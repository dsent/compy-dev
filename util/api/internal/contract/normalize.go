package contract

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"

	"compy-ide/util/api/internal/luals"
	"compy-ide/util/api/internal/luapkg"
	"compy-ide/util/api/internal/metadata"
)

type BuildOptions struct {
	Mode           string // "draft" | "strict"
	LuaLSVersion   string
	ExporterSHA256 string
	Lockfile       *luapkg.Lockfile
}

// NormalizeSurface validates LuaLS raw exports + structured comment metadata and
// produces the normalized surface contract plus per-profile filtered contracts.
func NormalizeSurface(m *luapkg.Manifest, surf luapkg.Surface, raw *luals.RawExport, opts BuildOptions) (*SurfaceBundle, error) {
	if opts.Mode != "draft" && opts.Mode != "strict" {
		return nil, fmt.Errorf("invalid validation mode %q (expected draft or strict)", opts.Mode)
	}
	allProfiles := surf.SortedProfileIDs()
	profileSet := make(map[string]bool, len(allProfiles))
	for _, p := range allProfiles {
		profileSet[p] = true
	}

	// Build export root lookup.
	var globalRoot *ExportRoot
	moduleRootsByFile := make(map[string]ExportRoot)
	var defaultModuleRoot *ExportRoot
	exportsOut := make([]ExportRoot, 0, len(surf.Exports))
	for _, e := range surf.Exports {
		er := ExportRoot{Kind: e.Kind, Name: e.Name, ModuleFile: e.ModuleFile, Preload: e.Preload}
		exportsOut = append(exportsOut, er)
		if e.Kind == "global" && globalRoot == nil {
			cp := er
			globalRoot = &cp
		} else if e.Kind == "module" {
			if e.ModuleFile != "" {
				moduleRootsByFile[e.ModuleFile] = er
			} else if defaultModuleRoot == nil {
				cp := er
				defaultModuleRoot = &cp
			}
		}
	}

	// Index imported symbols so `replaces` and aliases can distinguish pinned
	// (expanded) upstream definitions from link-only (unexpanded) imports.
	importedSymbols := make(map[string]bool)
	importsOut := make([]ImportInfo, 0, len(surf.Imports))
	for _, imp := range surf.Imports {
		resolved := len(imp.Files) > 0 || (len(imp.Globals) == 0 && len(imp.Modules) == 0)
		importsOut = append(importsOut, ImportInfo{
			Dependency:   imp.Dependency,
			Surface:      imp.Surface,
			Globals:      sortStringsCopy(imp.Globals),
			Modules:      sortStringsCopy(imp.Modules),
			Files:        sortStringsCopy(imp.Files),
			Resolved:     resolved,
			ReferenceURL: imp.ReferenceURL,
			Notes:        imp.Notes,
		})
		for _, g := range imp.Globals {
			importedSymbols[g] = true
			importedSymbols[imp.Surface+":"+g] = true
			importedSymbols[imp.Dependency+"/"+imp.Surface+":"+g] = true
		}
		for _, mod := range imp.Modules {
			importedSymbols[mod] = true
			importedSymbols[imp.Surface+":"+mod] = true
			importedSymbols[imp.Dependency+"/"+imp.Surface+":"+mod] = true
		}
	}

	// Load test registries if present on disk.
	fixturesReg, fixturesPresent, err := loadRegistryIDs(m.RepoRoot, m.Registries.Fixtures)
	if err != nil {
		return nil, err
	}
	scenariosReg, scenariosPresent, err := loadRegistryIDs(m.RepoRoot, m.Registries.Scenarios)
	if err != nil {
		return nil, err
	}

	// Track accumulated entries & named types across all files of this surface.
	entriesByID := make(map[string]*Entry)
	typesByName := make(map[string]*TypeDef)
	classMethods := make(map[string]map[string][]*CallForm) // className -> methodName -> callForms
	entryDeclMeta := make(map[string]bool)                 // track non-overload single-definition conflicts
	fileDigests := make([]FileDigest, 0, len(raw.Files))

	// Verify every selected surface file and pinned import file was parsed by LuaLS.
	rawByFile := make(map[string]luals.RawFile, len(raw.Files))
	for _, rf := range raw.Files {
		rawByFile[rf.File] = rf
	}
	for _, rel := range surf.Files {
		if _, ok := rawByFile[rel]; !ok {
			return nil, fmt.Errorf("surface %q: LuaLS did not export selected file %q", surf.ID, rel)
		}
	}
	// Collect exact declared symbols from pinned local import stub files (no arbitrary prefix matching).
	pinnedImportSymbols := make(map[string]bool)
	for _, imp := range surf.Imports {
		for _, rel := range imp.Files {
			rf, ok := rawByFile[rel]
			if !ok {
				return nil, fmt.Errorf("surface %q: LuaLS did not export pinned import file %q", surf.ID, rel)
			}
			if len(rf.Errors) > 0 {
				e := rf.Errors[0]
				return nil, fmt.Errorf("%s:%d:%d: %s", e.File, e.Line, e.Column, e.Message)
			}
			for _, d := range rf.Decls {
				if d.RootKind == "global" && len(d.Path) > 0 {
					sym := strings.Join(d.Path, ".")
					pinnedImportSymbols[sym] = true
					pinnedImportSymbols[imp.Surface+":"+sym] = true
					pinnedImportSymbols[imp.Dependency+"/"+imp.Surface+":"+sym] = true
				}
			}
		}
	}

	for _, rel := range surf.Files {
		rf := rawByFile[rel]
		// Compute source digest.
		srcBytes, err := os.ReadFile(filepath.Join(m.RepoRoot, filepath.FromSlash(rel)))
		if err != nil {
			return nil, fmt.Errorf("read %s: %w", rel, err)
		}
		sum := sha256.Sum256(srcBytes)
		fileDigests = append(fileDigests, FileDigest{Path: rel, SHA256: hex.EncodeToString(sum[:])})

		// Fail on LuaLS parse errors.
		if len(rf.Errors) > 0 {
			e := rf.Errors[0]
			return nil, fmt.Errorf("%s:%d:%d: %s", e.File, e.Line, e.Column, e.Message)
		}

		// Require ---@meta header at top of file.
		if !rf.HasMeta {
			return nil, fmt.Errorf("%s:1:1: definition stub must begin with ---@meta", rel)
		}

		// Parse all -- api* metadata comments strictly.
		metas, err := metadata.ParseFileComments(rel, rf.Comments)
		if err != nil {
			return nil, err
		}
		blankSet := make(map[int]bool, len(rf.BlankLines))
		for _, bl := range rf.BlankLines {
			blankSet[bl] = true
		}

		// Collect statement lines so we can guarantee no intervening statement sits
		// between an `-- api:` comment and its target.
		stmtLines := collectStatementLines(rf)

		// Helper to validate metadata profile IDs and replaces references.
		validateMetaRefs := func(mp *metadata.Parsed) error {
			if mp == nil {
				return nil
			}
			for _, pid := range mp.Profiles {
				if !profileSet[pid] {
					return fmt.Errorf("%s:%d:%d: unknown profile %q (surface %q defines: %s)", mp.File, mp.Line, mp.Column, pid, surf.ID, strings.Join(allProfiles, ", "))
				}
			}
			if mp.Replaces != "" {
				if len(surf.Imports) == 0 {
					return fmt.Errorf("%s:%d:%d: replaces %q declared on surface %q with no imports", mp.File, mp.Line, mp.Column, mp.Replaces, surf.ID)
				}
				// Allow matching exact global/module name, module.member prefix, or surface:name.
				if !matchesImported(mp.Replaces, importedSymbols) {
					return fmt.Errorf("%s:%d:%d: replaces %q does not match any imported global or module on surface %q", mp.File, mp.Line, mp.Column, mp.Replaces, surf.ID)
				}
			}
			return nil
		}

		// Identify module return local/global in this file, if any.
		var modRoot *ExportRoot
		if mr, ok := moduleRootsByFile[rel]; ok {
			cp := mr
			modRoot = &cp
		} else if len(rf.Returns) > 0 && defaultModuleRoot != nil {
			cp := *defaultModuleRoot
			modRoot = &cp
		}
		if len(rf.Returns) > 1 {
			return nil, fmt.Errorf("%s:%d:%d: multiple return statements in definition stub", rel, rf.Returns[1].Span.Line, rf.Returns[1].Span.Column)
		}
		returnedLocal := ""
		returnedGlobal := ""
		if len(rf.Returns) == 1 {
			if modRoot == nil {
				return nil, fmt.Errorf("%s:%d:%d: return statement in file not configured as a module export root", rel, rf.Returns[0].Span.Line, rf.Returns[0].Span.Column)
			}
			switch rf.Returns[0].Kind {
			case "local":
				returnedLocal = rf.Returns[0].Name
			case "global":
				returnedGlobal = rf.Returns[0].Name
			}
		}

		// Map local names to bound class names (for `---@class Foo\nlocal Foo = {}\nfunction Foo:bar() end`).
		localClass := make(map[string]string)
		localEnum := make(map[string]string)
		for _, loc := range rf.Locals {
			if loc.BoundClass != "" {
				localClass[loc.Name] = loc.BoundClass
			}
			if loc.BoundEnum != "" {
				localEnum[loc.Name] = loc.BoundEnum
			}
		}

		// 1. Process named types (`---@class`, `---@alias`, `---@enum`).
		for _, rt := range rf.Types {
			if rt.BoundLocal != "" && rt.Kind == "class" {
				localClass[rt.BoundLocal] = rt.Name
			}
			mp, err := attachEntryMeta(metas, rt.DocStartLine, rt.Span.Line, blankSet, stmtLines)
			if err != nil {
				return nil, err
			}
			if err := validateMetaRefs(mp); err != nil {
				return nil, err
			}

			profiles := allProfiles
			if mp != nil && len(mp.Profiles) > 0 {
				profiles = sortStringsCopy(mp.Profiles)
			}

			td := &TypeDef{
				ID:          fmt.Sprintf("%s:type:%s", surf.ID, rt.Name),
				Surface:     surf.ID,
				Name:        rt.Name,
				Kind:        rt.Kind,
				Anchor:      MakeAnchor(surf.ID, "type", rt.Name),
				Profiles:    profiles,
				Source:      spanToLoc(rel, rt.Span),
				Description: rt.Description,
				Extends:     rt.Extends,
				Target:      rt.Target,
			}
			if rt.Kind == "class" {
				td.Members = "closed"
			}
			if mp != nil {
				if mp.Members != "" {
					td.Members = mp.Members
				}
				td.Fixture = mp.Fixture
				td.Checks = mp.Checks
				td.Failures = mp.Failures
				td.Replaces = mp.Replaces
			}

			// Extract alias choices when target is a union of literals/types.
			if rt.Kind == "alias" && rt.Target != nil {
				td.Choices = extractAliasChoices(*rt.Target)
			}

			// Extract class fields & attach `-- api.field:` comments.
			if rt.Kind == "class" {
				fieldScope := make(map[string]string)
				for _, rfld := range rt.Fields {
					fmp, err := attachFieldMeta(metas, rfld.Line, blankSet)
					if err != nil {
						return nil, err
					}
					if err := validateMetaRefs(fmp); err != nil {
						return nil, err
					}
					if rfld.Name != "" {
						low := strings.ToLower(rfld.Name)
						if prev, dup := fieldScope[low]; dup && prev != rfld.Name {
							return nil, fmt.Errorf("%s:%d:%d: case-only field collision %q vs %q on class %q", rel, rfld.Line, rfld.Column, rfld.Name, prev, rt.Name)
						}
						fieldScope[low] = rfld.Name
					}
					fProfiles := profiles
					if fmp != nil && len(fmp.Profiles) > 0 {
						fProfiles = sortStringsCopy(fmp.Profiles)
					}
					fld := Field{
						Name:        rfld.Name,
						IndexType:   rfld.IndexType,
						Optional:    rfld.Optional,
						Visibility:  rfld.Visibility,
						Type:        rfld.Type,
						Description: rfld.Description,
						Profiles:    fProfiles,
						Source: SourceLoc{
							File: rel, Line: rfld.Line, Column: rfld.Column,
							EndLine: rfld.EndLine, EndColumn: rfld.EndColumn,
						},
					}
					if fmp != nil {
						fld.Kind = fmp.Kind
						fld.Members = fmp.Members
						fld.Checks = fmp.Checks
						fld.Failures = fmp.Failures
						fld.Fixture = fmp.Fixture
						if fmp.Default.Set {
							fld.Default = &ValueBox{Value: fmp.Default.Value}
						}
						if fmp.Initial.Set {
							fld.Initial = &ValueBox{Value: fmp.Initial.Value}
						}
					}
					td.Fields = append(td.Fields, fld)
				}
			}

			// Extract enum values if present.
			if rt.Kind == "enum" && len(rt.Entries) > 0 {
				for _, e := range rt.Entries {
					td.EnumValues = append(td.EnumValues, EnumValue{
						Name:        fmt.Sprint(e.Key),
						KeyKind:     e.KeyKind,
						Key:         e.Key,
						Literal:     rawLiteralToBox(e.Value),
						Description: e.Description,
						Source:      spanToLoc(rel, e.Span),
					})
				}
			}

			if prev, exists := typesByName[rt.Name]; exists && (mp == nil || mp.Replaces == "") {
				return nil, fmt.Errorf("%s:%d:%d: duplicate type declaration %q (previously defined at %s:%d)", rel, rt.Span.Line, rt.Span.Column, rt.Name, prev.Source.File, prev.Source.Line)
			}
			typesByName[rt.Name] = td
		}

		// 2. If a module returns a local table (e.g. `local M = {} ... return M`), register
		//    the module root entry itself and check for metadata attached to `local M = {}`.
		if modRoot != nil && returnedLocal != "" {
			for _, loc := range rf.Locals {
				if loc.Name != returnedLocal {
					continue
				}
				mp, err := attachEntryMeta(metas, loc.DocStartLine, loc.Span.Line, blankSet, stmtLines)
				if err != nil {
					return nil, err
				}
				if err := validateMetaRefs(mp); err != nil {
					return nil, err
				}
				profiles := allProfiles
				if mp != nil && len(mp.Profiles) > 0 {
					profiles = sortStringsCopy(mp.Profiles)
				}
				entryID := fmt.Sprintf("%s:module:%s:%s", surf.ID, modRoot.Name, modRoot.Name)
				kind := "namespace"
				if mp != nil && mp.Kind != "" {
					kind = mp.Kind
				}
				members := "closed"
				if mp != nil && mp.Members != "" {
					members = mp.Members
				}
				ent := &Entry{
					ID:          entryID,
					Surface:     surf.ID,
					ExportRoot:  *modRoot,
					Path:        modRoot.Name,
					Name:        modRoot.Name,
					Kind:        kind,
					Anchor:      MakeAnchor(surf.ID, "module", modRoot.Name),
					Profiles:    profiles,
					Source:      spanToLoc(rel, loc.Span),
					Description: loc.Description,
					Type:        loc.DocType,
					Members:     members,
					Provenance:  "owned",
				}
				if mp != nil {
					ent.Checks = mp.Checks
					ent.Failures = mp.Failures
					ent.Fixture = mp.Fixture
					ent.Replaces = mp.Replaces
				}
				entriesByID[entryID] = ent
				// Expand literal entries inside `local M = { CONST = 1 }` if non-empty.
				if loc.Literal != nil && len(loc.Literal.Entries) > 0 {
					for _, le := range loc.Literal.Entries {
						childPath := modRoot.Name + "." + fmt.Sprint(le.Key)
						cid := fmt.Sprintf("%s:module:%s:%s", surf.ID, modRoot.Name, childPath)
						box := rawLiteralToBox(le.Value)
						entriesByID[cid] = &Entry{
							ID:           cid,
							Surface:      surf.ID,
							ExportRoot:   *modRoot,
							Path:         childPath,
							Name:         fmt.Sprint(le.Key),
							ParentPath:   modRoot.Name,
							IndexKeyKind: le.KeyKind,
							IndexKey:     le.Key,
							Kind:         "constant",
							Anchor:       MakeAnchor(surf.ID, "module", childPath),
							Profiles:     profiles,
							Source:       spanToLoc(rel, le.Span),
							Description:  le.Description,
							Literal:      &box,
							Provenance:   "owned",
						}
					}
				}
			}
		}

		// Handle inline `return { ... }` module roots.
		if modRoot != nil && len(rf.Returns) == 1 && rf.Returns[0].Kind == "table" {
			ret := rf.Returns[0]
			entryID := fmt.Sprintf("%s:module:%s:%s", surf.ID, modRoot.Name, modRoot.Name)
			entriesByID[entryID] = &Entry{
				ID:         entryID,
				Surface:    surf.ID,
				ExportRoot: *modRoot,
				Path:       modRoot.Name,
				Name:       modRoot.Name,
				Kind:       "namespace",
				Anchor:     MakeAnchor(surf.ID, "module", modRoot.Name),
				Profiles:   allProfiles,
				Source:     spanToLoc(rel, ret.Span),
				Members:    "closed",
				Provenance: "owned",
			}
			for _, d := range ret.Decls {
				d.RootKind = "return"
				rf.Decls = append(rf.Decls, d)
			}
			if ret.Literal != nil {
				for _, le := range ret.Literal.Entries {
					childPath := modRoot.Name + "." + fmt.Sprint(le.Key)
					cid := fmt.Sprintf("%s:module:%s:%s", surf.ID, modRoot.Name, childPath)
					box := rawLiteralToBox(le.Value)
					entriesByID[cid] = &Entry{
						ID:           cid,
						Surface:      surf.ID,
						ExportRoot:   *modRoot,
						Path:         childPath,
						Name:         fmt.Sprint(le.Key),
						ParentPath:   modRoot.Name,
						IndexKeyKind: le.KeyKind,
						IndexKey:     le.Key,
						Kind:         "constant",
						Anchor:       MakeAnchor(surf.ID, "module", childPath),
						Profiles:     allProfiles,
						Source:       spanToLoc(rel, le.Span),
						Description:  le.Description,
						Literal:      &box,
						Provenance:   "owned",
					}
				}
			}
		}

		// 3. Process top-level declarations (functions, methods, namespaces, constants, aliases, callbacks).
		for _, rd := range rf.Decls {
			mp, err := attachEntryMeta(metas, rd.DocStartLine, rd.Span.Line, blankSet, stmtLines)
			if err != nil {
				return nil, err
			}
			if err := validateMetaRefs(mp); err != nil {
				return nil, err
			}

			profiles := allProfiles
			if mp != nil && len(mp.Profiles) > 0 {
				profiles = sortStringsCopy(mp.Profiles)
			}

			// Case A: Method/field on a class-bound local (`local Widget = {}; function Widget:setText() end`).
			if rd.RootKind == "local" && len(rd.Path) >= 2 && rd.Path[0] != returnedLocal {
				if clsName, ok := localClass[rd.Path[0]]; ok {
					if rd.ValueKind == "function" && rd.Func != nil {
						cf, err := buildCallForm(rel, clsName, rd.Func, mp, metas, blankSet, profiles, validateMetaRefs)
						if err != nil {
							return nil, err
						}
						mName := strings.Join(rd.Path[1:], ".")
						if classMethods[clsName] == nil {
							classMethods[clsName] = make(map[string][]*CallForm)
						}
						classMethods[clsName][mName] = append(classMethods[clsName][mName], cf)
						continue
					}
				}
				// Ignore other non-exported local table mutations unless metadata was attached.
				if mp != nil {
					return nil, fmt.Errorf("%s:%d:%d: metadata attached to unexported local %q (neither returned module nor ---@class)", mp.File, mp.Line, mp.Column, strings.Join(rd.Path, "."))
				}
				continue
			}

			// Determine export root and normalized qualified path.
			var root ExportRoot
			var normPath []string
			switch {
			case rd.RootKind == "local" && modRoot != nil && len(rd.Path) >= 1 && rd.Path[0] == returnedLocal:
				root = *modRoot
				normPath = append([]string{modRoot.Name}, rd.Path[1:]...)
			case rd.RootKind == "return" && modRoot != nil:
				root = *modRoot
				normPath = append([]string{modRoot.Name}, rd.Path...)
			case rd.RootKind == "global" && modRoot != nil && returnedGlobal != "" && len(rd.Path) >= 1 && rd.Path[0] == returnedGlobal:
				root = *modRoot
				normPath = append([]string{modRoot.Name}, rd.Path[1:]...)
			case rd.RootKind == "global":
				if globalRoot == nil {
					return nil, fmt.Errorf("%s:%d:%d: global declaration %q found on surface %q which has no global export root", rel, rd.Span.Line, rd.Span.Column, strings.Join(rd.Path, "."), surf.ID)
				}
				root = *globalRoot
				normPath = rd.Path
			default:
				return nil, fmt.Errorf("%s:%d:%d: declaration %q has unsupported root kind %q", rel, rd.Span.Line, rd.Span.Column, strings.Join(rd.Path, "."), rd.RootKind)
			}

			fullPath := formatQualifiedPath(normPath, rd.IndexKeyKind, rd.IndexKey)
			entryName := normPath[len(normPath)-1]
			parentPath := ""
			if len(normPath) > 1 {
				parentPath = strings.Join(normPath[:len(normPath)-1], ".")
			}
			entryID := fmt.Sprintf("%s:%s:%s:%s", surf.ID, root.Kind, root.Name, fullPath)

			// Classify entry kind.
			kind, err := inferEntryKind(rel, rd, mp)
			if err != nil {
				return nil, err
			}

			// Handle functions / methods / function-declared callbacks (supports repeated overloads!).
			if rd.ValueKind == "function" && rd.Func != nil {
				cf, err := buildCallForm(rel, parentPath, rd.Func, mp, metas, blankSet, profiles, validateMetaRefs)
				if err != nil {
					return nil, err
				}
				// Fold any `---@overload` annotations if present on the same declaration.
				extraForms := buildInlineOverloads(rel, parentPath, rd.Func, cf, profiles)

				existing, exists := entriesByID[entryID]
				if !exists {
					ent := &Entry{
						ID:           entryID,
						Surface:      surf.ID,
						ExportRoot:   root,
						Path:         fullPath,
						Name:         entryName,
						ParentPath:   parentPath,
						IndexKeyKind: rd.IndexKeyKind,
						IndexKey:     rd.IndexKey,
						Kind:         kind,
						Anchor:       MakeAnchor(surf.ID, root.Kind, fullPath),
						Profiles:     profiles,
						Source:       spanToLoc(rel, rd.Span),
						Description:  rd.Func.Description,
						CallForms:    append([]CallForm{*cf}, extraForms...),
						Provenance:   provenanceOf(mp),
					}
					if mp != nil {
						ent.Checks = mp.Checks
						ent.Failures = mp.Failures
						ent.Fixture = mp.Fixture
						ent.Replaces = mp.Replaces
					}
					entriesByID[entryID] = ent
				} else {
					if existing.Kind != kind && !(existing.Kind == "function" && kind == "method") && !(existing.Kind == "method" && kind == "function") {
						return nil, fmt.Errorf("%s:%d:%d: conflicting declaration for %q (was %s at %s:%d, now %s)", rel, rd.Span.Line, rd.Span.Column, fullPath, existing.Kind, existing.Source.File, existing.Source.Line, kind)
					}
					existing.CallForms = append(existing.CallForms, *cf)
					existing.CallForms = append(existing.CallForms, extraForms...)
					existing.Profiles = unionSorted(existing.Profiles, profiles)
				}
				continue
			}

			// Non-function declaration: reject duplicate definitions unless `replaces` is set.
			if prev, exists := entriesByID[entryID]; exists && (mp == nil || mp.Replaces == "") {
				return nil, fmt.Errorf("%s:%d:%d: conflicting duplicate declaration for %q (previously declared at %s:%d)", rel, rd.Span.Line, rd.Span.Column, fullPath, prev.Source.File, prev.Source.Line)
			}
			_ = entryDeclMeta

			ent := &Entry{
				ID:           entryID,
				Surface:      surf.ID,
				ExportRoot:   root,
				Path:         fullPath,
				Name:         entryName,
				ParentPath:   parentPath,
				IndexKeyKind: rd.IndexKeyKind,
				IndexKey:     rd.IndexKey,
				Kind:         kind,
				Anchor:       MakeAnchor(surf.ID, root.Kind, fullPath),
				Profiles:     profiles,
				Source:       spanToLoc(rel, rd.Span),
				Description:  rd.Description,
				Type:         rd.DocType,
				Provenance:   provenanceOf(mp),
			}

			if mp != nil {
				ent.Checks = mp.Checks
				ent.Failures = mp.Failures
				ent.Fixture = mp.Fixture
				ent.Replaces = mp.Replaces
				if mp.Members != "" {
					ent.Members = mp.Members
				}
				if mp.Default.Set {
					ent.Default = &ValueBox{Value: mp.Default.Value}
				}
				if mp.Initial.Set {
					ent.Initial = &ValueBox{Value: mp.Initial.Value}
				}
			}

			switch rd.ValueKind {
			case "alias":
				targetPath := strings.Join(rd.AliasPath, ".")
				if rd.AliasRootKind == "local" && modRoot != nil && len(rd.AliasPath) > 0 && rd.AliasPath[0] == returnedLocal {
					targetPath = strings.Join(append([]string{modRoot.Name}, rd.AliasPath[1:]...), ".")
				}
				ent.Kind = "alias"
				ent.AliasOf = targetPath
			case "literal":
				box := rawLiteralToBox(*rd.Literal)
				if box.Kind == "nil" && kind == "constant" && rd.DocType != nil {
					// Platform-defined typed constant (e.g., CODAL C constant without hardcoded literal).
					box.Known = false
				}
				if box.Kind == "nil" && kind == "callback" {
					if ent.Initial == nil {
						ent.Initial = &ValueBox{Value: nil}
					}
					if rd.DocType != nil {
						if cf := callFormFromFuncType(*rd.DocType, mp, profiles, ent.Source, ent.Description); cf != nil {
							ent.CallForms = []CallForm{*cf}
						}
					}
				} else {
					ent.Literal = &box
				}
			case "table":
				if ent.Members == "" && (kind == "namespace" || kind == "enum") {
					ent.Members = "closed"
				}
				if kind == "collection" && ent.Members == "" {
					ent.Members = "indexed"
				}
				if rd.Literal != nil && len(rd.Literal.Entries) > 0 {
					if kind == "enum" {
						for _, le := range rd.Literal.Entries {
							ent.EnumValues = append(ent.EnumValues, EnumValue{
								Name:        fmt.Sprint(le.Key),
								KeyKind:     le.KeyKind,
								Key:         le.Key,
								Literal:     rawLiteralToBox(le.Value),
								Description: le.Description,
								Source:      spanToLoc(rel, le.Span),
							})
						}
					} else if kind == "constant" || isArrayLiteral(rd.Literal.Entries) {
						box := rawLiteralToBox(*rd.Literal)
						ent.Literal = &box
					} else {
						// Named members inside a namespace table literal (`compy.color = { red = 1, ... }`).
						for _, le := range rd.Literal.Entries {
							cNorm := append(append([]string(nil), normPath...), fmt.Sprint(le.Key))
							cPath := formatQualifiedPath(cNorm, le.KeyKind, le.Key)
							cid := fmt.Sprintf("%s:%s:%s:%s", surf.ID, root.Kind, root.Name, cPath)
							box := rawLiteralToBox(le.Value)
							entriesByID[cid] = &Entry{
								ID:           cid,
								Surface:      surf.ID,
								ExportRoot:   root,
								Path:         cPath,
								Name:         fmt.Sprint(le.Key),
								ParentPath:   fullPath,
								IndexKeyKind: le.KeyKind,
								IndexKey:     le.Key,
								Kind:         "constant",
								Anchor:       MakeAnchor(surf.ID, root.Kind, cPath),
								Profiles:     profiles,
								Source:       spanToLoc(rel, le.Span),
								Description:  le.Description,
								Literal:      &box,
								Provenance:   provenanceOf(mp),
							}
						}
					}
				}
			}

			// If indexed collection (`members == "indexed"` or `kind == "collection"`), extract & verify key/value types.
			if ent.Members == "indexed" || ent.Kind == "collection" {
				ent.Members = "indexed"
				kt, vt := extractIndexedKeyValue(ent.Type, rd.BoundClass, typesByName)
				if kt == nil || vt == nil {
					return nil, fmt.Errorf("%s:%d:%d: indexed collection %q must declare key and value types in LuaCATS (e.g. ---@type table<K, V> or ---@field [K] V)", rel, rd.Span.Line, rd.Span.Column, fullPath)
				}
				ent.KeyType = kt
				ent.ValueType = vt
			}

			entriesByID[entryID] = ent
		}

		// 4. Fail closed if ANY metadata comment in this file was not attached!
		for _, mp := range metas {
			if !mp.Attached {
				return nil, fmt.Errorf("%s:%d:%d: unattached -- %s: metadata comment (must immediately precede its target with no blank line or intervening statement)", mp.File, mp.Line, mp.Column, mp.CommentKind)
			}
		}
	}

	// Attach collected class methods to their TypeDefs and validate overload cases on them.
	for clsName, methodMap := range classMethods {
		td, ok := typesByName[clsName]
		if !ok {
			return nil, fmt.Errorf("surface %q: methods declared on unknown class %q", surf.ID, clsName)
		}
		mNames := make([]string, 0, len(methodMap))
		for mn := range methodMap {
			mNames = append(mNames, mn)
		}
		sort.Strings(mNames)
		for _, mn := range mNames {
			forms := methodMap[mn]
			if err := validateCallForms(clsName+":"+mn, forms); err != nil {
				return nil, err
			}
			flat := make([]CallForm, len(forms))
			for i, f := range forms {
				flat[i] = *f
			}
			td.Methods = append(td.Methods, TypeMethod{
				Name:      mn,
				Anchor:    MakeAnchor(surf.ID, "type", clsName, mn),
				CallForms: flat,
			})
		}
	}

	// Validate call forms (overloads must have explicit unique `case`; single form defaults to "default").
	for _, ent := range entriesByID {
		if len(ent.CallForms) > 0 {
			ptrs := make([]*CallForm, len(ent.CallForms))
			for i := range ent.CallForms {
				ptrs[i] = &ent.CallForms[i]
			}
			if err := validateCallForms(ent.Path, ptrs); err != nil {
				return nil, err
			}
		}
	}

	// Validate case-insensitive identity within each runtime scope (global/module/namespace).
	if err := checkCaseCollisions(surf.ID, entriesByID); err != nil {
		return nil, err
	}

	// Validate aliases: detect cycles and verify targets exist (either declared or imported).
	if err := checkAliases(surf.ID, entriesByID, importedSymbols); err != nil {
		return nil, err
	}

	// Sort entries and types deterministically.
	entries := make([]Entry, 0, len(entriesByID))
	for _, e := range entriesByID {
		entries = append(entries, *e)
	}
	sort.Slice(entries, func(i, j int) bool {
		return entries[i].ID < entries[j].ID
	})

	types := make([]TypeDef, 0, len(typesByName))
	for _, t := range typesByName {
		types = append(types, *t)
	}
	sort.Slice(types, func(i, j int) bool {
		return types[i].Name < types[j].Name
	})

	sort.Slice(fileDigests, func(i, j int) bool {
		return fileDigests[i].Path < fileDigests[j].Path
	})

	// Build dependency provenance deterministically.
	depProv := buildDepProvenance(m, opts.Lockfile)

	// Verify profile coverage: every declared profile must be covered by at least one entry or type.
	if len(entries) > 0 || len(types) > 0 {
		for _, pid := range allProfiles {
			covered := false
			for _, e := range entries {
				if containsStr(e.Profiles, pid) {
					covered = true
					break
				}
			}
			if !covered {
				for _, t := range types {
					if containsStr(t.Profiles, pid) {
						covered = true
						break
					}
				}
			}
			if !covered {
				return nil, fmt.Errorf("surface %q: profile %q has zero declarations covering it", surf.ID, pid)
			}
		}
	}

	// Run registry, lockfile, description, and behavior-coverage verification.
	buildVerification := func(profileID string, profEntries []Entry, profTypes []TypeDef) (VerificationReport, error) {
		regStatus := RegistryStatus{Fixtures: "missing", Scenarios: "missing"}
		if fixturesPresent {
			regStatus.Fixtures = "present"
		}
		if scenariosPresent {
			regStatus.Scenarios = "present"
		}
		var gaps []VerificationGap
		for _, imp := range importsOut {
			if !imp.Resolved {
				gaps = append(gaps, VerificationGap{
					Kind:    "unresolved-import",
					Ref:     imp.Dependency + "/" + imp.Surface,
					Message: fmt.Sprintf("upstream import %s/%s has no pinned definition files (files={}); imported members are unexpanded", imp.Dependency, imp.Surface),
				})
			}
		}
		if opts.Lockfile == nil {
			gaps = append(gaps, VerificationGap{
				Kind:    "missing-lockfile",
				Ref:     m.Lockfile,
				Message: fmt.Sprintf("dependency lockfile %q is missing", m.Lockfile),
			})
		}
		if !fixturesPresent {
			gaps = append(gaps, VerificationGap{
				Kind:    "missing-registry",
				Ref:     m.Registries.Fixtures,
				Message: fmt.Sprintf("fixture registry %q is missing", m.Registries.Fixtures),
			})
		}
		if !scenariosPresent {
			gaps = append(gaps, VerificationGap{
				Kind:    "missing-registry",
				Ref:     m.Registries.Scenarios,
				Message: fmt.Sprintf("scenario registry %q is missing", m.Registries.Scenarios),
			})
		}
		if profileID != "" {
			prof := surf.Profiles[profileID]
			if fixturesPresent && !fixturesReg[prof.SetupFixture] {
				gaps = append(gaps, VerificationGap{
					Kind:    "unresolved-fixture",
					Ref:     prof.SetupFixture,
					Message: fmt.Sprintf("profile %q setupFixture %q not found in %s", profileID, prof.SetupFixture, m.Registries.Fixtures),
				})
			}
		}

		checkFixture := func(entryID, fix string) {
			if fix == "" {
				return
			}
			if fixturesPresent && !fixturesReg[fix] {
				gaps = append(gaps, VerificationGap{
					Kind:    "unresolved-fixture",
					EntryID: entryID,
					Ref:     fix,
					Message: fmt.Sprintf("fixture %q not found in %s", fix, m.Registries.Fixtures),
				})
			}
		}
		checkScenarios := func(entryID string, ids []string) {
			if !scenariosPresent {
				return
			}
			for _, id := range ids {
				if !scenariosReg[id] {
					gaps = append(gaps, VerificationGap{
						Kind:    "unresolved-check",
						EntryID: entryID,
						Ref:     id,
						Message: fmt.Sprintf("scenario %q not found in %s", id, m.Registries.Scenarios),
					})
				}
			}
		}

		for _, e := range profEntries {
			if e.Replaces != "" && !pinnedImportSymbols[e.Replaces] {
				gaps = append(gaps, VerificationGap{
					Kind:    "unresolved-import",
					EntryID: e.ID,
					Ref:     e.Replaces,
					Message: fmt.Sprintf("entry %q replaces %q which is not declared in a pinned import definition file", e.Path, e.Replaces),
				})
			}
			if e.Kind == "alias" && e.AliasOf != "" {
				_, localDeclared := entriesByPathFor(profEntries)[e.AliasOf]
				if !localDeclared && !pinnedImportSymbols[e.AliasOf] {
					gaps = append(gaps, VerificationGap{
						Kind:    "unresolved-import",
						EntryID: e.ID,
						Ref:     e.AliasOf,
						Message: fmt.Sprintf("alias %q targets %q which is not declared in a pinned import definition file", e.Path, e.AliasOf),
					})
				}
			}
			checkFixture(e.ID, e.Fixture)
			checkScenarios(e.ID, e.Checks)
			for _, f := range e.Failures {
				checkScenarios(e.ID, f.Checks)
			}
			needsChecks := e.Kind == "function" || e.Kind == "method" || e.Kind == "callback" || e.Default != nil || len(e.Failures) > 0
			if len(e.CallForms) > 0 {
				for _, cf := range e.CallForms {
					checkFixture(e.ID, cf.Fixture)
					checkScenarios(e.ID, cf.Checks)
					for _, p := range cf.Params {
						checkScenarios(e.ID, p.Checks)
						if p.Default != nil && len(p.Checks) == 0 && len(cf.Checks) == 0 {
							gaps = append(gaps, VerificationGap{
								Kind:    "missing-checks",
								EntryID: e.ID,
								Ref:     cf.Case + "." + p.Name,
								Message: fmt.Sprintf("parameter %q of %s (case %q) declares a default without checks", p.Name, e.Path, cf.Case),
							})
						}
					}
					for _, f := range cf.Failures {
						checkScenarios(e.ID, f.Checks)
					}
					if len(cf.Checks) == 0 {
						gaps = append(gaps, VerificationGap{
							Kind:    "missing-checks",
							EntryID: e.ID,
							Ref:     cf.Case,
							Message: fmt.Sprintf("%s %q (case %q) requires behavior check IDs", e.Kind, e.Path, cf.Case),
						})
					}
					if strings.TrimSpace(cf.Description) == "" && strings.TrimSpace(e.Description) == "" {
						gaps = append(gaps, VerificationGap{
							Kind:    "missing-description",
							EntryID: e.ID,
							Ref:     cf.Case,
							Message: fmt.Sprintf("%s %q (case %q) is missing documentation prose", e.Kind, e.Path, cf.Case),
						})
					}
				}
			} else {
				if needsChecks && len(e.Checks) == 0 {
					gaps = append(gaps, VerificationGap{
						Kind:    "missing-checks",
						EntryID: e.ID,
						Message: fmt.Sprintf("%s %q requires behavior check IDs", e.Kind, e.Path),
					})
				}
				if e.Kind != "namespace" && strings.TrimSpace(e.Description) == "" {
					gaps = append(gaps, VerificationGap{
						Kind:    "missing-description",
						EntryID: e.ID,
						Message: fmt.Sprintf("%s %q is missing documentation prose", e.Kind, e.Path),
					})
				}
			}
		}

		for _, td := range profTypes {
			checkFixture(td.ID, td.Fixture)
			checkScenarios(td.ID, td.Checks)
			for _, f := range td.Fields {
				checkFixture(td.ID, f.Fixture)
				checkScenarios(td.ID, f.Checks)
				for _, fail := range f.Failures {
					checkScenarios(td.ID, fail.Checks)
				}
				if (f.Default != nil || len(f.Failures) > 0) && len(f.Checks) == 0 {
					gaps = append(gaps, VerificationGap{
						Kind:    "missing-checks",
						EntryID: td.ID,
						Ref:     f.Name,
						Message: fmt.Sprintf("field %q on type %q declares default/failures without checks", f.Name, td.Name),
					})
				}
			}
			for _, mth := range td.Methods {
				for _, cf := range mth.CallForms {
					checkFixture(td.ID, cf.Fixture)
					checkScenarios(td.ID, cf.Checks)
					for _, fail := range cf.Failures {
						checkScenarios(td.ID, fail.Checks)
					}
					if len(cf.Checks) == 0 {
						gaps = append(gaps, VerificationGap{
							Kind:    "missing-checks",
							EntryID: td.ID,
							Ref:     mth.Name + ":" + cf.Case,
							Message: fmt.Sprintf("method %s:%s (case %q) requires behavior check IDs", td.Name, mth.Name, cf.Case),
						})
					}
				}
			}
		}

		if gaps == nil {
			gaps = []VerificationGap{}
		}
		sort.Slice(gaps, func(i, j int) bool {
			if gaps[i].Kind != gaps[j].Kind {
				return gaps[i].Kind < gaps[j].Kind
			}
			if gaps[i].EntryID != gaps[j].EntryID {
				return gaps[i].EntryID < gaps[j].EntryID
			}
			if gaps[i].Ref != gaps[j].Ref {
				return gaps[i].Ref < gaps[j].Ref
			}
			return gaps[i].Message < gaps[j].Message
		})

		status := "contract-valid"
		if len(gaps) > 0 || opts.Mode == "draft" {
			status = "unverified"
		}
		rep := VerificationReport{
			Mode:               opts.Mode,
			Status:             status,
			RuntimeConformance: "not-run",
			Registries:         regStatus,
			Gaps:               gaps,
		}
		if opts.Mode == "strict" && len(gaps) > 0 {
			var lines []string
			limit := len(gaps)
			if limit > 12 {
				limit = 12
			}
			for _, g := range gaps[:limit] {
				lines = append(lines, fmt.Sprintf("  - [%s] %s", g.Kind, g.Message))
			}
			if len(gaps) > limit {
				lines = append(lines, fmt.Sprintf("  ... and %d more gaps", len(gaps)-limit))
			}
			return rep, fmt.Errorf("strict contract validation failed for surface %q (%d gaps):\n%s", surf.ID, len(gaps), strings.Join(lines, "\n"))
		}
		return rep, nil
	}

	fullVer, err := buildVerification("", entries, types)
	if err != nil {
		return nil, err
	}

	lockHash := ""
	if opts.Lockfile != nil {
		lockHash = opts.Lockfile.SHA256
	}

	baseProv := Provenance{
		LuaLSVersion:    opts.LuaLSVersion,
		ExtractorFormat: luapkg.PackageFormat,
		PackageSHA256:   m.SHA256,
		ExporterSHA256:  opts.ExporterSHA256,
		LockfileSHA256:  lockHash,
		SourceFiles:     fileDigests,
		Dependencies:    depProv,
	}

	pkgInfo := PackageInfo{
		Name:        m.Name,
		Format:      m.Format,
		Title:       m.Title,
		Description: m.Description,
	}

	fullContract := &Contract{
		Format:       ContractFormat,
		Package:      pkgInfo,
		Surface:      surf.ID,
		SurfaceTitle: surf.Title,
		SurfaceDesc:  surf.Description,
		Profile: ProfileInfo{
			ID:       "all",
			Features: []string{},
		},
		Provenance:   baseProv,
		Verification: fullVer,
		Exports:      exportsOut,
		Imports:      importsOut,
		Entries:      entries,
		Types:        types,
	}

	byProfile := make(map[string]*Contract, len(allProfiles))
	for _, pid := range allProfiles {
		prof := surf.Profiles[pid]
		pEntries := filterEntriesForProfile(entries, pid)
		pTypes := filterTypesForProfile(types, pid)
		pVer, err := buildVerification(pid, pEntries, pTypes)
		if err != nil {
			return nil, err
		}
		byProfile[pid] = &Contract{
			Format:       ContractFormat,
			Package:      pkgInfo,
			Surface:      surf.ID,
			SurfaceTitle: surf.Title,
			SurfaceDesc:  surf.Description,
			Profile: ProfileInfo{
				ID:           prof.ID,
				Title:        prof.Title,
				Description:  prof.Description,
				Runner:       prof.Runner,
				SetupFixture: prof.SetupFixture,
				Features:     sortStringsCopy(prof.Features),
				LuaVersion:   prof.LuaVersion,
				Required:     prof.Required,
			},
			Provenance:   baseProv,
			Verification: pVer,
			Exports:      exportsOut,
			Imports:      importsOut,
			Entries:      pEntries,
			Types:        pTypes,
		}
	}

	return &SurfaceBundle{
		SurfaceID:     surf.ID,
		AllProfileIDs: allProfiles,
		Full:          fullContract,
		ByProfile:     byProfile,
	}, nil
}

func filterEntriesForProfile(entries []Entry, profileID string) []Entry {
	out := make([]Entry, 0, len(entries))
	for _, e := range entries {
		if !containsStr(e.Profiles, profileID) {
			continue
		}
		cp := e
		if len(e.CallForms) > 0 {
			var forms []CallForm
			for _, cf := range e.CallForms {
				if containsStr(cf.Profiles, profileID) {
					forms = append(forms, cf)
				}
			}
			if len(forms) == 0 {
				continue
			}
			cp.CallForms = forms
		}
		out = append(out, cp)
	}
	return out
}

func filterTypesForProfile(types []TypeDef, profileID string) []TypeDef {
	out := make([]TypeDef, 0, len(types))
	for _, t := range types {
		if !containsStr(t.Profiles, profileID) {
			continue
		}
		cp := t
		if len(t.Fields) > 0 {
			var fields []Field
			for _, f := range t.Fields {
				if containsStr(f.Profiles, profileID) {
					fields = append(fields, f)
				}
			}
			cp.Fields = fields
		}
		if len(t.Methods) > 0 {
			var methods []TypeMethod
			for _, m := range t.Methods {
				var forms []CallForm
				for _, cf := range m.CallForms {
					if containsStr(cf.Profiles, profileID) {
						forms = append(forms, cf)
					}
				}
				if len(forms) > 0 {
					methods = append(methods, TypeMethod{Name: m.Name, Anchor: m.Anchor, CallForms: forms})
				}
			}
			cp.Methods = methods
		}
		out = append(out, cp)
	}
	return out
}

func collectStatementLines(rf luals.RawFile) map[int]bool {
	lines := make(map[int]bool)
	for _, d := range rf.Decls {
		for l := d.Span.Line; l <= d.Span.EndLine; l++ {
			lines[l] = true
		}
	}
	for _, loc := range rf.Locals {
		for l := loc.Span.Line; l <= loc.Span.EndLine; l++ {
			lines[l] = true
		}
	}
	for _, r := range rf.Returns {
		for l := r.Span.Line; l <= r.Span.EndLine; l++ {
			lines[l] = true
		}
	}
	return lines
}

// attachEntryMeta finds at most one `-- api:` comment attached to a declaration
// whose doc block begins at docStartLine and whose statement/tag is at declLine.
// Enforces: no blank line and no intervening statement between the comment and target.
func attachEntryMeta(metas []*metadata.Parsed, docStartLine, declLine int, blankSet, stmtLines map[int]bool) (*metadata.Parsed, error) {
	if docStartLine <= 0 || docStartLine > declLine {
		docStartLine = declLine
	}
	var matched []*metadata.Parsed
	for _, mp := range metas {
		if mp.CommentKind != metadata.KindEntry || mp.Attached {
			continue
		}
		if mp.Line > declLine {
			continue
		}
		// Must be either immediately above docStartLine (contiguous) or between docStartLine and declLine.
		if mp.Line < docStartLine-1 {
			continue
		}
		// Ensure no blank line or statement lies between mp.Line+1 and declLine-1.
		blocked := false
		for l := mp.Line + 1; l < declLine; l++ {
			if blankSet[l] || stmtLines[l] {
				blocked = true
				break
			}
		}
		if blocked {
			continue
		}
		matched = append(matched, mp)
	}
	if len(matched) == 0 {
		return nil, nil
	}
	if len(matched) > 1 {
		return nil, fmt.Errorf("%s:%d:%d: multiple -- api: metadata comments attached to the same declaration (first at line %d)", matched[1].File, matched[1].Line, matched[1].Column, matched[0].Line)
	}
	matched[0].Attached = true
	return matched[0], nil
}

// attachFieldMeta attaches an `-- api.field:` comment immediately preceding `---@field` on fieldLine.
func attachFieldMeta(metas []*metadata.Parsed, fieldLine int, blankSet map[int]bool) (*metadata.Parsed, error) {
	return attachImmediateMeta(metas, metadata.KindField, fieldLine, blankSet)
}

// attachParamMeta attaches an `-- api.param:` comment immediately preceding `---@param` on paramLine.
func attachParamMeta(metas []*metadata.Parsed, paramLine int, blankSet map[int]bool) (*metadata.Parsed, error) {
	return attachImmediateMeta(metas, metadata.KindParam, paramLine, blankSet)
}

func attachImmediateMeta(metas []*metadata.Parsed, kind metadata.Kind, targetLine int, blankSet map[int]bool) (*metadata.Parsed, error) {
	if targetLine <= 1 {
		return nil, nil
	}
	var matched []*metadata.Parsed
	for _, mp := range metas {
		if mp.CommentKind != kind || mp.Attached {
			continue
		}
		if mp.Line == targetLine-1 && !blankSet[mp.Line] {
			matched = append(matched, mp)
		}
	}
	if len(matched) == 0 {
		return nil, nil
	}
	if len(matched) > 1 {
		return nil, fmt.Errorf("%s:%d:%d: multiple -- %s: comments attached to line %d", matched[1].File, matched[1].Line, matched[1].Column, kind, targetLine)
	}
	matched[0].Attached = true
	return matched[0], nil
}

func buildCallForm(
	rel, receiver string,
	fn *luals.RawFunction,
	mp *metadata.Parsed,
	metas []*metadata.Parsed,
	blankSet map[int]bool,
	profiles []string,
	validateMetaRefs func(*metadata.Parsed) error,
) (*CallForm, error) {
	if len(fn.ExtraParamDocs) > 0 {
		ep := fn.ExtraParamDocs[0]
		return nil, fmt.Errorf("%s:%d:%d: ---@param %q does not match any parameter in function signature", rel, ep.DocLine, ep.DocColumn, ep.Name)
	}
	params := make([]Param, 0, len(fn.Params))
	for _, rp := range fn.Params {
		pmp, err := attachParamMeta(metas, rp.DocLine, blankSet)
		if err != nil {
			return nil, err
		}
		if err := validateMetaRefs(pmp); err != nil {
			return nil, err
		}
		p := Param{
			Name:        rp.Name,
			Optional:    rp.Optional,
			Vararg:      rp.Vararg,
			Type:        rp.Type,
			Description: rp.Description,
		}
		if pmp != nil {
			if pmp.Default.Set {
				p.Default = &ValueBox{Value: pmp.Default.Value}
			}
			p.Checks = pmp.Checks
		}
		params = append(params, p)
	}
	rets := make([]Return, 0, len(fn.Returns))
	for _, rr := range fn.Returns {
		rets = append(rets, Return{
			Position:    rr.Position,
			Name:        rr.Name,
			Optional:    rr.Optional,
			Vararg:      rr.Vararg,
			Type:        rr.Type,
			Description: rr.Description,
		})
	}
	cf := &CallForm{
		Method:      fn.Method,
		Async:       fn.Async,
		Deprecated:  fn.Deprecated,
		Params:      params,
		Returns:     rets,
		Description: fn.Description,
		Profiles:    profiles,
		Source:      spanToLoc(rel, fn.Span),
	}
	if fn.Method {
		cf.Receiver = receiver
	}
	if mp != nil {
		cf.Case = mp.Case
		cf.Checks = mp.Checks
		cf.Failures = mp.Failures
		cf.Fixture = mp.Fixture
	}
	return cf, nil
}

func buildInlineOverloads(rel, receiver string, fn *luals.RawFunction, base *CallForm, profiles []string) []CallForm {
	if len(fn.Overloads) == 0 {
		return nil
	}
	out := make([]CallForm, 0, len(fn.Overloads))
	for i, ov := range fn.Overloads {
		if ov.Kind != "function" {
			continue
		}
		params := make([]Param, 0, len(ov.FuncArgs))
		for _, a := range ov.FuncArgs {
			params = append(params, Param{
				Name:     a.Name,
				Optional: a.Optional,
				Vararg:   a.Vararg,
				Type:     a.Type,
			})
		}
		rets := make([]Return, 0, len(ov.Returns))
		for _, r := range ov.Returns {
			rets = append(rets, Return{
				Position: r.Position,
				Name:     r.Name,
				Optional: r.Optional,
				Vararg:   r.Vararg,
				Type:     r.Type,
			})
		}
		out = append(out, CallForm{
			Case:        fmt.Sprintf("overload-%d", i+1),
			Method:      fn.Method,
			Receiver:    receiver,
			Async:       ov.Async,
			Params:      params,
			Returns:     rets,
			Description: base.Description,
			Profiles:    profiles,
			Checks:      base.Checks,
			Failures:    base.Failures,
			Fixture:     base.Fixture,
			Source:      spanToLoc(rel, fn.Span),
		})
	}
	return out
}

func validateCallForms(name string, forms []*CallForm) error {
	if len(forms) == 1 {
		if forms[0].Case == "" {
			forms[0].Case = "default"
		}
		return nil
	}
	seen := make(map[string]bool, len(forms))
	for _, cf := range forms {
		if cf.Case == "" {
			return fmt.Errorf("%s:%d:%d: overloaded declaration %q requires an explicit '-- api: {\"case\": \"...\"}' on every call form", cf.Source.File, cf.Source.Line, cf.Source.Column, name)
		}
		if seen[cf.Case] {
			return fmt.Errorf("%s:%d:%d: duplicate overload case %q on %q", cf.Source.File, cf.Source.Line, cf.Source.Column, cf.Case, name)
		}
		seen[cf.Case] = true
	}
	return nil
}

func inferEntryKind(rel string, rd luals.RawDecl, mp *metadata.Parsed) (string, error) {
	if mp != nil && mp.Kind != "" {
		return mp.Kind, nil
	}
	if rd.BoundEnum != "" {
		return "enum", nil
	}
	switch rd.ValueKind {
	case "function":
		if rd.Func != nil && rd.Func.Method {
			return "method", nil
		}
		return "function", nil
	case "alias":
		return "alias", nil
	case "table":
		if mp != nil && mp.Members == "indexed" {
			return "collection", nil
		}
		if rd.Literal != nil && len(rd.Literal.Entries) > 0 && isArrayLiteral(rd.Literal.Entries) {
			return "constant", nil
		}
		return "namespace", nil
	case "literal":
		if rd.Literal != nil && rd.Literal.Kind == "nil" {
			if rd.DocType != nil && isFuncType(*rd.DocType) {
				return "callback", nil
			}
			return "field", nil
		}
		return "constant", nil
	default:
		return "", fmt.Errorf("%s:%d:%d: cannot infer API kind for %q; specify '-- api: {\"kind\": \"...\"}'", rel, rd.Span.Line, rd.Span.Column, strings.Join(rd.Path, "."))
	}
}

func isFuncType(t luals.TypeExpr) bool {
	switch t.Kind {
	case "function":
		return true
	case "optional":
		return t.Inner != nil && isFuncType(*t.Inner)
	case "union":
		for _, u := range t.Types {
			if isFuncType(u) {
				return true
			}
		}
	}
	return false
}

func callFormFromFuncType(t luals.TypeExpr, mp *metadata.Parsed, profiles []string, src SourceLoc, desc string) *CallForm {
	ft := unwrapFuncType(t)
	if ft == nil {
		return nil
	}
	params := make([]Param, 0, len(ft.FuncArgs))
	for _, a := range ft.FuncArgs {
		params = append(params, Param{
			Name:     a.Name,
			Optional: a.Optional,
			Vararg:   a.Vararg,
			Type:     a.Type,
		})
	}
	rets := make([]Return, 0, len(ft.Returns))
	for _, r := range ft.Returns {
		rets = append(rets, Return{
			Position: r.Position,
			Name:     r.Name,
			Optional: r.Optional,
			Vararg:   r.Vararg,
			Type:     r.Type,
		})
	}
	cf := &CallForm{
		Case:        "default",
		Async:       ft.Async,
		Params:      params,
		Returns:     rets,
		Description: desc,
		Profiles:    profiles,
		Source:      src,
	}
	if mp != nil {
		if mp.Case != "" {
			cf.Case = mp.Case
		}
		cf.Checks = mp.Checks
		cf.Failures = mp.Failures
		cf.Fixture = mp.Fixture
	}
	return cf
}

func unwrapFuncType(t luals.TypeExpr) *luals.TypeExpr {
	switch t.Kind {
	case "function":
		return &t
	case "optional":
		if t.Inner != nil {
			return unwrapFuncType(*t.Inner)
		}
	case "union":
		for _, u := range t.Types {
			if ft := unwrapFuncType(u); ft != nil {
				return ft
			}
		}
	}
	return nil
}

func extractIndexedKeyValue(docType *luals.TypeExpr, boundClass string, typesByName map[string]*TypeDef) (*luals.TypeExpr, *luals.TypeExpr) {
	if docType != nil {
		if docType.Kind == "generic" && docType.Base != nil && docType.Base.Name == "table" && len(docType.Args) == 2 {
			k := docType.Args[0]
			v := docType.Args[1]
			return &k, &v
		}
		if docType.Kind == "array" && docType.Element != nil {
			k := luals.TypeExpr{Kind: "name", Name: "integer"}
			v := *docType.Element
			return &k, &v
		}
		if docType.Kind == "table" {
			for _, f := range docType.Fields {
				if f.IndexType != nil {
					k := *f.IndexType
					v := f.Type
					return &k, &v
				}
			}
		}
		if docType.Kind == "name" {
			if td, ok := typesByName[docType.Name]; ok {
				for _, f := range td.Fields {
					if f.IndexType != nil {
						k := *f.IndexType
						v := f.Type
						return &k, &v
					}
				}
			}
		}
	}
	if boundClass != "" {
		if td, ok := typesByName[boundClass]; ok {
			for _, f := range td.Fields {
				if f.IndexType != nil {
					k := *f.IndexType
					v := f.Type
					return &k, &v
				}
			}
		}
	}
	return nil, nil
}

func extractAliasChoices(t luals.TypeExpr) []AliasChoice {
	if t.Kind == "union" {
		out := make([]AliasChoice, 0, len(t.Types))
		for _, u := range t.Types {
			out = append(out, AliasChoice{Type: u, Description: u.Comment})
		}
		return out
	}
	if t.Kind == "literal" {
		return []AliasChoice{{Type: t, Description: t.Comment}}
	}
	return nil
}

func checkCaseCollisions(surfID string, entriesByID map[string]*Entry) error {
	// Scope key: exportRoot.kind + ":" + exportRoot.name + ":" + parentPath
	scopes := make(map[string]map[string]*Entry)
	ids := make([]string, 0, len(entriesByID))
	for id := range entriesByID {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	for _, id := range ids {
		e := entriesByID[id]
		if e.IndexKeyKind == "integer" {
			continue
		}
		scopeKey := fmt.Sprintf("%s:%s:%s", e.ExportRoot.Kind, e.ExportRoot.Name, e.ParentPath)
		if scopes[scopeKey] == nil {
			scopes[scopeKey] = make(map[string]*Entry)
		}
		low := strings.ToLower(e.Name)
		if prev, exists := scopes[scopeKey][low]; exists && prev.Name != e.Name {
			return fmt.Errorf("%s:%d:%d: case-only name collision in surface %q scope %q: %q conflicts with %q (%s:%d)", e.Source.File, e.Source.Line, e.Source.Column, surfID, scopeKey, e.Name, prev.Name, prev.Source.File, prev.Source.Line)
		}
		scopes[scopeKey][low] = e
	}
	return nil
}

func checkAliases(surfID string, entriesByID map[string]*Entry, imported map[string]bool) error {
	byPath := make(map[string]*Entry, len(entriesByID))
	for _, e := range entriesByID {
		byPath[e.Path] = e
	}
	ids := make([]string, 0, len(entriesByID))
	for id := range entriesByID {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	for _, id := range ids {
		e := entriesByID[id]
		if e.Kind != "alias" {
			continue
		}
		// Walk alias chain to detect cycles.
		visited := map[string]bool{e.Path: true}
		cur := e.AliasOf
		for {
			if visited[cur] {
				return fmt.Errorf("%s:%d:%d: cyclic alias definition involving %q -> %q in surface %q", e.Source.File, e.Source.Line, e.Source.Column, e.Path, cur, surfID)
			}
			visited[cur] = true
			next, ok := byPath[cur]
			if !ok {
				// Target may be an imported upstream global/module (e.g., `gfx = love.graphics`).
				if !matchesImported(cur, imported) {
					return fmt.Errorf("%s:%d:%d: alias %q targets unknown symbol %q (neither declared in surface %q nor imported)", e.Source.File, e.Source.Line, e.Source.Column, e.Path, cur, surfID)
				}
				break
			}
			if next.Kind != "alias" {
				break
			}
			cur = next.AliasOf
		}
	}
	return nil
}

func matchesImported(sym string, imported map[string]bool) bool {
	if imported[sym] {
		return true
	}
	// Check prefix match for module members (e.g. `love.graphics` when `love` or `love.graphics` is imported, or `io.write` when `io` is imported).
	parts := strings.Split(sym, ".")
	for i := len(parts) - 1; i >= 1; i-- {
		prefix := strings.Join(parts[:i], ".")
		if imported[prefix] {
			return true
		}
	}
	return false
}

func entriesByPathFor(entries []Entry) map[string]bool {
	m := make(map[string]bool, len(entries))
	for _, e := range entries {
		m[e.Path] = true
	}
	return m
}

func buildDepProvenance(m *luapkg.Manifest, lock *luapkg.Lockfile) []DepProvenance {
	out := make([]DepProvenance, 0, len(m.Dependencies))
	for _, id := range m.SortedDependencyIDs() {
		d := m.Dependencies[id]
		dp := DepProvenance{
			ID:           d.ID,
			Repository:   d.Repository,
			Revision:     d.Revision,
			Kind:         d.Kind,
			ReferenceURL: d.ReferenceURL,
		}
		if lock != nil {
			if ld, ok := lock.Dependencies[id]; ok {
				dp.SHA256 = ld.SHA256
				for f, h := range ld.Files {
					dp.Files = append(dp.Files, FileDigest{Path: f, SHA256: h})
				}
				sort.Slice(dp.Files, func(i, j int) bool { return dp.Files[i].Path < dp.Files[j].Path })
			}
		}
		out = append(out, dp)
	}
	return out
}

func rawLiteralToBox(rl luals.RawLiteral) LiteralBox {
	box := LiteralBox{
		Kind:  rl.Kind,
		Value: rl.Value,
		Known: true,
	}
	if rl.Kind == "table" && len(rl.Entries) > 0 {
		box.Entries = make([]LiteralEntry, len(rl.Entries))
		for i, e := range rl.Entries {
			box.Entries[i] = LiteralEntry{
				KeyKind:     e.KeyKind,
				Key:         e.Key,
				Value:       rawLiteralToBox(e.Value),
				Description: e.Description,
			}
		}
	}
	return box
}

func isArrayLiteral(entries []luals.RawLiteralEntry) bool {
	for _, e := range entries {
		if e.KeyKind != "integer" {
			return false
		}
	}
	return len(entries) > 0
}

func formatQualifiedPath(parts []string, indexKeyKind string, indexKey any) string {
	if len(parts) == 0 {
		return ""
	}
	if indexKeyKind == "integer" && len(parts) >= 2 {
		return fmt.Sprintf("%s[%s]", strings.Join(parts[:len(parts)-1], "."), formatNumber(indexKey))
	}
	return strings.Join(parts, ".")
}

func spanToLoc(file string, s luals.RawSpan) SourceLoc {
	return SourceLoc{
		File:      file,
		Line:      s.Line,
		Column:    s.Column,
		EndLine:   s.EndLine,
		EndColumn: s.EndColumn,
	}
}

func provenanceOf(mp *metadata.Parsed) string {
	if mp != nil && mp.Replaces != "" {
		return "adapted"
	}
	return "owned"
}

func containsStr(slice []string, target string) bool {
	for _, s := range slice {
		if s == target {
			return true
		}
	}
	return false
}

func unionSorted(a, b []string) []string {
	set := make(map[string]bool, len(a)+len(b))
	for _, s := range a {
		set[s] = true
	}
	for _, s := range b {
		set[s] = true
	}
	out := make([]string, 0, len(set))
	for s := range set {
		out = append(out, s)
	}
	sort.Strings(out)
	return out
}

var luaKeyRe = regexp.MustCompile(`(?m)^\s*(?:\["([^"]+)"\]|\['([^']+)'\]|([A-Za-z_][A-Za-z0-9_]*))\s*=`)

// loadRegistryIDs reads fixture or scenario registry IDs without executing Lua.
// Supports JSON registries (object keys or array of strings) or Lua table registries
// (pure literal table via luapkg, or top-level keyed entries in a Lua registry module).
func loadRegistryIDs(repoRoot, relPath string) (map[string]bool, bool, error) {
	if relPath == "" {
		return nil, false, nil
	}
	full := filepath.Join(repoRoot, filepath.FromSlash(relPath))
	raw, err := os.ReadFile(full)
	if err != nil {
		if os.IsNotExist(err) {
			return nil, false, nil
		}
		return nil, false, fmt.Errorf("read registry %s: %w", relPath, err)
	}
	ids := make(map[string]bool)
	if strings.HasSuffix(relPath, ".json") {
		var obj map[string]any
		if err := json.Unmarshal(raw, &obj); err == nil {
			for k := range obj {
				ids[k] = true
			}
			return ids, true, nil
		}
		var arr []string
		if err := json.Unmarshal(raw, &arr); err == nil {
			for _, k := range arr {
				ids[k] = true
			}
			return ids, true, nil
		}
		return nil, false, fmt.Errorf("registry %s: invalid JSON registry format", relPath)
	}
	// Try literal Lua module first.
	if tbl, err := luapkg.ParseLiteralModule(relPath, string(raw)); err == nil {
		for k := range tbl.ByKey {
			ids[k] = true
		}
		for _, v := range tbl.Array {
			if v.Kind == "string" {
				ids[v.Str] = true
			}
		}
		return ids, true, nil
	}
	// Fallback for executable Lua registry files (`return { ["id"] = function() ... end }`):
	// extract top-level string keys statically without executing Lua.
	for _, m := range luaKeyRe.FindAllStringSubmatch(string(raw), -1) {
		for i := 1; i <= 3; i++ {
			if m[i] != "" {
				ids[m[i]] = true
				break
			}
		}
	}
	return ids, true, nil
}
