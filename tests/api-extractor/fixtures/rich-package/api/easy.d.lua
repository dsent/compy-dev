---@meta

---Easy beginner drawing library module.
local easy = {}

---Default stroke width in pixels.
easy.DEFAULT_WIDTH = 2

-- api: {"checks": ["easy.circle"]}
---Draw a filled circle at `(x, y)`.
---@param x number Center X coordinate.
---@param y number Center Y coordinate.
-- api.param: {"default": 10, "checks": ["easy.circle.default-radius"]}
---@param radius? number Circle radius in pixels.
function easy.circle(x, y, radius) end

return easy
