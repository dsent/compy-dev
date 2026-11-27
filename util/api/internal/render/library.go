package render

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"compy-ide/util/api/internal/contract"
	"compy-ide/util/api/internal/luals"
)

// GeneratedLibraryHeaderPrefix identifies LuaCATS `.d.lua` stub files written by
// compy-api so stale generated stubs can be removed on rebuild without touching
// handwritten user files.
const GeneratedLibraryHeaderPrefix = "-- Generated profile-filtered LuaCATS "

// IsGeneratedLibraryStub reports whether path is a regular `.d.lua` file
// carrying the compy-api generated library stub header.
func IsGeneratedLibraryStub(path string) bool {
	if !strings.HasSuffix(path, ".d.lua") {
		return false
	}
	info, err := os.Lstat(path)
	if err != nil || !info.Mode().IsRegular() {
		return false
	}
	f, err := os.Open(path)
	if err != nil {
		return false
	}
	defer f.Close()
	buf := make([]byte, 512)
	n, _ := io.ReadFull(f, buf)
	head := bytes.ReplaceAll(buf[:n], []byte("\r\n"), []byte("\n"))
	for _, line := range bytes.Split(head, []byte("\n")) {
		if bytes.HasPrefix(line, []byte(GeneratedLibraryHeaderPrefix)) {
			return true
		}
	}
	return false
}

// WriteEditorLibrary generates profile-filtered LuaCATS `.d.lua` stubs and a
// `.luarc.json` file under outDir (`dist/api/<profile>/library/`) directly from
// the normalized profile contract so unavailable entries, fields, and overloads
// are excluded cleanly. After all new files are written, any stale `.d.lua`
// files in outDir carrying the compy-api generated header are removed while
// handwritten files are preserved.
func WriteEditorLibrary(outDir string, c *contract.Contract) error {
	_, err := WriteEditorLibraryFiles(outDir, c)
	return err
}

// WriteEditorLibraryFiles writes the editor library into outDir, cleans stale
// compy-api generated `.d.lua` stubs in outDir after successful generation, and
// returns the sorted basenames of files written in outDir.
func WriteEditorLibraryFiles(outDir string, c *contract.Contract) ([]string, error) {
	if err := os.MkdirAll(outDir, 0o755); err != nil {
		return nil, err
	}

	// Group runtime entries by global vs module root up front so module names
	// and filenames are known before emitting the surface/named-types stub.
	var globalEntries []contract.Entry
	moduleEntries := make(map[string][]contract.Entry)
	for _, e := range c.Entries {
		if e.ExportRoot.Kind == "module" {
			moduleEntries[e.ExportRoot.Name] = append(moduleEntries[e.ExportRoot.Name], e)
		} else {
			globalEntries = append(globalEntries, e)
		}
	}

	modNames := make([]string, 0, len(moduleEntries))
	modFiles := make(map[string]bool, len(moduleEntries))
	modNameSet := make(map[string]bool, len(moduleEntries))
	for mn := range moduleEntries {
		modNames = append(modNames, mn)
		modFiles[mn+".d.lua"] = true
		modNameSet[mn] = true
	}
	sort.Strings(modNames)

	var sb strings.Builder
	if modNameSet[c.Surface] {
		sb.WriteString("---@meta\n")
	} else {
		sb.WriteString(fmt.Sprintf("---@meta %s\n", c.Surface))
	}
	sb.WriteString(fmt.Sprintf("%slibrary for %s (%s).\n\n", GeneratedLibraryHeaderPrefix, c.Surface, c.Profile.ID))

	// Emit named types first.
	for _, td := range c.Types {
		writeDocComment(&sb, td.Description)
		typeNameWithGen := td.Name + formatGenericSuffix(td.Generics)
		switch td.Kind {
		case "alias":
			if td.Target != nil {
				sb.WriteString(fmt.Sprintf("---@alias %s %s\n\n", typeNameWithGen, contract.FormatType(*td.Target)))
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
			hasIndexField := false
			for _, f := range td.Fields {
				if f.IndexType != nil {
					hasIndexField = true
					break
				}
			}
			exact := ""
			if td.Members == "closed" && !hasIndexField {
				exact = "(exact) "
			}
			if len(td.Extends) > 0 {
				exts := make([]string, len(td.Extends))
				for i, e := range td.Extends {
					exts[i] = contract.FormatType(e)
				}
				sb.WriteString(fmt.Sprintf("---@class %s%s : %s\n", exact, typeNameWithGen, strings.Join(exts, ", ")))
			} else {
				sb.WriteString(fmt.Sprintf("---@class %s%s\n", exact, typeNameWithGen))
			}
			for _, f := range td.Fields {
				vis := ""
				if f.Visibility != "" && f.Visibility != "public" {
					vis = f.Visibility + " "
				}
				opt := ""
				ftExpr := f.Type
				if f.Optional {
					opt = "?"
					ftExpr = contract.StripTopOptional(ftExpr)
				}
				ft := contract.FormatType(ftExpr)
				fname := f.Name
				if fname == "" && f.IndexType != nil {
					fname = "[" + contract.FormatType(*f.IndexType) + "]"
				}
				desc := ""
				if f.Description != "" {
					desc = " " + strings.ReplaceAll(strings.TrimSpace(f.Description), "\n", " ")
				}
				sb.WriteString(fmt.Sprintf("---@field %s%s%s %s%s\n", vis, fname, opt, ft, desc))
			}
			if len(td.Methods) > 0 {
				sb.WriteString(fmt.Sprintf("local %s = {}\n\n", td.Name))
				for _, mth := range td.Methods {
					writeCallFormsStub(&sb, td.Name+":"+mth.Name, mth.CallForms)
				}
			} else {
				sb.WriteString("\n")
			}
		}
	}

	// Emit namespaces before their children.
	sortEntriesForStubs(globalEntries)
	for _, e := range globalEntries {
		writeEntryStub(&sb, e, e.Path)
	}

	written := make(map[string]bool)

	// Keep module filenames intact for LuaLS `require(...)` resolution; if the
	// surface anchor matches any module basename, choose a distinct filename for
	// the surface/named-types stub so named types are never overwritten.
	baseStem := contract.MakeAnchor(c.Surface)
	stubBase := baseStem + ".d.lua"
	if modFiles[stubBase] {
		stubBase = baseStem + "-surface.d.lua"
		for n := 2; modFiles[stubBase]; n++ {
			stubBase = fmt.Sprintf("%s-surface-%d.d.lua", baseStem, n)
		}
	}
	stubPath := filepath.Join(outDir, stubBase)
	if err := os.WriteFile(stubPath, []byte(sb.String()), 0o644); err != nil {
		return nil, err
	}
	written[stubBase] = true

	// Emit module stubs as `<moduleName>.d.lua` with `---@meta <moduleName>` and `return M`.
	for _, mn := range modNames {
		entries := moduleEntries[mn]
		sortEntriesForStubs(entries)
		var msb strings.Builder
		msb.WriteString(fmt.Sprintf("---@meta %s\n", mn))
		msb.WriteString(fmt.Sprintf("%smodule stub for %s (%s).\n\n", GeneratedLibraryHeaderPrefix, c.Surface, c.Profile.ID))
		msb.WriteString("local _M = {}\n\n")
		for _, e := range entries {
			if e.Path == mn {
				continue
			}
			subPath := strings.TrimPrefix(e.Path, mn)
			target := "_M" + subPath
			if e.AliasOf == mn || strings.HasPrefix(e.AliasOf, mn+".") {
				e.AliasOf = "_M" + strings.TrimPrefix(e.AliasOf, mn)
			}
			writeEntryStub(&msb, e, target)
		}
		msb.WriteString("return _M\n")
		mBase := mn + ".d.lua"
		mPath := filepath.Join(outDir, mBase)
		if err := os.WriteFile(mPath, []byte(msb.String()), 0o644); err != nil {
			return nil, err
		}
		written[mBase] = true
	}

	// Emit profile-specific LuaLS settings `.luarc.json`.
	// `workspace.library` stays empty here so checking the library directory
	// directly does not load its own `.d.lua` files twice; consumer workspaces
	// point their own `workspace.library` at this directory.
	// `diagnostics.globals` always serializes as a JSON array (`[]`, never `null`)
	// containing root global identifiers only (never dotted sub-paths).
	importedGlobals := make([]string, 0)
	seenImp := make(map[string]bool)
	addRootGlobal := func(name string) {
		root := name
		if dot := strings.IndexByte(root, '.'); dot >= 0 {
			root = root[:dot]
		}
		if root == "" || seenImp[root] {
			return
		}
		seenImp[root] = true
		importedGlobals = append(importedGlobals, root)
	}
	for _, imp := range c.Imports {
		for _, g := range imp.Globals {
			addRootGlobal(g)
		}
		for _, mod := range imp.Modules {
			addRootGlobal(mod)
		}
	}
	sort.Strings(importedGlobals)

	luarc := map[string]any{
		"runtime.version":           c.Profile.LuaVersion,
		"workspace.library":         []string{},
		"workspace.checkThirdParty": false,
		"diagnostics.disable":       []string{"duplicate-set-field"},
		"diagnostics.globals":       importedGlobals,
		"diagnostics.severity": map[string]string{
			"undefined-field": "Warning",
		},
	}
	if builtins := buildRuntimeBuiltins(c.Imports); builtins != nil {
		luarc["runtime.builtin"] = builtins
	}
	luarcBytes, err := json.MarshalIndent(luarc, "", "  ")
	if err != nil {
		return nil, err
	}
	if err := os.WriteFile(filepath.Join(outDir, ".luarc.json"), append(luarcBytes, '\n'), 0o644); err != nil {
		return nil, err
	}
	written[".luarc.json"] = true

	// Remove stale tool-generated `.d.lua` stubs from previous runs after all
	// current files have been written successfully. Handwritten files are never
	// touched.
	if err := cleanupStaleLibraryStubs(outDir, written); err != nil {
		return nil, err
	}

	names := make([]string, 0, len(written))
	for name := range written {
		names = append(names, name)
	}
	sort.Strings(names)
	return names, nil
}

func cleanupStaleLibraryStubs(outDir string, written map[string]bool) error {
	entries, err := os.ReadDir(outDir)
	if err != nil {
		return err
	}
	for _, ent := range entries {
		if ent.IsDir() {
			continue
		}
		name := ent.Name()
		if written[name] || !strings.HasSuffix(name, ".d.lua") {
			continue
		}
		full := filepath.Join(outDir, name)
		if IsGeneratedLibraryStub(full) {
			if err := os.Remove(full); err != nil && !os.IsNotExist(err) {
				return err
			}
		}
	}
	return nil
}

var lualsBuiltinLibs = []string{
	"basic",
	"bit",
	"bit32",
	"builtin",
	"coroutine",
	"debug",
	"ffi",
	"io",
	"jit",
	"jit.profile",
	"jit.util",
	"math",
	"os",
	"package",
	"string",
	"string.buffer",
	"table",
	"table.clear",
	"table.new",
	"utf8",
}

// buildRuntimeBuiltins selectively disables LuaLS standard library builtins that
// are not imported by the surface when the surface declares explicit Lua runtime
// imports (e.g., board.prompt enables basic/coroutine/table/string/math and
// disables os/debug/io/package/ffi/jit/utf8 so prompt-only `io.write` works
// while `os.remove` and `io.open` are rejected).
func buildRuntimeBuiltins(imports []contract.ImportInfo) map[string]string {
	hasLuaRuntimeImport := false
	for _, imp := range imports {
		if strings.HasPrefix(imp.Dependency, "lua-") || strings.HasPrefix(imp.Dependency, "luajit") ||
			strings.HasPrefix(imp.Surface, "lua51.") || strings.HasPrefix(imp.Surface, "luajit.") {
			hasLuaRuntimeImport = true
			break
		}
	}
	if !hasLuaRuntimeImport {
		return nil
	}
	builtins := make(map[string]string, len(lualsBuiltinLibs))
	for _, lib := range lualsBuiltinLibs {
		builtins[lib] = "disable"
	}
	builtins["builtin"] = "enable"
	for _, imp := range imports {
		if strings.HasSuffix(imp.Surface, ".base") || imp.Surface == "base" {
			builtins["basic"] = "enable"
		}
		for _, mod := range imp.Modules {
			if _, ok := builtins[mod]; ok {
				builtins[mod] = "enable"
			}
		}
		for _, g := range imp.Globals {
			if g == "utf8" {
				builtins["utf8"] = "enable"
			}
		}
	}
	return builtins
}

func formatGenericSuffix(generics []contract.GenericParam) string {
	if len(generics) == 0 {
		return ""
	}
	parts := make([]string, len(generics))
	for i, g := range generics {
		if g.Extends != nil {
			parts[i] = g.Name + ": " + contract.FormatType(*g.Extends)
		} else {
			parts[i] = g.Name
		}
	}
	return "<" + strings.Join(parts, ", ") + ">"
}

func formatGenericTag(generics []contract.GenericParam) string {
	if len(generics) == 0 {
		return ""
	}
	parts := make([]string, len(generics))
	for i, g := range generics {
		if g.Extends != nil {
			parts[i] = g.Name + ": " + contract.FormatType(*g.Extends)
		} else {
			parts[i] = g.Name
		}
	}
	return "---@generic " + strings.Join(parts, ", ") + "\n"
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
		if e.Type != nil {
			sb.WriteString(fmt.Sprintf("---@type %s\n", contract.FormatType(*e.Type)))
		}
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
			writeCallFormsStub(sb, targetPath, e.CallForms)
		} else {
			writeDocComment(sb, e.Description)
			if e.Type != nil {
				sb.WriteString(fmt.Sprintf("---@type %s\n", contract.FormatType(*e.Type)))
			}
			sb.WriteString(fmt.Sprintf("%s = nil\n\n", targetPath))
		}
	case "function", "method":
		writeCallFormsStub(sb, targetPath, e.CallForms)
	}
}

// writeCallFormsStub emits a single LuaCATS function declaration carrying all
// call forms via `---@overload` annotations when multiple forms are present.
// Using one function declaration with `---@overload` ensures aliases such as
// `prj = project` inherit every overload in LuaLS instead of only the last
// repeated `function` definition.
func writeCallFormsStub(sb *strings.Builder, targetPath string, forms []contract.CallForm) {
	if len(forms) == 0 {
		return
	}
	if len(forms) == 1 {
		writeCallFormStub(sb, targetPath, forms[0], nil, nil)
		return
	}

	// Prefer the first form with explicit generics as the primary declaration so
	// its parameter bindings stay directly attached to the function signature.
	primaryIdx := 0
	for i, cf := range forms {
		if len(cf.Generics) > 0 {
			primaryIdx = i
			break
		}
	}

	// Collect all unique generic parameters across all forms so `---@generic`
	// bounds apply to both `---@overload` lines and the primary declaration.
	var combinedGenerics []contract.GenericParam
	seenGen := make(map[string]bool)
	for _, cf := range forms {
		for _, g := range cf.Generics {
			if !seenGen[g.Name] {
				seenGen[g.Name] = true
				combinedGenerics = append(combinedGenerics, g)
			}
		}
	}

	overloads := make([]contract.CallForm, 0, len(forms)-1)
	for i, cf := range forms {
		if i != primaryIdx {
			overloads = append(overloads, cf)
		}
	}
	writeCallFormStub(sb, targetPath, forms[primaryIdx], overloads, combinedGenerics)
}

func callFormAsOverloadType(cf contract.CallForm) luals.TypeExpr {
	args := make([]luals.TypeFuncArg, 0, len(cf.Params)+1)
	if cf.Method && cf.Receiver != "" {
		args = append(args, luals.TypeFuncArg{
			Name: "self",
			Type: luals.TypeExpr{Kind: "name", Name: cf.Receiver},
		})
	}
	for _, p := range cf.Params {
		args = append(args, luals.TypeFuncArg{
			Name:     p.Name,
			Optional: p.Optional,
			Vararg:   p.Vararg,
			Type:     p.Type,
		})
	}
	rets := make([]luals.TypeFuncRet, 0, len(cf.Returns))
	for _, r := range cf.Returns {
		rets = append(rets, luals.TypeFuncRet{
			Position: r.Position,
			Name:     r.Name,
			Optional: r.Optional,
			Vararg:   r.Vararg,
			Type:     r.Type,
		})
	}
	return luals.TypeExpr{
		Kind:     "function",
		Async:    cf.Async,
		FuncArgs: args,
		Returns:  rets,
	}
}

func writeCallFormStub(sb *strings.Builder, targetPath string, cf contract.CallForm, overloads []contract.CallForm, sharedGenerics []contract.GenericParam) {
	writeDocComment(sb, cf.Description)
	if cf.Async {
		sb.WriteString("---@async\n")
	}
	if cf.Deprecated {
		sb.WriteString("---@deprecated\n")
	}
	generics := cf.Generics
	if len(sharedGenerics) > 0 {
		generics = sharedGenerics
	}
	if len(generics) > 0 {
		sb.WriteString(formatGenericTag(generics))
	}
	for _, ov := range overloads {
		sb.WriteString(fmt.Sprintf("---@overload %s\n", contract.FormatType(callFormAsOverloadType(ov))))
	}
	var argNames []string
	for _, p := range cf.Params {
		opt := ""
		ptExpr := p.Type
		if p.Optional && !p.Vararg {
			opt = "?"
			ptExpr = contract.StripTopOptional(ptExpr)
		}
		pt := contract.FormatType(ptExpr)
		desc := ""
		if p.Description != "" {
			desc = " " + strings.ReplaceAll(strings.TrimSpace(p.Description), "\n", " ")
		}
		if p.Vararg {
			sb.WriteString(fmt.Sprintf("---@param ... %s%s\n", pt, desc))
			argNames = append(argNames, "...")
		} else {
			sb.WriteString(fmt.Sprintf("---@param %s%s %s%s\n", p.Name, opt, pt, desc))
			argNames = append(argNames, p.Name)
		}
	}
	for _, r := range cf.Returns {
		rt := contract.FormatOptionalType(r.Type, r.Optional)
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
