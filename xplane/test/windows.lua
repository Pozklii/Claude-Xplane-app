-- The window check: made-up aircraft with and without cabin windows, a
-- protected one, and files that mustn't be listed as folders. Through run.sh.
local script, REAL = arg[1], arg[2] -- (or a folder of real aircraft to report on)
local root = REAL or os.getenv("TMPDIR_TEST")
SYSTEM, SCRIPT_DIRECTORY, SYSTEM_DIRECTORY = "LIN", os.getenv("TMPDIR_TEST"), root .. "/"
local fails, logs = 0, {}
local function check(ok, msg) if not ok then fails = fails + 1 print("FAIL: " .. msg) end end
for _, n in ipairs({ "do_every_frame", "do_every_draw", "do_on_keystroke", "do_on_mouse_click", "do_on_mouse_wheel",
    "do_on_exit", "create_command", "add_macro", "command_once" }) do _G[n] = function() end end
function logMsg(s) logs[#logs + 1] = s end
function XPLMFindDataRef() return nil end
function directory_to_table(d)
    local t, p = {}, io.popen('test -d "' .. d .. '" && ls -A "' .. d .. '" || echo __BAD__')
    for l in p:lines() do t[#t + 1] = l end
    p:close()
    -- (the real one stops every script then)
    if t[1] == "__BAD__" then print("FAIL: listed something that isn't a folder: " .. d) os.exit(1) end
    return t
end
local function write(path, text) local f = assert(io.open(path, "wb")) f:write(text) f:close() end
local function acf(list)
    local t = { "I", "1200 Version", "ACF", "", "PROPERTIES_BEGIN", "P acf/_cgY 0.0", "P acf/_cgZ 40.0", "P acf/_pe_xyz/2 -9.0" }
    for i, o in ipairs(list) do
        t[#t + 1] = "P _obja/" .. i - 1 .. "/_obj_flags " .. o[2]
        t[#t + 1] = "P _obja/" .. i - 1 .. "/_v10_att_file_stl " .. o[1]
    end
    return table.concat(t, "\r\n") .. "\r\n" -- (Windows line ends)
end
-- a model with a row of n windows a side, inner and outer panes, a door's gap in it
local function obj(n)
    local v, idx = {}, {}
    for _, side in ipairs({ -1, 1 }) do for i = 1, n do for _, pane in ipairs({ 0, 0.04 }) do
        local x, z, at = side * (1.9 + pane), 0.54 * i + (i > n / 2 and 1.2 or 0), #v
        for _, c in ipairs({ { -0.17, -0.13 }, { 0.17, -0.13 }, { 0.17, 0.13 }, { -0.17, 0.13 } }) do
            v[#v + 1] = string.format("VT\t%.4f %.4f %.4f\t1 0 0\t0 0", x, 0.6 + c[1], z + c[2])
        end
        for _, k in ipairs({ 0, 1, 2, 0, 2, 3 }) do idx[#idx + 1] = "IDX\t" .. at + k end
    end end end
    return "I\n800\nOBJ\n\nPOINT_COUNTS\t" .. #v .. " 0 0 " .. #idx .. "\n" .. table.concat(v, "\n") .. "\n"
        .. table.concat(idx, "\n") .. "\nTRIS\t0 " .. #idx .. "\n"
end
if not REAL then
    os.execute('mkdir -p "' .. root .. '/Aircraft/Pay v1.7/Airliner/objects" "' .. root .. '/Aircraft/Light/objects" "' .. root .. '/Aircraft/Locked/objects"')
    write(root .. "/Aircraft/README", "x") write(root .. "/Aircraft/EMPTY", "")
    write(root .. "/Aircraft/Pay v1.7/Airliner/big.acf", acf({ { "wing.obj", 24 }, { "glazing.obj", 8194 } }))
    write(root .. "/Aircraft/Pay v1.7/Airliner/objects/glazing.obj", obj(20))
    write(root .. "/Aircraft/Light/light.acf", acf({ { "windows.obj", 0 } }))
    write(root .. "/Aircraft/Light/objects/windows.obj", obj(2))
    write(root .. "/Aircraft/Locked/locked.acf", acf({ { "glass.obj", 8195 } }))
    write(root .. "/Aircraft/Locked/objects/glass.obj", ("\0\1\2\250"):rep(500))
end
dofile(script)
local function upvalue(f, name)
    for i = 1, 200 do
        local n, v = debug.getupvalue(f, i)
        if not n then return nil end
        if n == name then return v end
    end
end
local W = upvalue(upvalue(ForzaViews_tick, "fn"), "SHAPE").windows
local function run(what, limit)
    what()
    check(W.busy(), "it starts")
    local worst, n = 0, 0
    while W.busy() and n < (limit or 1e6) do
        local t = os.clock()
        if n < 3 then ForzaViews_tick() else W.step() end
        worst, n = math.max(worst, os.clock() - t), n + 1
    end
    check(not W.busy(), "and finishes")
    return n, worst
end
local n, worst = run(W.all)
local f = assert(io.open(SCRIPT_DIRECTORY .. "/forza_views_windows.txt")) local text = f:read("*a") f:close()
if REAL then
    for _, t in ipairs({ { "/Aircraft/Payware/A320/", "a320.acf" }, { "/Aircraft/Tu154/", "tu154.acf" } }) do
        AIRCRAFT_PATH, AIRCRAFT_FILENAME = root .. t[1], t[2]
        run(W.this)
        local w = W.found()
        print(t[2], W.status(), w and #w)
        for _, i in ipairs(w and { 1, #w } or {}) do print(string.format("   x %.2f y %.2f z %.2f", w[i].x, w[i].y, w[i].z)) end
    end
    print(string.format("%s\n%s%d frames, %.0f ms at worst", W.text(), text, n, worst * 1000)) os.exit(0) end
check(text:find("YES +Airliner / big.acf: 20 left, 20 right"), "the airliner's windows, each once:\n" .. text)
check(text:find("NO +Light / light.acf"), "too few to be a cabin's")
check(text:find("CAN'T TELL +Locked / locked.acf"), "a protected model says so")
check(text:find("3 aircraft files. Cabin windows found: 1 yes, 1 no, 1 can't tell", 1, true), "counted")
for _, t in ipairs({ { "/Aircraft/Pay v1.7/Airliner/", "big.acf", "Windows found: 20 left, 20 right" },
    { "/Aircraft/Light/", "light.acf", "No windows found for this aircraft" }, { "/Aircraft/Locked/", "locked.acf", "Can't tell for this aircraft" },
    { "/nowhere/", "gone.acf", "Can't tell for this aircraft: couldn't open it" } }) do
    AIRCRAFT_PATH, AIRCRAFT_FILENAME = root .. t[1], t[2]
    run(W.this)
    check(W.status():find(t[3], 1, true), t[2] .. ": " .. W.status())
end
AIRCRAFT_PATH, AIRCRAFT_FILENAME = nil, nil
run(W.this)
check(W.status():find("doesn't say which file", 1, true) and not W.ready(), "no aircraft: " .. W.status())
print(fails == 0 and "window check OK" or fails .. " window check failures")
os.exit(fails == 0 and 0 or 1)
