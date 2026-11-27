---@meta

---LÖVE-compatible RGBA color tuple `{ r, g, b, a }` with channels in `0..1`.
---@alias ColorRGBA { [1]: number, [2]: number, [3]: number, [4]: number }

---Indexed 64-color palette table (`compy.color` / `pal`).
---Indexing `compy.color[n]` with an integer `0 <= n <= 63` returns its
---`ColorRGBA` tuple (lazily cached via `__index`); invalid indices return
---`nil`. Add `compy.color.bright` (`8`) to any base color number for its vivid
---variant.
---@class CompyColorNamespace
---@field [integer] ColorRGBA?

-- api: {"kind": "namespace", "members": "indexed", "checks": ["color.palette-lookup", "color.bright-offset"]}
---Compy's 64-color palette (`0..63`), color name numbers, and color helpers.
---Organized into four 16-color groups, each holding 8 plain colors followed by
---their 8 bright variants (`index + pal.bright`, where `pal.bright == 8`):
--- - `0..15`: classic 16 (`black`..`white`, plus bright)
--- - `16..31`: everyday extras (`orange`..`gray`, plus bright)
--- - `32..47`: color wheel (`coral`..`crimson`, plus bright)
--- - `48..63`: soft and pale tones (`khaki`..`slategray`, plus bright)
---
---Every plain color is 0.75x its bright RGB variant except bright black (`8`,
---`#404040`). Index `pal[n]` to get a LÖVE-compatible `ColorRGBA` table for
---`gfx.setColor`, or `nil` for invalid indices.
---
---```lua
---gfx.setColor(pal[pal.green + pal.bright])
---gfx.circle("fill", 200, 150, 40)
---```
---@type CompyColorNamespace
compy.color = {}

-- api: {"kind": "constant"}
---Palette index for black (`#000000`; bright variant `8` is `#404040`).
compy.color.black = 0

-- api: {"kind": "constant"}
---Palette index for blue (`#0000BF`; bright `#0000FF`).
compy.color.blue = 1

-- api: {"kind": "constant"}
---Palette index for red (`#BF0000`; bright `#FF0000`).
compy.color.red = 2

-- api: {"kind": "constant"}
---Palette index for magenta (`#BF00BF`; bright `#FF00FF`).
compy.color.magenta = 3

-- api: {"kind": "constant"}
---Palette index for green (`#00BF00`; bright `#00FF00`).
compy.color.green = 4

-- api: {"kind": "constant"}
---Palette index for cyan (`#00BFBF`; bright `#00FFFF`).
compy.color.cyan = 5

-- api: {"kind": "constant"}
---Palette index for yellow (`#BFBF00`; bright `#FFFF00`).
compy.color.yellow = 6

-- api: {"kind": "constant"}
---Palette index for white (`#BFBFBF`; bright `#FFFFFF`).
compy.color.white = 7

-- api: {"kind": "constant"}
---Offset (`8`) added to any base color index to select its bright variant.
compy.color.bright = 8

-- api: {"kind": "constant"}
---Palette index for orange (`16`; bright `24` is `#FFA500`).
compy.color.orange = 16

-- api: {"kind": "constant"}
---Palette index for brown (`17`; bright `25` is `#964B00`).
compy.color.brown = 17

-- api: {"kind": "constant"}
---Palette index for tan (`18`; bright `26` is `#FFCC99`).
compy.color.tan = 18

-- api: {"kind": "constant"}
---Palette index for yellowgreen (`19`; bright `27` is `#9ACD32`).
compy.color.yellowgreen = 19

-- api: {"kind": "constant"}
---Palette index for skyblue (`20`; bright `28` is `#00BFFF`).
compy.color.skyblue = 20

-- api: {"kind": "constant"}
---Palette index for purple (`21`; bright `29` is `#8A2BE2`).
compy.color.purple = 21

-- api: {"kind": "constant"}
---Palette index for pink (`22`; bright `30` is `#FF69B4`).
compy.color.pink = 22

-- api: {"kind": "constant"}
---Palette index for gray (`23`; bright `31` is `#999999`).
compy.color.gray = 23

-- api: {"kind": "constant"}
---Palette index for coral (`32`; bright `40` is `#FF7F50`).
compy.color.coral = 32

-- api: {"kind": "constant"}
---Palette index for gold (`33`; bright `41` is `#FFD700`).
compy.color.gold = 33

-- api: {"kind": "constant"}
---Palette index for limegreen (`34`; bright `42` is `#32CD32`).
compy.color.limegreen = 34

-- api: {"kind": "constant"}
---Palette index for springgreen (`35`; bright `43` is `#00FF80`).
compy.color.springgreen = 35

-- api: {"kind": "constant"}
---Palette index for turquoise (`36`; bright `44` is `#40E0D0`).
compy.color.turquoise = 36

-- api: {"kind": "constant"}
---Palette index for azure (`37`; bright `45` is `#0080FF`).
compy.color.azure = 37

-- api: {"kind": "constant"}
---Palette index for slateblue (`38`; bright `46` is `#6A5ACD`).
compy.color.slateblue = 38

-- api: {"kind": "constant"}
---Palette index for crimson (`39`; bright `47` is `#DC143C`).
compy.color.crimson = 39

-- api: {"kind": "constant"}
---Palette index for khaki (`48`; bright `56` is `#F0E68C`).
compy.color.khaki = 48

-- api: {"kind": "constant"}
---Palette index for salmon (`49`; bright `57` is `#FF8080`).
compy.color.salmon = 49

-- api: {"kind": "constant"}
---Palette index for mint (`50`; bright `58` is `#99FFCC`).
compy.color.mint = 50

-- api: {"kind": "constant"}
---Palette index for powderblue (`51`; bright `59` is `#99DDFF`).
compy.color.powderblue = 51

-- api: {"kind": "constant"}
---Palette index for lavender (`52`; bright `60` is `#CC99FF`).
compy.color.lavender = 52

-- api: {"kind": "constant"}
---Palette index for orchid (`53`; bright `61` is `#DA70D6`).
compy.color.orchid = 53

-- api: {"kind": "constant"}
---Palette index for royalblue (`54`; bright `62` is `#4169E1`).
compy.color.royalblue = 54

-- api: {"kind": "constant"}
---Palette index for slategray (`55`; bright `63` is `#708090`).
compy.color.slategray = 55

-- api: {"checks": ["color.valid"]}
---Return whether `c` is a valid palette index (an integer `0 <= c < 64`).
---Returns `true` for valid integers `0..63`, `nil` when `c` is `nil`, and
---`false` for any other non-integer or out-of-range value.
---
---```lua
---if pal.valid(n) then gfx.setColor(pal[n]) end
---```
---@param c any Candidate palette index.
---@return boolean? valid `true` if `c` is an integer in `0..63`, `nil` for `nil`, `false` otherwise.
function compy.color.valid(c) end

-- api: {"checks": ["color.with-alpha"]}
---Return a new RGBA table `{ color[1], color[2], color[3], alpha }` without
---mutating `color`. Returns `nil` when `color` is not a table.
---
---```lua
---local faded = pal.withAlpha(pal[pal.white], 0.5)
---gfx.setColor(faded)
---```
---@param color ColorRGBA Source RGB or RGBA table.
---@param alpha number Alpha channel in `0..1`.
---@return ColorRGBA? result New RGBA tuple, or `nil` if `color` is not a table.
function compy.color.withAlpha(color, alpha) end

-- api: {"case": "channels", "checks": ["color.to-hex.channels"]}
---Format floating-point color channels in `0..1` as an uppercase `#RRGGBB` or
---`#RRGGBBAA` hex string.
---
---```lua
---print(pal.toHex(1, 0, 0))      -- "#FF0000"
---print(pal.toHex(1, 0, 0, 0.5)) -- "#FF00007F"
---```
---@param r number Red channel (`0..1`).
---@param g number Green channel (`0..1`).
---@param b number Blue channel (`0..1`).
-- api.param: {"default": null}
---@param a? number Optional alpha channel (`0..1`).
---@return string hex Uppercase hex string beginning with `"#"`.
function compy.color.toHex(r, g, b, a) end

-- api: {"case": "table", "checks": ["color.to-hex.table"]}
---Format a `ColorRGBA` (or 3-element RGB) table as an uppercase `#RRGGBB` or
---`#RRGGBBAA` hex string.
---
---```lua
---print(pal.toHex(pal[pal.red + pal.bright])) -- "#FF0000FF"
---```
---@param color ColorRGBA|number[] Color table `{ r, g, b [, a] }` with channels in `0..1`.
---@return string hex Uppercase hex string beginning with `"#"`.
function compy.color.toHex(color) end

-- api: {"checks": ["color.pal-alias"]}
---Shorthand alias for `compy.color`, sharing table identity.
---
---```lua
---gfx.setColor(pal[pal.cyan + pal.bright])
---```
pal = compy.color
