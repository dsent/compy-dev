-- Custom LuaLS 3.19.2 AST and LuaCATS exporter for Compy API definitions.
-- Runs inside `lua-language-server --doc` via Lua.docScriptPath.
-- Reads LuaLS's parsed AST, LuaCATS doc nodes, and parsed comments directly;
-- never reconstructs signatures from hover labels.

local files = require 'files'
local fs    = require 'bee.filesystem'
local furi  = require 'file-uri'
local json  = require 'json'

local function posOf(pos)
    if not pos then
        return 0, 0
    end
    local row, col = guide.rowColOf(pos)
    return row + 1, col + 1
end

local function makeSpan(node)
    local sl, sc = posOf(node and node.start)
    local el, ec = posOf(node and node.finish)
    return {
        line = sl,
        column = sc,
        endLine = el,
        endColumn = ec,
    }
end

local function cleanDocProse(comments)
    if not comments or #comments == 0 then
        return ''
    end
    local lines = {}
    for _, item in ipairs(comments) do
        local comm = item.originalComment or item.comment or item
        if comm and comm.type == 'comment.short' and type(comm.text) == 'string' then
            if comm.text:sub(1, 1) == '-' then
                local body = comm.text:sub(2)
                if body:sub(1, 1) == ' ' then
                    body = body:sub(2)
                end
                lines[#lines + 1] = body
            end
        elseif comm and comm.type == 'comment.long' and type(comm.text) == 'string' then
            local text = comm.text
            if text:sub(1, 1) == '-' then
                text = text:sub(2)
            end
            for line in (text .. '\n'):gmatch('(.-)\r?\n') do
                lines[#lines + 1] = line
            end
        end
    end
    while #lines > 0 and lines[1] == '' do
        table.remove(lines, 1)
    end
    while #lines > 0 and lines[#lines] == '' do
        table.remove(lines)
    end
    return table.concat(lines, '\n')
end

local function isApiMetadataCommentText(text)
    if type(text) ~= 'string' then
        return false
    end
    return text:match('^%s*api[%.:]') ~= nil or text:match('^%s*api$') ~= nil
end

local function buildContext(relPath, state)
    local ctx = {
        file = relPath,
        state = state,
        errors = {},
    }
    function ctx:fail(node, message)
        local span = makeSpan(node)
        self.errors[#self.errors + 1] = {
            file = self.file,
            line = span.line,
            column = span.column,
            message = message,
        }
    end
    return ctx
end

local serializeType

local function serializeTypeUnit(ctx, unit)
    if not unit then
        return { kind = 'unknown' }
    end
    local t = unit.type
    if t == 'doc.type' then
        return serializeType(ctx, unit, false)
    elseif t == 'doc.type.name' or t == 'doc.generic.name' or t == 'doc.extends.name' or t == 'doc.class.name' then
        return {
            kind = 'name',
            name = unit[1],
            generic = (t == 'doc.generic.name') or nil,
            comment = unit.comment,
        }
    elseif t == 'doc.type.string' then
        return {
            kind = 'literal',
            literalKind = 'string',
            value = unit[1],
            comment = unit.comment,
        }
    elseif t == 'doc.type.integer' then
        return {
            kind = 'literal',
            literalKind = 'integer',
            value = unit[1],
            comment = unit.comment,
        }
    elseif t == 'doc.type.boolean' then
        return {
            kind = 'literal',
            literalKind = 'boolean',
            value = unit[1],
            comment = unit.comment,
        }
    elseif t == 'doc.type.code' then
        return {
            kind = 'code',
            text = unit[1],
            comment = unit.comment,
        }
    elseif t == 'doc.type.array' then
        return {
            kind = 'array',
            element = serializeTypeUnit(ctx, unit.node),
            comment = unit.comment,
        }
    elseif t == 'doc.type.sign' then
        local args = {}
        if unit.signs then
            for i, s in ipairs(unit.signs) do
                args[i] = serializeType(ctx, s, false)
            end
        end
        return {
            kind = 'generic',
            base = serializeTypeUnit(ctx, unit.node),
            args = args,
            comment = unit.comment,
        }
    elseif t == 'doc.type.table' then
        local fields = {}
        if unit.fields then
            for i, f in ipairs(unit.fields) do
                local isOpt = (f.optional or (f.extends and f.extends.optional)) and true or false
                local fieldObj = {
                    optional = isOpt,
                    type = serializeType(ctx, f.extends, isOpt),
                }
                if f.name and f.name.type == 'doc.field.name' then
                    fieldObj.name = f.name[1]
                elseif f.name then
                    fieldObj.indexType = serializeType(ctx, f.name, false)
                end
                fields[i] = fieldObj
            end
        end
        return {
            kind = 'table',
            isTuple = unit.isTuple and true or false,
            fields = fields,
            comment = unit.comment,
        }
    elseif t == 'doc.type.function' then
        local generics = {}
        if unit.signs then
            for i, s in ipairs(unit.signs) do
                generics[i] = { name = s[1] }
            end
        end
        local args = {}
        if unit.args then
            for i, a in ipairs(unit.args) do
                local argName = a.name and a.name[1] or ''
                local isVararg = (argName == '...')
                local isOpt = (a.optional or (a.extends and a.extends.optional)) and true or false
                args[i] = {
                    name = argName,
                    optional = isOpt,
                    vararg = isVararg,
                    type = serializeType(ctx, a.extends, isOpt),
                }
            end
        end
        local returns = {}
        if unit.returns then
            for i, r in ipairs(unit.returns) do
                local retName = r.name and r.name[1] or ''
                local isVararg = (retName == '...')
                local isOpt = r.optional and true or false
                returns[i] = {
                    position = i,
                    name = isVararg and '' or retName,
                    optional = isOpt,
                    vararg = isVararg,
                    type = serializeType(ctx, r, isOpt),
                }
            end
        end
        return {
            kind = 'function',
            async = unit.async and true or false,
            generics = (#generics > 0) and generics or nil,
            args = args,
            returns = returns,
            comment = unit.comment,
        }
    else
        ctx:fail(unit, 'unsupported LuaCATS type node: ' .. tostring(t))
        return { kind = 'unknown' }
    end
end

serializeType = function(ctx, node, ignoreOptional)
    if not node then
        return { kind = 'unknown' }
    end
    if node.type ~= 'doc.type' then
        return serializeTypeUnit(ctx, node)
    end
    local items = {}
    if node.types then
        for i, u in ipairs(node.types) do
            items[i] = serializeTypeUnit(ctx, u)
        end
    end
    if #items == 0 then
        return { kind = 'unknown' }
    end
    local opt = (not ignoreOptional) and (node.optional and true or false) or false
    if #items == 1 then
        if opt then
            return {
                kind = 'optional',
                inner = items[1],
            }
        end
        return items[1]
    end
    return {
        kind = 'union',
        types = items,
        optional = opt,
    }
end

local function extractReferencePath(expr)
    if not expr then
        return nil, nil
    end
    if expr.type == 'getglobal' then
        return 'global', { expr[1] }
    elseif expr.type == 'getlocal' then
        return 'local', { expr[1] }
    elseif expr.type == 'getfield' then
        local rootKind, parts = extractReferencePath(expr.node)
        if not parts or not expr.field then
            return nil, nil
        end
        local out = {}
        for i, p in ipairs(parts) do
            out[i] = p
        end
        out[#out + 1] = expr.field[1]
        return rootKind, out
    end
    return nil, nil
end

local function extractLiteralValue(ctx, expr)
    if not expr then
        return nil
    end
    local t = expr.type
    if t == 'string' then
        return { kind = 'string', value = expr[1] }
    elseif t == 'integer' then
        return { kind = 'integer', value = expr[1] }
    elseif t == 'number' then
        return { kind = 'number', value = expr[1] }
    elseif t == 'boolean' then
        return { kind = 'boolean', value = expr[1] }
    elseif t == 'nil' then
        return { kind = 'nil' }
    elseif t == 'unary' and expr.op and expr.op.type == '-' and expr[1] then
        local inner = expr[1]
        if inner.type == 'integer' then
            return { kind = 'integer', value = -inner[1] }
        elseif inner.type == 'number' then
            return { kind = 'number', value = -inner[1] }
        end
    elseif t == 'table' then
        if #expr == 0 then
            return { kind = 'table', empty = true, entries = {} }
        end
        local entries = {}
        local arrayIndex = 1
        for _, item in ipairs(expr) do
            if item.type == 'tablefield' then
                local val = extractLiteralValue(ctx, item.value)
                if not val then
                    return nil
                end
                local docs = item.bindDocs or {}
                local prose = {}
                for _, d in ipairs(docs) do
                    if d.type == 'doc.comment' then
                        prose[#prose + 1] = d
                    end
                end
                entries[#entries + 1] = {
                    keyKind = 'string',
                    key = item.field[1],
                    value = val,
                    description = cleanDocProse(prose),
                    span = makeSpan(item),
                }
            elseif item.type == 'tableindex' then
                local keyLit = extractLiteralValue(ctx, item.index)
                if not keyLit or (keyLit.kind ~= 'integer' and keyLit.kind ~= 'string') then
                    return nil
                end
                local val = extractLiteralValue(ctx, item.value)
                if not val then
                    return nil
                end
                local docs = item.bindDocs or {}
                local prose = {}
                for _, d in ipairs(docs) do
                    if d.type == 'doc.comment' then
                        prose[#prose + 1] = d
                    end
                end
                entries[#entries + 1] = {
                    keyKind = keyLit.kind,
                    key = keyLit.value,
                    value = val,
                    description = cleanDocProse(prose),
                    span = makeSpan(item),
                }
            elseif item.type == 'tableexp' then
                local val = extractLiteralValue(ctx, item.value)
                if not val then
                    return nil
                end
                entries[#entries + 1] = {
                    keyKind = 'integer',
                    key = arrayIndex,
                    value = val,
                    span = makeSpan(item),
                }
                arrayIndex = arrayIndex + 1
            else
                local val = extractLiteralValue(ctx, item)
                if not val then
                    return nil
                end
                entries[#entries + 1] = {
                    keyKind = 'integer',
                    key = arrayIndex,
                    value = val,
                    span = makeSpan(item),
                }
                arrayIndex = arrayIndex + 1
            end
        end
        return { kind = 'table', empty = false, entries = entries }
    end
    return nil
end

local function collectBindDocs(stmt, val)
    local out = {}
    local seen = {}
    local function addList(list)
        if not list then return end
        for _, d in ipairs(list) do
            if not seen[d] then
                seen[d] = true
                out[#out + 1] = d
            end
        end
    end
    addList(stmt and stmt.bindDocs)
    addList(val and val.bindDocs)
    table.sort(out, function(a, b)
        return (a.start or 0) < (b.start or 0)
    end)
    return out
end

local function extractBoundCommentDocs(docs)
    local comments = {}
    for _, d in ipairs(docs) do
        if d.type == 'doc.comment' then
            local orig = d.originalComment
            if orig and not isApiMetadataCommentText(orig.text) then
                comments[#comments + 1] = d
            end
        end
    end
    return cleanDocProse(comments)
end

local function firstDocLine(docs, fallbackSpan)
    local minLine = fallbackSpan.line
    for _, d in ipairs(docs) do
        local orig = d.originalComment
        if orig then
            local l = posOf(orig.start)
            if l > 0 and l < minLine then
                minLine = l
            end
        else
            local l = posOf(d.start)
            if l > 0 and l < minLine then
                minLine = l
            end
        end
    end
    return minLine
end

local function extractFunction(ctx, stmt, fn, isMethod)
    if #fn > 0 then
        ctx:fail(fn[1], 'non-empty function body is not allowed in definition stubs')
    end
    local docs = collectBindDocs(stmt, fn)
    local paramDocsByName = {}
    local paramDocsOrder = {}
    local generics = {}
    local varargDoc = nil
    local returns = {}
    local overloads = {}
    local deprecated = false
    local async = false

    for _, d in ipairs(docs) do
        if d.type == 'doc.generic' and d.generics then
            for _, gobj in ipairs(d.generics) do
                if gobj.generic and gobj.generic[1] then
                    generics[#generics + 1] = {
                        name = gobj.generic[1],
                        extends = gobj.extends and serializeType(ctx, gobj.extends, false) or nil,
                    }
                end
            end
        elseif d.type == 'doc.param' and d.param then
            local pname = d.param[1]
            local line, col = posOf(d.originalComment and d.originalComment.start or d.start)
            local isOpt = (d.optional or (d.extends and d.extends.optional)) and true or false
            local info = {
                name = pname,
                optional = isOpt,
                type = serializeType(ctx, d.extends, isOpt),
                description = d.comment and d.comment.text or '',
                docLine = line,
                docColumn = col,
            }
            paramDocsByName[pname] = info
            paramDocsOrder[#paramDocsOrder + 1] = info
        elseif d.type == 'doc.vararg' then
            local line, col = posOf(d.originalComment and d.originalComment.start or d.start)
            varargDoc = {
                type = serializeType(ctx, d.vararg, false),
                description = d.comment and d.comment.text or '',
                docLine = line,
                docColumn = col,
            }
        elseif d.type == 'doc.return' and d.returns then
            local tailDesc = d.comment and d.comment.text or ''
            for idx, r in ipairs(d.returns) do
                local rname = r.name and r.name[1] or ''
                local isVararg = (rname == '...')
                local isOpt = r.optional and true or false
                returns[#returns + 1] = {
                    position = r.returnIndex or (#returns + 1),
                    name = isVararg and '' or rname,
                    optional = isOpt,
                    vararg = isVararg,
                    type = serializeType(ctx, r, isOpt),
                    description = (idx == #d.returns) and tailDesc or '',
                }
            end
        elseif d.type == 'doc.overload' and d.overload then
            overloads[#overloads + 1] = serializeTypeUnit(ctx, d.overload)
        elseif d.type == 'doc.deprecated' then
            deprecated = true
        elseif d.type == 'doc.async' then
            async = true
        end
    end

    local params = {}
    local seenArgNames = {}
    if fn.args then
        for _, arg in ipairs(fn.args) do
            if arg.type == 'self' then
                -- Implicit colon receiver: preserved via method = true.
            elseif arg.type == 'local' then
                local aname = arg[1]
                seenArgNames[aname] = true
                local pd = paramDocsByName[aname]
                if not pd and arg.bindDocs then
                    for _, d in ipairs(arg.bindDocs) do
                        if d.type == 'doc.param' and d.param and d.param[1] == aname then
                            local line, col = posOf(d.originalComment and d.originalComment.start or d.start)
                            local isOpt = (d.optional or (d.extends and d.extends.optional)) and true or false
                            pd = {
                                name = aname,
                                optional = isOpt,
                                type = serializeType(ctx, d.extends, isOpt),
                                description = d.comment and d.comment.text or '',
                                docLine = line,
                                docColumn = col,
                            }
                            break
                        end
                    end
                end
                params[#params + 1] = {
                    name = aname,
                    optional = pd and pd.optional or false,
                    vararg = false,
                    type = pd and pd.type or { kind = 'unknown' },
                    description = pd and pd.description or '',
                    docLine = pd and pd.docLine or 0,
                    docColumn = pd and pd.docColumn or 0,
                }
            elseif arg.type == '...' then
                seenArgNames['...'] = true
                local pd = paramDocsByName['...']
                local vtype = (pd and pd.type) or (varargDoc and varargDoc.type) or { kind = 'unknown' }
                local vdesc = (pd and pd.description) or (varargDoc and varargDoc.description) or ''
                local vline = (pd and pd.docLine) or (varargDoc and varargDoc.docLine) or 0
                local vcol = (pd and pd.docColumn) or (varargDoc and varargDoc.docColumn) or 0
                params[#params + 1] = {
                    name = '...',
                    optional = pd and pd.optional or false,
                    vararg = true,
                    type = vtype,
                    description = vdesc,
                    docLine = vline,
                    docColumn = vcol,
                }
            else
                ctx:fail(arg, 'unsupported function parameter AST node: ' .. tostring(arg.type))
            end
        end
    end

    local extraParamDocs = {}
    for _, pd in ipairs(paramDocsOrder) do
        if pd.name ~= 'self' and not seenArgNames[pd.name] then
            extraParamDocs[#extraParamDocs + 1] = pd
        end
    end

    local span = makeSpan(stmt)
    return {
        method = isMethod and true or false,
        generics = generics,
        params = params,
        extraParamDocs = extraParamDocs,
        returns = returns,
        overloads = overloads,
        deprecated = deprecated,
        async = async,
        description = extractBoundCommentDocs(docs),
        docStartLine = firstDocLine(docs, span),
        span = span,
    }
end

local function extractDocTypeAnnotation(ctx, docs)
    for _, d in ipairs(docs) do
        if d.type == 'doc.type' then
            return serializeType(ctx, d)
        end
    end
    return nil
end

local function hasDocTag(docs, tagType)
    for _, d in ipairs(docs) do
        if d.type == tagType then
            return d
        end
    end
    return nil
end

local function extractTableMembers(ctx, rootKind, basePath, tblNode, outDecls)
    local arrayIndex = 1
    for _, item in ipairs(tblNode) do
        local keyKind, keyVal, valNode
        if item.type == 'tablefield' then
            keyKind = 'string'
            keyVal = item.field[1]
            valNode = item.value
        elseif item.type == 'tableindex' then
            local kl = extractLiteralValue(ctx, item.index)
            if not kl or (kl.kind ~= 'integer' and kl.kind ~= 'string') then
                ctx:fail(item, 'table index key must be an integer or string literal')
                goto CONTINUE
            end
            keyKind = kl.kind
            keyVal = kl.value
            valNode = item.value
        elseif item.type == 'tableexp' then
            keyKind = 'integer'
            keyVal = arrayIndex
            arrayIndex = arrayIndex + 1
            valNode = item.value
        else
            keyKind = 'integer'
            keyVal = arrayIndex
            arrayIndex = arrayIndex + 1
            valNode = item
        end

        local childPath = {}
        for i, p in ipairs(basePath) do
            childPath[i] = p
        end
        childPath[#childPath + 1] = tostring(keyVal)

        local docs = collectBindDocs(item, valNode)
        local span = makeSpan(item)
        local decl = {
            stmtType = item.type,
            rootKind = rootKind,
            path = childPath,
            indexKeyKind = keyKind,
            indexKey = keyVal,
            description = extractBoundCommentDocs(docs),
            docType = extractDocTypeAnnotation(ctx, docs),
            docStartLine = firstDocLine(docs, span),
            span = span,
        }

        if valNode.type == 'function' then
            decl.valueKind = 'function'
            decl.func = extractFunction(ctx, item, valNode, false)
            outDecls[#outDecls + 1] = decl
        else
            local refKind, refParts = extractReferencePath(valNode)
            if refParts then
                decl.valueKind = 'alias'
                decl.aliasRootKind = refKind
                decl.aliasPath = refParts
                outDecls[#outDecls + 1] = decl
            else
                local lit = extractLiteralValue(ctx, valNode)
                if lit then
                    decl.valueKind = 'literal'
                    decl.literal = lit
                    outDecls[#outDecls + 1] = decl
                else
                    ctx:fail(valNode, 'unsupported expression in table member: ' .. tostring(valNode.type))
                end
            end
        end
        ::CONTINUE::
    end
end

local function extractFile(relPath, uri)
    local state = files.getState(uri)
    if not state or not state.ast then
        return {
            file = relPath,
            hasMeta = false,
            errors = {
                { file = relPath, line = 1, column = 1, message = 'LuaLS failed to parse file' }
            },
            comments = {},
            blankLines = {},
            decls = {},
            types = {},
            locals = {},
            returns = {},
        }
    end

    local ctx = buildContext(relPath, state)

    -- Collect syntax / LuaCATS parse errors from LuaLS.
    if state.errs then
        for _, err in ipairs(state.errs) do
            if err.level == 'Error' or (err.type and err.type:match('^LUADOC_')) then
                local sl, sc = posOf(err.start)
                ctx.errors[#ctx.errors + 1] = {
                    file = relPath,
                    line = sl,
                    column = sc,
                    message = 'LuaLS parse ' .. tostring(err.level or 'Error') .. ': ' .. tostring(err.type),
                }
            end
        end
    end

    -- Collect blank lines from source text for strict metadata attachment checks.
    local blankLines = {}
    local lineNum = 0
    local text = state.lua or ''
    for line in (text .. '\n'):gmatch('(.-)\r?\n') do
        lineNum = lineNum + 1
        if line:match('^%s*$') then
            blankLines[#blankLines + 1] = lineNum
        end
    end

    -- Collect all parsed Lua comments from state.comms.
    local comments = {}
    if state.comms then
        for _, c in ipairs(state.comms) do
            local sl, sc = posOf(c.start)
            local el, ec = posOf(c.finish)
            comments[#comments + 1] = {
                type = c.type,
                text = c.text,
                line = sl,
                column = sc,
                endLine = el,
                endColumn = ec,
            }
        end
    end

    -- Check ---@meta header and collect named types (doc.class, doc.alias, doc.enum).
    local hasMeta = false
    local metaLine = 0
    local types = {}
    local docEnumByTable = {}
    local docClassBySource = {}

    if state.ast.docs then
        for _, d in ipairs(state.ast.docs) do
            if d.type == 'doc.meta' then
                hasMeta = true
                local l = posOf(d.originalComment and d.originalComment.start or d.start)
                if metaLine == 0 or l < metaLine then
                    metaLine = l
                end
            elseif d.type == 'doc.class' and d.class then
                local generics = {}
                if d.signs then
                    for i, s in ipairs(d.signs) do
                        generics[i] = { name = s[1] }
                    end
                end
                local extends = {}
                if d.extends then
                    for i, e in ipairs(d.extends) do
                        extends[i] = serializeTypeUnit(ctx, e)
                    end
                end
                local fields = {}
                if d.fields then
                    for _, f in ipairs(d.fields) do
                        local fLine, fCol = posOf(f.originalComment and f.originalComment.start or f.start)
                        local fEndLine, fEndCol = posOf(f.originalComment and f.originalComment.finish or f.finish)
                        local leadProse = cleanDocProse(f.bindComments)
                        local tailProse = f.comment and f.comment.text or ''
                        local fDesc = leadProse
                        if tailProse ~= '' then
                            fDesc = (fDesc ~= '' and (fDesc .. '\n' .. tailProse)) or tailProse
                        end
                        local isOpt = (f.optional or (f.extends and f.extends.optional)) and true or false
                        local fObj = {
                            optional = isOpt,
                            visibility = f.visible or 'public',
                            type = serializeType(ctx, f.extends, isOpt),
                            description = fDesc,
                            line = fLine,
                            column = fCol,
                            endLine = fEndLine,
                            endColumn = fEndCol,
                        }
                        if f.field and f.field.type == 'doc.field.name' then
                            fObj.name = f.field[1]
                        elseif f.field then
                            fObj.indexType = serializeType(ctx, f.field, false)
                        end
                        fields[#fields + 1] = fObj
                    end
                end
                local cLine, cCol = posOf(d.originalComment and d.originalComment.start or d.start)
                local cEndLine, cEndCol = posOf(d.finish)
                local docStart = cLine
                if d.bindComments then
                    for _, bc in ipairs(d.bindComments) do
                        local orig = bc.originalComment
                        if orig and not isApiMetadataCommentText(orig.text) then
                            local bl = posOf(orig.start)
                            if bl > 0 and bl < docStart then
                                docStart = bl
                            end
                        end
                    end
                end
                local boundLocal = nil
                local boundGlobal = nil
                if d.bindSource then
                    docClassBySource[d.bindSource] = d.class[1]
                    if d.bindSource.type == 'local' then
                        boundLocal = d.bindSource[1]
                    elseif d.bindSource.type == 'setglobal' then
                        boundGlobal = d.bindSource[1]
                    end
                end
                types[#types + 1] = {
                    kind = 'class',
                    name = d.class[1],
                    generics = generics,
                    extends = extends,
                    fields = fields,
                    description = cleanDocProse(d.bindComments),
                    boundLocal = boundLocal,
                    boundGlobal = boundGlobal,
                    docStartLine = docStart,
                    span = { line = cLine, column = cCol, endLine = cEndLine, endColumn = cEndCol },
                }
            elseif d.type == 'doc.alias' and d.alias then
                local generics = {}
                if d.signs then
                    for i, s in ipairs(d.signs) do
                        generics[i] = { name = s[1] }
                    end
                end
                local aLine, aCol = posOf(d.originalComment and d.originalComment.start or d.start)
                local aEndLine, aEndCol = posOf(d.finish)
                local docStart = aLine
                if d.bindComments then
                    for _, bc in ipairs(d.bindComments) do
                        local orig = bc.originalComment
                        if orig and not isApiMetadataCommentText(orig.text) then
                            local bl = posOf(orig.start)
                            if bl > 0 and bl < docStart then
                                docStart = bl
                            end
                        end
                    end
                end
                types[#types + 1] = {
                    kind = 'alias',
                    name = d.alias[1],
                    generics = generics,
                    target = serializeType(ctx, d.extends, false),
                    description = cleanDocProse(d.bindComments),
                    docStartLine = docStart,
                    span = { line = aLine, column = aCol, endLine = aEndLine, endColumn = aEndCol },
                }
            elseif d.type == 'doc.enum' and d.enum then
                local eLine, eCol = posOf(d.originalComment and d.originalComment.start or d.start)
                local eEndLine, eEndCol = posOf(d.finish)
                local docStart = eLine
                if d.bindComments then
                    for _, bc in ipairs(d.bindComments) do
                        local orig = bc.originalComment
                        if orig and not isApiMetadataCommentText(orig.text) then
                            local bl = posOf(orig.start)
                            if bl > 0 and bl < docStart then
                                docStart = bl
                            end
                        end
                    end
                end
                local enumObj = {
                    kind = 'enum',
                    name = d.enum[1],
                    description = cleanDocProse(d.bindComments),
                    docStartLine = docStart,
                    span = { line = eLine, column = eCol, endLine = eEndLine, endColumn = eEndCol },
                }
                if d.bindSource then
                    docEnumByTable[d.bindSource] = enumObj
                end
                types[#types + 1] = enumObj
            end
        end
    end

    -- Walk top-level statements in state.ast.
    local decls = {}
    local locals = {}
    local returns = {}

    for _, stmt in ipairs(state.ast) do
        local st = stmt.type
        if st == 'setglobal' or st == 'setfield' or st == 'setmethod' or st == 'setindex' then
            local rootKind, pathParts, indexKeyKind, indexKey
            if st == 'setglobal' then
                rootKind = 'global'
                pathParts = { stmt[1] }
            elseif st == 'setfield' then
                rootKind, pathParts = extractReferencePath(stmt.node)
                if not pathParts or not stmt.field then
                    ctx:fail(stmt, 'unsupported setfield target')
                    goto NEXT_STMT
                end
                pathParts[#pathParts + 1] = stmt.field[1]
            elseif st == 'setmethod' then
                rootKind, pathParts = extractReferencePath(stmt.node)
                if not pathParts or not stmt.method then
                    ctx:fail(stmt, 'unsupported setmethod target')
                    goto NEXT_STMT
                end
                pathParts[#pathParts + 1] = stmt.method[1]
            elseif st == 'setindex' then
                rootKind, pathParts = extractReferencePath(stmt.node)
                local kl = extractLiteralValue(ctx, stmt.index)
                if not pathParts or not kl or (kl.kind ~= 'integer' and kl.kind ~= 'string') then
                    ctx:fail(stmt, 'setindex key must be an integer or string literal')
                    goto NEXT_STMT
                end
                indexKeyKind = kl.kind
                indexKey = kl.value
                pathParts[#pathParts + 1] = tostring(kl.value)
            end

            local val = stmt.value
            local docs = collectBindDocs(stmt, val)
            local span = makeSpan(stmt)
            local enumInfo = val and docEnumByTable[val] or nil
            local className = docClassBySource[stmt]

            local decl = {
                stmtType = st,
                rootKind = rootKind,
                path = pathParts,
                indexKeyKind = indexKeyKind,
                indexKey = indexKey,
                description = extractBoundCommentDocs(docs),
                docType = extractDocTypeAnnotation(ctx, docs),
                boundClass = className,
                boundEnum = enumInfo and enumInfo.name or nil,
                docStartLine = firstDocLine(docs, span),
                span = span,
            }

            if val and val.type == 'function' then
                decl.valueKind = 'function'
                decl.func = extractFunction(ctx, stmt, val, st == 'setmethod')
                decls[#decls + 1] = decl
            elseif val and val.type == 'table' then
                local lit = extractLiteralValue(ctx, val)
                if enumInfo and lit then
                    enumInfo.runtimePath = table.concat(pathParts, '.')
                    enumInfo.rootKind = rootKind
                    enumInfo.entries = lit.entries
                end
                if #val == 0 then
                    decl.valueKind = 'table'
                    decl.literal = { kind = 'table', empty = true, entries = {} }
                    decls[#decls + 1] = decl
                elseif lit then
                    -- Keep table literal on decl AND expand non-array named members if namespace/enum.
                    decl.valueKind = 'table'
                    decl.literal = lit
                    decls[#decls + 1] = decl
                else
                    -- Table contains functions or aliases (e.g. M = { foo = function() end }).
                    decl.valueKind = 'table'
                    decl.literal = { kind = 'table', empty = false, entries = {} }
                    decls[#decls + 1] = decl
                    extractTableMembers(ctx, rootKind, pathParts, val, decls)
                end
            else
                local refKind, refParts = extractReferencePath(val)
                if refParts then
                    decl.valueKind = 'alias'
                    decl.aliasRootKind = refKind
                    decl.aliasPath = refParts
                    decls[#decls + 1] = decl
                else
                    local lit = extractLiteralValue(ctx, val)
                    if lit then
                        decl.valueKind = 'literal'
                        decl.literal = lit
                        decls[#decls + 1] = decl
                    else
                        ctx:fail(val or stmt, 'unsupported assignment value in definition stub: ' .. tostring(val and val.type))
                    end
                end
            end
        elseif st == 'local' then
            local lname = stmt[1]
            local val = stmt.value
            local docs = collectBindDocs(stmt, val)
            local span = makeSpan(stmt)
            local className = docClassBySource[stmt]
            local enumInfo = val and docEnumByTable[val] or nil

            local locObj = {
                name = lname,
                boundClass = className,
                boundEnum = enumInfo and enumInfo.name or nil,
                description = extractBoundCommentDocs(docs),
                docType = extractDocTypeAnnotation(ctx, docs),
                docStartLine = firstDocLine(docs, span),
                span = span,
            }
            if val == nil then
                locObj.valueKind = 'nil'
            elseif val.type == 'table' then
                local lit = extractLiteralValue(ctx, val)
                if enumInfo and lit then
                    enumInfo.localName = lname
                    enumInfo.entries = lit.entries
                end
                if lit then
                    locObj.valueKind = 'table'
                    locObj.literal = lit
                else
                    locObj.valueKind = 'table'
                    locObj.literal = { kind = 'table', empty = false, entries = {} }
                    extractTableMembers(ctx, 'local', { lname }, val, decls)
                end
            elseif val.type == 'function' then
                locObj.valueKind = 'function'
                locObj.func = extractFunction(ctx, stmt, val, false)
            else
                local lit = extractLiteralValue(ctx, val)
                if lit then
                    locObj.valueKind = 'literal'
                    locObj.literal = lit
                else
                    ctx:fail(val, 'unsupported local initializer in definition stub: ' .. tostring(val.type))
                end
            end
            locals[#locals + 1] = locObj
        elseif st == 'return' then
            if #stmt ~= 1 then
                ctx:fail(stmt, 'return statement in definition stub must return a single module table')
            else
                local retExpr = stmt[1]
                if retExpr.type == 'getlocal' then
                    returns[#returns + 1] = {
                        kind = 'local',
                        name = retExpr[1],
                        span = makeSpan(stmt),
                    }
                elseif retExpr.type == 'getglobal' then
                    returns[#returns + 1] = {
                        kind = 'global',
                        name = retExpr[1],
                        span = makeSpan(stmt),
                    }
                elseif retExpr.type == 'table' then
                    local lit = extractLiteralValue(ctx, retExpr)
                    if lit then
                        returns[#returns + 1] = {
                            kind = 'table',
                            literal = lit,
                            span = makeSpan(stmt),
                        }
                    else
                        local inlineDecls = {}
                        extractTableMembers(ctx, 'return', {}, retExpr, inlineDecls)
                        returns[#returns + 1] = {
                            kind = 'table',
                            decls = inlineDecls,
                            span = makeSpan(stmt),
                        }
                    end
                else
                    ctx:fail(retExpr, 'unsupported return expression in definition stub: ' .. tostring(retExpr.type))
                end
            end
        elseif st == 'nil' then
            -- ignore empty placeholder
        else
            ctx:fail(stmt, 'unsupported top-level statement in definition stub: ' .. tostring(st))
        end
        ::NEXT_STMT::
    end

    return {
        file = relPath,
        hasMeta = hasMeta,
        metaLine = metaLine,
        errors = ctx.errors,
        comments = comments,
        blankLines = blankLines,
        decls = decls,
        types = types,
        locals = locals,
        returns = returns,
    }
end

-- Override LuaLS's stock doc export pipeline to extract every selected workspace stub.
export.gatherGlobals = function()
    local rootPath = fs.canonical(fs.path(DOC)):string()
    local result = {}
    for uri in files.eachFile(ws.rootUri) do
        local filePath = fs.canonical(furi.decode(uri)):string()
        local rel = fs.relative(filePath, rootPath):string():gsub('\\', '/')
        if rel:match('^stubs/.+%.d%.lua$') then
            result[#result + 1] = {
                uri = uri,
                rel = rel:sub(#'stubs/' + 1),
            }
        end
    end
    table.sort(result, function(a, b)
        return a.rel < b.rel
    end)
    return result
end

export.makeDocs = function(fileEntries, callback)
    local out = {
        format = 'compy-api-raw-export/v1',
        files = {},
    }
    for i, entry in ipairs(fileEntries) do
        out.files[#out.files + 1] = extractFile(entry.rel, entry.uri)
        if callback then
            callback(i, #fileEntries)
        end
    end
    return out
end

export.serializeAndExport = function(docs, outputDir)
    local outPath = outputDir .. '/raw-export.json'
    local encoded = json.encode(docs)
    local ok, err = util.saveFile(outPath, encoded .. '\n')
    if not ok then
        return false, { outPath }, { err }
    end
    return true, { outPath }
end
