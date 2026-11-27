---@meta

-- api: {"checks": ["console.projects"]}
---Return an array of project names without printing.
---Use `ps()` to print the names one per line.
---
---```lua
---for _, name in ipairs(projects()) do
---  print(name)
---end
---```
---@return string[] names Project names.
function projects() end

-- api: {"checks": ["console.files"]}
---Return an array of file and folder names in the open project without printing.
---Use `fs()` to print the names one per line.
---
---```lua
---local names = files()
---printList(names)
---```
---@return string[] names File and folder names in the open project.
function files() end

-- api: {"checks": ["console.print-list"]}
---Print each element visited by `ipairs(items)`, in sequence order.
---Each visited element is passed to `print` once. An empty list prints nothing.
---Named fields and entries beyond the first missing index are not visited.
---Values print without indices, braces or recursive table expansion.
---
---```lua
---printList({ "alpha", "bravo", "charlie" })
---```
---@param items table Sequence to print.
function printList(items) end

-- api: {"checks": ["console.ps"]}
---Print the project names, one per line, using `printList(projects())`.
---Use `projects()` when your program needs the names as a table.
function ps() end

-- api: {"checks": ["console.fs"]}
---Print the open project's file and folder names using `printList(files())`.
---Use `files()` when your program needs the names as a table.
function fs() end
