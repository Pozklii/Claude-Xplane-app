--[[
    Window check: a one-off companion to Forza Views.

    Finds out which of your aircraft have cabin windows a script could find.
    It only reads files: nothing in your aircraft is changed or sent anywhere.

    1. Copy it to X-Plane 12/Resources/plugins/FlyWithLua/Scripts/
    2. Start X-Plane, or reload the Lua scripts.
    3. Plugins > FlyWithLua > FlyWithLua Macros > Window check: scan my aircraft
    4. When it says it's done, the report is window_check.txt, in Scripts.
    5. Delete this file from Scripts.
]]

local NEED = 5 -- windows a side, evenly spaced, to call it a cabin row
local BUDGET = 0.02 -- seconds of each frame it may use
local job, message = nil, nil
local slice = 0

local function breathe() if os.clock() - slice > BUDGET then coroutine.yield() end end

local function join(dir, name) return dir:gsub("[/\\]+$", "") .. "/" .. name end

local function list(dir)
    local ok, t = pcall(directory_to_table, dir)
    return ok and type(t) == "table" and t or {}
end

-- Whether a name from a folder's list is itself a folder. It matters:
-- FlyWithLua stops every script if asked to list something that isn't one.
local function is_folder(path)
    local f = io.open(path, "rb")
    if not f then return SYSTEM == "IBM" end -- (Windows won't open a folder as a file)
    local _, why, code = f:read(1)
    f:close()
    return code == 21 or (why ~= nil and tostring(why):find("directory") ~= nil)
end

-- Every .acf under a folder. An aircraft's own subfolders aren't searched.
local function find_acf(dir, depth, found)
    message = "looking for aircraft (" .. #found .. " so far)"
    breathe()
    local names, any = list(dir), false
    for _, name in ipairs(names) do
        if name:lower():match("%.acf$") and name:sub(1, 1) ~= "." then
            found[#found + 1] = { dir = dir, name = name }
            any = true
        end
    end
    if any or depth >= 5 then return found end
    for _, name in ipairs(names) do
        -- (no files with an extension, nor hidden ones)
        if name:sub(1, 1) ~= "." and not name:match("%.%a%w?%w?%w?$") and is_folder(join(dir, name)) then
            find_acf(join(dir, name), depth + 1, found)
        end
    end
    return found
end

-- The model files an aircraft lists, and which are marked as glass.
local function models(path)
    local f = io.open(path, "rb")
    if not f then return nil, "couldn't open it" end
    local first = f:read(64) or ""
    if not first:find("^%s*[IA]%s") or first:find("%z") then f:close() return nil, "an old or protected .acf" end
    f:seek("set", 0)
    local by, n = {}, 0
    for line in f:lines() do
        n = n + 1
        if n % 2000 == 0 then breathe() end
        local i, key, value = line:match("^P _obja/(%d+)/([%w_]+) (.-)%s*$")
        if i then by[i] = by[i] or {} by[i][key] = value end
    end
    f:close()
    local out = {}
    for _, o in pairs(by) do
        local file, flags = o._v10_att_file_stl, tonumber(o._obj_flags) or 0
        if file and file ~= "" then
            out[#out + 1] = { file = file, glass = math.floor(flags / 8192) % 2 == 1,
                named = file:lower():find("glass") ~= nil or file:lower():find("window") ~= nil }
        end
    end
    table.sort(out, function(a, b) return a.file < b.file end)
    return out
end

-- The separate pieces of a model: each one's middle and size.
local function pieces(path)
    local f = io.open(path, "rb")
    if not f then return nil, "missing" end
    local head = f:read(400) or ""
    if not head:find("OBJ", 1, true) or head:find("%z") then f:close() return nil, "not readable (protected?)" end
    local glassy = false
    f:seek("set", 0)
    local ids, X, Y, Z, V, I, T = {}, {}, {}, {}, {}, {}, {}
    local n = 0
    for line in f:lines() do
        n = n + 1
        if n % 1000 == 0 then breathe() end
        local c = line:match("^%s*(%S+)")
        if c == "VT" then
            local x, y, z = line:match("VT%s+(%S+)%s+(%S+)%s+(%S+)")
            x, y, z = tonumber(x), tonumber(y), tonumber(z)
            if not (x and y and z) then f:close() return nil, "not readable (protected?)" end
            local key = string.format("%.3f %.3f %.3f", x, y, z) -- (joined where they touch)
            local id = ids[key]
            if not id then id = #X + 1 ids[key] = id X[id], Y[id], Z[id] = x, y, z end
            V[#V + 1] = id
        elseif c == "IDX" or c == "IDX10" then
            for v in line:gmatch("%s(%d+)") do I[#I + 1] = tonumber(v) + 1 end
        elseif c == "TRIS" then
            local a, b = line:match("TRIS%s+(%d+)%s+(%d+)")
            if a then T[#T + 1] = { tonumber(a), tonumber(b) } end
        elseif c and c:find("GLASS", 1, true) then
            glassy = true
        end
    end
    f:close()
    if #V == 0 then return {}, nil, glassy end
    local up = {}
    local function root(a)
        up[a] = up[a] or a
        while up[a] ~= a do up[a] = up[up[a]] or up[a] a = up[a] end
        return a
    end
    for _, t in ipairs(T) do
        for j = t[1] + 1, t[1] + t[2] - 2, 3 do
            if j % 3000 < 3 then breathe() end
            local a, b, c = V[I[j] or 0], V[I[j + 1] or 0], V[I[j + 2] or 0]
            if a and b and c then
                up[root(a)] = root(b)
                up[root(b)] = root(c)
            end
        end
    end
    local box, out, seen = {}, {}, 0
    for id in pairs(up) do
        seen = seen + 1
        if seen % 3000 == 0 then breathe() end
        local r = root(id)
        local b = box[r]
        local x, y, z = X[id], Y[id], Z[id]
        if not b then box[r] = { x, x, y, y, z, z }
        else
            b[1], b[2] = math.min(b[1], x), math.max(b[2], x)
            b[3], b[4] = math.min(b[3], y), math.max(b[4], y)
            b[5], b[6] = math.min(b[5], z), math.max(b[6], z)
        end
    end
    for _, b in pairs(box) do
        out[#out + 1] = { x = (b[1] + b[2]) / 2, y = (b[3] + b[4]) / 2, z = (b[5] + b[6]) / 2,
            w = b[2] - b[1], h = b[4] - b[3], l = b[6] - b[5] }
    end
    return out, nil, glassy
end

-- The longest row of windows down one side: window-sized, at about the same
-- height, each no more than 2.5 m on from the last (past a door, or a wing exit).
local function row(all, side)
    local t = {}
    for _, p in ipairs(all) do
        if p.x * side > 0.4 and p.h > 0.15 and p.h < 0.8 and p.l > 0.12 and p.l < 0.8 and p.w < 0.5 then t[#t + 1] = p end
    end
    table.sort(t, function(a, b) return a.z < b.z end)
    local best = 0
    for i = 1, #t do
        if i % 50 == 0 then breathe() end
        local count, last = 1, t[i]
        for j = i + 1, #t do
            local d = t[j].z - last.z
            if d > 2.5 then break end
            -- (a second pane of the same window doesn't count again)
            if d > 0.3 and math.abs(t[j].y - last.y) < 0.15 and math.abs(t[j].x - last.x) < 0.35 then count, last = count + 1, t[j] end
        end
        if count > best then best = count end
    end
    return best, #t
end

local function look_at(acf)
    local list_, why = models(join(acf.dir, acf.name))
    if not list_ then return "CAN'T TELL", why, {} end
    local notes, best_l, best_r, unread, glass = {}, 0, 0, 0, 0
    local function try(m)
        local path = m.file:find("^%.%./") and join(acf.dir, m.file:sub(4)) or join(join(acf.dir, "objects"), m.file)
        local all, bad = pieces(path)
        if not all then
            unread = unread + 1
            notes[#notes + 1] = m.file .. ": " .. bad
            return
        end
        local l, r = row(all, -1), row(all, 1)
        notes[#notes + 1] = string.format("%s: %d pieces, rows of %d left and %d right", m.file, #all, l, r)
        best_l, best_r = math.max(best_l, l), math.max(best_r, r)
    end
    for _, m in ipairs(list_) do if m.glass or m.named then glass = glass + 1 try(m) end end
    -- no row there: they may be in the fuselage's or the cabin's own model
    if math.min(best_l, best_r) < NEED then
        for _, m in ipairs(list_) do
            local n = m.file:lower()
            if not (m.glass or m.named) and (n:find("fus") or n:find("cabin") or n:find("exterior") or n:find("body") or n:find("hull")) then try(m) end
        end
    end
    local found = string.format("%d left, %d right", best_l, best_r)
    if math.min(best_l, best_r) >= NEED then return "YES", found, notes end
    if unread > 0 then return "CAN'T TELL", unread .. " model file(s) couldn't be read", notes end
    if #list_ == 0 then return "NO", "it lists no model files", notes end
    return "NO", "no row of cabin windows (" .. found .. ", " .. glass .. " glass model files)", notes
end

local function scan()
    local found = find_acf(join(SYSTEM_DIRECTORY, "Aircraft"), 0, {})
    table.sort(found, function(a, b) return a.dir .. a.name < b.dir .. b.name end)
    local lines, details, count = {}, {}, {}
    for i, acf in ipairs(found) do
        message = string.format("%d of %d: %s", i, #found, acf.name)
        coroutine.yield()
        local ok, verdict, why, notes = pcall(look_at, acf)
        if not ok then verdict, why, notes = "CAN'T TELL", "error: " .. tostring(verdict), {} end
        collectgarbage()
        count[verdict] = (count[verdict] or 0) + 1
        local folder = acf.dir:match("([^/\\]+)[/\\]*$") or ""
        lines[#lines + 1] = string.format("%-11s %s / %s: %s", verdict, folder, acf.name, why)
        details[#details + 1] = folder .. " / " .. acf.name
        for _, n in ipairs(notes) do details[#details + 1] = "    " .. n end
    end
    table.sort(lines, function(a, b) return a > b end)
    local path = join(SCRIPT_DIRECTORY, "window_check.txt")
    local f = assert(io.open(path, "w"), "couldn't write " .. path)
    f:write(string.format("Window check: %d aircraft files. Cabin windows found: %d yes, %d no, %d can't tell.\n\n",
        #found, count.YES or 0, count.NO or 0, count["CAN'T TELL"] or 0))
    f:write(table.concat(lines, "\n"), "\n\nDetails\n-------\n", table.concat(details, "\n"), "\n")
    f:close()
    message = "done: see window_check.txt in FlyWithLua/Scripts"
    logMsg("Window check: " .. message)
end

function WindowCheck_start()
    if job then return end
    message = "starting"
    job = coroutine.create(scan)
end

function WindowCheck_frame()
    if not job then return end
    slice = os.clock()
    local ok, err = coroutine.resume(job)
    if not ok then
        message = "stopped: " .. tostring(err)
        logMsg("Window check: " .. message)
    end
    if not ok or coroutine.status(job) == "dead" then job = nil end
end

function WindowCheck_draw()
    if message then draw_string(40, 60, "Window check: " .. message, 1, 1, 1) end
end

do_every_frame("WindowCheck_frame()")
do_every_draw("WindowCheck_draw()")
add_macro("Window check: scan my aircraft", "WindowCheck_start()")
