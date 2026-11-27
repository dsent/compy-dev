---@meta

-- api: {"checks": ["console.projects"]}
---Return an array of available project names in storage without printing.
---Each element is the folder name of a valid project (a directory containing
---`main.lua`). Use `ps()` to print the names one per line.
---
---```lua
---for _, name in ipairs(projects()) do
---  print(name)
---end
---```
---@return string[] names Project names in storage.
function projects() end

-- api: {"checks": ["console.files"]}
---Return an array of file and folder names in the open project without
---printing. Internal temporary save files (`.<name>.compy-tmp`) are omitted.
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
---Each visited element is passed to `print` once. An empty list prints
---nothing. Named fields and entries beyond the first missing index are not
---visited. Values print without indices, braces, or recursive table
---expansion.
---
---```lua
---printList({ "alpha", "bravo", "charlie" })
---```
---@param items table Sequence of values to print.
function printList(items) end

-- api: {"checks": ["console.ps"]}
---Print the available project names, one per line, using
---`printList(projects())`.
---Use `projects()` when your program needs the names as a table.
---
---```lua
---ps()
---```
function ps() end

-- api: {"checks": ["console.fs"]}
---Print the open project's file and folder names, one per line, using
---`printList(files())`.
---Use `files()` when your program needs the names as a table.
---
---```lua
---fs()
---```
function fs() end
