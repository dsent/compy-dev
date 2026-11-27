# `compy-manual`

Build the combined Compy API reference from the Markdown chapters in local
checkouts. The product's `api/manual.json` sets the chapter order and pins
each chapter to a Git commit and a SHA-256 digest. The assembler checks
those pins, gives each chapter's anchors unique names and updates links to
point to their destinations in the book.

To change a command's description, edit the owning package's LuaCATS
`.d.lua` file or `api/package.lua`, then regenerate that chapter. To change
the book's introduction, chapter order or pins, edit `manual.json`. The
assembler reads local files and checks the manual without running Compy.

## Build The Book

Run this command from `util/api`. Replace the paths with the absolute
paths to your local checkouts. `GOWORK=off` selects this Go module if a
surrounding workspace omits it.

```bash
GOWORK=off go run ./cmd/compy-manual build \
  --manifest /path/to/compy/compy-product/api/manual.json \
  --source compy-ide=/path/to/compy-ide \
  --source microbit-lua=/path/to/microbit-lua \
  --source easy=/path/to/compy.easy \
  --source classroom-pack-1=/path/to/compy.classroom-pack.1
```

## Check A Build

- Use `validate` in place of `build` to check the manifest, source commits,
  chapter digests, and internal links and anchors. It reports the result
  without writing the book.
- With `build`, add `--check-drift` to compare the assembled book with the
  existing output byte for byte. The command leaves the output in place and
  exits with an error if the files differ.
- Pass one `--source <id>=<absolute-root>` for each chapter in the manifest.
- By default, `build` writes to the manifest's `output` path. When the
  manifest lives in `api/`, the path starts one directory above `api/`. For
  other locations, it starts in the manifest directory. Use `--out <path>`
  to choose another destination.
- Add `--allow-local-drafts` when a chapter is marked `draft-local` or its
  reference has uncommitted changes. Both modes still check the checkout's
  `HEAD` and the reference's exact SHA-256 digest. The book labels those
  chapters `Local draft on <commit>`.

## HTML Preview With Pandoc

To preview the assembled book as a standalone HTML file, run the following
command.

```bash
pandoc --standalone --from gfm --to html5 \
  --metadata title="Compy API Reference" \
  /path/to/compy/compy-product/api.md \
  -o /tmp/compy-api-reference.html
```

## Tests

```bash
GOWORK=off go test -v ./cmd/compy-manual
```
