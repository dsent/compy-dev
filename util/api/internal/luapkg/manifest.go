package luapkg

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
)

const (
	PackageFormat = "compy-api/v1"
	LockFormat    = "compy-api-lock/v1"
	PinnedLuaLS   = "3.19.2"
)

type Manifest struct {
	Format       string                `json:"format"`
	Name         string                `json:"name"`
	Title        string                `json:"title,omitempty"`
	Description  string                `json:"description,omitempty"`
	Reference    string                `json:"reference"`
	Lockfile     string                `json:"lockfile"`
	Registries   RegistriesConfig      `json:"registries"`
	Dependencies map[string]Dependency `json:"dependencies"`
	Surfaces     map[string]Surface    `json:"surfaces"`
	SHA256       string                `json:"-"`
	RepoRoot     string                `json:"-"`
	PackagePath  string                `json:"-"`
}

type RegistriesConfig struct {
	Fixtures  string `json:"fixtures"`
	Scenarios string `json:"scenarios"`
}

type Dependency struct {
	ID           string   `json:"id"`
	Repository   string   `json:"repository"`
	Revision     string   `json:"revision"`
	Surfaces     []string `json:"surfaces"`
	ReferenceURL string   `json:"referenceUrl,omitempty"`
	Kind         string   `json:"kind,omitempty"`
}

type Surface struct {
	ID          string             `json:"id"`
	Title       string             `json:"title,omitempty"`
	Description string             `json:"description,omitempty"`
	Files       []string           `json:"files"`
	Imports     []SurfaceImport    `json:"imports"`
	Exports     []ExportRoot       `json:"exports"`
	Profiles    map[string]Profile `json:"profiles"`
}

type SurfaceImport struct {
	Dependency   string   `json:"dependency"`
	Surface      string   `json:"surface"`
	Globals      []string `json:"globals,omitempty"`
	Modules      []string `json:"modules,omitempty"`
	Files        []string `json:"files,omitempty"`
	ReferenceURL string   `json:"referenceUrl,omitempty"`
	Notes        string   `json:"notes,omitempty"`
}

type ExportRoot struct {
	Kind       string `json:"kind"` // "global" | "module"
	Name       string `json:"name"`
	ModuleFile string `json:"moduleFile,omitempty"`
	Preload    string `json:"preload,omitempty"`
}

type Profile struct {
	ID           string   `json:"id"`
	Title        string   `json:"title,omitempty"`
	Description  string   `json:"description,omitempty"`
	Runner       string   `json:"runner"`
	SetupFixture string   `json:"setupFixture"`
	Features     []string `json:"features"`
	LuaVersion   string   `json:"luaVersion"`
	Required     bool     `json:"required"`
}

type Lockfile struct {
	Format       string                     `json:"format"`
	Tools        LockTools                  `json:"tools"`
	Dependencies map[string]LockDependency  `json:"dependencies"`
	SHA256       string                     `json:"-"`
}

type LockTools struct {
	LuaLS     LockLuaLS     `json:"luals"`
	Extractor LockExtractor `json:"extractor"`
}

type LockLuaLS struct {
	Version string `json:"version"`
	SHA256  string `json:"sha256,omitempty"`
}

type LockExtractor struct {
	Format         string `json:"format"`
	ExporterSHA256 string `json:"exporterSha256,omitempty"`
}

type LockDependency struct {
	Repository string            `json:"repository"`
	Revision   string            `json:"revision"`
	SHA256     string            `json:"sha256,omitempty"`
	Files      map[string]string `json:"files,omitempty"`
}

var sha256Re = regexp.MustCompile(`^[0-9a-f]{64}$`)

// LoadManifest reads and strictly validates api/package.lua without executing Lua.
func LoadManifest(packagePath string) (*Manifest, error) {
	absPkg, err := filepath.Abs(packagePath)
	if err != nil {
		return nil, err
	}
	raw, err := os.ReadFile(absPkg)
	if err != nil {
		return nil, fmt.Errorf("read package manifest %s: %w", packagePath, err)
	}
	sum := sha256.Sum256(raw)

	// Repo root is the parent of the directory containing package.lua (e.g., api/package.lua -> repo root).
	pkgDir := filepath.Dir(absPkg)
	repoRoot := filepath.Dir(pkgDir)
	if filepath.Base(pkgDir) != "api" {
		repoRoot = pkgDir
	}

	tbl, err := ParseLiteralModule(packagePath, string(raw))
	if err != nil {
		return nil, err
	}
	if err := checkMapOnly(packagePath, "package", tbl); err != nil {
		return nil, err
	}
	if err := checkAllowedKeys(packagePath, "package", tbl, map[string]bool{
		"format": true, "name": true, "title": true, "description": true,
		"reference": true, "lockfile": true, "registries": true,
		"dependencies": true, "surfaces": true,
	}); err != nil {
		return nil, err
	}

	m := &Manifest{
		Reference: "doc/api.md",
		Lockfile:  "api/dependencies.lock.json",
		Registries: RegistriesConfig{
			Fixtures:  "tests/api/fixtures.lua",
			Scenarios: "tests/api/scenarios.lua",
		},
		Dependencies: make(map[string]Dependency),
		Surfaces:     make(map[string]Surface),
		SHA256:       hex.EncodeToString(sum[:]),
		RepoRoot:     repoRoot,
		PackagePath:  absPkg,
	}

	m.Format, err = reqString(packagePath, "package.format", tbl, "format")
	if err != nil {
		return nil, err
	}
	if m.Format != PackageFormat {
		return nil, fmt.Errorf("%s: unsupported package format %q (expected %q)", packagePath, m.Format, PackageFormat)
	}
	m.Name, err = reqString(packagePath, "package.name", tbl, "name")
	if err != nil {
		return nil, err
	}
	if m.Title, err = optString(packagePath, "package.title", tbl, "title", ""); err != nil {
		return nil, err
	}
	if m.Description, err = optString(packagePath, "package.description", tbl, "description", ""); err != nil {
		return nil, err
	}
	if m.Reference, err = optString(packagePath, "package.reference", tbl, "reference", m.Reference); err != nil {
		return nil, err
	}
	if m.Lockfile, err = optString(packagePath, "package.lockfile", tbl, "lockfile", m.Lockfile); err != nil {
		return nil, err
	}

	if regVal, ok := tbl.ByKey["registries"]; ok {
		if regVal.Kind != "table" {
			return nil, fmt.Errorf("%s:%d:%d: package.registries must be a table", packagePath, regVal.Line, regVal.Column)
		}
		if err := checkMapOnly(packagePath, "package.registries", regVal.Table); err != nil {
			return nil, err
		}
		if err := checkAllowedKeys(packagePath, "package.registries", regVal.Table, map[string]bool{
			"fixtures": true, "scenarios": true,
		}); err != nil {
			return nil, err
		}
		if m.Registries.Fixtures, err = optString(packagePath, "package.registries.fixtures", regVal.Table, "fixtures", m.Registries.Fixtures); err != nil {
			return nil, err
		}
		if m.Registries.Scenarios, err = optString(packagePath, "package.registries.scenarios", regVal.Table, "scenarios", m.Registries.Scenarios); err != nil {
			return nil, err
		}
	}

	depsVal, ok := tbl.ByKey["dependencies"]
	if !ok || depsVal.Kind != "table" {
		return nil, fmt.Errorf("%s: package.dependencies is required and must be a table", packagePath)
	}
	if err := checkMapOnly(packagePath, "package.dependencies", depsVal.Table); err != nil {
		return nil, err
	}
	for _, entry := range depsVal.Table.Entries {
		dep, err := decodeDependency(packagePath, entry.Key, entry.Value)
		if err != nil {
			return nil, err
		}
		m.Dependencies[entry.Key] = dep
	}

	surfVal, ok := tbl.ByKey["surfaces"]
	if !ok || surfVal.Kind != "table" {
		return nil, fmt.Errorf("%s: package.surfaces is required and must be a table", packagePath)
	}
	if err := checkMapOnly(packagePath, "package.surfaces", surfVal.Table); err != nil {
		return nil, err
	}
	if len(surfVal.Table.Entries) == 0 {
		return nil, fmt.Errorf("%s: package.surfaces must declare at least one surface", packagePath)
	}
	for _, entry := range surfVal.Table.Entries {
		s, err := decodeSurface(packagePath, entry.Key, entry.Value, m.Dependencies)
		if err != nil {
			return nil, err
		}
		m.Surfaces[entry.Key] = s
	}

	// Verify referenced stub and local import files exist inside repoRoot.
	for _, sID := range m.SortedSurfaceIDs() {
		s := m.Surfaces[sID]
		fileSet := make(map[string]bool)
		for _, rel := range s.Files {
			if err := validateRepoRelPath(packagePath, rel); err != nil {
				return nil, err
			}
			if !strings.HasSuffix(rel, ".d.lua") {
				return nil, fmt.Errorf("%s: surface %q file %q must end with .d.lua", packagePath, sID, rel)
			}
			full := filepath.Join(repoRoot, filepath.FromSlash(rel))
			if _, err := os.Stat(full); err != nil {
				return nil, fmt.Errorf("%s: surface %q missing stub file %q", packagePath, sID, rel)
			}
			if fileSet[rel] {
				return nil, fmt.Errorf("%s: surface %q lists duplicate file %q", packagePath, sID, rel)
			}
			fileSet[rel] = true
		}
		for _, imp := range s.Imports {
			for _, rel := range imp.Files {
				if err := validateRepoRelPath(packagePath, rel); err != nil {
					return nil, err
				}
				full := filepath.Join(repoRoot, filepath.FromSlash(rel))
				if _, err := os.Stat(full); err != nil {
					return nil, fmt.Errorf("%s: surface %q import %s/%s missing file %q", packagePath, sID, imp.Dependency, imp.Surface, rel)
				}
			}
		}
		for _, exp := range s.Exports {
			if exp.Kind == "module" && exp.ModuleFile != "" && !fileSet[exp.ModuleFile] {
				return nil, fmt.Errorf("%s: surface %q module export %q references moduleFile %q not listed in surface.files", packagePath, sID, exp.Name, exp.ModuleFile)
			}
		}
	}

	return m, nil
}

func (m *Manifest) SortedSurfaceIDs() []string {
	ids := make([]string, 0, len(m.Surfaces))
	for id := range m.Surfaces {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	return ids
}

func (m *Manifest) SortedDependencyIDs() []string {
	ids := make([]string, 0, len(m.Dependencies))
	for id := range m.Dependencies {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	return ids
}

func (s Surface) SortedProfileIDs() []string {
	ids := make([]string, 0, len(s.Profiles))
	for id := range s.Profiles {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	return ids
}

func decodeDependency(file, id string, val LiteralValue) (Dependency, error) {
	ctx := fmt.Sprintf("dependencies[%q]", id)
	if val.Kind != "table" {
		return Dependency{}, fmt.Errorf("%s:%d:%d: %s must be a table", file, val.Line, val.Column, ctx)
	}
	if err := checkMapOnly(file, ctx, val.Table); err != nil {
		return Dependency{}, err
	}
	if err := checkAllowedKeys(file, ctx, val.Table, map[string]bool{
		"repository": true, "revision": true, "surfaces": true, "referenceUrl": true, "kind": true,
	}); err != nil {
		return Dependency{}, err
	}
	repo, err := reqString(file, ctx+".repository", val.Table, "repository")
	if err != nil {
		return Dependency{}, err
	}
	rev, err := reqString(file, ctx+".revision", val.Table, "revision")
	if err != nil {
		return Dependency{}, err
	}
	surfs, err := reqStringArray(file, ctx+".surfaces", val.Table, "surfaces", false)
	if err != nil {
		return Dependency{}, err
	}
	refURL, err := optString(file, ctx+".referenceUrl", val.Table, "referenceUrl", "")
	if err != nil {
		return Dependency{}, err
	}
	kind, err := optString(file, ctx+".kind", val.Table, "kind", "upstream")
	if err != nil {
		return Dependency{}, err
	}
	if kind != "upstream" && kind != "package" {
		return Dependency{}, fmt.Errorf("%s: %s.kind must be 'upstream' or 'package', got %q", file, ctx, kind)
	}
	return Dependency{
		ID:           id,
		Repository:   repo,
		Revision:     rev,
		Surfaces:     surfs,
		ReferenceURL: refURL,
		Kind:         kind,
	}, nil
}

func decodeSurface(file, id string, val LiteralValue, deps map[string]Dependency) (Surface, error) {
	ctx := fmt.Sprintf("surfaces[%q]", id)
	if val.Kind != "table" {
		return Surface{}, fmt.Errorf("%s:%d:%d: %s must be a table", file, val.Line, val.Column, ctx)
	}
	if err := checkMapOnly(file, ctx, val.Table); err != nil {
		return Surface{}, err
	}
	if err := checkAllowedKeys(file, ctx, val.Table, map[string]bool{
		"title": true, "description": true, "files": true, "imports": true, "exports": true, "profiles": true,
	}); err != nil {
		return Surface{}, err
	}
	title, err := optString(file, ctx+".title", val.Table, "title", "")
	if err != nil {
		return Surface{}, err
	}
	desc, err := optString(file, ctx+".description", val.Table, "description", "")
	if err != nil {
		return Surface{}, err
	}
	filesList, err := reqStringArray(file, ctx+".files", val.Table, "files", true)
	if err != nil {
		return Surface{}, err
	}

	impVal, ok := val.Table.ByKey["imports"]
	if !ok || impVal.Kind != "table" {
		return Surface{}, fmt.Errorf("%s: %s.imports is required and must be an array", file, ctx)
	}
	if err := checkArrayOnly(file, ctx+".imports", impVal.Table); err != nil {
		return Surface{}, err
	}
	imports := make([]SurfaceImport, 0, len(impVal.Table.Array))
	for i, item := range impVal.Table.Array {
		imp, err := decodeImport(file, fmt.Sprintf("%s.imports[%d]", ctx, i+1), item, deps)
		if err != nil {
			return Surface{}, err
		}
		imports = append(imports, imp)
	}

	expVal, ok := val.Table.ByKey["exports"]
	if !ok || expVal.Kind != "table" {
		return Surface{}, fmt.Errorf("%s: %s.exports is required and must be a non-empty array", file, ctx)
	}
	if err := checkArrayOnly(file, ctx+".exports", expVal.Table); err != nil {
		return Surface{}, err
	}
	if len(expVal.Table.Array) == 0 {
		return Surface{}, fmt.Errorf("%s: %s.exports must contain at least one export root", file, ctx)
	}
	exports := make([]ExportRoot, 0, len(expVal.Table.Array))
	for i, item := range expVal.Table.Array {
		exp, err := decodeExport(file, fmt.Sprintf("%s.exports[%d]", ctx, i+1), item)
		if err != nil {
			return Surface{}, err
		}
		exports = append(exports, exp)
	}

	profVal, ok := val.Table.ByKey["profiles"]
	if !ok || profVal.Kind != "table" {
		return Surface{}, fmt.Errorf("%s: %s.profiles is required and must be a non-empty table", file, ctx)
	}
	if err := checkMapOnly(file, ctx+".profiles", profVal.Table); err != nil {
		return Surface{}, err
	}
	if len(profVal.Table.Entries) == 0 {
		return Surface{}, fmt.Errorf("%s: %s.profiles must declare at least one profile", file, ctx)
	}
	profiles := make(map[string]Profile, len(profVal.Table.Entries))
	for _, entry := range profVal.Table.Entries {
		prof, err := decodeProfile(file, fmt.Sprintf("%s.profiles[%q]", ctx, entry.Key), entry.Key, entry.Value)
		if err != nil {
			return Surface{}, err
		}
		profiles[entry.Key] = prof
	}

	return Surface{
		ID:          id,
		Title:       title,
		Description: desc,
		Files:       filesList,
		Imports:     imports,
		Exports:     exports,
		Profiles:    profiles,
	}, nil
}

func decodeImport(file, ctx string, val LiteralValue, deps map[string]Dependency) (SurfaceImport, error) {
	if val.Kind != "table" {
		return SurfaceImport{}, fmt.Errorf("%s:%d:%d: %s must be a table", file, val.Line, val.Column, ctx)
	}
	if err := checkMapOnly(file, ctx, val.Table); err != nil {
		return SurfaceImport{}, err
	}
	if err := checkAllowedKeys(file, ctx, val.Table, map[string]bool{
		"dependency": true, "surface": true, "globals": true, "modules": true,
		"files": true, "referenceUrl": true, "notes": true,
	}); err != nil {
		return SurfaceImport{}, err
	}
	depID, err := reqString(file, ctx+".dependency", val.Table, "dependency")
	if err != nil {
		return SurfaceImport{}, err
	}
	surfID, err := reqString(file, ctx+".surface", val.Table, "surface")
	if err != nil {
		return SurfaceImport{}, err
	}
	dep, ok := deps[depID]
	if !ok {
		return SurfaceImport{}, fmt.Errorf("%s: %s references unknown dependency %q", file, ctx, depID)
	}
	foundSurf := false
	for _, s := range dep.Surfaces {
		if s == surfID {
			foundSurf = true
			break
		}
	}
	if !foundSurf {
		return SurfaceImport{}, fmt.Errorf("%s: %s references surface %q not listed in dependencies[%q].surfaces", file, ctx, surfID, depID)
	}
	globals, err := optStringArray(file, ctx+".globals", val.Table, "globals")
	if err != nil {
		return SurfaceImport{}, err
	}
	modules, err := optStringArray(file, ctx+".modules", val.Table, "modules")
	if err != nil {
		return SurfaceImport{}, err
	}
	filesList, err := optStringArray(file, ctx+".files", val.Table, "files")
	if err != nil {
		return SurfaceImport{}, err
	}
	refURL, err := optString(file, ctx+".referenceUrl", val.Table, "referenceUrl", dep.ReferenceURL)
	if err != nil {
		return SurfaceImport{}, err
	}
	notes, err := optString(file, ctx+".notes", val.Table, "notes", "")
	if err != nil {
		return SurfaceImport{}, err
	}
	return SurfaceImport{
		Dependency:   depID,
		Surface:      surfID,
		Globals:      globals,
		Modules:      modules,
		Files:        filesList,
		ReferenceURL: refURL,
		Notes:        notes,
	}, nil
}

func decodeExport(file, ctx string, val LiteralValue) (ExportRoot, error) {
	if val.Kind != "table" {
		return ExportRoot{}, fmt.Errorf("%s:%d:%d: %s must be a table", file, val.Line, val.Column, ctx)
	}
	if err := checkMapOnly(file, ctx, val.Table); err != nil {
		return ExportRoot{}, err
	}
	if err := checkAllowedKeys(file, ctx, val.Table, map[string]bool{
		"kind": true, "name": true, "moduleFile": true, "preload": true,
	}); err != nil {
		return ExportRoot{}, err
	}
	kind, err := reqString(file, ctx+".kind", val.Table, "kind")
	if err != nil {
		return ExportRoot{}, err
	}
	if kind != "global" && kind != "module" {
		return ExportRoot{}, fmt.Errorf("%s: %s.kind must be 'global' or 'module', got %q", file, ctx, kind)
	}
	name, err := reqString(file, ctx+".name", val.Table, "name")
	if err != nil {
		return ExportRoot{}, err
	}
	modFile, err := optString(file, ctx+".moduleFile", val.Table, "moduleFile", "")
	if err != nil {
		return ExportRoot{}, err
	}
	preload, err := optString(file, ctx+".preload", val.Table, "preload", "")
	if err != nil {
		return ExportRoot{}, err
	}
	if kind == "global" && modFile != "" {
		return ExportRoot{}, fmt.Errorf("%s: %s.moduleFile is only valid when kind = 'module'", file, ctx)
	}
	return ExportRoot{
		Kind:       kind,
		Name:       name,
		ModuleFile: modFile,
		Preload:    preload,
	}, nil
}

func decodeProfile(file, ctx, id string, val LiteralValue) (Profile, error) {
	if val.Kind != "table" {
		return Profile{}, fmt.Errorf("%s:%d:%d: %s must be a table", file, val.Line, val.Column, ctx)
	}
	if err := checkMapOnly(file, ctx, val.Table); err != nil {
		return Profile{}, err
	}
	if err := checkAllowedKeys(file, ctx, val.Table, map[string]bool{
		"title": true, "description": true, "runner": true, "setupFixture": true,
		"features": true, "luaVersion": true, "required": true,
	}); err != nil {
		return Profile{}, err
	}
	title, err := optString(file, ctx+".title", val.Table, "title", "")
	if err != nil {
		return Profile{}, err
	}
	desc, err := optString(file, ctx+".description", val.Table, "description", "")
	if err != nil {
		return Profile{}, err
	}
	runner, err := reqString(file, ctx+".runner", val.Table, "runner")
	if err != nil {
		return Profile{}, err
	}
	setupFixture, err := reqString(file, ctx+".setupFixture", val.Table, "setupFixture")
	if err != nil {
		return Profile{}, err
	}
	features, err := reqStringArray(file, ctx+".features", val.Table, "features", false)
	if err != nil {
		return Profile{}, err
	}
	luaVer, err := optString(file, ctx+".luaVersion", val.Table, "luaVersion", "LuaJIT")
	if err != nil {
		return Profile{}, err
	}
	if luaVer != "LuaJIT" && luaVer != "Lua 5.1" && luaVer != "Lua 5.4" {
		return Profile{}, fmt.Errorf("%s: %s.luaVersion must be 'LuaJIT', 'Lua 5.1', or 'Lua 5.4', got %q", file, ctx, luaVer)
	}
	reqBool := true
	if rv, ok := val.Table.ByKey["required"]; ok {
		if rv.Kind != "bool" {
			return Profile{}, fmt.Errorf("%s:%d:%d: %s.required must be a boolean", file, rv.Line, rv.Column, ctx)
		}
		reqBool = rv.Bool
	}
	return Profile{
		ID:           id,
		Title:        title,
		Description:  desc,
		Runner:       runner,
		SetupFixture: setupFixture,
		Features:     features,
		LuaVersion:   luaVer,
		Required:     reqBool,
	}, nil
}

// LoadAndValidateLockfile loads and verifies api/dependencies.lock.json.
// Returns (nil, nil) if the lockfile does not exist on disk.
func LoadAndValidateLockfile(m *Manifest, exporterSHA256 string) (*Lockfile, error) {
	lockPath := filepath.Join(m.RepoRoot, filepath.FromSlash(m.Lockfile))
	raw, err := os.ReadFile(lockPath)
	if err != nil {
		if os.IsNotExist(err) {
			return nil, nil
		}
		return nil, fmt.Errorf("read lockfile %s: %w", m.Lockfile, err)
	}
	sum := sha256.Sum256(raw)

	var lock Lockfile
	dec := json.NewDecoder(strings.NewReader(string(raw)))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&lock); err != nil {
		return nil, fmt.Errorf("%s: invalid lockfile JSON: %w", m.Lockfile, err)
	}
	if dec.More() {
		return nil, fmt.Errorf("%s: trailing data after JSON object", m.Lockfile)
	}
	lock.SHA256 = hex.EncodeToString(sum[:])

	if lock.Format != LockFormat {
		return nil, fmt.Errorf("%s: unsupported lockfile format %q (expected %q)", m.Lockfile, lock.Format, LockFormat)
	}
	if lock.Tools.LuaLS.Version != PinnedLuaLS {
		return nil, fmt.Errorf("%s: tools.luals.version is %q, expected pinned %q", m.Lockfile, lock.Tools.LuaLS.Version, PinnedLuaLS)
	}
	if lock.Tools.LuaLS.SHA256 != "" && !sha256Re.MatchString(lock.Tools.LuaLS.SHA256) {
		return nil, fmt.Errorf("%s: tools.luals.sha256 must be 64 lowercase hex chars", m.Lockfile)
	}
	if lock.Tools.Extractor.Format != PackageFormat {
		return nil, fmt.Errorf("%s: tools.extractor.format is %q, expected %q", m.Lockfile, lock.Tools.Extractor.Format, PackageFormat)
	}
	if lock.Tools.Extractor.ExporterSHA256 != "" {
		if !sha256Re.MatchString(lock.Tools.Extractor.ExporterSHA256) {
			return nil, fmt.Errorf("%s: tools.extractor.exporterSha256 must be 64 lowercase hex chars", m.Lockfile)
		}
		if exporterSHA256 != "" && lock.Tools.Extractor.ExporterSHA256 != exporterSHA256 {
			return nil, fmt.Errorf("%s: exporter SHA-256 mismatch (lock=%s, actual=%s)", m.Lockfile, lock.Tools.Extractor.ExporterSHA256, exporterSHA256)
		}
	}

	if lock.Dependencies == nil {
		lock.Dependencies = make(map[string]LockDependency)
	}
	for _, depID := range m.SortedDependencyIDs() {
		dep := m.Dependencies[depID]
		ld, ok := lock.Dependencies[depID]
		if !ok {
			return nil, fmt.Errorf("%s: missing lock entry for dependency %q", m.Lockfile, depID)
		}
		if ld.Repository != dep.Repository {
			return nil, fmt.Errorf("%s: dependency %q repository mismatch (lock=%q, package=%q)", m.Lockfile, depID, ld.Repository, dep.Repository)
		}
		if ld.Revision != dep.Revision {
			return nil, fmt.Errorf("%s: dependency %q revision mismatch (lock=%q, package=%q)", m.Lockfile, depID, ld.Revision, dep.Revision)
		}
		if ld.SHA256 != "" && !sha256Re.MatchString(ld.SHA256) {
			return nil, fmt.Errorf("%s: dependency %q sha256 must be 64 lowercase hex chars", m.Lockfile, depID)
		}
		for rel, wantHash := range ld.Files {
			if !sha256Re.MatchString(wantHash) {
				return nil, fmt.Errorf("%s: dependency %q file %q hash must be 64 lowercase hex chars", m.Lockfile, depID, rel)
			}
			full := filepath.Join(m.RepoRoot, filepath.FromSlash(rel))
			data, err := os.ReadFile(full)
			if err != nil {
				return nil, fmt.Errorf("%s: dependency %q pinned file %q cannot be read: %w", m.Lockfile, depID, rel, err)
			}
			got := sha256.Sum256(data)
			gotHex := hex.EncodeToString(got[:])
			if gotHex != wantHash {
				return nil, fmt.Errorf("%s: dependency %q file %q hash mismatch (lock=%s, actual=%s)", m.Lockfile, depID, rel, wantHash, gotHex)
			}
		}
	}
	// Require a pinned SHA-256 entry for every import file selected by any surface.
	for _, sID := range m.SortedSurfaceIDs() {
		surf := m.Surfaces[sID]
		for _, imp := range surf.Imports {
			ld := lock.Dependencies[imp.Dependency]
			for _, rel := range imp.Files {
				if _, ok := ld.Files[rel]; !ok {
					return nil, fmt.Errorf("%s: surface %q import %s/%s selects file %q without a SHA-256 entry in dependencies[%q].files", m.Lockfile, sID, imp.Dependency, imp.Surface, rel, imp.Dependency)
				}
			}
		}
	}
	for depID := range lock.Dependencies {
		if _, ok := m.Dependencies[depID]; !ok {
			return nil, fmt.Errorf("%s: unknown dependency %q not declared in %s", m.Lockfile, depID, m.PackagePath)
		}
	}
	return &lock, nil
}

func validateRepoRelPath(file, rel string) error {
	if rel == "" || filepath.IsAbs(rel) || strings.HasPrefix(rel, "/") || strings.Contains(rel, "\\") {
		return fmt.Errorf("%s: path %q must be a repository-relative POSIX path", file, rel)
	}
	clean := filepath.Clean(rel)
	if clean == ".." || strings.HasPrefix(clean, "../") {
		return fmt.Errorf("%s: path %q escapes repository root", file, rel)
	}
	return nil
}

func checkMapOnly(file, ctx string, t *LiteralTable) error {
	if t.HasArr {
		return fmt.Errorf("%s: %s must be a keyed table, not an array", file, ctx)
	}
	return nil
}

func checkArrayOnly(file, ctx string, t *LiteralTable) error {
	if t.HasMap {
		return fmt.Errorf("%s: %s must be an array, not a keyed table", file, ctx)
	}
	return nil
}

func checkAllowedKeys(file, ctx string, t *LiteralTable, allowed map[string]bool) error {
	for _, e := range t.Entries {
		if !allowed[e.Key] {
			return fmt.Errorf("%s:%d:%d: unknown key %q in %s", file, e.Line, e.Column, e.Key, ctx)
		}
	}
	return nil
}

func reqString(file, ctx string, t *LiteralTable, key string) (string, error) {
	v, ok := t.ByKey[key]
	if !ok {
		return "", fmt.Errorf("%s: missing required field %s", file, ctx)
	}
	if v.Kind != "string" || v.Str == "" {
		return "", fmt.Errorf("%s:%d:%d: %s must be a non-empty string", file, v.Line, v.Column, ctx)
	}
	return v.Str, nil
}

func optString(file, ctx string, t *LiteralTable, key, def string) (string, error) {
	v, ok := t.ByKey[key]
	if !ok {
		return def, nil
	}
	if v.Kind != "string" {
		return "", fmt.Errorf("%s:%d:%d: %s must be a string", file, v.Line, v.Column, ctx)
	}
	return v.Str, nil
}

func reqStringArray(file, ctx string, t *LiteralTable, key string, nonEmpty bool) ([]string, error) {
	v, ok := t.ByKey[key]
	if !ok {
		return nil, fmt.Errorf("%s: missing required field %s", file, ctx)
	}
	return decodeStringArray(file, ctx, v, nonEmpty)
}

func optStringArray(file, ctx string, t *LiteralTable, key string) ([]string, error) {
	v, ok := t.ByKey[key]
	if !ok {
		return nil, nil
	}
	return decodeStringArray(file, ctx, v, false)
}

func decodeStringArray(file, ctx string, v LiteralValue, nonEmpty bool) ([]string, error) {
	if v.Kind != "table" {
		return nil, fmt.Errorf("%s:%d:%d: %s must be a string array", file, v.Line, v.Column, ctx)
	}
	if err := checkArrayOnly(file, ctx, v.Table); err != nil {
		return nil, err
	}
	if nonEmpty && len(v.Table.Array) == 0 {
		return nil, fmt.Errorf("%s:%d:%d: %s must be non-empty", file, v.Line, v.Column, ctx)
	}
	out := make([]string, 0, len(v.Table.Array))
	for i, item := range v.Table.Array {
		if item.Kind != "string" || item.Str == "" {
			return nil, fmt.Errorf("%s:%d:%d: %s[%d] must be a non-empty string", file, item.Line, item.Column, ctx, i+1)
		}
		out = append(out, item.Str)
	}
	return out, nil
}
