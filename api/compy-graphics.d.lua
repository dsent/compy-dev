---@meta

---Single SVG-style path command element accepted by `compy.graphics.shape2d`:
--- - `{"M", x, y}`: move to `(x, y)` and record subpath start.
--- - `{"L", x, y}`: straight line to `(x, y)`.
--- - `{"C", cx1, cy1, cx2, cy2, x, y}`: cubic Bezier curve to `(x, y)`.
--- - `{"Z"}`: close subpath back to the last `"M"` point.
---@alias Shape2DCommand { [1]: "M", [2]: number, [3]: number } | { [1]: "L", [2]: number, [3]: number } | { [1]: "C", [2]: number, [3]: number, [4]: number, [5]: number, [6]: number, [7]: number } | { [1]: "Z" }

---Sequence of `Shape2DCommand` tables describing a 2D vector path.
---@alias Shape2DPath Shape2DCommand[]

---Classified simple sub-polygon returned by
---`compy.graphics.shape2d.boDecomposeClassified`.
---@class Shape2DSubPolygon
---@field pts number[] Flat vertex coordinate array `{ x1, y1, x2, y2, ... }`.
---@field convex boolean `true` when `pts` is convex according to `boIsConvex`.

-- api: {"kind": "namespace", "members": "closed"}
---Compy drawing helpers beyond LÖVE's `love.graphics`.
compy.graphics = {}

-- api: {"kind": "namespace", "members": "closed"}
---2D Bezier path flattening, polygon filling, stroking, and Bentley-Ottmann
---self-intersection helpers.
---Fill and stroke functions cache flattened geometry by path table identity
---and mark the program's picture as drawn.
compy.graphics.shape2d = {}

-- api: {"checks": ["graphics.shape2d.convex-fill"]}
---Flatten `path` and fill it as a single convex polygon using
---`love.graphics.polygon("fill", pts)`.
---Does nothing if the flattened path has fewer than 3 vertices (6 numbers).
---Marks the program's picture as drawn.
---
---```lua
---local tri = { { "M", 100, 50 }, { "L", 160, 150 }, { "L", 40, 150 }, { "Z" } }
---compy.graphics.shape2d.convexFill(tri)
---```
---@param path Shape2DPath Path table of `"M"`, `"L"`, `"C"`, and `"Z"` commands.
function compy.graphics.shape2d.convexFill(path) end

-- api: {"checks": ["graphics.shape2d.concave-fill"]}
---Flatten `path`, triangulate it with `love.math.triangulate` (cached by path
---table), and fill each triangle. Falls back to `love.graphics.polygon("fill", pts)`
---if triangulation fails.
---Does nothing if the flattened path has fewer than 3 vertices. Marks the
---program's picture as drawn.
---
---```lua
---compy.graphics.shape2d.concaveFill(starPath)
---```
---@param path Shape2DPath Path table of `"M"`, `"L"`, `"C"`, and `"Z"` commands.
function compy.graphics.shape2d.concaveFill(path) end

-- api: {"checks": ["graphics.shape2d.selfx-fill"]}
---Flatten `path`, decompose any self-crossing edges into simple sub-polygons
---using `boDecomposeClassified` (cached by path table), and fill each piece.
---Does nothing if the flattened path has fewer than 3 vertices. Marks the
---program's picture as drawn.
---
---```lua
---local bowtie = {
---  { "M", 50, 50 }, { "L", 150, 150 },
---  { "L", 150, 50 }, { "L", 50, 150 }, { "Z" },
---}
---compy.graphics.shape2d.selfxFill(bowtie)
---```
---@param path Shape2DPath Path table of `"M"`, `"L"`, `"C"`, and `"Z"` commands.
function compy.graphics.shape2d.selfxFill(path) end

-- api: {"checks": ["graphics.shape2d.bezier-stroke"]}
---Flatten `path` and stroke its polyline with `love.graphics.line(pts)`.
---Does nothing if the flattened path has fewer than 2 points (4 numbers).
---Marks the program's picture as drawn.
---
---```lua
---local curve = { { "M", 20, 100 }, { "C", 80, 10, 160, 190, 220, 100 } }
---compy.graphics.shape2d.bezierStroke(curve)
---```
---@param path Shape2DPath Path table of `"M"`, `"L"`, `"C"`, and `"Z"` commands.
function compy.graphics.shape2d.bezierStroke(path) end

-- api: {"checks": ["graphics.shape2d.flatten-path"]}
---Convert `path` (`"M"`, `"L"`, `"C"`, `"Z"` commands) into a freshly copied
---flat coordinate array `{ x1, y1, x2, y2, ... }` via de Casteljau
---subdivision of cubic Bezier curves.
---
---```lua
---local pts, n = compy.graphics.shape2d.flattenPath(curve)
---```
---@param path Shape2DPath Path table of `"M"`, `"L"`, `"C"`, and `"Z"` commands.
---@return number[] coords Flat array of alternating `x, y` coordinates.
---@return integer length Number of coordinates in `coords` (`#coords`).
function compy.graphics.shape2d.flattenPath(path) end

-- api: {"checks": ["graphics.shape2d.bo-is-convex"]}
---Test whether a flat polygon coordinate array `pts` is convex by checking
---cross-product sign consistency across consecutive vertices.
---Unlike `love.math.isConvex`, returns `true` for fewer than 3 vertices and
---evaluates collinear/reflex vertices strictly by turn sign.
---
---```lua
---local ok = compy.graphics.shape2d.boIsConvex({ 0, 0, 10, 0, 10, 10, 0, 10 })
---```
---@param pts number[] Flat coordinate array `{ x1, y1, x2, y2, ... }`.
---@return boolean convex `true` if all non-zero turns share the same sign (or fewer than 3 vertices).
function compy.graphics.shape2d.boIsConvex(pts) end

-- api: {"checks": ["graphics.shape2d.bo-count-selfx"]}
---Count self-intersection points in the closed polygon given by flat array
---`pts` of length `n` using a Bentley-Ottmann sweep.
---Returns `0` when `n < 8` (fewer than 4 vertices).
---
---```lua
---local pts = { 0, 0, 10, 10, 10, 0, 0, 10 }
---local crossings = compy.graphics.shape2d.boCountSelfx(pts, #pts)
---```
---@param pts number[] Flat coordinate array `{ x1, y1, ... }`.
---@param n integer Number of coordinates in `pts` (must be even).
---@return integer count Number of self-intersection points detected.
function compy.graphics.shape2d.boCountSelfx(pts, n) end

-- api: {"checks": ["graphics.shape2d.bo-decompose-classified"]}
---Decompose a potentially self-crossing polygon (`pts`, length `n`) into
---simple interior faces and classify each face's convexity.
---If the polygon has no self-intersections, returns a single-element list
---containing `{ pts = pts, convex = boIsConvex(pts) }`.
---
---```lua
---local pieces = compy.graphics.shape2d.boDecomposeClassified(pts, #pts)
---for _, piece in ipairs(pieces) do
---  print(#piece.pts / 2, piece.convex)
---end
---```
---@param pts number[] Flat coordinate array `{ x1, y1, ... }`.
---@param n integer Number of coordinates in `pts` (must be even).
---@return Shape2DSubPolygon[] polygons Decomposed sub-polygons with `pts` and `convex` fields.
function compy.graphics.shape2d.boDecomposeClassified(pts, n) end
