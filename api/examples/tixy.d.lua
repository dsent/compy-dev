---@meta

-- api: {"checks": ["example.tixy.hypot"]}
---Return the length of the diagonal of a rectangle with sides `a` and `b`,
---calculated as `math.sqrt(a ^ 2 + b ^ 2)`. In a tixy expression,
---`hypot(x - 7.5, y - 7.5)` gives the distance from the dot at `(x, y)` to
---`(7.5, 7.5)`.
---
---```lua
---local d = hypot(x - 7.5, y - 7.5)
---```
---@param a number First leg length.
---@param b number Second leg length.
---@return number length Euclidean distance `sqrt(a^2 + b^2)`.
function hypot(a, b) end
