package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strings"

	"compy-ide/util/api/internal/compare"
	"compy-ide/util/api/internal/contract"
	"compy-ide/util/api/internal/luals"
	"compy-ide/util/api/internal/luapkg"
	"compy-ide/util/api/internal/render"
)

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
		err = runCompare(os.Args[2:])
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
  compy-api build    --package <api/package.lua> [--mode draft|strict] [--out <dist-dir>] [--reference <path>] [--check-drift] [--no-library] [--luals <bin>]
  compy-api validate --package <api/package.lua> [--mode strict|draft] [--luals <bin>]
  compy-api compare  --contract <contract.json> --observed <observed.json> [--out <results.json>]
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
	mode := fs.String("mode", "strict", "Validation mode: strict or draft")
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
	mode := fs.String("mode", "strict", "Validation mode: strict or draft")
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

	// Write per-profile contract.json and editor library.
	multiSurface := len(bundles) > 1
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
			if !*noLib {
				if err := render.WriteEditorLibrary(filepath.Join(profDir, "library"), c); err != nil {
					return err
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

	fmt.Printf("Rendered reference: %s\n", refPath)
	fmt.Printf("Contracts written under: %s\n", distBase)
	printSummary(manifest, bundles)
	return nil
}

func runCompare(args []string) error {
	fs := flag.NewFlagSet("compare", flag.ExitOnError)
	contractPath := fs.String("contract", "", "Path to generated contract.json")
	observedPath := fs.String("observed", "", "Path to runtime observed snapshot JSON")
	outPath := fs.String("out", "", "Optional output path for results.json")
	_ = fs.Parse(args)

	cPath := resolveCallerPath(*contractPath)
	oPath := resolveCallerPath(*observedPath)
	outFile := resolveCallerPath(*outPath)
	if cPath == "" || oPath == "" {
		return fmt.Errorf("compare requires --contract and --observed")
	}
	cBytes, err := os.ReadFile(cPath)
	if err != nil {
		return err
	}
	var c contract.Contract
	if err := json.Unmarshal(cBytes, &c); err != nil {
		return fmt.Errorf("decode contract %s: %w", cPath, err)
	}
	oBytes, err := os.ReadFile(oPath)
	if err != nil {
		return err
	}
	var obs compare.ObservedSnapshot
	if err := json.Unmarshal(oBytes, &obs); err != nil {
		return fmt.Errorf("decode observed %s: %w", oPath, err)
	}
	res, err := compare.Compare(&c, cBytes, obs)
	if err != nil {
		return err
	}
	encoded, err := json.MarshalIndent(res, "", "  ")
	if err != nil {
		return err
	}
	encoded = append(encoded, '\n')
	if outFile != "" {
		if err := os.MkdirAll(filepath.Dir(outFile), 0o755); err != nil {
			return err
		}
		if err := os.WriteFile(outFile, encoded, 0o644); err != nil {
			return err
		}
	} else {
		_, _ = os.Stdout.Write(encoded)
	}
	if res.Status != "passed" {
		return fmt.Errorf("runtime comparison status=%s (missing=%d extra=%d kind=%d const=%d alias=%d scenariosFailed=%d coverageGaps=%d)",
			res.Status, res.Summary.MissingMembers, res.Summary.ExtraMembers, res.Summary.KindMismatches,
			res.Summary.ConstantMismatches, res.Summary.AliasMismatches, res.Summary.ScenariosFailed, res.Summary.CoverageGaps)
	}
	return nil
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
