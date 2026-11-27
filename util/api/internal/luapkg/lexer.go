package luapkg

import (
	"fmt"
	"strconv"
	"strings"
)

type tokenKind int

const (
	tokEOF tokenKind = iota
	tokIdent
	tokString
	tokNumber
	tokLBrace
	tokRBrace
	tokLBracket
	tokRBracket
	tokAssign
	tokComma
	tokSemicolon
	tokMinus
)

type token struct {
	kind tokenKind
	text string
	line int
	col  int
}

type lexer struct {
	src  string
	file string
	pos  int
	line int
	col  int
}

func newLexer(file, src string) *lexer {
	return &lexer{src: src, file: file, pos: 0, line: 1, col: 1}
}

func (l *lexer) peek() byte {
	if l.pos >= len(l.src) {
		return 0
	}
	return l.src[l.pos]
}

func (l *lexer) peekAt(off int) byte {
	if l.pos+off >= len(l.src) {
		return 0
	}
	return l.src[l.pos+off]
}

func (l *lexer) advance() byte {
	if l.pos >= len(l.src) {
		return 0
	}
	ch := l.src[l.pos]
	l.pos++
	if ch == '\n' {
		l.line++
		l.col = 1
	} else {
		l.col++
	}
	return ch
}

func (l *lexer) errf(line, col int, format string, args ...any) error {
	return fmt.Errorf("%s:%d:%d: %s", l.file, line, col, fmt.Sprintf(format, args...))
}

func (l *lexer) longBracketLevel() int {
	if l.peek() != '[' {
		return -1
	}
	i := 1
	for l.peekAt(i) == '=' {
		i++
	}
	if l.peekAt(i) == '[' {
		return i - 1
	}
	return -1
}

func (l *lexer) readLongString(level int, startLine, startCol int) (string, error) {
	// consume '[' + '='*level + '['
	for i := 0; i < level+2; i++ {
		l.advance()
	}
	// Lua strips an immediately following newline in long brackets.
	if l.peek() == '\r' {
		l.advance()
		if l.peek() == '\n' {
			l.advance()
		}
	} else if l.peek() == '\n' {
		l.advance()
	}
	var sb strings.Builder
	for l.pos < len(l.src) {
		if l.peek() == ']' {
			eq := 0
			for l.peekAt(1+eq) == '=' {
				eq++
			}
			if eq == level && l.peekAt(1+eq) == ']' {
				for i := 0; i < level+2; i++ {
					l.advance()
				}
				return sb.String(), nil
			}
		}
		sb.WriteByte(l.advance())
	}
	return "", l.errf(startLine, startCol, "unterminated long string or comment")
}

func (l *lexer) skipSpaceAndComments() error {
	for l.pos < len(l.src) {
		ch := l.peek()
		if ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n' {
			l.advance()
			continue
		}
		if ch == '-' && l.peekAt(1) == '-' {
			sl, sc := l.line, l.col
			l.advance()
			l.advance()
			if lvl := l.longBracketLevel(); lvl >= 0 {
				if _, err := l.readLongString(lvl, sl, sc); err != nil {
					return err
				}
			} else {
				for l.pos < len(l.src) && l.peek() != '\n' {
					l.advance()
				}
			}
			continue
		}
		break
	}
	return nil
}

func (l *lexer) readQuotedString(quote byte, startLine, startCol int) (string, error) {
	l.advance() // opening quote
	var sb strings.Builder
	for l.pos < len(l.src) {
		ch := l.advance()
		if ch == quote {
			return sb.String(), nil
		}
		if ch == '\n' || ch == '\r' {
			return "", l.errf(startLine, startCol, "unterminated string literal")
		}
		if ch == '\\' {
			if l.pos >= len(l.src) {
				return "", l.errf(startLine, startCol, "unterminated escape sequence")
			}
			esc := l.advance()
			switch esc {
			case 'a':
				sb.WriteByte('\a')
			case 'b':
				sb.WriteByte('\b')
			case 'f':
				sb.WriteByte('\f')
			case 'n':
				sb.WriteByte('\n')
			case 'r':
				sb.WriteByte('\r')
			case 't':
				sb.WriteByte('\t')
			case 'v':
				sb.WriteByte('\v')
			case '\\', '"', '\'':
				sb.WriteByte(esc)
			case '\n':
				sb.WriteByte('\n')
			case 'x':
				if l.pos+2 > len(l.src) {
					return "", l.errf(l.line, l.col, "invalid hex escape")
				}
				hex := l.src[l.pos : l.pos+2]
				v, err := strconv.ParseUint(hex, 16, 8)
				if err != nil {
					return "", l.errf(l.line, l.col, "invalid hex escape \\x%s", hex)
				}
				l.advance()
				l.advance()
				sb.WriteByte(byte(v))
			default:
				if esc >= '0' && esc <= '9' {
					digits := string(esc)
					for i := 0; i < 2 && l.peek() >= '0' && l.peek() <= '9'; i++ {
						digits += string(l.advance())
					}
					v, err := strconv.Atoi(digits)
					if err != nil || v > 255 {
						return "", l.errf(l.line, l.col, "invalid decimal escape \\%s", digits)
					}
					sb.WriteByte(byte(v))
				} else {
					return "", l.errf(l.line, l.col, "unsupported string escape \\%c", esc)
				}
			}
			continue
		}
		sb.WriteByte(ch)
	}
	return "", l.errf(startLine, startCol, "unterminated string literal")
}

func isIdentStart(ch byte) bool {
	return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch == '_'
}

func isIdentCont(ch byte) bool {
	return isIdentStart(ch) || (ch >= '0' && ch <= '9')
}

func (l *lexer) next() (token, error) {
	if err := l.skipSpaceAndComments(); err != nil {
		return token{}, err
	}
	if l.pos >= len(l.src) {
		return token{kind: tokEOF, line: l.line, col: l.col}, nil
	}
	sl, sc := l.line, l.col
	ch := l.peek()

	switch ch {
	case '{':
		l.advance()
		return token{kind: tokLBrace, text: "{", line: sl, col: sc}, nil
	case '}':
		l.advance()
		return token{kind: tokRBrace, text: "}", line: sl, col: sc}, nil
	case '[':
		if lvl := l.longBracketLevel(); lvl >= 0 {
			s, err := l.readLongString(lvl, sl, sc)
			if err != nil {
				return token{}, err
			}
			return token{kind: tokString, text: s, line: sl, col: sc}, nil
		}
		l.advance()
		return token{kind: tokLBracket, text: "[", line: sl, col: sc}, nil
	case ']':
		l.advance()
		return token{kind: tokRBracket, text: "]", line: sl, col: sc}, nil
	case '=':
		l.advance()
		return token{kind: tokAssign, text: "=", line: sl, col: sc}, nil
	case ',':
		l.advance()
		return token{kind: tokComma, text: ",", line: sl, col: sc}, nil
	case ';':
		l.advance()
		return token{kind: tokSemicolon, text: ";", line: sl, col: sc}, nil
	case '-':
		l.advance()
		return token{kind: tokMinus, text: "-", line: sl, col: sc}, nil
	case '"', '\'':
		s, err := l.readQuotedString(ch, sl, sc)
		if err != nil {
			return token{}, err
		}
		return token{kind: tokString, text: s, line: sl, col: sc}, nil
	}

	if isIdentStart(ch) {
		start := l.pos
		for isIdentCont(l.peek()) {
			l.advance()
		}
		return token{kind: tokIdent, text: l.src[start:l.pos], line: sl, col: sc}, nil
	}

	if (ch >= '0' && ch <= '9') || (ch == '.' && l.peekAt(1) >= '0' && l.peekAt(1) <= '9') {
		start := l.pos
		if ch == '0' && (l.peekAt(1) == 'x' || l.peekAt(1) == 'X') {
			l.advance()
			l.advance()
			for {
				c := l.peek()
				if (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F') {
					l.advance()
				} else {
					break
				}
			}
		} else {
			for l.peek() >= '0' && l.peek() <= '9' {
				l.advance()
			}
			if l.peek() == '.' {
				l.advance()
				for l.peek() >= '0' && l.peek() <= '9' {
					l.advance()
				}
			}
			if l.peek() == 'e' || l.peek() == 'E' {
				l.advance()
				if l.peek() == '+' || l.peek() == '-' {
					l.advance()
				}
				for l.peek() >= '0' && l.peek() <= '9' {
					l.advance()
				}
			}
		}
		return token{kind: tokNumber, text: l.src[start:l.pos], line: sl, col: sc}, nil
	}

	return token{}, l.errf(sl, sc, "unexpected character %q in literal Lua table", ch)
}
