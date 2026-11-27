package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"sort"
	"strings"

	"compy-ide/util/api/internal/contract"
	"compy-ide/util/api/internal/luals"
	"compy-ide/util/api/internal/luapkg"
	"compy-ide/util/api/internal/render"
)

const (
	outputManifestFormat = "compy-api-outputs/v1"
	outputManifestName   = ".compy-api-manifest.json"
)

type outputManifest struct {
	Format  string   `json:"format"`
	Package string   `json:"package"`
	Files   []string `json:"files"`
}

func main() {
	if len(os.Args) < 2 {
		usage()
		os.Exit(2)
	}
	sub := os.Args[1]
	var err error
	switch sub {
	case "build":
		err = runBuild(os.Args[2:])
	case "validate":
		err = runValidate(os.Args[2:])
	case "compare":
		err = fmt.Errorf("compare is not implemented in this draft manual toolchain; runtime conformance comparison is deferred to future runtime-verification work")
	case "version":
		expPath, err := defaultExporterPath()
		expSHA := "unknown"
		if err == nil {
			if s, sErr := luals.ExporterSHA256(expPath); sErr == nil {
				expSHA = s
			}
		}
		fmt.Printf("compy-api format=%s pinned-luals=%s exporterSha256=%s\n", luapkg.PackageFormat, luals.PinnedVersion, expSHA)
	case "-h", "--help", "help":
		usage()
	default:
		fmt.Fprintf(os.Stderr, "unknown subcommand %q\n", sub)
		usage()
		os.Exit(2)
	}
	if err != nil {
		fmt.Fprintf(os.Stderr, "error: %v\n", err)
		os.Exit(1)
	}
}

func usage() {
	fmt.Fprintln(os.Stderr, `Usage:
  compy-api build    --package <api/package.lua> [--mode draft] [--out <dist-dir>] [--reference <path>] [--check-drift] [--no-library] [--luals <bin>]
  compy-api validate --package <api/package.lua> [--mode draft] [--luals <bin>]
  compy-api version`)
}

func defaultExporterPath() (string, error) {
	_, thisFile, _, ok := runtime.Caller(0)
	if !ok {
		return "", fmt.Errorf("cannot locate exporter script path")
	}
	// thisFile is .../util/api/cmd/compy-api/main.go -> .../util/api/exporter/export.lua
	root := filepath.Dir(filepath.Dir(filepath.Dir(thisFile)))
	p := filepath.Join(root, "exporter", "export.lua")
	if _, err := os.Stat(p); err != nil {
		return "", fmt.Errorf("exporter script not found at %s: %w", p, err)
	}
	return p, nil
}

func extractPackage(pkgPath, mode, lualsBin, exporterPath string) (*luapkg.Manifest, []*contract.SurfaceBundle, error) {
	ver, err := luals.CheckVersion(lualsBin)
	if err != nil {
		return nil, nil, err
	}
	if exporterPath == "" {
		exporterPath, err = defaultExporterPath()
		if err != nil {
			return nil, nil, err
		}
	}
	expSHA, err := luals.ExporterSHA256(exporterPath)
	if err != nil {
		return nil, nil, err
	}
	manifest, err := luapkg.LoadManifest(pkgPath)
	if err != nil {
		return nil, nil, err
	}
	lock, err := luapkg.LoadAndValidateLockfile(manifest, expSHA)
	if err != nil {
		return nil, nil, err
	}

	opts := contract.BuildOptions{
		Mode:           mode,
		LuaLSVersion:   ver,
		ExporterSHA256: expSHA,
		Lockfile:       lock,
	}

	surfIDs := manifest.SortedSurfaceIDs()
	bundles := make([]*contract.SurfaceBundle, 0, len(surfIDs))
	for _, sID := range surfIDs {
		surf := manifest.Surfaces[sID]
		// Select the surface's stub files (plus any pinned local import files).
		fileSet := make(map[string]bool)
		var allFiles []string
		for _, f := range surf.Files {
			if !fileSet[f] {
				fileSet[f] = true
				allFiles = append(allFiles, f)
			}
		}
		for _, imp := range surf.Imports {
			for _, f := range imp.Files {
				if !fileSet[f] {
					fileSet[f] = true
					allFiles = append(allFiles, f)
				}
			}
		}
		luaVer := "LuaJIT"
		for _, pid := range surf.SortedProfileIDs() {
			if surf.Profiles[pid].LuaVersion != "" {
				luaVer = surf.Profiles[pid].LuaVersion
				break
			}
		}
		raw, err := luals.RunExport(lualsBin, exporterPath, manifest.RepoRoot, allFiles, luaVer)
		if err != nil {
			return nil, nil, fmt.Errorf("surface %q: %w", sID, err)
		}
		bundle, err := contract.NormalizeSurface(manifest, surf, raw, opts)
		if err != nil {
			return nil, nil, err
		}
		bundles = append(bundles, bundle)
	}
	return manifest, bundles, nil
}

func resolveCallerPath(p string) string {
	if p == "" || filepath.IsAbs(p) {
		return p
	}
	if caller := os.Getenv("COMPY_API_CALLER_PWD"); caller != "" {
		return filepath.Join(caller, p)
	}
	return p
}

func runValidate(args []string) error {
	fs := flag.NewFlagSet("validate", flag.ExitOnError)
	pkgPath := fs.String("package", "api/package.lua", "Path to api/package.lua")
	mode := fs.String("mode", "draft", "Validation mode (only \"draft\" is supported)")
	lualsBin := fs.String("luals", "lua-language-server", "Path to lua-language-server binary")
	exporterPath := fs.String("exporter", "", "Optional override path to export.lua")
	_ = fs.Parse(args)

	manifest, bundles, err := extractPackage(resolveCallerPath(*pkgPath), *mode, *lualsBin, resolveCallerPath(*exporterPath))
	if err != nil {
		return err
	}
	printSummary(manifest, bundles)
	return nil
}

func runBuild(args []string) error {
	fs := flag.NewFlagSet("build", flag.ExitOnError)
	pkgPath := fs.String("package", "api/package.lua", "Path to api/package.lua")
	mode := fs.String("mode", "draft", "Validation mode (only \"draft\" is supported)")
	outDir := fs.String("out", "", "Output directory for dist/api/<profile>/ (default: <repo>/dist/api)")
	refOut := fs.String("reference", "", "Override output path for rendered Markdown reference")
	checkDrift := fs.Bool("check-drift", false, "Fail if rendered Markdown differs from existing reference file")
	noLib := fs.Bool("no-library", false, "Skip generating dist/api/<profile>/library/")
	lualsBin := fs.String("luals", "lua-language-server", "Path to lua-language-server binary")
	exporterPath := fs.String("exporter", "", "Optional override path to export.lua")
	_ = fs.Parse(args)

	manifest, bundles, err := extractPackage(resolveCallerPath(*pkgPath), *mode, *lualsBin, resolveCallerPath(*exporterPath))
	if err != nil {
		return err
	}

	distBase := resolveCallerPath(*outDir)
	if distBase == "" {
		distBase = filepath.Join(manifest.RepoRoot, "dist", "api")
	}

	md := render.RenderMarkdown(manifest, bundles)
	refPath := resolveCallerPath(*refOut)
	if refPath == "" {
		refPath = filepath.Join(manifest.RepoRoot, filepath.FromSlash(manifest.Reference))
	}

	if *checkDrift {
		existing, err := os.ReadFile(refPath)
		if err != nil {
			return fmt.Errorf("drift check failed: cannot read %s: %w", refPath, err)
		}
		if string(existing) != md {
			return fmt.Errorf("drift detected: %s does not match generated reference", refPath)
		}
		fmt.Printf("No drift: %s matches generated reference.\n", refPath)
		printSummary(manifest, bundles)
		return nil
	}

	// Write per-profile contract.json and editor library, tracking every file
	// written under distBase so obsolete tool-owned outputs from prior runs can
	// be removed safely after generation succeeds.
	multiSurface := len(bundles) > 1
	currentFiles := make(map[string]bool)
	recordOutFile := func(absPath string) {
		rel, err := filepath.Rel(distBase, absPath)
		if err != nil {
			return
		}
		currentFiles[filepath.ToSlash(rel)] = true
	}
	for _, b := range bundles {
		for _, pid := range b.AllProfileIDs {
			profDir := filepath.Join(distBase, pid)
			if multiSurface {
				profDir = filepath.Join(distBase, contract.MakeAnchor(b.SurfaceID), pid)
			}
			if err := os.MkdirAll(profDir, 0o755); err != nil {
				return err
			}
			c := b.ByProfile[pid]
			data, err := json.MarshalIndent(c, "", "  ")
			if err != nil {
				return err
			}
			contractPath := filepath.Join(profDir, "contract.json")
			if err := os.WriteFile(contractPath, append(data, '\n'), 0o644); err != nil {
				return err
			}
			recordOutFile(contractPath)
			if !*noLib {
				libDir := filepath.Join(profDir, "library")
				libFiles, err := render.WriteEditorLibraryFiles(libDir, c)
				if err != nil {
					return err
				}
				for _, name := range libFiles {
					recordOutFile(filepath.Join(libDir, name))
				}
			}
		}
	}

	if err := os.MkdirAll(filepath.Dir(refPath), 0o755); err != nil {
		return err
	}
	if err := os.WriteFile(refPath, []byte(md), 0o644); err != nil {
		return err
	}

	if err := reconcileOutputManifest(distBase, manifest.Name, currentFiles); err != nil {
		return err
	}

	fmt.Printf("Rendered reference: %s\n", refPath)
	fmt.Printf("Contracts written under: %s\n", distBase)
	printSummary(manifest, bundles)
	return nil
}

// reconcileOutputManifest removes stale compy-api-owned files recorded from an
// earlier build of the same package into distBase, prunes now-empty parent
// directories under distBase (never deleting non-empty directories or unrelated
// user files), and records the new ownership manifest.
func reconcileOutputManifest(distBase, pkgName string, currentFiles map[string]bool) error {
	manifestPath := filepath.Join(distBase, outputManifestName)
	absBase, err := filepath.Abs(distBase)
	if err != nil {
		return err
	}

	if prevBytes, err := os.ReadFile(manifestPath); err == nil {
		var prev outputManifest
		if json.Unmarshal(prevBytes, &prev) == nil && prev.Format == outputManifestFormat && prev.Package == pkgName {
			for _, rel := range prev.Files {
				if currentFiles[rel] {
					continue
				}
				target, ok := safeJoinUnder(absBase, rel)
				if !ok {
					continue
				}
				if !isOwnedOutputFile(target, rel, pkgName) {
					continue
				}
				if err := os.Remove(target); err != nil && !os.IsNotExist(err) {
					return err
				}
				pruneEmptyParents(filepath.Dir(target), absBase)
			}
		}
	}

	files := make([]string, 0, len(currentFiles))
	for rel := range currentFiles {
		files = append(files, rel)
	}
	sort.Strings(files)
	next := outputManifest{
		Format:  outputManifestFormat,
		Package: pkgName,
		Files:   files,
	}
	data, err := json.MarshalIndent(next, "", "  ")
	if err != nil {
		return err
	}
	if err := os.MkdirAll(distBase, 0o755); err != nil {
		return err
	}
	return os.WriteFile(manifestPath, append(data, '\n'), 0o644)
}

func safeJoinUnder(absBase, relSlash string) (string, bool) {
	if relSlash == "" || strings.HasPrefix(relSlash, "/") {
		return "", false
	}
	clean := filepath.Clean(filepath.FromSlash(relSlash))
	if clean == "." || clean == ".." || strings.HasPrefix(clean, ".."+string(filepath.Separator)) || filepath.IsAbs(clean) {
		return "", false
	}
	full := filepath.Join(absBase, clean)
	relCheck, err := filepath.Rel(absBase, full)
	if err != nil || relCheck == "." || relCheck == ".." || strings.HasPrefix(relCheck, ".."+string(filepath.Separator)) {
		return "", false
	}
	return full, true
}

func isOwnedOutputFile(absPath, relSlash, pkgName string) bool {
	info, err := os.Lstat(absPath)
	if err != nil || !info.Mode().IsRegular() {
		return false
	}
	base := filepath.Base(absPath)
	switch {
	case strings.HasSuffix(base, ".d.lua"):
		return render.IsGeneratedLibraryStub(absPath)
	case base == "contract.json":
		raw, err := os.ReadFile(absPath)
		if err != nil {
			return false
		}
		var doc struct {
			Format  string `json:"format"`
			Package struct {
				Name string `json:"name"`
			} `json:"package"`
		}
		return json.Unmarshal(raw, &doc) == nil && doc.Format == contract.ContractFormat && doc.Package.Name == pkgName
	case base == ".luarc.json":
		if !strings.HasSuffix(filepath.ToSlash(filepath.Dir(relSlash)), "/library") && filepath.ToSlash(filepath.Dir(relSlash)) != "library" {
			return false
		}
		raw, err := os.ReadFile(absPath)
		if err != nil {
			return false
		}
		var obj map[string]any
		if json.Unmarshal(raw, &obj) != nil {
			return false
		}
		_, hasVer := obj["runtime.version"]
		_, hasLib := obj["workspace.library"]
		return hasVer && hasLib
	default:
		return false
	}
}

func pruneEmptyParents(dir, stopAt string) {
	cur := filepath.Clean(dir)
	stop := filepath.Clean(stopAt)
	for cur != stop && strings.HasPrefix(cur, stop+string(filepath.Separator)) {
		if err := os.Remove(cur); err != nil {
			return
		}
		cur = filepath.Dir(cur)
	}
}

func printSummary(m *luapkg.Manifest, bundles []*contract.SurfaceBundle) {
	fmt.Printf("Package: %s (%s)\n", m.Name, m.Format)
	for _, b := range bundles {
		c := b.Full
		fmt.Printf("  Surface %s: %d runtime entries, %d named types, %d profiles (%s)\n",
			b.SurfaceID, len(c.Entries), len(c.Types), len(b.AllProfileIDs), strings.Join(b.AllProfileIDs, ", "))
		fmt.Printf("    Verification: mode=%s status=%s runtimeConformance=%s registries(fixtures=%s, scenarios=%s) gaps=%d\n",
			c.Verification.Mode, c.Verification.Status, c.Verification.RuntimeConformance,
			c.Verification.Registries.Fixtures, c.Verification.Registries.Scenarios, len(c.Verification.Gaps))
	}
}
