package render

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"compy-ide/util/api/internal/contract"
)

// WriteEditorLibrary generates profile-filtered LuaCATS `.d.lua` stubs and a
// `.luarc.json` file under outDir (`dist/api/<profile>/library/`) directly from
// the normalized profile contract so unavailable entries, fields, and overloads
// are excluded cleanly.
func WriteEditorLibrary(outDir string, c *contract.Contract) error {
	if err := os.MkdirAll(outDir, 0o755); err != nil {
		return err
	}

	var sb strings.Builder
	sb.WriteString(fmt.Sprintf("---@meta %s\n", c.Surface))
	sb.WriteString(fmt.Sprintf("-- Generated profile-filtered LuaCATS library for %s (%s).\n\n", c.Surface, c.Profile.ID))

	// Emit named types first.
	for _, td := range c.Types {
		writeDocComment(&sb, td.Description)
		switch td.Kind {
		case "alias":
			if td.Target != nil {
				sb.WriteString(fmt.Sprintf("---@alias %s %s\n\n", td.Name, contract.FormatType(*td.Target)))
			}
		case "enum":
			sb.WriteString(fmt.Sprintf("---@enum %s\n", td.Name))
			sb.WriteString(fmt.Sprintf("local %s = {\n", td.Name))
			for _, ev := range td.EnumValues {
				writeDocComment(&sb, ev.Description)
				if ev.KeyKind == "integer" {
					sb.WriteString(fmt.Sprintf("  [%v] = %s,\n", ev.Key, contract.FormatLiteral(ev.Literal)))
				} else {
					sb.WriteString(fmt.Sprintf("  %s = %s,\n", ev.Name, contract.FormatLiteral(ev.Literal)))
				}
			}
			sb.WriteString("}\n\n")
		case "class":
			exact := ""
			if td.Members == "closed" {
				exact = "(exact) "
			}
			if len(td.Extends) > 0 {
				exts := make([]string, len(td.Extends))
				for i, e := range td.Extends {
					exts[i] = contract.FormatType(e)
				}
				sb.WriteString(fmt.Sprintf("---@class %s%s : %s\n", exact, td.Name, strings.Join(exts, ", ")))
			} else {
				sb.WriteString(fmt.Sprintf("---@class %s%s\n", exact, td.Name))
			}
			for _, f := range td.Fields {
				vis := ""
				if f.Visibility != "" && f.Visibility != "public" {
					vis = f.Visibility + " "
				}
				opt := ""
				if f.Optional {
					opt = "?"
				}
				fname := f.Name
				if fname == "" && f.IndexType != nil {
					fname = "[" + contract.FormatType(*f.IndexType) + "]"
				}
				desc := ""
				if f.Description != "" {
					desc = " " + strings.ReplaceAll(strings.TrimSpace(f.Description), "\n", " ")
				}
				sb.WriteString(fmt.Sprintf("---@field %s%s%s %s%s\n", vis, fname, opt, contract.FormatType(f.Type), desc))
			}
			if len(td.Methods) > 0 {
				sb.WriteString(fmt.Sprintf("local %s = {}\n\n", td.Name))
				for _, mth := range td.Methods {
					for _, cf := range mth.CallForms {
						writeCallFormStub(&sb, td.Name+":"+mth.Name, cf)
					}
				}
			} else {
				sb.WriteString("\n")
			}
		}
	}

	// Emit runtime entries grouped by global vs module root.
	var globalEntries []contract.Entry
	moduleEntries := make(map[string][]contract.Entry)
	for _, e := range c.Entries {
		if e.ExportRoot.Kind == "module" {
			moduleEntries[e.ExportRoot.Name] = append(moduleEntries[e.ExportRoot.Name], e)
		} else {
			globalEntries = append(globalEntries, e)
		}
	}

	// Emit namespaces before their children.
	sortEntriesForStubs(globalEntries)
	for _, e := range globalEntries {
		writeEntryStub(&sb, e, e.Path)
	}

	stubPath := filepath.Join(outDir, contract.MakeAnchor(c.Surface)+".d.lua")
	if err := os.WriteFile(stubPath, []byte(sb.String()), 0o644); err != nil {
		return err
	}

	// Emit module stubs as `<moduleName>.d.lua` with `---@meta <moduleName>` and `return M`.
	modNames := make([]string, 0, len(moduleEntries))
	for mn := range moduleEntries {
		modNames = append(modNames, mn)
	}
	sort.Strings(modNames)
	for _, mn := range modNames {
		entries := moduleEntries[mn]
		sortEntriesForStubs(entries)
		var msb strings.Builder
		msb.WriteString(fmt.Sprintf("---@meta %s\n\n", mn))
		msb.WriteString("local _M = {}\n\n")
		for _, e := range entries {
			if e.Path == mn {
				continue
			}
			subPath := strings.TrimPrefix(e.Path, mn)
			target := "_M" + subPath
			writeEntryStub(&msb, e, target)
		}
		msb.WriteString("return _M\n")
		mPath := filepath.Join(outDir, mn+".d.lua")
		if err := os.WriteFile(mPath, []byte(msb.String()), 0o644); err != nil {
			return err
		}
	}

	// Emit profile-specific LuaLS settings `.luarc.json`.
	var importedGlobals []string
	seenImp := make(map[string]bool)
	for _, imp := range c.Imports {
		for _, g := range imp.Globals {
			if !seenImp[g] {
				seenImp[g] = true
				importedGlobals = append(importedGlobals, g)
			}
		}
		for _, mod := range imp.Modules {
			if !seenImp[mod] {
				seenImp[mod] = true
				importedGlobals = append(importedGlobals, mod)
			}
		}
	}
	sort.Strings(importedGlobals)

	luarc := map[string]any{
		"runtime.version":          c.Profile.LuaVersion,
		"workspace.library":        []string{"."},
		"workspace.checkThirdParty": false,
		"diagnostics.disable":      []string{"duplicate-set-field"},
		"diagnostics.globals":      importedGlobals,
	}
	luarcBytes, err := json.MarshalIndent(luarc, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(outDir, ".luarc.json"), append(luarcBytes, '\n'), 0o644)
}

func writeEntryStub(sb *strings.Builder, e contract.Entry, targetPath string) {
	switch e.Kind {
	case "namespace", "collection":
		writeDocComment(sb, e.Description)
		if e.Type != nil {
			sb.WriteString(fmt.Sprintf("---@type %s\n", contract.FormatType(*e.Type)))
		} else if e.Kind == "namespace" && e.Members == "closed" {
			sb.WriteString(fmt.Sprintf("---@class %s\n", targetPath))
		}
		sb.WriteString(fmt.Sprintf("%s = {}\n\n", targetPath))
	case "enum":
		writeDocComment(sb, e.Description)
		sb.WriteString(fmt.Sprintf("%s = {\n", targetPath))
		for _, ev := range e.EnumValues {
			writeDocComment(sb, ev.Description)
			if ev.KeyKind == "integer" {
				sb.WriteString(fmt.Sprintf("  [%v] = %s,\n", ev.Key, contract.FormatLiteral(ev.Literal)))
			} else {
				sb.WriteString(fmt.Sprintf("  %s = %s,\n", ev.Name, contract.FormatLiteral(ev.Literal)))
			}
		}
		sb.WriteString("}\n\n")
	case "alias":
		writeDocComment(sb, e.Description)
		sb.WriteString(fmt.Sprintf("%s = %s\n\n", targetPath, e.AliasOf))
	case "constant":
		writeDocComment(sb, e.Description)
		if e.Type != nil {
			sb.WriteString(fmt.Sprintf("---@type %s\n", contract.FormatType(*e.Type)))
		}
		if e.Literal != nil && e.Literal.Known {
			sb.WriteString(fmt.Sprintf("%s = %s\n\n", targetPath, contract.FormatLiteral(*e.Literal)))
		} else {
			sb.WriteString(fmt.Sprintf("%s = nil\n\n", targetPath))
		}
	case "callback", "field":
		if len(e.CallForms) > 0 && e.Initial == nil {
			for _, cf := range e.CallForms {
				writeCallFormStub(sb, targetPath, cf)
			}
		} else {
			writeDocComment(sb, e.Description)
			if e.Type != nil {
				sb.WriteString(fmt.Sprintf("---@type %s\n", contract.FormatType(*e.Type)))
			}
			sb.WriteString(fmt.Sprintf("%s = nil\n\n", targetPath))
		}
	case "function", "method":
		for _, cf := range e.CallForms {
			writeCallFormStub(sb, targetPath, cf)
		}
	}
}

func writeCallFormStub(sb *strings.Builder, targetPath string, cf contract.CallForm) {
	writeDocComment(sb, cf.Description)
	if cf.Async {
		sb.WriteString("---@async\n")
	}
	if cf.Deprecated {
		sb.WriteString("---@deprecated\n")
	}
	var argNames []string
	for _, p := range cf.Params {
		opt := ""
		if p.Optional && !p.Vararg {
			opt = "?"
		}
		desc := ""
		if p.Description != "" {
			desc = " " + strings.ReplaceAll(strings.TrimSpace(p.Description), "\n", " ")
		}
		if p.Vararg {
			sb.WriteString(fmt.Sprintf("---@param ... %s%s\n", contract.FormatType(p.Type), desc))
			argNames = append(argNames, "...")
		} else {
			sb.WriteString(fmt.Sprintf("---@param %s%s %s%s\n", p.Name, opt, contract.FormatType(p.Type), desc))
			argNames = append(argNames, p.Name)
		}
	}
	for _, r := range cf.Returns {
		rt := contract.FormatType(r.Type)
		if r.Optional && !strings.HasSuffix(rt, "?") {
			rt += "?"
		}
		rname := r.Name
		if r.Vararg {
			rname = "..."
		}
		desc := ""
		if r.Description != "" {
			desc = " " + strings.ReplaceAll(strings.TrimSpace(r.Description), "\n", " ")
		}
		if rname != "" {
			sb.WriteString(fmt.Sprintf("---@return %s %s%s\n", rt, rname, desc))
		} else {
			sb.WriteString(fmt.Sprintf("---@return %s%s\n", rt, desc))
		}
	}
	fnName := targetPath
	if cf.Method && !strings.Contains(fnName, ":") {
		if idx := strings.LastIndex(fnName, "."); idx >= 0 {
			fnName = fnName[:idx] + ":" + fnName[idx+1:]
		}
	}
	sb.WriteString(fmt.Sprintf("function %s(%s) end\n\n", fnName, strings.Join(argNames, ", ")))
}

func writeDocComment(sb *strings.Builder, desc string) {
	if strings.TrimSpace(desc) == "" {
		return
	}
	for _, line := range strings.Split(strings.TrimRight(desc, "\n"), "\n") {
		if line == "" {
			sb.WriteString("---\n")
		} else {
			sb.WriteString("---" + line + "\n")
		}
	}
}

func sortEntriesForStubs(entries []contract.Entry) {
	rank := func(kind string) int {
		switch kind {
		case "namespace", "collection", "enum":
			return 0
		case "constant", "field", "callback":
			return 1
		case "function", "method":
			return 2
		case "alias":
			return 3
		default:
			return 4
		}
	}
	sort.Slice(entries, func(i, j int) bool {
		ri, rj := rank(entries[i].Kind), rank(entries[j].Kind)
		if ri != rj {
			return ri < rj
		}
		di := strings.Count(entries[i].Path, ".")
		dj := strings.Count(entries[j].Path, ".")
		if di != dj {
			return di < dj
		}
		return entries[i].Path < entries[j].Path
	})
}
