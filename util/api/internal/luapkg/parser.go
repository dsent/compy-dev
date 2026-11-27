package luapkg

import (
	"fmt"
	"strconv"
)

// LiteralValue is a parsed Lua literal AST value without executing Lua.
type LiteralValue struct {
	Kind   string // "string", "number", "bool", "table"
	Str    string
	Num    float64
	IsInt  bool
	Int    int64
	Bool   bool
	Table  *LiteralTable
	Line   int
	Column int
}

// LiteralTable preserves both ordered entries and key lookup while rejecting
// duplicate keys and mixed array/map ambiguity during schema decoding.
type LiteralTable struct {
	Entries []TableEntry
	ByKey   map[string]LiteralValue
	Array   []LiteralValue
	HasMap  bool
	HasArr  bool
}

type TableEntry struct {
	IsIndexed bool
	Key       string
	Value     LiteralValue
	Line      int
	Column    int
}

type parser struct {
	file string
	toks []token
	pos  int
}

// ParseLiteralModule parses a pure literal Lua file of the form `return { ... }`
// without executing Lua.
func ParseLiteralModule(file, src string) (*LiteralTable, error) {
	lex := newLexer(file, src)
	var toks []token
	for {
		tok, err := lex.next()
		if err != nil {
			return nil, err
		}
		toks = append(toks, tok)
		if tok.kind == tokEOF {
			break
		}
	}
	p := &parser{file: file, toks: toks}
	ret := p.peek()
	if ret.kind != tokIdent || ret.text != "return" {
		return nil, p.errf(ret, "literal Lua manifest must begin with 'return { ... }'")
	}
	p.advance()
	val, err := p.parseValue()
	if err != nil {
		return nil, err
	}
	if val.Kind != "table" {
		return nil, fmt.Errorf("%s:%d:%d: manifest return value must be a table literal", file, val.Line, val.Column)
	}
	if p.peek().kind == tokSemicolon {
		p.advance()
	}
	if p.peek().kind != tokEOF {
		return nil, p.errf(p.peek(), "unexpected trailing token %q after manifest table", p.peek().text)
	}
	return val.Table, nil
}

func (p *parser) peek() token {
	if p.pos >= len(p.toks) {
		return token{kind: tokEOF}
	}
	return p.toks[p.pos]
}

func (p *parser) peekAt(off int) token {
	if p.pos+off >= len(p.toks) {
		return token{kind: tokEOF}
	}
	return p.toks[p.pos+off]
}

func (p *parser) advance() token {
	t := p.peek()
	if p.pos < len(p.toks) {
		p.pos++
	}
	return t
}

func (p *parser) errf(t token, format string, args ...any) error {
	return fmt.Errorf("%s:%d:%d: %s", p.file, t.line, t.col, fmt.Sprintf(format, args...))
}

func (p *parser) parseValue() (LiteralValue, error) {
	t := p.peek()
	switch t.kind {
	case tokString:
		p.advance()
		return LiteralValue{Kind: "string", Str: t.text, Line: t.line, Column: t.col}, nil
	case tokNumber:
		p.advance()
		return p.parseNumber(t, false)
	case tokMinus:
		p.advance()
		numTok := p.peek()
		if numTok.kind != tokNumber {
			return LiteralValue{}, p.errf(numTok, "expected numeric literal after '-'")
		}
		p.advance()
		v, err := p.parseNumber(numTok, true)
		v.Line = t.line
		v.Column = t.col
		return v, err
	case tokIdent:
		if t.text == "true" {
			p.advance()
			return LiteralValue{Kind: "bool", Bool: true, Line: t.line, Column: t.col}, nil
		}
		if t.text == "false" {
			p.advance()
			return LiteralValue{Kind: "bool", Bool: false, Line: t.line, Column: t.col}, nil
		}
		return LiteralValue{}, p.errf(t, "non-literal identifier %q is not allowed in package manifest", t.text)
	case tokLBrace:
		tbl, err := p.parseTable()
		if err != nil {
			return LiteralValue{}, err
		}
		return LiteralValue{Kind: "table", Table: tbl, Line: t.line, Column: t.col}, nil
	default:
		return LiteralValue{}, p.errf(t, "unexpected token %q where a literal value was expected", t.text)
	}
}

func (p *parser) parseNumber(t token, neg bool) (LiteralValue, error) {
	raw := t.text
	if neg {
		raw = "-" + raw
	}
	if i, err := strconv.ParseInt(raw, 0, 64); err == nil {
		return LiteralValue{Kind: "number", Num: float64(i), IsInt: true, Int: i, Line: t.line, Column: t.col}, nil
	}
	f, err := strconv.ParseFloat(raw, 64)
	if err != nil {
		return LiteralValue{}, p.errf(t, "invalid numeric literal %q", raw)
	}
	return LiteralValue{Kind: "number", Num: f, Line: t.line, Column: t.col}, nil
}

func (p *parser) parseTable() (*LiteralTable, error) {
	open := p.advance() // '{'
	if open.kind != tokLBrace {
		return nil, p.errf(open, "expected '{'")
	}
	tbl := &LiteralTable{
		ByKey: make(map[string]LiteralValue),
	}
	for {
		t := p.peek()
		if t.kind == tokRBrace {
			p.advance()
			return tbl, nil
		}
		if t.kind == tokEOF {
			return nil, p.errf(open, "unterminated table literal")
		}

		// Bracketed string key: ["foo"] = val
		if t.kind == tokLBracket {
			p.advance()
			keyTok := p.peek()
			if keyTok.kind != tokString {
				return nil, p.errf(keyTok, "table bracket key must be a string literal")
			}
			p.advance()
			rb := p.peek()
			if rb.kind != tokRBracket {
				return nil, p.errf(rb, "expected ']' after bracket key")
			}
			p.advance()
			eq := p.peek()
			if eq.kind != tokAssign {
				return nil, p.errf(eq, "expected '=' after table key")
			}
			p.advance()
			val, err := p.parseValue()
			if err != nil {
				return nil, err
			}
			if _, exists := tbl.ByKey[keyTok.text]; exists {
				return nil, p.errf(keyTok, "duplicate table key %q", keyTok.text)
			}
			tbl.HasMap = true
			tbl.ByKey[keyTok.text] = val
			tbl.Entries = append(tbl.Entries, TableEntry{Key: keyTok.text, Value: val, Line: keyTok.line, Column: keyTok.col})
		} else if t.kind == tokIdent && p.peekAt(1).kind == tokAssign {
			keyTok := p.advance()
			p.advance() // '='
			val, err := p.parseValue()
			if err != nil {
				return nil, err
			}
			if _, exists := tbl.ByKey[keyTok.text]; exists {
				return nil, p.errf(keyTok, "duplicate table key %q", keyTok.text)
			}
			tbl.HasMap = true
			tbl.ByKey[keyTok.text] = val
			tbl.Entries = append(tbl.Entries, TableEntry{Key: keyTok.text, Value: val, Line: keyTok.line, Column: keyTok.col})
		} else {
			val, err := p.parseValue()
			if err != nil {
				return nil, err
			}
			tbl.HasArr = true
			tbl.Array = append(tbl.Array, val)
			tbl.Entries = append(tbl.Entries, TableEntry{IsIndexed: true, Value: val, Line: val.Line, Column: val.Column})
		}

		sep := p.peek()
		if sep.kind == tokComma || sep.kind == tokSemicolon {
			p.advance()
		} else if sep.kind != tokRBrace {
			return nil, p.errf(sep, "expected ',', ';', or '}' in table literal")
		}
	}
}
