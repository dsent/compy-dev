package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path"
	"path/filepath"
	"regexp"
	"strings"
)

const manualFormat = "compy-manual/v1"

var (
	chapterIDRe = regexp.MustCompile(`^[a-z0-9][a-z0-9-]*$`)
	commitRe    = regexp.MustCompile(`^[0-9a-f]{40}$`)
	sha256Re    = regexp.MustCompile(`^[0-9a-f]{64}$`)
)

type ManualManifest struct {
	Format             string              `json:"format"`
	Title              string              `json:"title"`
	Description        string              `json:"description,omitempty"`
	Status             string              `json:"status,omitempty"`
	Audience           string              `json:"audience,omitempty"`
	Output             string              `json:"output"`
	Notice             *ManualNotice       `json:"notice,omitempty"`
	Intro              []string            `json:"intro"`
	UpstreamReferences []UpstreamReference `json:"upstreamReferences,omitempty"`
	Chapters           []ChapterSpec       `json:"chapters"`
}

type ManualNotice struct {
	Heading string `json:"heading"`
	Body    string `json:"body"`
}

type UpstreamReference struct {
	Title string `json:"title"`
	URL   string `json:"url"`
	Notes string `json:"notes"`
}

type ChapterSpec struct {
	ID            string `json:"id"`
	Title         string `json:"title"`
	Summary       string `json:"summary,omitempty"`
	Repository    string `json:"repository"`
	Branch        string `json:"branch"`
	Commit        string `json:"commit"`
	ReferencePath string `json:"referencePath"`
	SHA256        string `json:"sha256"`
	Status        string `json:"status,omitempty"`
}

func (c ChapterSpec) EffectiveStatus() string {
	if c.Status == "" {
		return "pinned"
	}
	return c.Status
}

type LoadedChapter struct {
	Spec        ChapterSpec
	Content     string
	ActualSHA   string
	ActualHead  string
	LocalDirty  bool
	IsDraftMode bool
}

type sourceFlags map[string]string

func (s *sourceFlags) String() string {
	var parts []string
	for k, v := range *s {
		parts = append(parts, k+"="+v)
	}
	return strings.Join(parts, ",")
}

func (s *sourceFlags) Set(val string) error {
	if *s == nil {
		*s = make(map[string]string)
	}
	eq := strings.IndexByte(val, '=')
	if eq <= 0 || eq == len(val)-1 {
		return fmt.Errorf("invalid --source %q: expected id=/absolute/path", val)
	}
	id := strings.TrimSpace(val[:eq])
	root := strings.TrimSpace(val[eq+1:])
	if !chapterIDRe.MatchString(id) {
		return fmt.Errorf("invalid --source chapter id %q", id)
	}
	if !filepath.IsAbs(root) {
		return fmt.Errorf("--source %s path %q must be an absolute path", id, root)
	}
	if _, exists := (*s)[id]; exists {
		return fmt.Errorf("duplicate --source for chapter %q", id)
	}
	(*s)[id] = filepath.Clean(root)
	return nil
}

func main() {
	if err := runCLI(os.Args[1:], os.Stdout, os.Stderr); err != nil {
		fmt.Fprintf(os.Stderr, "compy-manual: %v\n", err)
		os.Exit(1)
	}
}

func runCLI(args []string, stdout, stderr io.Writer) error {
	if len(args) == 0 || args[0] == "-h" || args[0] == "--help" || args[0] == "help" {
		printUsage(stdout)
		return nil
	}
	sub := args[0]
	if sub != "build" && sub != "validate" {
		return fmt.Errorf("unknown subcommand %q (expected build or validate)", sub)
	}

	fs := flag.NewFlagSet(sub, flag.ContinueOnError)
	fs.SetOutput(stderr)

	var (
		manifestPath     string
		outOverride      string
		allowLocalDrafts bool
		checkDrift       bool
		sources          sourceFlags
	)
	fs.StringVar(&manifestPath, "manifest", "", "Path to manual.json manifest (required)")
	fs.Var(&sources, "source", "Local source root mapping id=/absolute/path (repeatable, required per chapter)")
	fs.BoolVar(&allowLocalDrafts, "allow-local-drafts", false, "Allow chapters marked draft-local or with uncommitted reference edits (still checks HEAD and SHA-256)")
	if sub == "build" {
		fs.StringVar(&outOverride, "out", "", "Optional output path override")
		fs.BoolVar(&checkDrift, "check-drift", false, "Verify existing output matches assembled Markdown without writing")
	}

	if err := fs.Parse(args[1:]); err != nil {
		return err
	}
	if fs.NArg() > 0 {
		return fmt.Errorf("unexpected positional arguments: %s", strings.Join(fs.Args(), " "))
	}
	if manifestPath == "" {
		return errors.New("--manifest is required")
	}

	manifest, baseDir, err := LoadManifest(manifestPath)
	if err != nil {
		return err
	}
	chapters, err := LoadChapters(manifest, sources, allowLocalDrafts, defaultGitInspector)
	if err != nil {
		return err
	}
	assembled, stats, err := AssembleManual(manifest, chapters)
	if err != nil {
		return err
	}

	outPath := filepath.Join(baseDir, filepath.FromSlash(manifest.Output))
	if outOverride != "" {
		outPath = outOverride
	}

	if sub == "validate" {
		fmt.Fprintf(stdout, "Validated %s (%d chapters, %d anchors, %d internal links)\n",
			manifestPath, len(chapters), stats.Anchors, stats.InternalLinks)
		return nil
	}

	if checkDrift {
		existing, err := os.ReadFile(outPath)
		if err != nil {
			return fmt.Errorf("drift check failed reading %s: %w", outPath, err)
		}
		if !bytes.Equal(existing, []byte(assembled)) {
			return fmt.Errorf("drift detected: %s does not match assembled manual", outPath)
		}
		fmt.Fprintf(stdout, "No drift: %s (%d chapters, %d anchors, %d internal links)\n",
			outPath, len(chapters), stats.Anchors, stats.InternalLinks)
		return nil
	}

	if err := os.MkdirAll(filepath.Dir(outPath), 0o755); err != nil {
		return fmt.Errorf("create output directory for %s: %w", outPath, err)
	}
	if err := os.WriteFile(outPath, []byte(assembled), 0o644); err != nil {
		return fmt.Errorf("write %s: %w", outPath, err)
	}
	fmt.Fprintf(stdout, "Wrote %s (%d chapters, %d anchors, %d internal links)\n",
		outPath, len(chapters), stats.Anchors, stats.InternalLinks)
	return nil
}

func printUsage(w io.Writer) {
	fmt.Fprintln(w, "Usage:")
	fmt.Fprintln(w, "  compy-manual build --manifest <manual.json> --source <id>=<abs-root> [...] [--out <file>] [--allow-local-drafts] [--check-drift]")
	fmt.Fprintln(w, "  compy-manual validate --manifest <manual.json> --source <id>=<abs-root> [...] [--allow-local-drafts]")
}

func LoadManifest(manifestPath string) (*ManualManifest, string, error) {
	absPath, err := filepath.Abs(manifestPath)
	if err != nil {
		return nil, "", err
	}
	raw, err := os.ReadFile(absPath)
	if err != nil {
		return nil, "", fmt.Errorf("read manifest %s: %w", manifestPath, err)
	}

	var m ManualManifest
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&m); err != nil {
		return nil, "", fmt.Errorf("parse manifest %s: %w", manifestPath, err)
	}
	if err := dec.Decode(&struct{}{}); err != io.EOF {
		return nil, "", fmt.Errorf("parse manifest %s: unexpected trailing content", manifestPath)
	}

	if err := ValidateManifest(&m); err != nil {
		return nil, "", fmt.Errorf("invalid manifest %s: %w", manifestPath, err)
	}

	manifestDir := filepath.Dir(absPath)
	baseDir := manifestDir
	if filepath.Base(manifestDir) == "api" {
		baseDir = filepath.Dir(manifestDir)
	}
	return &m, baseDir, nil
}

func ValidateManifest(m *ManualManifest) error {
	if m.Format != manualFormat {
		return fmt.Errorf("format must be %q, got %q", manualFormat, m.Format)
	}
	if strings.TrimSpace(m.Title) == "" {
		return errors.New("title is required")
	}
	if m.Status != "" && m.Status != "draft" && m.Status != "active" {
		return fmt.Errorf("status must be 'draft' or 'active', got %q", m.Status)
	}
	if err := validateRelPOSIXPath("output", m.Output); err != nil {
		return err
	}
	if m.Notice != nil {
		if strings.TrimSpace(m.Notice.Heading) == "" || strings.TrimSpace(m.Notice.Body) == "" {
			return errors.New("notice.heading and notice.body must be non-empty")
		}
	}
	if len(m.Intro) == 0 {
		return errors.New("intro must contain at least one paragraph")
	}
	for i, p := range m.Intro {
		if strings.TrimSpace(p) == "" {
			return fmt.Errorf("intro[%d] must be non-empty", i)
		}
	}
	for i, u := range m.UpstreamReferences {
		if strings.TrimSpace(u.Title) == "" || strings.TrimSpace(u.Notes) == "" {
			return fmt.Errorf("upstreamReferences[%d] requires title and notes", i)
		}
		if !isHTTPURL(u.URL) {
			return fmt.Errorf("upstreamReferences[%d].url %q must start with http:// or https://", i, u.URL)
		}
	}
	if len(m.Chapters) == 0 {
		return errors.New("chapters must contain at least one chapter")
	}
	seenIDs := make(map[string]bool, len(m.Chapters))
	for i, ch := range m.Chapters {
		ctx := fmt.Sprintf("chapters[%d]", i)
		if !chapterIDRe.MatchString(ch.ID) {
			return fmt.Errorf("%s.id %q must match ^[a-z0-9][a-z0-9-]*$", ctx, ch.ID)
		}
		if seenIDs[ch.ID] {
			return fmt.Errorf("duplicate chapter id %q", ch.ID)
		}
		seenIDs[ch.ID] = true
		if strings.TrimSpace(ch.Title) == "" {
			return fmt.Errorf("%s (%s): title is required", ctx, ch.ID)
		}
		if !isHTTPURL(ch.Repository) {
			return fmt.Errorf("%s (%s): repository %q must be an http(s) URL", ctx, ch.ID, ch.Repository)
		}
		if strings.TrimSpace(ch.Branch) == "" {
			return fmt.Errorf("%s (%s): branch is required", ctx, ch.ID)
		}
		if !commitRe.MatchString(ch.Commit) {
			return fmt.Errorf("%s (%s): commit %q must be 40 lowercase hex characters", ctx, ch.ID, ch.Commit)
		}
		if err := validateRelPOSIXPath(ctx+".referencePath", ch.ReferencePath); err != nil {
			return err
		}
		if !sha256Re.MatchString(ch.SHA256) {
			return fmt.Errorf("%s (%s): sha256 %q must be 64 lowercase hex characters", ctx, ch.ID, ch.SHA256)
		}
		if ch.Status != "" && ch.Status != "pinned" && ch.Status != "draft-local" {
			return fmt.Errorf("%s (%s): status must be 'pinned' or 'draft-local', got %q", ctx, ch.ID, ch.Status)
		}
	}
	return nil
}

func validateRelPOSIXPath(field, p string) error {
	if p == "" || strings.HasPrefix(p, "/") || strings.Contains(p, "\\") {
		return fmt.Errorf("%s %q must be a relative POSIX path", field, p)
	}
	clean := path.Clean(p)
	if clean == "." || clean == ".." || strings.HasPrefix(clean, "../") {
		return fmt.Errorf("%s %q escapes base directory", field, p)
	}
	return nil
}

func isHTTPURL(u string) bool {
	return strings.HasPrefix(u, "https://") || strings.HasPrefix(u, "http://")
}

type gitFileInfo struct {
	Head           string
	InCommit       bool
	Mode           string
	ObjectType     string
	CommittedBytes []byte
}

func (g gitFileInfo) IsCommittedRegularBlob() bool {
	return g.InCommit && g.ObjectType == "blob" && (g.Mode == "100644" || g.Mode == "100755")
}

type gitInspector func(repoRoot, refPath string) (gitFileInfo, error)

func defaultGitInspector(repoRoot, refPath string) (gitFileInfo, error) {
	headCmd := exec.Command("git", "-C", repoRoot, "rev-parse", "HEAD")
	headOut, err := headCmd.Output()
	if err != nil {
		return gitFileInfo{}, fmt.Errorf("git rev-parse HEAD in %s: %w", repoRoot, err)
	}
	info := gitFileInfo{
		Head: strings.TrimSpace(string(headOut)),
	}

	cleanRef := path.Clean(refPath)
	lsCmd := exec.Command("git", "-C", repoRoot, "ls-tree", "-z", info.Head, "--", cleanRef)
	lsOut, err := lsCmd.Output()
	if err != nil {
		return gitFileInfo{}, fmt.Errorf("git ls-tree %s -- %s in %s: %w", info.Head, cleanRef, repoRoot, err)
	}

	mode, objType, oid, found, err := parseLsTreeEntry(lsOut, cleanRef)
	if err != nil {
		return gitFileInfo{}, fmt.Errorf("parse git ls-tree output for %s in %s: %w", cleanRef, repoRoot, err)
	}
	if !found {
		return info, nil
	}
	info.InCommit = true
	info.Mode = mode
	info.ObjectType = objType

	if info.IsCommittedRegularBlob() {
		catCmd := exec.Command("git", "-C", repoRoot, "cat-file", "blob", oid)
		blobBytes, err := catCmd.Output()
		if err != nil {
			return gitFileInfo{}, fmt.Errorf("git cat-file blob %s in %s: %w", oid, repoRoot, err)
		}
		info.CommittedBytes = blobBytes
	}
	return info, nil
}

// parseLsTreeEntry parses `git ls-tree -z` output (`<mode> <type> <oid>\t<path>\0`)
// and returns the entry matching wantPath exactly.
func parseLsTreeEntry(out []byte, wantPath string) (mode, objType, oid string, found bool, err error) {
	if len(out) == 0 {
		return "", "", "", false, nil
	}
	records := bytes.Split(out, []byte{0})
	for _, rec := range records {
		if len(rec) == 0 {
			continue
		}
		tab := bytes.IndexByte(rec, '\t')
		if tab < 0 {
			return "", "", "", false, fmt.Errorf("malformed ls-tree record %q", string(rec))
		}
		entryPath := string(rec[tab+1:])
		if entryPath != wantPath {
			continue
		}
		fields := strings.Fields(string(rec[:tab]))
		if len(fields) != 3 {
			return "", "", "", false, fmt.Errorf("malformed ls-tree metadata %q", string(rec[:tab]))
		}
		return fields[0], fields[1], fields[2], true, nil
	}
	return "", "", "", false, nil
}

func LoadChapters(m *ManualManifest, sources map[string]string, allowLocalDrafts bool, inspect gitInspector) ([]LoadedChapter, error) {
	known := make(map[string]bool, len(m.Chapters))
	for _, ch := range m.Chapters {
		known[ch.ID] = true
	}
	for id := range sources {
		if !known[id] {
			return nil, fmt.Errorf("--source provided for unknown chapter %q", id)
		}
	}

	out := make([]LoadedChapter, 0, len(m.Chapters))
	for _, ch := range m.Chapters {
		root, ok := sources[ch.ID]
		if !ok {
			return nil, fmt.Errorf("missing --source %s=/absolute/path", ch.ID)
		}
		if ch.EffectiveStatus() == "draft-local" && !allowLocalDrafts {
			return nil, fmt.Errorf("chapter %q has status 'draft-local'; pin its commit or pass --allow-local-drafts", ch.ID)
		}

		gitInfo, err := inspect(root, ch.ReferencePath)
		if err != nil {
			return nil, fmt.Errorf("chapter %q git inspection failed: %w", ch.ID, err)
		}
		if gitInfo.Head != ch.Commit {
			return nil, fmt.Errorf("chapter %q revision mismatch: manifest expects %s, checkout HEAD is %s", ch.ID, ch.Commit, gitInfo.Head)
		}

		fullPath := filepath.Join(root, filepath.FromSlash(ch.ReferencePath))
		fi, err := os.Lstat(fullPath)
		if err != nil {
			return nil, fmt.Errorf("chapter %q stat %s: %w", ch.ID, fullPath, err)
		}
		workingRegular := fi.Mode().IsRegular()

		raw, err := os.ReadFile(fullPath)
		if err != nil {
			return nil, fmt.Errorf("chapter %q read %s: %w", ch.ID, fullPath, err)
		}
		sum := sha256.Sum256(raw)
		actualSHA := hex.EncodeToString(sum[:])
		if actualSHA != ch.SHA256 {
			return nil, fmt.Errorf("chapter %q SHA-256 mismatch for %s: manifest expects %s, actual is %s",
				ch.ID, ch.ReferencePath, ch.SHA256, actualSHA)
		}

		committedMatch := gitInfo.IsCommittedRegularBlob() && workingRegular && bytes.Equal(gitInfo.CommittedBytes, raw)
		if !committedMatch && !allowLocalDrafts {
			switch {
			case !gitInfo.InCommit:
				return nil, fmt.Errorf("chapter %q reference %q is not committed at %s (untracked or ignored); commit and pin it or pass --allow-local-drafts",
					ch.ID, ch.ReferencePath, ch.Commit)
			case !gitInfo.IsCommittedRegularBlob():
				return nil, fmt.Errorf("chapter %q reference %q at %s has git mode %s (%s), expected a regular blob (100644 or 100755); commit a regular file or pass --allow-local-drafts",
					ch.ID, ch.ReferencePath, ch.Commit, gitInfo.Mode, gitInfo.ObjectType)
			case !workingRegular:
				return nil, fmt.Errorf("chapter %q reference %q in working tree is not a regular file; use a regular committed file or pass --allow-local-drafts",
					ch.ID, ch.ReferencePath)
			default:
				return nil, fmt.Errorf("chapter %q reference %q working-tree bytes differ from committed blob at %s; commit and pin it or pass --allow-local-drafts",
					ch.ID, ch.ReferencePath, ch.Commit)
			}
		}

		localDirty := !committedMatch
		out = append(out, LoadedChapter{
			Spec:        ch,
			Content:     strings.ReplaceAll(string(raw), "\r\n", "\n"),
			ActualSHA:   actualSHA,
			ActualHead:  gitInfo.Head,
			LocalDirty:  localDirty,
			IsDraftMode: ch.EffectiveStatus() == "draft-local" || localDirty,
		})
	}
	return out, nil
}
