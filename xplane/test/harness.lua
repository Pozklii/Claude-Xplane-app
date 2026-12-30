-- Simulates FlyWithLua and X-Plane around forza_views.lua and checks what
-- it does: idle detection, shots, camera control, restoring the view, input,
-- the settings window. Run through run.sh.
-- usage: luajit harness.lua <script> ffi|fallback   (from the directory holding Resources/plugins/XPLM_64.so)
local script, mode = arg[1], arg[2] or "ffi"
local ffi = require("ffi")
local fails, checks = 0, 0
local function check(cond, msg) checks = checks + 1 if not cond then fails = fails + 1 print("FAIL: " .. msg) end end
local function finite(v) return type(v) == "number" and v == v and v > -1e30 and v < 1e30 end

-- FlyWithLua globals -------------------------------------------------------
SYSTEM = mode == "ffi" and "LIN" or "NONE"
SYSTEM_DIRECTORY = "./"
SCRIPT_DIRECTORY = os.getenv("TMPDIR_TEST") or "."
SCREEN_WIDTH, SCREEN_HEIGHT = 1920, 1080
MOUSE_X, MOUSE_Y = 500, 500
PLANE_ICAO, PLANE_TAILNUMBER = "A320", "D-AXLA"
AIRCRAFT_FILENAME = "Test A320.acf"
local chunks = { frame = {}, draw = {}, key = {}, click = {}, wheel = {} }
local exit_code = {}
local commands, command_ends, macros, logs, drawn = {}, {}, {}, {}, { rects = 0, strings = {} }
local in_draw = false
function do_every_frame(c) table.insert(chunks.frame, c) end
function do_every_draw(c) table.insert(chunks.draw, c) end
function do_on_keystroke(c) table.insert(chunks.key, c) end
function do_on_mouse_click(c) table.insert(chunks.click, c) end
function do_on_mouse_wheel(c) table.insert(chunks.wheel, c) end
-- (as FlyWithLua.ini keeps it, with code from an earlier script that fails)
DO_ON_EXIT_LUA_CODE = "-- Never touch this variable or FylWithLua will crash!\nerror('an earlier script fails on exit')"
function do_on_exit(c) table.insert(exit_code, c) DO_ON_EXIT_LUA_CODE = DO_ON_EXIT_LUA_CODE .. "\n" .. c end
function create_command(name, desc, b, c, e) commands[name] = b command_ends[name] = e end
function add_macro(name, a) macros[name] = a end
function logMsg(s) table.insert(logs, s) end
local function need_draw(fn) if not in_draw then error(fn .. " outside draw") end end
function XPLMSetGraphicsState() need_draw("XPLMSetGraphicsState") end
function glColor4f(r, g, b, a) need_draw("glColor4f") end
function glRectf(x1, y1, x2, y2) need_draw("glRectf") drawn.rects = drawn.rects + 1 end
function draw_string(x, y, s, r, g, b)
    need_draw("draw_string")
    assert(type(x) == "number" and type(y) == "number" and type(s) == "string", "draw_string args")
    assert(r == nil or (type(r) == "number" and type(g) == "number" and type(b) == "number"), "draw_string color")
    table.insert(drawn.strings, s)
end
function measure_string(s) return #s * 8 end

-- imgui stubs: record widgets, simulate clicks on demand (not on disabled
-- widgets), and keep count of everything pushed or begun so a frame can be
-- checked for balance
local imgui_clicks = {}
local widgets, checkboxes = {}, {}
local ui = { colors = 0, vars = 0, disabled = 0, tabbar = 0, tabitem = 0 }
local function clicked(l) return ui.disabled == 0 and imgui_clicks[l] end
local function num(v, what) assert(type(v) == "number" and v == v, what .. " needs a number") end
imgui = { constant = { Col = {}, StyleVar = {} } }
for i, name in ipairs({ "Text", "FrameBg", "FrameBgHovered", "FrameBgActive", "SliderGrab", "SliderGrabActive",
    "CheckMark", "Button", "ButtonHovered", "ButtonActive", "Separator", "Tab", "TabHovered", "TabSelected",
    "TabSelectedOverline", "PlotHistogram", "Border" }) do imgui.constant.Col[name] = i end
for i, name in ipairs({ "FrameRounding", "GrabRounding", "TabRounding", "FramePadding", "ItemSpacing", "FrameBorderSize" }) do
    imgui.constant.StyleVar[name] = i
end
function imgui.TextWrapped(s) assert(type(s) == "string") table.insert(widgets, s) end
function imgui.SeparatorText(s) assert(type(s) == "string") table.insert(widgets, s) end
function imgui.Separator() end
local tips = {}
function imgui.TextUnformatted(s) assert(type(s) == "string") table.insert(ui.tip and tips or widgets, s) end
function imgui.IsItemHovered() return ui.hover == true end
function imgui.BeginTooltip() ui.tip = true return true end
function imgui.EndTooltip() assert(ui.tip) ui.tip = false end
function imgui.PushTextWrapPos(x) num(x, "wrap") ui.wrap = true end
function imgui.PopTextWrapPos() assert(ui.wrap) ui.wrap = false end
function imgui.Spacing() end
function imgui.Bullet() end
function imgui.AlignTextToFramePadding() end
function imgui.SameLine(x, sp) if x then num(x, "SameLine") end end
function imgui.Indent(w) num(w, "Indent") end
function imgui.Unindent(w) num(w, "Unindent") end
function imgui.SetNextItemWidth(w) num(w, "SetNextItemWidth") end
function imgui.GetWindowWidth() return ui.width or 440 end
function imgui.GetContentRegionAvail() return (ui.width or 440) - 16, 400 end
function imgui.CalcTextSize(s) assert(type(s) == "string") return #s * 7, 13 end
function imgui.ProgressBar(f, w, h, overlay) num(f, "ProgressBar") assert(f >= 0 and f <= 1, "progress 0..1") num(w, "bar width") if h == 10 then ui.bars = ui.bars or {} table.insert(ui.bars, w) end num(h, "bar height") assert(type(overlay) == "string") end
function imgui.PushStyleColor(idx, col) num(idx, "colour index") num(col, "colour") assert(col >= 0 and col < 2 ^ 32) ui.colors = ui.colors + 1 end
function imgui.PopStyleColor(n) n = n or 1 ui.colors = ui.colors - n assert(ui.colors >= 0, "popped more colours than pushed") end
function imgui.PushStyleVar(idx, v) num(idx, "style index") num(v, "style value") ui.vars = ui.vars + 1 end
function imgui.PushStyleVar_2(idx, x, y) num(idx, "style index") num(x, "style x") num(y, "style y") ui.vars = ui.vars + 1 end
function imgui.PopStyleVar(n) assert(n == nil, "pop style vars one at a time") ui.vars = ui.vars - 1 assert(ui.vars >= 0, "popped more style vars than pushed") end
function imgui.BeginDisabled(d) assert(d == nil or type(d) == "boolean") ui.disabled = ui.disabled + ((d == false) and 0 or 1) ui.dstack = ui.dstack or {} table.insert(ui.dstack, d ~= false) end
function imgui.EndDisabled() local d = table.remove(ui.dstack) assert(d ~= nil, "EndDisabled without BeginDisabled") if d then ui.disabled = ui.disabled - 1 end end
function imgui.BeginTabBar(id) assert(type(id) == "string") ui.tabbar = ui.tabbar + 1 return true end
function imgui.EndTabBar() ui.tabbar = ui.tabbar - 1 assert(ui.tabbar >= 0) end
function imgui.BeginTabItem(l, ...) assert(type(l) == "string" and select("#", ...) == 0, "tab items take just a label") table.insert(widgets, l) ui.tabitem = ui.tabitem + 1 return true end
function imgui.EndTabItem() ui.tabitem = ui.tabitem - 1 assert(ui.tabitem >= 0) end
function imgui.Button(l, w, h) assert(type(l) == "string") table.insert(widgets, l) return clicked(l) == true end
function imgui.SmallButton(l) assert(type(l) == "string") table.insert(widgets, l) return clicked(l) == true end
function imgui.Checkbox(l, v) assert(type(v) == "boolean", l) table.insert(widgets, l) table.insert(checkboxes, l) if clicked(l) then return true, not v end return false, v end
function imgui.SliderInt(l, v, a, b, f) assert(type(v) == "number", l) table.insert(widgets, l) if clicked(l) then return true, imgui_clicks[l] end return false, v end
function imgui.SliderFloat(l, v, a, b, f) assert(type(v) == "number", l) table.insert(widgets, l) if clicked(l) then return true, imgui_clicks[l] end return false, v end
function imgui.RadioButton(l, active) table.insert(widgets, l) return clicked(l) == true end
local windows = {}
function float_wnd_create(w, h, d, im) assert(im == true) local wnd = { w = w, h = h, visible = true, geo = { 100, 900, 100 + w, 900 - h } } windows[wnd] = true return wnd end
function float_wnd_get_visible(w) return windows[w] ~= nil and w.visible end
function float_wnd_is_popped(w) return w.popped == true end
function float_wnd_is_vr(w) return false end
-- (FlyWithLua_closes_hidden: as a FlyWithLua that closes a window once it's hidden would)
function float_wnd_set_visible(w, v)
    assert(windows[w], "set_visible on a closed window")
    w.visible = v == true or v == 1
    if not w.visible and FlyWithLua_closes_hidden then windows[w] = nil _G[w.onclose]() end
end
function float_wnd_set_title(w, t) end
function float_wnd_set_imgui_builder(w, name) w.builder = name end
function float_wnd_set_onclose(w, name) w.onclose = name end
function float_wnd_get_geometry(w) return unpack(w.geo) end
function float_wnd_set_geometry(w, l, t, r, b) for _, v in ipairs({ l, t, r, b }) do num(v, "geometry") end w.geo = { l, t, r, b } end
function float_wnd_destroy(w) windows[w] = nil end

-- data store: through the mock XPLM in ffi mode, a Lua table in fallback mode
local lib
local store = {}
local set_i, set_f, set_d, get_i, get_f, get_d
if mode == "ffi" then
    lib = ffi.load("./Resources/plugins/XPLM_64.so")
    ffi.cdef[[
        void mock_set_time(float t); int mock_camera_controlled(void); int mock_camera_duration(void);
        typedef struct { float x, y, z, pitch, heading, roll, zoom; } mock_cam_t;
        int mock_call_camera(mock_cam_t *pos, int losing); void mock_set_ground(float g);
        void mock_set_axis(int i, float v); void mock_set_button(int i, int v);
        void mock_set_wall(float z0, float z1, float h); void mock_set_cloud(int i, float base, float tops, float cover);
        void mock_set_gear(int i, float deploy); void mock_set_tire(int i, float x, float y, float z);
        void mock_set_engine(int i, int running, int starter); void mock_set_engine_at(int i, float x, float y, float z);
        int mock_command(const char *name, int phase); int mock_handlers(const char *name);
        void mock_run_loops(void); int mock_loops(void); int mock_loops_active(void);
        void *XPLMFindDataRef(const char *); int XPLMGetDatai(void *); void XPLMSetDatai(void *, int);
        float XPLMGetDataf(void *); void XPLMSetDataf(void *, float); double XPLMGetDatad(void *);
    ]]
    set_i = function(n, v) lib.XPLMSetDatai(lib.XPLMFindDataRef(n), v) end
    set_f = function(n, v) lib.XPLMSetDataf(lib.XPLMFindDataRef(n), v) end
    get_i = function(n) return lib.XPLMGetDatai(lib.XPLMFindDataRef(n)) end
    get_f = function(n) return lib.XPLMGetDataf(lib.XPLMFindDataRef(n)) end
    get_d = function(n) return lib.XPLMGetDatad(lib.XPLMFindDataRef(n)) end
    -- doubles: the mock has no setter, so write the field through its struct layout
    ffi.cdef("typedef struct { char name[128]; int type; int i; float f; double d; float *vf; int *vi; int n; int readonly; } mock_dr_t;")
    set_d = function(n, v) ffi.cast("mock_dr_t *", lib.XPLMFindDataRef(n)).d = v end
else
    -- FlyWithLua's own wrappers
    local known = {}
    for _, n in ipairs({ "sim/flightmodel/position/local_x", "sim/flightmodel/position/local_y", "sim/flightmodel/position/local_z",
        "sim/flightmodel/position/elevation", "sim/flightmodel/position/psi", "sim/flightmodel/position/theta",
        "sim/flightmodel/position/phi", "sim/flightmodel/position/local_vx", "sim/flightmodel/position/local_vy",
        "sim/flightmodel/position/local_vz", "sim/flightmodel/position/y_agl", "sim/operation/misc/frame_rate_period",
        "sim/graphics/view/pilots_head_x", "sim/graphics/view/pilots_head_y", "sim/graphics/view/pilots_head_z",
        "sim/graphics/view/pilots_head_psi", "sim/graphics/view/pilots_head_the", "sim/graphics/view/pilots_head_phi",
        "sim/aircraft/view/acf_peX", "sim/aircraft/view/acf_peY", "sim/aircraft/view/acf_peZ",
        "sim/aircraft/weight/acf_m_max", "sim/time/paused", "sim/graphics/view/view_type", "sim/graphics/VR/enabled",
        "sim/joystick/joystick_axis_values", "sim/flightmodel/failures/onground_any",
        "sim/flightmodel/forces/g_nrml", "sim/cockpit2/autopilot/servos_on",
        "sim/cockpit/autopilot/autopilot_mode" }) do known[n] = true store[n] = 0 end
    function XPLMFindDataRef(n) if known[n] then return n end return nil end
    function XPLMGetDatai(r) return math.floor(store[r]) end
    function XPLMGetDataf(r) return store[r] end
    function XPLMGetDatad(r) return store[r] end
    function XPLMSetDatai(r, v) store[r] = v end
    function XPLMSetDataf(r, v) store[r] = v end
    function XPLMGetDatavf(r, off, n) local t = {} for i = off, off + n - 1 do t[i] = 0 end return t end
    local btn = {}
    function button(i) return btn[i] == true end
    set_i = function(n, v) store[n] = v end
    set_f = set_i set_d = set_i
    get_i = function(n) return math.floor(store[n]) end
    get_f = function(n) return store[n] end
    get_d = get_f
end

-- view commands change view_type like X-Plane would
local VIEWS = { ["sim/view/chase"] = 1017, ["sim/view/circle"] = 1018, ["sim/view/still_spot"] = 1031,
    ["sim/view/linear_spot"] = 1032, ["sim/view/3d_cockpit_cmnd_look"] = 1026 }
local command_log = {}
local held_commands = {}
function command_begin(c) table.insert(command_log, "begin " .. c) held_commands[c] = true end
function command_end(c) table.insert(command_log, "end " .. c) held_commands[c] = nil end
function command_once(c)
    table.insert(command_log, c)
    if VIEWS[c] then set_i("sim/graphics/view/view_type", VIEWS[c]) end
    -- X-Plane's screenshot, through the handlers on it
    if c == "sim/operation/screenshot" and lib then
        local ran = lib.mock_command(c, 0) == 1
        lib.mock_command(c, 2)
        if ran and harness_xp_screenshot then harness_xp_screenshot() end
    end
end

local function run(list) for _, c in ipairs(list) do local f = assert(loadstring(c)) f() end end

-- aircraft state ----------------------------------------------------------
local T = 0
local ac = { x = 1000, y = 3000, z = -2000, psi = 90, the = 3, phi = 0, vx = 120, vy = 2, vz = 0, agl = 2900,
    onground = false, g = 1 }
local function push_aircraft()
    set_d("sim/flightmodel/position/local_x", ac.x)
    set_d("sim/flightmodel/position/local_y", ac.y)
    set_d("sim/flightmodel/position/local_z", ac.z)
    set_d("sim/flightmodel/position/elevation", ac.y)
    set_f("sim/flightmodel/position/psi", ac.psi)
    set_f("sim/flightmodel/position/theta", ac.the)
    set_f("sim/flightmodel/position/phi", ac.phi)
    set_f("sim/flightmodel/position/local_vx", ac.vx)
    set_f("sim/flightmodel/position/local_vy", ac.vy)
    set_f("sim/flightmodel/position/local_vz", ac.vz)
    set_f("sim/flightmodel/position/y_agl", ac.agl)
    set_i("sim/flightmodel/failures/onground_any", ac.onground and 1 or 0)
    set_f("sim/flightmodel/forces/g_nrml", ac.g)
end

set_f("sim/aircraft/view/acf_peX", -0.55)
set_f("sim/aircraft/view/acf_peY", 2.3)
set_f("sim/aircraft/view/acf_peZ", -16.5)
set_f("sim/graphics/view/pilots_head_x", -0.55)
set_f("sim/graphics/view/pilots_head_y", 2.3)
set_f("sim/graphics/view/pilots_head_z", -16.5)
set_f("sim/aircraft/weight/acf_m_max", 78000)
if mode == "ffi" then
    set_f("mock/camera/focus_distance_m", 500)
    set_i("mock/camera/auto_focus", 1)
    set_f("sim/graphics/scenery/sun_pitch_degrees", 45) -- midday, until the light tests
    set_f("sim/graphics/scenery/sun_heading_degrees", 180)
    -- an A320's gear (down) and engines (running), in metres right, up and aft of its centre
    lib.mock_set_tire(0, 0, -3.6, -11.5)
    lib.mock_set_tire(1, -3.8, -3.6, 1.2)
    lib.mock_set_tire(2, 3.8, -3.6, 1.2)
    for g = 0, 2 do lib.mock_set_gear(g, 1) end
    set_i("sim/aircraft/engine/acf_num_engines", 2)
    lib.mock_set_engine_at(0, -5.75, -2.2, -3.0)
    lib.mock_set_engine_at(1, 5.75, -2.2, -3.0)
    lib.mock_set_engine(0, 1, 0)
    lib.mock_set_engine(1, 1, 0)
end
set_f("sim/operation/misc/frame_rate_period", 1 / 30)
set_i("sim/graphics/view/view_type", 1026)
set_i("sim/cockpit2/autopilot/servos_on", 1) -- the autopilot flying, so auto-start may start
-- half the A320's width and length, as X-Plane gives them (the length with a little added)
set_f("sim/aircraft/view/acf_size_x", 17.9)
set_f("sim/aircraft/view/acf_size_z", 19.6)
push_aircraft()

-- settings from when the script was called cinematic_view.lua
do
    local f = assert(io.open(SCRIPT_DIRECTORY .. "/cinematic_view.ini", "w"))
    f:write("# Cinematic View settings (written by cinematic_view.lua)\njoystick_deadband = 0.031\nsize:Other.acf = 50.0\n"
        .. "window_seat = true\nseat:Test A320.acf = 0.30 2.0\n") -- (from when there were window seat shots)
    f:close()
end

-- load the script ----------------------------------------------------------
local ok, err = pcall(dofile, script)
check(ok, "script loads: " .. tostring(err))
check(commands["FlyWithLua/forza_views/toggle"] ~= nil, "toggle command created")
for _, id in ipairs({ "toggle", "next_shot", "hold", "toggle_afk", "settings" }) do
    check(commands["FlyWithLua/forza_views/" .. id] and command_ends["FlyWithLua/forza_views/" .. id] ~= "",
        id .. " command with press and release")
end
for _, id in ipairs({ "cycle_mode", "zoom_in", "zoom_out" }) do
    check(commands["FlyWithLua/forza_views/" .. id] == nil, "no " .. id .. " command")
end
local macro_count = 0
for name in pairs(macros) do macro_count = macro_count + 1 end
check(macro_count == 1 and macros["Forza Views"] == "ForzaViews_toggle_settings()", "one menu entry, opening the window")
check(#chunks.frame == 1 and #chunks.draw == 2 and #chunks.key == 1 and #chunks.click == 1, "callbacks registered")
for _, l in ipairs(logs) do check(not l:find("copies", 1, true) and not l:find("copy", 1, true), "one copy: no warning about another") end
for _, l in ipairs(logs) do print("log: " .. l) end
do
    local f = io.open(SCRIPT_DIRECTORY .. "/forza_views.ini", "r")
    local new = f and f:read("*a") or ""
    if f then f:close() end
    check(new:find("joystick_deadband = 0.031", 1, true) and new:find("size:Other.acf = 50.0", 1, true),
        "settings from cinematic_view.ini carried over to forza_views.ini:\n" .. new)
    check(new:find("window_seat = true", 1, true) and not new:find("seat:", 1, true), "the old window seat positions dropped")
    check(io.open(SCRIPT_DIRECTORY .. "/cinematic_view.ini", "r") ~= nil, "and the old file left alone")
end

local cam = mode == "ffi" and ffi.new("mock_cam_t") or nil
local function upvalue(f, name)
    for i = 1, 200 do local n, v = debug.getupvalue(f, i) if not n then return nil end if n == name then return v end end
end
local CVt = upvalue(upvalue(ForzaViews_tick, "fn"), "CV")
local per_shot = {}
local shots_seen, shot_log = {}, {}
local function shots_since(i)
    local seen = {}
    for k = i + 1, #shot_log do seen[shot_log[k]] = true end
    return seen
end
-- FlyWithLua passes VKEY as a signed char
local function key(vk, action, mods)
    mods = mods or {}
    VKEY = vk >= 128 and vk - 256 or vk
    CKEY = ""
    SHIFT_KEY, CONTROL_KEY, OPTION_KEY = mods.shift or false, mods.ctrl or false, mods.alt or false
    KEY_ACTION = action
    RESUME_KEY = false
    run(chunks.key)
    return RESUME_KEY
end
local function tap(vk, mods)
    local consumed = key(vk, "pressed", mods)
    key(vk, "released", mods)
    return consumed
end
local function command(id)
    run({ commands["FlyWithLua/forza_views/" .. id] })
    run({ command_ends["FlyWithLua/forza_views/" .. id] })
end
local MODE_BUTTONS = { mixed = "Mixed##mode", outside = "Outside##mode", cockpit = "Inside##mode" }
-- Sets the shots shown. While a cinematic runs, with the window's button;
-- otherwise straight in the settings, since the button would start one.
local function set_mode(m)
    if not CVt.active then
        upvalue(upvalue(upvalue(ForzaViews_build_settings, "fn"), "header"), "settings").mode = m
        return
    end
    local opened = next(windows) == nil
    if opened then command("settings") end
    local w = next(windows)
    imgui_clicks[MODE_BUTTONS[m]] = true
    _G[w.builder](w, 0, 0)
    imgui_clicks = {}
    if opened then command("settings") end
end
local function ini_text()
    local f = io.open(SCRIPT_DIRECTORY .. "/forza_views.ini", "r")
    local text = f and f:read("*a") or ""
    if f then f:close() end
    return text
end
local stats = { shots = {}, cam_frames = 0, cockpit_frames = 0, min_dist = 1e9, max_dist = 0, below_ground = 0,
    too_close = 0, cruise_ground_trackside = 0, focus_frames = 0, focus_off = 0, focus_kept = 0, focus_back = 0,
    overzoom = 0, cockpit_all = 0, head_moved = false, glides = 0, glide_rate = 0, glide_over = 0, glide_jump = 0 }
-- the camera last frame, for following glides
local glide_prev = {}
local S_expected = 2 * 19.6 * 0.95
-- generated shots, as they start
local orbiting_shots, cockpit_shots = {}, {}
-- how fast the picture moves, per kind of shot, only while `measuring`
local measuring, motion, prev = false, {}, nil
-- shots that move their camera round the aircraft, measured like orbiting ones
local ORBIT_LIKE = { orbiting = true, hero = true, crane = true, dolly = true, walkaround = true, formation = true }
local function note_motion(kind, rate, limit)
    local m = motion[kind] or { peak = 0, over = 0, n = 0 }
    motion[kind] = m
    m.n = m.n + 1
    m.peak = math.max(m.peak, rate / limit)
    if rate > limit then m.over = m.over + 1 end
end

local function frame(dt)
    T = T + dt
    if lib then lib.mock_set_time(T) end
    ac.x = ac.x + ac.vx * dt
    ac.y = ac.y + ac.vy * dt
    ac.z = ac.z + ac.vz * dt
    push_aircraft()
    run(chunks.frame)
    if lib then lib.mock_run_loops() end
    if CVt.shot and CVt.shot ~= shot_log.last then
        shots_seen[CVt.shot.def.id] = true
        table.insert(shot_log, CVt.shot.def.id)
        shot_log.last = CVt.shot
        if CVt.shot.def.kind == "cockpit" then table.insert(cockpit_shots, CVt.shot) end
    end
    if lib and lib.mock_camera_controlled() ~= 0 then
        local r = lib.mock_call_camera(cam, 0)
        if r == 1 then
            stats.cam_frames = stats.cam_frames + 1
            for _, f in ipairs({ "x", "y", "z", "heading", "pitch", "roll", "zoom" }) do
                check(finite(cam[f]), "camera " .. f .. " finite")
            end
            local d = math.sqrt((cam.x - ac.x) ^ 2 + (cam.y - ac.y) ^ 2 + (cam.z - ac.z) ^ 2)
            stats.min_dist = math.min(stats.min_dist, d)
            stats.max_dist = math.max(stats.max_dist, d)
            if cam.y < ac.y - ac.agl + 0.5 then stats.below_ground = stats.below_ground + 1 end
            local h, p = math.rad(cam.heading), math.rad(cam.pitch)
            local fx, fy, fz = math.cos(p) * math.sin(h), math.sin(p), -math.cos(p) * math.cos(h)
            -- (a close camera looks at, and focuses on, a part of the aircraft rather than its centre)
            local close = CVt.shot and CVt.shot.aim_x and CVt.shot
            local tx, ty, tz = ac.x, ac.y, ac.z
            if close then tx, ty, tz = close.aim_x, close.aim_y, close.aim_z end
            local td = math.sqrt((tx - cam.x) ^ 2 + (ty - cam.y) ^ 2 + (tz - cam.z) ^ 2)
            local dx, dy, dz = (tx - cam.x) / td, (ty - cam.y) / td, (tz - cam.z) / td
            local ang = math.deg(math.acos(math.max(-1, math.min(1, fx * dx + fy * dy + fz * dz))))
            local id = CVt.shot and CVt.shot.def.id or "?"
            local ps = per_shot[id] or { n = 0, ang = 0, dmin = 1e9, dmax = 0, zmax = 0, rollmax = 0 }
            per_shot[id] = ps
            ps.n = ps.n + 1
            local shot_zoom = cam.zoom / CVt.user_zoom -- framing as the shot set it, before + and -
            ps.ang = math.max(ps.ang, ang * shot_zoom)
            ps.dmin, ps.dmax = math.min(ps.dmin, d), math.max(ps.dmax, d)
            ps.zmax = math.max(ps.zmax, cam.zoom)
            ps.rollmax = math.max(ps.rollmax, math.abs(cam.roll))
            check(shot_zoom >= 0.64 and shot_zoom <= 10.01 and cam.zoom >= 0.4 and cam.zoom <= 30.01, "zoom in range " .. cam.zoom)
            -- past 4x, + and - never make the aircraft more than three times the picture's width
            if CVt.user_zoom > 4.0001 and CVt.size * cam.zoom / (2 * d * math.tan(math.rad(30))) > 3.05 then
                stats.overzoom = stats.overzoom + 1
            end
            if d < 0.65 * CVt.size + 2 - 0.5 and not (CVt.shot and CVt.shot.def.close) then stats.too_close = stats.too_close + 1 end
            if mode == "ffi" then
                stats.focus_frames = stats.focus_frames + 1
                if math.abs(get_f("mock/camera/focus_distance_m") - math.max(td, 1)) > 0.05 * td + 0.5 then stats.focus_off = stats.focus_off + 1 end
                if get_i("mock/camera/auto_focus") ~= 0 then stats.focus_kept = stats.focus_kept + 1 end
            end
            local sh = CVt.shot
            if sh and sh.def.id == "orbiting" and sh.inited and not sh.counted then
                sh.counted = true
                table.insert(orbiting_shots, sh)
            end
            if sh and sh.def.id == "trackside" and CVt.phase == "cruise" and sh.ground then
                stats.cruise_ground_trackside = stats.cruise_ground_trackside + 1
            end
            -- how fast the picture moves: an orbiting camera going round the
            -- aircraft, a trackside camera turning, both magnified by zoom
            -- glides: the camera flies on from where it was, round the aircraft at
            -- the glide pace (in the frame that turns with its track), no jumps
            do
                local track = math.sqrt(ac.vx * ac.vx + ac.vz * ac.vz) > 3 and math.deg(math.atan2(ac.vx, -ac.vz)) or ac.psi
                local th = math.rad(track)
                local gx, gz = cam.x - ac.x, cam.z - ac.z
                local rr, ra, ru = gx * math.cos(th) + gz * math.sin(th), -gx * math.sin(th) + gz * math.cos(th), cam.y - ac.y
                local rl = math.sqrt(rr * rr + ra * ra + ru * ru)
                local gliding = CVt.glide ~= nil and CVt.glide.dur ~= nil
                local q = glide_prev
                -- (a glide's own frames, from the old shot's last, to the new shot's first after it:
                -- not a cut that ends one early, on a change of mode, say)
                if (gliding or (q.gliding and q.shot == CVt.shot)) and q.rl and math.abs(q.T - (T - dt)) < 1e-6 then
                    local dot = (rr * q.rr + ru * q.ru + ra * q.ra) / (rl * q.rl)
                    local rate = math.deg(math.acos(math.max(-1, math.min(1, dot)))) / dt
                    local limit = 40 * CVt.shot.pace * 1.6 + 5
                    stats.glide_rate = math.max(stats.glide_rate, rate / limit)
                    if rate > limit then stats.glide_over = stats.glide_over + 1 end
                    stats.glide_jump = math.max(stats.glide_jump, math.abs(math.log(rl / q.rl)))
                end
                if gliding and CVt.glide ~= q.glide then stats.glides = stats.glides + 1 end
                glide_prev = { rr = rr, ru = ru, ra = ra, rl = rl, T = T, gliding = gliding,
                    glide = gliding and CVt.glide or q.glide, shot = CVt.shot }
            end
            if measuring and sh and prev and prev.shot == sh and T - sh.t0 > 0.2 and not (CVt.glide and CVt.glide.dur) then
                if ORBIT_LIKE[sh.def.id] then
                    local a = math.rad(-sh.hdg)
                    local rx, ry, rz = cam.x - ac.x, cam.y - ac.y, cam.z - ac.z
                    rx, rz = rx * math.cos(a) + rz * math.sin(a), -rx * math.sin(a) + rz * math.cos(a)
                    local len = math.sqrt(rx * rx + ry * ry + rz * rz)
                    rx, ry, rz = rx / len, ry / len, rz / len
                    if prev.rx then
                        local dot = math.max(-1, math.min(1, rx * prev.rx + ry * prev.ry + rz * prev.rz))
                        local rate = math.deg(math.acos(dot)) / dt * shot_zoom
                        note_motion(sh.def.id, rate, 5 * sh.pace * 1.5 + 1)
                    end
                    prev.rx, prev.ry, prev.rz = rx, ry, rz
                elseif sh.def.id == "trackside" then
                    local dh = ((cam.heading - prev.h + 180) % 360) - 180
                    local rate = math.sqrt(dh * dh + (cam.pitch - prev.p) ^ 2) / dt * shot_zoom
                    note_motion("trackside", rate, sh.pan_cap * 1.5 + 2)
                elseif sh.def.id == "spotter" then
                    -- (the true angle the look turns through, the camera looking almost straight up at times)
                    local function look(hd, pt)
                        local h, p = math.rad(hd), math.rad(pt)
                        return math.cos(p) * math.sin(h), math.sin(p), -math.cos(p) * math.cos(h)
                    end
                    local ax, ay, az = look(cam.heading, cam.pitch)
                    local bx, by, bz = look(prev.h, prev.p)
                    local rate = math.deg(math.acos(math.max(-1, math.min(1, ax * bx + ay * by + az * bz)))) / dt * shot_zoom
                    note_motion("spotter", rate, sh.pan_cap * 1.5 + 2)
                end
            end
            if not prev or prev.shot ~= sh then prev = { shot = sh } end
            prev.h, prev.p = cam.heading, cam.pitch
        end
    end
    -- and back to X-Plane's own focus whenever the camera isn't ours
    if mode == "ffi" and (not CVt.shot or CVt.shot.def.kind ~= "outside") and lib.mock_camera_controlled() == 0 then
        if get_i("mock/camera/auto_focus") ~= 1 or math.abs(get_f("mock/camera/focus_distance_m") - 500) > 1e-3 then
            stats.focus_back = stats.focus_back + 1
        end
    end
    -- cockpit shots, all through
    if CVt.active and get_i("sim/graphics/view/view_type") == 1026 then
        stats.cockpit_all = stats.cockpit_all + 1
        if math.abs(get_f("sim/graphics/view/pilots_head_psi")) > 1 then stats.head_moved = true end
    end
    local strings_before = #drawn.strings
    in_draw = true
    run(chunks.draw)
    in_draw = false
    drawn.last_strings = #drawn.strings - strings_before
end

local function seconds(n, dt) dt = dt or 1 / 30 for _ = 1, math.floor(n / dt + 0.5) do frame(dt) end end

-- 1. nothing happens before the timeout
seconds(60)
check(not drawn.strings[1], "nothing drawn while idle")
check(lib == nil or lib.mock_camera_controlled() == 0, "camera untouched while idle")

-- 2. mouse movement resets the idle timer
MOUSE_X = 530
seconds(1)
seconds(100)
check(get_i("sim/graphics/view/view_type") == 1026, "still in cockpit at 101 s after input")

-- 3. AFK start after 120 s of no input
seconds(25)
local started_view = get_i("sim/graphics/view/view_type")
local saw_letterbox = drawn.rects > 0
check(saw_letterbox, "letterbox drawn once active")

-- run a long cinematic and record what happens
local head_moved = false
check(CVt.shot and CVt.shot.pace == 0.5 and CVt.shot.pan == 0.5, "camera and panning speeds start at 0.5")
measuring = true
for i = 1, 30 * 240 do
    frame(1 / 30)
    local vt = get_i("sim/graphics/view/view_type")
    if vt == 1026 then
        local psi = get_f("sim/graphics/view/pilots_head_psi")
        if math.abs(psi) > 1 then head_moved = true end
        stats.cockpit_frames = stats.cockpit_frames + 1
    end
    -- bank and climb now and then
    ac.phi = 30 * math.sin(T * 0.05)
    ac.psi = (ac.psi + 0.02) % 360
end
measuring = false
local n = 0
for _ in pairs(shots_seen) do n = n + 1 end
print(string.format("cam frames %d, cockpit frames %d, camera distance %.1f..%.1f m (span %.1f), below ground %d, distinct shots %d",
    stats.cam_frames, stats.cockpit_frames, stats.min_dist, stats.max_dist, S_expected, stats.below_ground, n))
if mode == "ffi" then
    check(stats.cam_frames > 1000, "outside shots drove the camera")
    check(stats.too_close == 0, "cameras stay outside the aircraft's clearance: " .. stats.too_close .. " frames inside")
    for kind, m in pairs(motion) do
        print(string.format("  %s motion: peak %.2f of the limit over %d frames", kind, m.peak, m.n))
        check(m.over == 0, kind .. " shots move within the camera speed limit (peak " .. m.peak .. ")")
    end
    check(motion.orbiting, "orbiting motion measured")
    check(stats.focus_frames > 1000 and stats.focus_off == 0, "outside shots focus on the aircraft (" .. stats.focus_off .. " frames off)")
    check(stats.focus_kept == 0, "X-Plane's auto-focus is paused during outside shots")
    check(stats.focus_back == 0, "and X-Plane's focus settings are back otherwise (" .. stats.focus_back .. " frames not)")
    local found_log = false
    for _, l in ipairs(logs) do if l:find("focusing outside shots with mock/camera/focus_distance_m, pausing mock/camera/auto_focus", 1, true) then found_log = true end end
    check(found_log, "the focus settings it found are logged")
    check(lib.mock_camera_duration() == 0 or lib.mock_camera_duration() == 2, "camera controlled forever mode")
else
    local builtin = 0
    for _, c in ipairs(command_log) do if c == "sim/view/circle" or c == "sim/view/still_spot" or c == "sim/view/linear_spot" then builtin = builtin + 1 end end
    check(builtin > 0, "fallback used built-in views")
    -- in X-Plane's own views the wheel runs X-Plane's zoom, like + and -
    set_mode("outside")
    local tries = 0
    while not (CVt.active and CVt.shot and CVt.shot.def.kind == "builtin") and tries < 600 do
        frame(1 / 30)
        tries = tries + 1
    end
    check(CVt.shot and CVt.shot.def.kind == "builtin", "a built-in view running")
    MOUSE_WHEEL_CLICKS, MOUSE_WHEEL_NUMBER, RESUME_MOUSE_WHEEL = 1, 0, false
    run(chunks.wheel)
    check(RESUME_MOUSE_WHEEL == true and held_commands["sim/general/zoom_in"], "the wheel zooms X-Plane's own views")
    seconds(0.5)
    check(not held_commands["sim/general/zoom_in"] and CVt.active, "for a moment, without ending the cinematic")
    set_mode("mixed")
end
check(stats.below_ground == 0, "camera never below ground")
local view_commands = {}
for _, c in ipairs(command_log) do if c:find("^sim/view/") then view_commands[c] = (view_commands[c] or 0) + 1 end end
check(not view_commands["sim/view/3d_cockpit_cmnd_look"], "the cockpit view is set directly, not with its command")
for c, count in pairs(view_commands) do check(count == 1, c .. " used once, to learn its view number, then set directly: " .. count) end
if mode == "ffi" then
    seconds(2)
    check(ini_text():find("chase_view = 1017", 1, true), "the chase view number is remembered")
end
check(stats.cruise_ground_trackside == 0, "no ground-level trackside shots in cruise")
check(#drawn.strings == 0, "no text drawn during the cinematic")

-- 4. a key press ends the AFK cinematic and restores view and head
check(not tap(0x41), "an ordinary key goes on to X-Plane")
seconds(0.5)
check(get_i("sim/graphics/view/view_type") == 1026, "back in the 3D cockpit after key press: " .. get_i("sim/graphics/view/view_type"))
check(math.abs(get_f("sim/graphics/view/pilots_head_psi")) < 1e-3 and math.abs(get_f("sim/graphics/view/pilots_head_x") + 0.55) < 1e-3, "head restored")
check(lib == nil or lib.mock_camera_controlled() == 0, "camera released after exit")
seconds(2)
-- bars slide out then nothing more is drawn
local r1 = drawn.rects
seconds(2)
check(drawn.rects == r1, "nothing drawn once stopped")

-- 5. manual start: input doesn't end it; toggling does
run({ commands["FlyWithLua/forza_views/toggle"] })
seconds(3)
MOUSE_X = MOUSE_X + 50
tap(0x41)
seconds(3)
local active_after_input = false
-- active if the letterbox is still being drawn
local r2 = drawn.rects seconds(0.5) active_after_input = drawn.rects > r2
check(active_after_input, "manual cinematic survives input")
run({ commands["FlyWithLua/forza_views/next_shot"] })
seconds(2)
run({ commands["FlyWithLua/forza_views/toggle"] })
seconds(3)
local r3 = drawn.rects seconds(1)
check(drawn.rects == r3, "manual cinematic stops on toggle")
check(get_i("sim/graphics/view/view_type") == 1026, "view restored after manual stop")

-- 6. user picks another view during a cinematic: stop and leave them there
run({ commands["FlyWithLua/forza_views/toggle"] })
seconds(5)
set_i("sim/graphics/view/view_type", 1000) -- e.g. the 2D panel
seconds(1)
check(get_i("sim/graphics/view/view_type") == 1000, "user's view choice kept")
local r4 = drawn.rects seconds(2)
check(drawn.rects == r4, "cinematic stopped after the user picked a view")

-- 7. another plugin takes the camera
if lib then
    set_mode("outside")
    run({ commands["FlyWithLua/forza_views/toggle"] })
    seconds(3)
    check(lib.mock_camera_controlled() ~= 0, "outside-only mode holds the camera")
    lib.mock_call_camera(nil, 1) -- losing control
    seconds(1)
    check(lib.mock_camera_controlled() == 0, "doesn't fight for the camera")
    local r5 = drawn.rects seconds(2)
    check(drawn.rects == r5, "cinematic stopped after losing the camera")
    set_mode("mixed")
end

-- 8. a stalled script hands the camera back (heartbeat)
if lib then
    set_mode("outside")
    run({ commands["FlyWithLua/forza_views/toggle"] })
    seconds(3)
    T = T + 5 lib.mock_set_time(T)
    local r = lib.mock_call_camera(cam, 0)
    check(r == 0, "camera callback lets go when the script stops ticking")
    seconds(1)
    check(lib.mock_camera_controlled() ~= 0, "camera taken back once ticking resumes")
    run({ commands["FlyWithLua/forza_views/toggle"] })
    seconds(1)
    set_mode("mixed")
end

-- 9. ground: on a runway at takeoff speed, camera stays above ground
ac.y, ac.agl, ac.vy, ac.the, ac.phi, ac.onground = 2.5, 2.5, 0, 0, 0, true
if lib then lib.mock_set_ground(0) end
stats.below_ground = 0
run({ commands["FlyWithLua/forza_views/toggle"] })
seconds(120)
run({ commands["FlyWithLua/forza_views/toggle"] })
check(stats.below_ground == 0, "camera above ground on the runway")

-- 10. parked and paused: no flyby, still works
ac.vx, ac.vy, ac.vz = 0, 0, 0
set_i("sim/time/paused", 1)
run({ commands["FlyWithLua/forza_views/toggle"] })
local before = #shot_log
seconds(90)
local parked_shots = shots_since(before)
check(not parked_shots.trackside and not parked_shots.xp_spot, "no trackside shots while parked")
run({ commands["FlyWithLua/forza_views/toggle"] })
-- 10a. it doesn't start by itself while paused
MOUSE_X = MOUSE_X + 40
seconds(1)
seconds(150)
check(not CVt.active, "no auto-start while paused")
set_i("sim/time/paused", 0)
seconds(2)
check(CVt.active and CVt.reason == "afk", "but starts once unpaused")
tap(0x41)
seconds(1)
check(not CVt.active, "and a key ends it")

-- 10b. part shots (the nose, a wing, an engine...) and the one from below come
-- up like any other shot, and nothing the aircraft does cuts to them
if lib then
    local tick_fn = upvalue(ForzaViews_tick, "fn")
    local Mt, cut_to = upvalue(tick_fn, "M"), upvalue(tick_fn, "cut_to")
    local pick_outside = upvalue(upvalue(upvalue(tick_fn, "next_shot"), "pick_shot"), "pick_outside")
    local kinds = {}
    local SH = upvalue(pick_outside, "SHOTS")
    for _, m in ipairs(SH.flight) do kinds[m.def.id] = m.def end
    for _, d in ipairs(SH.whole) do if not d.rear then kinds[d.id] = d end end
    kinds.hero = SH.hero
    local parts, part_ids = {}, {}
    for _, d in ipairs(SH.parts) do
        parts[d.id .. "/" .. d.spot] = d
        part_ids[d.id] = (part_ids[d.id] or 0) + 1
    end
    check(kinds.below and #SH.parts >= 13 and part_ids.nose and part_ids.wing and part_ids.engine and part_ids.gear
        and part_ids.tail and part_ids.side, "at least 13 part shots, of the nose, wings, engines, gear, tail and fuselage, and the one from below")

    local function world(x, y, z)
        local wx, wy, wz = Mt.body_to_world(x, y, z, ac.psi, ac.the, ac.phi)
        return ac.x + wx, ac.y + wy, ac.z + wz
    end
    local function dist3(ax, ay, az, bx, by, bz) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2) end
    -- how far a point is from the middle of the picture, in degrees
    local function off_centre(px, py, pz)
        local h, p = math.rad(cam.heading), math.rad(cam.pitch)
        local fx, fy, fz = math.cos(p) * math.sin(h), math.sin(p), -math.cos(p) * math.cos(h)
        local d = dist3(px, py, pz, cam.x, cam.y, cam.z)
        return math.deg(math.acos(math.max(-1, math.min(1, ((px - cam.x) * fx + (py - cam.y) * fy + (pz - cam.z) * fz) / d))))
    end
    -- cuts to a shot and measures the worst of measure() over 3 s of it
    local function try(def, measure)
        cut_to(def)
        local worst = { n = 0 }
        for _ = 1, 30 * 3 do
            frame(1 / 30)
            if CVt.shot and CVt.shot.def == def and lib.mock_camera_controlled() ~= 0 then
                worst.n = worst.n + 1
                for k, v in pairs(measure(CVt.shot)) do worst[k] = math.max(worst[k] or -1e9, v) end
            end
        end
        return worst
    end
    local S = CVt.size
    -- how far what it looks at is from the nearest of a part's places
    local function nearest(sh, places)
        local best = 1e9
        for _, q in ipairs(places) do best = math.min(best, dist3(sh.aim_x, sh.aim_y, sh.aim_z, world(q[1], q[2], q[3]))) end
        return best
    end
    local LEGS, ENGINES = { { -3.8, -3.6, 1.2 }, { 3.8, -3.6, 1.2 }, { 0, -3.6, -11.5 } }, { { -5.75, -2.2, -3 }, { 5.75, -2.2, -3 } }
    local function part_measure(places)
        return function(sh)
            return { dist = dist3(cam.x, cam.y, cam.z, sh.aim_x, sh.aim_y, sh.aim_z), off = off_centre(sh.aim_x, sh.aim_y, sh.aim_z),
                at = places and nearest(sh, places) or 0, low = -cam.y }
        end
    end
    local function below()
        local fx, fz = math.sin(math.rad(90)), -math.cos(math.rad(90)) -- along the track
        return { ahead = (cam.x - ac.x) * fx + (cam.z - ac.z) * fz, above = cam.y - ac.y,
            roll = math.abs(cam.roll), off = off_centre(ac.x, ac.y, ac.z) }
    end

    -- in the air, banked
    ac.x, ac.z, ac.y, ac.agl, ac.vx, ac.vy, ac.vz, ac.the, ac.phi, ac.psi, ac.onground = 0, 0, 300, 300, 70, 0, 0, 2, 30, 90, false
    set_mode("outside")
    command("toggle")
    seconds(3)
    for name, def in pairs(parts) do
        local places = def.id == "gear" and LEGS or def.id == "engine" and ENGINES or nil
        for _ = 1, 3 do
            local w = try(def, part_measure(places))
            check(w.n > 80 and (w.off or 1e9) < 1 and w.dist < 1.1 * S, name .. " shot: close, looking at it: "
                .. string.format("%d frames, %.2f deg off, %.1f m", w.n, w.off or -1, w.dist or -1))
            check(w.at < (places == ENGINES and 5 or 3), name .. " shot: at the right part: " .. w.at .. " m from it")
        end
    end
    for _ = 1, 3 do
        local b = try(kinds.below, below)
        check((b.ahead or 1) < 0 and (b.above or 1) < -1, "below shot: from behind and below")
        check((b.roll or 1) < 0.01 and (b.off or 1e9) < 1, "below shot: the camera level, the aircraft in the middle, banked")
    end
    -- the camera and what it looks at both glide along the airframe, already
    -- moving at the cut and still moving at the end; held, they come to rest
    do
        local begin_shot = upvalue(cut_to, "begin_shot")
        local function body_of(x, y, z)
            local v = { x - ac.x, y - ac.y, z - ac.z }
            local out = {}
            for i, e in ipairs({ { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }) do
                local ex, ey, ez = Mt.body_to_world(e[1], e[2], e[3], ac.psi, ac.the, ac.phi)
                out[i] = v[1] * ex + v[2] * ey + v[3] * ez
            end
            return out
        end
        local function moved(a, b) return dist3(a[1], a[2], a[3], b[1], b[2], b[3]) end
        for name, def in pairs(parts) do
            CVt.trans, CVt.reel = nil, nil
            begin_shot(def, 5.5)
            CVt.hold = true
            local sh, cams, aims = CVt.shot, {}, {}
            for i = 1, 30 * 20 do
                frame(1 / 30)
                cams[i], aims[i] = body_of(cam.x, cam.y, cam.z), body_of(sh.aim_x, sh.aim_y, sh.aim_z)
            end
            CVt.hold = false
            -- (over a second each, the first starting two frames after the cut)
            local first, middle, last = moved(cams[2], cams[32]), moved(cams[65], cams[95]), moved(cams[130], cams[160])
            check(sh.def == def and moved(cams[2], cams[160]) > 0.25 and moved(aims[2], aims[160]) > 0.04, string.format(
                "%s shot: both the camera (%.2f m) and what it looks at (%.2f m) glide", name, moved(cams[2], cams[160]), moved(aims[2], aims[160])))
            check(math.abs(first / middle - 1) < 0.1 and math.abs(last / middle - 1) < 0.1, string.format(
                "%s shot: at a steady speed from cut to cut (%.2f, %.2f, %.2f m/s)", name, first, middle, last))
            check(moved(cams[560], cams[600]) < 0.02 * moved(cams[2], cams[160]), name .. " shot: held, it comes to rest")
            -- the camera speed setting's limit: how far it goes round what it looks at
            local d = dist3(cams[80][1], cams[80][2], cams[80][3], aims[80][1], aims[80][2], aims[80][3])
            check(math.deg(middle / d) <= 5 * sh.pace * 1.25 * 1.15, name .. " shot: within the camera speed: " .. math.deg(middle / d))
        end
    end
    -- parked
    ac.y, ac.agl, ac.vx, ac.vy, ac.vz, ac.the, ac.phi, ac.onground = 2.5, 2.5, 0, 0, 0, 0, 0, true
    seconds(2)
    for name, def in pairs(parts) do
        local w = try(def, part_measure())
        check(w.n == 0 or w.low <= -0.79, name .. " shot: the camera stays above the ground")
    end

    -- the gear and flaps moving, a steep turn, an engine starting: none cuts the shot short
    ac.y, ac.agl, ac.vx, ac.onground = 300, 300, 70, false
    local waited = 0
    repeat frame(1 / 30) waited = waited + 1 until (CVt.shot and T - CVt.shot.t0 < 0.1) or waited > 30 * 30
    local running = CVt.shot
    lib.mock_set_engine(1, 0, 0)
    for i = 1, 30 * 3 do
        for g = 0, 2 do lib.mock_set_gear(g, math.max(0, 1 - i / 60)) end
        set_f("sim/flightmodel2/controls/flap1_deploy_ratio", math.min(0.25, i / 240))
        ac.phi = 35
        if i == 10 then lib.mock_set_engine(1, 0, 1) end
        if i == 40 then lib.mock_set_engine(1, 1, 0) end
        frame(1 / 30)
    end
    check(CVt.shot == running, "nothing the aircraft does cuts to a shot")
    for g = 0, 2 do lib.mock_set_gear(g, 1) end
    set_f("sim/flightmodel2/controls/flap1_deploy_ratio", 0)
    command("toggle")
    ac.x, ac.z, ac.vx, ac.vz, ac.psi, ac.phi = 0, 0, 75, 0, 90, 0

    -- 10d. low and level: trackside cameras on the ground (generated at random, so fly until some come up)
    ac.y, ac.agl, ac.vy, ac.the, ac.onground = 200, 200, 0, 0, false
    set_mode("outside")
    command("toggle")
    local ground_frames, ground_high = 0, 0
    measuring = true
    for _ = 1, 30 * 900 do
        frame(1 / 30)
        local sh = CVt.shot
        if sh and sh.def.id == "trackside" and sh.ground and lib.mock_camera_controlled() ~= 0 then
            ground_frames = ground_frames + 1
            if cam.y > 3.5 then ground_high = ground_high + 1 end
        end
        if ground_frames > 600 then break end
    end
    measuring = false
    check(ground_frames > 0, "trackside cameras on the ground come up flying low")
    check(ground_high == 0, "and stand on the ground")
    check(motion.trackside and motion.trackside.over == 0, "trackside cameras turn within the camera speed limit")
    -- a trackside camera far off: + zooms on past 4x until the aircraft fills the picture
    local function cam_dist() return math.sqrt((cam.x - ac.x) ^ 2 + (cam.y - ac.y) ^ 2 + (cam.z - ac.z) ^ 2) end
    for _ = 1, 30 * 600 do
        frame(1 / 30)
        local sh = CVt.shot
        if sh and sh.def.id == "trackside" and T - sh.t0 < 0.5 and lib.mock_camera_controlled() ~= 0 and cam_dist() > 250 then break end
    end
    local far_shot = CVt.shot
    check(far_shot and far_shot.def.id == "trackside" and cam_dist() > 250, "a far-off trackside camera to zoom on")
    local far_zoom, far_fill, far_cam, held_for = 0, 0, 0, 0
    key(0xB0, "pressed")
    for _ = 1, 30 * 4 do
        frame(1 / 30)
        key(0xB0, "released") -- key repeats, as FlyWithLua reports them
        if CVt.shot == far_shot and lib.mock_camera_controlled() ~= 0 then
            held_for = held_for + 1 / 30
            far_zoom = math.max(far_zoom, CVt.user_zoom)
            far_fill = CVt.size * cam.zoom / (2 * cam_dist() * math.tan(math.rad(30)))
            far_cam = cam.zoom
        end
    end
    seconds(1)
    print(string.format("  far-off zoom: + to %.1fx (camera %.1fx), aircraft %.2f of the picture's width after %.1f s", far_zoom, far_cam, far_fill, held_for))
    check(held_for > 2.5 and (far_fill > 0.9 or far_cam > 29.5),
        string.format("held long enough, the aircraft fills the picture (%.2f) or the zoom reaches 30x (%.1f)", far_fill, far_cam))
    command("toggle")

    -- 10e. a ridge beside the flight path: terrain never hides the aircraft for long
    ac.x, ac.z, ac.y, ac.agl, ac.vx, ac.vy, ac.vz, ac.the, ac.phi, ac.psi, ac.onground = 0, 0, 200, 200, 75, 0, 0, 0, 0, 90, false
    lib.mock_set_wall(-185, -150, 500)
    -- whether the line from a camera to a point crosses the ridge below its crest
    local function ridge_hides(cx, cy, cz, tx, ty, tz)
        if math.abs(tz - cz) < 1e-6 then return cz > -185 and cz < -150 and math.min(cy, ty) < 500 end
        local ka, kb = (-185 - cz) / (tz - cz), (-150 - cz) / (tz - cz)
        if ka > kb then ka, kb = kb, ka end
        ka, kb = math.max(ka, 0), math.min(kb, 1)
        if ka >= kb then return false end
        return math.min(cy + (ty - cy) * ka, cy + (ty - cy) * kb) < 500
    end
    command("toggle")
    local outside_frames, hidden_frames, hidden_run, hidden_worst, ridge_trackside = 0, 0, 0, 0, 0
    for i = 1, 30 * 1800 do
        if i > 30 * 360 and ridge_trackside > 0 then break end -- (on until a trackside camera has come up)
        frame(1 / 30)
        if lib.mock_camera_controlled() ~= 0 and CVt.shot and CVt.shot.def.kind == "outside" then
            outside_frames = outside_frames + 1
            if ridge_hides(cam.x, cam.y, cam.z, ac.x, ac.y + 0.1 * CVt.size + 1, ac.z) then
                hidden_frames = hidden_frames + 1
                hidden_run = hidden_run + 1 / 30
                hidden_worst = math.max(hidden_worst, hidden_run)
            else
                hidden_run = 0
            end
            if CVt.shot.def.id == "trackside" then ridge_trackside = ridge_trackside + 1 end
        else
            hidden_run = 0
        end
    end
    command("toggle")
    lib.mock_set_wall(0, 0, 0)
    print(string.format("  ridge: aircraft hidden %d of %d outside frames, longest %.2f s; trackside frames %d",
        hidden_frames, outside_frames, hidden_worst, ridge_trackside))
    check(hidden_worst < 1.5, "terrain never hides the aircraft for long: " .. hidden_worst .. " s")
    check(hidden_frames < 0.03 * outside_frames, "nor often: " .. hidden_frames .. " of " .. outside_frames .. " frames")
    check(ridge_trackside > 0, "trackside cameras still find spots that see it")

    -- 10f. golden hour: cameras line up with the low sun
    set_f("sim/graphics/scenery/sun_pitch_degrees", 6)
    set_f("sim/graphics/scenery/sun_heading_degrees", 250)
    ac.x, ac.z, ac.y, ac.agl, ac.vx, ac.vy, ac.vz, ac.the, ac.phi, ac.psi, ac.onground = 0, 0, 3000, 3000, 120, 0, 0, 2, 0, 90, false
    local sun_r, sun_e = math.rad(250), math.rad(6)
    local sx, sy, sz = math.cos(sun_e) * math.sin(sun_r), math.sin(sun_e), -math.cos(sun_e) * math.cos(sun_r)
    -- whether the sun is in the picture, inside the letterbox
    local function sun_in_picture()
        local h, p = math.rad(cam.heading), math.rad(cam.pitch)
        local fx, fy, fz = math.cos(p) * math.sin(h), math.sin(p), -math.cos(p) * math.cos(h)
        local rx, ry, rz = math.cos(h), 0, math.sin(h)
        local ux, uy, uz = ry * fz - rz * fy, rz * fx - rx * fz, rx * fy - ry * fx
        local f = sx * fx + sy * fy + sz * fz
        if f <= 0 then return false end
        local across, up = (sx * rx + sy * ry + sz * rz) / f, (sx * ux + sy * uy + sz * uz) / f
        local t = math.tan(math.rad(30)) / cam.zoom
        return math.abs(across) < t and math.abs(up) < t / 2.39
    end
    command("toggle")
    local golden = { shots = 0, into = 0, lit = 0, into_frames = 0, sun_seen = 0, lit_frames = 0, lit_ok = 0 }
    for _ = 1, 30 * 1600 do -- (long enough for some 50 shots: with fewer, chance alone can miss the share)
        frame(1 / 30)
        local sh = CVt.shot
        if sh and (sh.def.id == "orbiting" or sh.def.id == "hero") and sh.inited and not sh.golden then
            sh.golden = true
            golden.shots = golden.shots + 1
            if sh.light == "into_sun" then golden.into = golden.into + 1 elseif sh.light == "lit" then golden.lit = golden.lit + 1 end
        end
        -- (once any glide in has arrived: on the way the camera isn't lined up yet)
        if sh and sh.light and lib.mock_camera_controlled() ~= 0 and T - sh.t0 > 0.1 and not (CVt.glide and CVt.glide.dur) then
            if sh.light == "into_sun" then
                golden.into_frames = golden.into_frames + 1
                if sun_in_picture() then golden.sun_seen = golden.sun_seen + 1 end
            else
                golden.lit_frames = golden.lit_frames + 1
                local b = math.deg(math.atan2(cam.x - ac.x, -(cam.z - ac.z)))
                if math.abs(((b - 250 + 180) % 360) - 180) < 60 then golden.lit_ok = golden.lit_ok + 1 end
            end
        end
    end
    command("toggle")
    print(string.format("  golden hour: %d orbiting shots, %d into the sun (sun in the picture %d of %d frames), %d lit by it",
        golden.shots, golden.into, golden.sun_seen, golden.into_frames, golden.lit))
    local lined = (golden.into + golden.lit) / math.max(golden.shots, 1)
    check(golden.shots >= 12 and golden.into > 0 and golden.lit > 0, "golden hour: shots into the sun and lit by it")
    check(lined > 0.35 and lined < 0.9, "most, not all, line up with the sun: " .. lined)
    check(golden.sun_seen > 0.8 * golden.into_frames, "looking into the sun, it's in the picture")
    check(golden.lit_ok > 0.9 * golden.lit_frames, "lit shots have the sun behind the camera")

    -- 10g. night: close shots, few distant ones
    local pick_outside = upvalue(upvalue(upvalue(upvalue(ForzaViews_tick, "fn"), "next_shot"), "pick_shot"), "pick_outside")
    local function outside_mix()
        CVt.recent, CVt.prefer_close = {}, false
        local n = { orbiting = 0, trackside = 0, mounted = 0 }
        for _ = 1, 3000 do
            local def = pick_outside({ phase = "cruise", gs = 120, agl = 3000, vy = 0, paused = false })
            n[def.id] = (n[def.id] or 0) + 1
        end
        return n.trackside / 3000, n.mounted / 3000
    end
    set_f("sim/graphics/scenery/sun_pitch_degrees", -20)
    frame(1 / 30)
    local night_track, night_mounted = outside_mix()
    set_f("sim/graphics/scenery/sun_pitch_degrees", 45)
    frame(1 / 30)
    local day_track, day_mounted = outside_mix()
    print(string.format("  trackside / mounted shots: by day %.2f / %.2f, at night %.2f / %.2f", day_track, day_mounted, night_track, night_mounted))
    check(night_track < 0.6 * day_track, "fewer distant trackside shots at night")
    check(night_mounted > 1.5 * day_mounted, "more close mounted ones")
    set_f("sim/graphics/scenery/sun_pitch_degrees", -20)
    command("toggle")
    local night_orbits, night_wide = 0, 0
    for _ = 1, 30 * 400 do
        frame(1 / 30)
        local sh = CVt.shot
        if sh and (sh.def.id == "orbiting" or sh.def.id == "hero") and sh.inited and not sh.night_seen then
            sh.night_seen = true
            night_orbits = night_orbits + 1
            if sh.zoom > 1 or sh.f < 0.5 then night_wide = night_wide + 1 end
        end
    end
    command("toggle")
    check(night_orbits >= 5 and night_wide == 0, "orbiting shots at night are close, without long lenses (" .. night_orbits .. " shots)")
    set_f("sim/graphics/scenery/sun_pitch_degrees", 45)

    -- 10h. in cloud: the shots move into the cockpit until it's out
    local found_cloud_log = false
    for _, l in ipairs(logs) do if l:find("checks for cloud with sim/weather/aircraft/cloud_*", 1, true) then found_cloud_log = true end end
    check(found_cloud_log, "the cloud datarefs it uses are logged")
    lib.mock_set_cloud(1, 2500, 3600, 0.9)
    command("toggle")
    seconds(4)
    check(CVt.in_cloud, "in cloud")
    seconds(2)
    check(CVt.shot and CVt.shot.def.kind == "cockpit", "into the cockpit, even showing outside shots only")
    local cloud_log = false
    for _, l in ipairs(logs) do
        if l:find("in cloud (layer 2, 2500 to 3600 m, cover 0.90; the aircraft at 3000 m): cockpit shots until it's out", 1, true) then
            cloud_log = true
        end
    end
    check(cloud_log, "going into cloud is logged, with the layer")
    command("settings")
    local cw = next(windows)
    widgets = {}
    _G[cw.builder](cw, 0, 0)
    check(table.concat(widgets, "|"):find("in cloud: cockpit shots", 1, true), "the window says why the shots are in the cockpit")
    command("settings")
    local outside_in_cloud = 0
    for _ = 1, 30 * 60 do
        frame(1 / 30)
        if lib.mock_camera_controlled() ~= 0 then outside_in_cloud = outside_in_cloud + 1 end
    end
    check(outside_in_cloud == 0, "no outside shots in cloud: " .. outside_in_cloud .. " frames")
    lib.mock_set_cloud(1, 2500, 3600, 0.7) -- thinned to broken, with gaps
    seconds(5)
    check(not CVt.in_cloud, "broken cloud doesn't count")
    local out_log = false
    for _, l in ipairs(logs) do if l == "Forza Views: out of cloud" then out_log = true end end
    check(out_log, "coming out of cloud is logged too")
    local back_outside = false
    for _ = 1, 30 * 30 do
        frame(1 / 30)
        if CVt.shot and CVt.shot.def.kind == "outside" then back_outside = true break end
    end
    check(back_outside, "and outside shots come back")
    -- with cockpit shots in cloud turned off, outside shots carry on in it
    local function toggle_cloud_option()
        command("settings")
        local w = next(windows)
        imgui_clicks["Cockpit shots in cloud"] = true
        _G[w.builder](w, 0, 0)
        imgui_clicks = {}
        command("settings")
    end
    toggle_cloud_option()
    lib.mock_set_cloud(1, 2500, 3600, 0.9)
    seconds(5)
    local outside_anyway = 0
    for _ = 1, 30 * 30 do
        frame(1 / 30)
        if lib.mock_camera_controlled() ~= 0 then outside_anyway = outside_anyway + 1 end
    end
    check(CVt.in_cloud and outside_anyway > 600, "turned off, outside shots carry on in cloud: " .. outside_anyway .. " frames")
    lib.mock_set_cloud(1, 2000, 2900, 0.9) -- the aircraft just above the tops
    seconds(4)
    toggle_cloud_option() -- (back on)
    seconds(6)
    check(not CVt.in_cloud and CVt.shot.def.kind == "outside", "above the tops, outside shots carry on")
    command("toggle")
    lib.mock_set_cloud(1, 0, 0, 0)
    set_mode("mixed")

    -- 10i. glides: now and then the camera flies from one outside shot to the next
    local function toggle_option(label)
        command("settings")
        local w = next(windows)
        imgui_clicks[label] = true
        _G[w.builder](w, 0, 0)
        imgui_clicks = {}
        command("settings")
    end
    ac.x, ac.z, ac.y, ac.agl, ac.vx, ac.vy, ac.vz, ac.the, ac.phi, ac.psi, ac.onground = 0, 0, 3000, 3000, 120, 0, 0, 2, 0, 90, false
    toggle_option("Fades") -- (off: outside shots follow straight on from each other)
    set_mode("outside")
    local glides_before = stats.glides
    local all_settings = upvalue(upvalue(upvalue(ForzaViews_build_settings, "fn"), "header"), "settings")
    all_settings.showcase_share = 0 -- (showcase sequences are cut, never glided through)
    command("toggle")
    seconds(800)
    command("toggle")
    all_settings.showcase_share = 50
    -- half way round the aircraft, the new shot's camera drifting past the far
    -- side from where the glide set off: on the way it was going, no leap back
    do
        local next_shot = upvalue(upvalue(ForzaViews_tick, "fn"), "next_shot")
        local begin, start_glide, Mt = upvalue(next_shot, "begin_shot"), upvalue(next_shot, "glide_start"), upvalue(upvalue(ForzaViews_tick, "fn"), "M")
        local function circling(from, rate)
            -- (not to be counted among the script's own)
            return { id = "orbiting", kind = "outside", init = function(s) s.counted = true end, update = function(s, c, t, out)
                local a = math.rad(from + rate * t)
                out.x, out.y, out.z, out.roll, out.zoom = c.x + 100 * math.sin(a), c.y + 5, c.z + 100 * math.cos(a), 0, 1
                out.heading, out.pitch = Mt.look_at(out.x, out.y, out.z, c.x, c.y, c.z)
            end }
        end
        all_settings.camera_pace = 2
        ac.vx, ac.vz, ac.psi, ac.phi = 0, 0, 0, 0
        command("toggle")
        for _, way in ipairs({ 1, -1 }) do
            seconds(0.5)
            CVt.trans, CVt.reel, CVt.glide = nil, nil, nil
            begin(circling(0, 0), 60)
            seconds(1)
            begin(circling(way * 174, way * 6), 60)
            CVt.glide = start_glide(CVt.last_cam)
            local last, worst, went, flying = 0, 0, 0, 0
            for _ = 1, 30 * 4 do
                frame(1 / 30)
                if CVt.glide and CVt.glide.dur then flying = flying + 1 end
                local az = math.deg(math.atan2(cam.x - ac.x, cam.z - ac.z))
                local step = (az - last + 540) % 360 - 180
                worst, went, last = math.max(worst, math.abs(step)), went + step, az
            end
            check(flying > 30 and worst < 8 and math.abs(went - way * 198) < 3,
                string.format("a glide half way round keeps going the way it set off (%d frames, %.0f degrees at most in one, %.0f in all)", flying, worst, went))
        end
        command("toggle")
        all_settings.camera_pace = 0.5
        ac.vx, ac.psi = 120, 90
    end
    print(string.format("  glides: %d in 800 s of outside shots; fastest %.2f of the glide pace, largest in-or-out step %.3f",
        stats.glides - glides_before, stats.glide_rate, stats.glide_jump))
    check(stats.glides - glides_before >= 3, "glides happen between outside shots: " .. (stats.glides - glides_before))
    toggle_option("Glide between some shots") -- off
    glides_before = stats.glides
    command("toggle")
    seconds(200)
    command("toggle")
    check(stats.glides == glides_before, "none with gliding turned off")
    toggle_option("Glide between some shots")
    toggle_option("Fades")
    set_mode("mixed")

    -- 10j. two families: shots showing off the aircraft, and shots suited to what it's doing
    do
    -- how often each kind of outside shot comes up, and the showcase's share of the time
    local make_reel = upvalue(upvalue(tick_fn, "next_shot"), "make_reel")
    local function reel_time(reel)
        local t = 0
        for _, item in ipairs(reel) do t = t + item.dur end
        return t
    end
    local function shares(phase, gs, vy, agl)
        CVt.recent, CVt.prefer_close, CVt.phase = {}, false, phase
        local lo, hi = 7, 14
        if phase == "roll" or phase == "low" then hi = 10.5 else lo = 10.5 end
        local function M_rand(a, b) return a + (b - a) * math.random() end
        local n, flight_n, show, flight = {}, 0, 0, 0
        for _ = 1, 4000 do
            local def = pick_outside({ phase = phase, gs = gs, vy = vy, agl = agl, paused = false, onground = agl < 5 })
            if def.reel then
                show = show + SH.length[phase] * 5.5
            else
                flight, flight_n = flight + M_rand(lo, hi), flight_n + 1
                n[def.id] = (n[def.id] or 0) + 1
            end
        end
        return function(id) return (n[id] or 0) / math.max(flight_n, 1) end, show / (show + flight)
    end
    local parked_s, showcase_share = shares("parked", 0, 0, 2.5)
    local taxi_s, roll_s = shares("taxi", 8, 0, 2.5), shares("roll", 40, 0, 2.5)
    local climb_s, descend_s = shares("low", 70, 6, 200), shares("low", 70, -4, 200)
    local cruise_s = shares("cruise", 120, 0, 3000)
    print(string.format("  flight shots: walkaround %.2f parked, follow %.2f taxiing, chase %.2f on the runway, departure %.2f climbing, "
        .. "approach %.2f descending, formation %.2f in cruise; showcase %.2f of the time", parked_s("walkaround"), taxi_s("follow"),
        roll_s("chase"), climb_s("departure"), descend_s("approach"), cruise_s("formation"), showcase_share))
    local _, cruise_share = shares("cruise", 120, 0, 3000)
    check(math.abs(showcase_share - 0.5) < 0.05 and math.abs(cruise_share - 0.5) < 0.05,
        "about half the time outside shows off the aircraft: " .. showcase_share .. " parked, " .. cruise_share .. " in cruise")
    check(parked_s("walkaround") > 0.1 and parked_s("follow") + parked_s("chase") + parked_s("formation") == 0, "parked: walkarounds")
    check(taxi_s("follow") > 0.1 and taxi_s("walkaround") + taxi_s("chase") == 0, "taxiing: a follow car")
    check(roll_s("chase") > 0.1 and roll_s("follow") + roll_s("walkaround") == 0, "on the runway: a chase car")
    check(climb_s("departure") > 0.05 and climb_s("approach") == 0, "climbing out: departures")
    check(descend_s("approach") > 0.05 and descend_s("departure") == 0, "on the way down: approaches")
    check(cruise_s("formation") > 0.1 and cruise_s("walkaround") + cruise_s("chase") == 0, "in cruise: formation")
    -- where their cameras go: run one of a kind for 3 s, from its first frame
    local function shot(id, measure)
        cut_to(kinds[id])
        local first, last, worst = nil, nil, {}
        for _ = 1, 30 * 3 do
            frame(1 / 30)
            if CVt.shot and CVt.shot.def.id == id and lib.mock_camera_controlled() ~= 0 then
                local m = measure(CVt.shot)
                first = first or m
                last = m
                for k, v in pairs(m) do worst[k] = math.max(worst[k] or -1e9, v) end
            end
        end
        return first or {}, last or {}, worst
    end
    -- the camera's place round the aircraft: ahead along its track, to its right, up, and away
    local function place()
        local th = math.rad(90)
        local dx, dz = cam.x - ac.x, cam.z - ac.z
        return { ahead = dx * math.sin(th) - dz * math.cos(th), right = dx * math.cos(th) + dz * math.sin(th),
            up = cam.y - ac.y, ground = cam.y, dist = math.sqrt(dx * dx + dz * dz + (cam.y - ac.y) ^ 2), zoom = cam.zoom }
    end
    local clear = 0.65 * S + 2
    measuring = true
    command("toggle")
    seconds(2)
    -- parked
    ac.y, ac.agl, ac.vx, ac.vy, ac.vz, ac.the, ac.phi, ac.psi, ac.onground = 2.5, 2.5, 0, 0, 0, 0, 0, 90, true
    local _, _, w = shot("walkaround", function()
        local p = place()
        return { off_height = math.abs(p.ground - 1.7), near = -math.sqrt(p.ahead ^ 2 + p.right ^ 2) }
    end)
    check((w.off_height or 1) <= 0.11 and -(w.near or 0) >= clear, "walkaround: at head height, round the aircraft")
    -- taxiing
    ac.vx = 8
    _, _, w = shot("follow", function()
        local p = place()
        return { ahead = p.ahead, off_height = math.abs(p.ground - 1.7) }
    end)
    check((w.ahead or 1) < -clear * 0.8 and (w.off_height or 1) <= 0.31, "follow car: behind it, low")
    -- on the runway
    ac.vx = 40
    _, _, w = shot("chase", function()
        local p = place()
        return { inside = -math.abs(p.right), off_height = math.abs(p.ground - 1.7) }
    end)
    check(-(w.inside or 0) >= clear and (w.off_height or 1) <= 0.51, "chase car: alongside, low")
    -- climbing out, and on the way down
    ac.y, ac.agl, ac.vx, ac.vy, ac.the, ac.onground = 150, 150, 70, 6, 8, false
    local f1 = shot("departure", place)
    check((f1.ahead or 1) < 0, "departure: from behind")
    ac.y, ac.agl, ac.vy, ac.the = 400, 400, -4, -2
    f1 = shot("approach", place)
    check((f1.ahead or -1) > 0 and (f1.zoom or 0) > 2, "approach: ahead of it, on a long lens")
    -- in cruise
    ac.y, ac.agl, ac.vy, ac.the = 3000, 3000, 0, 2
    _, _, w = shot("formation", function()
        local p = place()
        return { steep = math.deg(math.asin(math.abs(p.up) / p.dist)), not_beside = math.abs(p.ahead) - math.abs(p.right) * 2 }
    end)
    check((w.steep or 90) <= 12 and (w.not_beside or 1) < 0, "formation: alongside, about level")
    f1 = shot("hero", place)
    check((f1.ahead or -1) > 0 and (f1.up or 1) / (f1.dist or 1) < math.sin(math.rad(9)), "hero: from a low front three-quarter")
    local c_first, c_last = shot("crane", place)
    check((c_last.up or 0) > (c_first.up or 0), "crane: rising")
    local d_first, d_last, d_worst = shot("dolly", function()
        local p = place()
        return { ahead = p.ahead, inside = -math.abs(p.right) }
    end)
    check(-(d_worst.inside or 0) >= clear and math.abs((d_last.ahead or 0) - (d_first.ahead or 0)) > 0.5,
        "dolly: out past the wingtip, sliding along")
    measuring = false
    -- a showcase sequence: a dozen shots parked, fewer on the move, about 5.5 s
    -- each, cut straight from one to the next, nearly all of parts of the
    -- aircraft, never the same one twice running, and a hero shot to end on
    do
        local dealt, twice, total = {}, 0, 0
        local function try_reels(phase, set, count)
            set()
            frame(1 / 30)
            check(CVt.phase == phase, "(" .. phase .. ")")
            for _ = 1, count do
                local reel = make_reel()
                local ok = #reel == SH.length[phase] and reel[#reel].def == SH.hero
                local whole = 0
                for i, item in ipairs(reel) do
                    if i < #reel then
                        ok = ok and item.dur >= 4.9 and item.dur <= 6.1
                        if item.def.spot then dealt[item.def.spot], total = (dealt[item.def.spot] or 0) + 1, total + 1 else whole = whole + 1 end
                        if i > 1 and reel[i - 1].def.id == item.def.id then twice = twice + 1 end
                    end
                end
                check(ok and whole == (#reel >= 8 and 1 or 0), phase .. ": the right number of shots, about 5.5 s each, ending on a hero shot")
            end
        end
        local function on_ground(v) ac.y, ac.agl, ac.vx, ac.vy, ac.the, ac.onground = 2.5, 2.5, v, 0, 0, true end
        try_reels("parked", function() on_ground(0) end, 40)
        check(math.abs(reel_time(make_reel()) - 68) < 8, "parked, a sequence runs for a bit over a minute")
        check(not dealt.belly, "none from under the belly on the ground")
        try_reels("taxi", function() on_ground(8) end, 20)
        try_reels("roll", function() on_ground(40) end, 20)
        try_reels("low", function() ac.y, ac.agl, ac.vx, ac.onground = 200, 200, 70, false end, 20)
        try_reels("cruise", function() ac.y, ac.agl, ac.vx, ac.onground = 3000, 3000, 120, false end, 60)
        local least, most = 1e9, 0
        for _, d in ipairs(SH.parts) do
            if not d.can then least, most = math.min(least, dealt[d.spot] or 0), math.max(most, dealt[d.spot] or 0) end
        end
        check(twice == 0, "never the same part twice running")
        check(most <= 1.25 * least, string.format("every part comes round as often: %d to %d of %d", least, most, total))
        -- with the wheels up there are no wheels to show
        local before_up = (dealt["main gear"] or 0) + (dealt["nose gear"] or 0)
        for g = 0, 2 do lib.mock_set_gear(g, 0) end
        try_reels("cruise", function() end, 30)
        check((dealt["main gear"] or 0) + (dealt["nose gear"] or 0) == before_up, "no wheel shots with the wheels up")
        for g = 0, 2 do lib.mock_set_gear(g, 1) end

        -- one played through: straight cuts, in order, to the hero shot
        CVt.phase = "cruise"
        local reel = make_reel()
        local want = {}
        for i, item in ipairs(reel) do want[i] = item.def.id end
        CVt.reel = reel
        command("next_shot")
        local seen, last_shot = {}, nil
        for _ = 1, 30 * 47 do
            if CVt.shot ~= last_shot then
                last_shot = CVt.shot
                table.insert(seen, { id = CVt.shot.def.id, dur = CVt.shot.duration, faded = CVt.trans ~= nil or CVt.glide ~= nil })
            end
            frame(1 / 30)
        end
        local played, ids = #seen >= #want, {}
        for i, id in ipairs(want) do
            played = played and seen[i] and seen[i].id == id and not seen[i].faded
            ids[i] = seen[i] and seen[i].id or "?"
        end
        check(played, "a sequence plays through in order, cut straight from shot to shot: " .. table.concat(ids, ", "))
        -- and stops at the next cut if the aircraft has moved on to something else
        CVt.reel = make_reel()
        command("next_shot")
        local planned = CVt.reel
        ac.y, ac.agl, ac.vx = 200, 200, 70
        frame(1 / 30)
        check(CVt.reel == planned, "nothing cuts in when the aircraft moves on")
        command("next_shot")
        check(CVt.reel ~= planned, "but the sequence ends with the shot")
        ac.y, ac.agl, ac.vx = 3000, 3000, 120
    end
    command("toggle")
    -- the Showcase slider sets the mix
    local function slide(v)
        command("settings")
        local w2 = next(windows)
        imgui_clicks["##showcase_share"] = v
        _G[w2.builder](w2, 0, 0)
        imgui_clicks = {}
        command("settings")
    end
    slide(100)
    local _, all_showcase = shares("cruise", 120, 0, 3000)
    slide(0)
    local _, no_showcase = shares("cruise", 120, 0, 3000)
    slide(50)
    check(all_showcase == 1 and no_showcase == 0, "Showcase at 100% is all showcase shots, at 0% none")

    -- the cockpit setting is a share of the time too
    do
        local pick_shot = upvalue(upvalue(tick_fn, "next_shot"), "pick_shot")
        ac.y, ac.agl, ac.vx, ac.vy, ac.onground = 3000, 3000, 120, 0, false
        frame(1 / 30)
        local inside, outside = 0, 0
        CVt.first_shot, CVt.eye = false, CVt.eye or { x = -0.5, y = 1.9, z = -13.2, seat = -1 }
        for _ = 1, 4000 do
            local def = pick_shot()
            if def.id == "cockpit" then inside = inside + 12.25
            elseif def.reel then outside = outside + SH.length.cruise * 5.5
            else outside = outside + 12.25 end
        end
        check(math.abs(inside / (inside + outside) - 0.3) < 0.04, "30% of the time in the cockpit: " .. inside / (inside + outside))
    end

    -- 10k. the spotter: at the fence, under the approach, past the runway end
    check(taxi_s("spotter") > 0.05 and roll_s("spotter") > 0.05 and climb_s("spotter") > 0.05 and descend_s("spotter") > 0.05,
        "spotters on the ground and low")
    check(parked_s("spotter") == 0 and cruise_s("spotter") == 0, "not parked, nor in cruise")
    local function fly() ac.agl = ac.y frame(1 / 30) end
    -- cuts to spotter shots (setting the aircraft up each time) until one stands
    -- where asked, and follows it through to its end
    local function spot(variant, setup, accelerate)
        for _ = 1, 20 do
            cut_to(kinds.orbiting) -- (a shot that moves with the aircraft, while it's moved)
            setup()
            if accelerate then for _ = 1, 30 * 3 do ac.vx = ac.vx + accelerate / 30 fly() end end
            cut_to(kinds.spotter)
            fly()
            local sh = CVt.shot
            if sh and sh.def.id == "spotter" and sh.variant == variant then
                local trace = {}
                while CVt.shot == sh and #trace < 30 * 20 do
                    if accelerate then ac.vx = ac.vx + accelerate / 30 end
                    fly()
                    if CVt.shot ~= sh then break end
                    local p = place()
                    p.pitch = cam.pitch
                    p.fill = CVt.size * cam.zoom / (2 * p.dist * math.tan(math.rad(30)))
                    p.lens_off = math.abs(cam.zoom / CVt.user_zoom - sh.lens) / sh.lens
                    trace[#trace + 1] = p
                end
                return trace
            end
        end
        return {}
    end
    local function span(trace, key)
        local lo, hi = 1e9, -1e9
        for _, p in ipairs(trace) do lo, hi = math.min(lo, p[key]), math.max(hi, p[key]) end
        return lo, hi
    end
    measuring = true
    set_mode("outside")
    command("toggle")
    seconds(2)
    -- by a taxiway
    local tr = spot("fence", function()
        ac.y, ac.vx, ac.vy, ac.vz, ac.the, ac.phi, ac.psi, ac.onground = 2.5, 8, 0, 0, 0, 0, 90, true
    end)
    local lo_h, hi_h = span(tr, "ground")
    local lo_a, hi_a = span(tr, "ahead")
    local lo_r = 1e9
    for _, p in ipairs(tr) do lo_r = math.min(lo_r, math.abs(p.right)) end
    local _, lens_off = span(tr, "lens_off")
    print(string.format("  spotter by a taxiway: %.2f to %.2f m up, %.0f m out at closest, lens off its setting by %.3f at most",
        lo_h, hi_h, lo_r, lens_off))
    check(#tr > 30 and lo_h >= 1.6 and hi_h <= 1.8, "spotter: at head height")
    check(lo_r >= 40 and lo_a < 0 and hi_a > 0, "by a taxiway: 40 m out or more, it taxis past")
    check(lens_off < 0.02, "on a fixed lens, taxiing past slowly enough to follow")
    -- under the approach
    tr = spot("under", function()
        ac.y, ac.vx, ac.vy, ac.vz, ac.the, ac.phi, ac.psi, ac.onground = 400, 70, -4, 0, -2, 0, 90, false
    end)
    local _, steepest = span(tr, "pitch")
    lo_r = 1e9
    for _, p in ipairs(tr) do lo_r = math.min(lo_r, math.abs(p.right)) end
    print(string.format("  spotter under the approach: %.0f m to one side, looking up %.0f degrees at most", lo_r, steepest))
    check(#tr > 30 and tr[1].ahead > 0 and lo_r <= 250 and steepest > 35, "under the approach: it comes in over the spotter")
    -- past the end of the takeoff run
    tr = spot("end", function()
        ac.y, ac.vx, ac.vy, ac.vz, ac.the, ac.phi, ac.psi, ac.onground = 2.5, 30, 0, 0, 0, 0, 90, true
    end, 2.5)
    lo_a = span(tr, "ahead")
    lo_h, hi_h = span(tr, "ground")
    print(string.format("  spotter past the runway end: %.0f m ahead at the shot's end, lens %.1fx at first, the aircraft %.2f of the picture at first, %.2f at the end",
        lo_a, tr[1] and tr[1].zoom or -1, tr[1] and tr[1].fill or -1, tr[#tr] and tr[#tr].fill or -1))
    check(#tr > 30 and lo_a > 0 and tr[1].zoom > 1.5 and lo_h >= 1.6 and hi_h <= 1.8,
        "past the runway end: on a long lens, ending before it gets there")
    local _, end_fill = span(tr, "fill")
    check(#tr > 30 and end_fill > 1.5 * tr[1].fill, "and it grows in the picture as it comes")
    check(motion.spotter and motion.spotter.over == 0,
        "spotters turn within the panning speed (peak " .. (motion.spotter and motion.spotter.peak or -1) .. " of it)")
    measuring = false
    command("toggle")
    set_mode("mixed")

    end

    -- 10l. wide-angle close-ups: some hero shots and close-ups on a lens wider than X-Plane's view
    do
    ac.x, ac.z, ac.y, ac.agl, ac.vx, ac.vy, ac.vz, ac.the, ac.phi, ac.psi, ac.onground = 0, 0, 3000, 3000, 120, 0, 0, 2, 0, 90, false
    set_mode("outside")
    command("toggle")
    seconds(2)
    -- cuts to n shots of a kind; for each, its lens and the camera's distance from what it looks at
    local function lenses(id, n)
        local out = {}
        for _ = 1, n do
            cut_to(kinds[id] or parts[id])
            frame(1 / 30)
            frame(1 / 30)
            local sh = CVt.shot
            local tx, ty, tz = sh.aim_x or ac.x, sh.aim_y or ac.y, sh.aim_z or ac.z
            out[#out + 1] = { wide = sh.wide, zoom = cam.zoom / CVt.user_zoom, reach = dist3(cam.x, cam.y, cam.z, tx, ty, tz) }
        end
        return out
    end
    local function wide_share(list)
        local w = 0
        for _, l in ipairs(list) do if l.wide then w = w + 1 end end
        return w / #list
    end
    local heroes, noses = lenses("hero", 200), lenses("nose/profile", 200)
    -- (a part shot's camera stands off by its lens: a wide one near, a long one further back)
    local lens_ok, used, reach = true, {}, {}
    for _, l in ipairs(heroes) do
        lens_ok = lens_ok and (l.wide and math.abs(l.zoom - l.wide) < 0.01 and l.wide >= 0.65 - 1e-6 and l.wide <= 0.8 + 1e-6
            or not l.wide and math.abs(l.zoom - 1) < 0.01)
    end
    for _, l in ipairs(noses) do
        local k = l.wide and "wide" or string.format("%.2f", l.zoom)
        lens_ok = lens_ok and (l.wide and l.zoom >= 0.64 and l.zoom <= 0.81 or l.zoom >= 0.99 and l.zoom <= 1.81)
        used[k] = true
        reach[k] = reach[k] or { 0, 0 }
        reach[k][1], reach[k][2] = reach[k][1] + l.reach, reach[k][2] + 1
    end
    local function mean(k) return reach[k] and reach[k][1] / reach[k][2] or -1 end
    print(string.format("  wide-angle: %.2f of hero shots, %.2f of nose close-ups; from %.1f m on a wide lens, %.1f m on the usual one, %.1f m on a long one",
        wide_share(heroes), wide_share(noses), mean("wide"), mean("1.00"), mean("1.80")))
    check(wide_share(heroes) > 0.2 and wide_share(heroes) < 0.6 and wide_share(noses) > 0.2 and wide_share(noses) < 0.6,
        "some hero shots and close-ups are wide-angle")
    check(lens_ok and used["1.00"] and used["1.35"] and used["1.80"], "on a lens 0.65x to 0.8x, the rest on the usual one or a longer one")
    check(mean("wide") < 0.9 * mean("1.00") and mean("1.80") > 1.4 * mean("1.00"), "nearer on a wide lens, further off on a long one: the part the same size")
    -- never wider than about 95 degrees across
    set_f("sim/graphics/view/field_of_view_deg", 85)
    local widest = 0
    for _, l in ipairs(lenses("hero", 40)) do
        if l.wide then widest = math.max(widest, 2 * math.deg(math.atan(math.tan(math.rad(42.5)) / l.wide))) end
    end
    set_f("sim/graphics/view/field_of_view_deg", 100)
    local any_wide = wide_share(lenses("hero", 30)) > 0
    set_f("sim/graphics/view/field_of_view_deg", 0) -- (back to its default, 60)
    check(widest > 90 and widest <= 95.1, "with an 85 degree view, widening to about 95 at most: " .. widest)
    check(not any_wide, "with a 100 degree view, none")
    -- turned off
    command("settings")
    local w3 = next(windows)
    imgui_clicks["Wide-angle close-ups"] = true
    _G[w3.builder](w3, 0, 0)
    imgui_clicks = {}
    local off_wide = wide_share(lenses("hero", 30)) + wide_share(lenses("tail/fin", 30))
    imgui_clicks["Wide-angle close-ups"] = true
    _G[w3.builder](w3, 0, 0)
    imgui_clicks = {}
    command("settings")
    check(off_wide == 0, "none with wide-angle close-ups turned off")
    command("toggle")
    set_mode("mixed")
    end
    -- back to parked on the ground for the tests that follow
    ac.y, ac.agl, ac.vx, ac.vy, ac.vz, ac.the, ac.phi, ac.onground = 2.5, 2.5, 0, 0, 0, 0, 0, true
    seconds(2)
end

-- 11. joystick input ends an AFK cinematic
if lib then
    MOUSE_X = MOUSE_X + 40 -- the user is back (re-arms auto-start after the camera was taken)
    seconds(1)
    seconds(125)
    local r6 = drawn.rects seconds(0.5)
    check(drawn.rects > r6, "AFK started again")
    seconds(2)
    lib.mock_set_axis(3, 0.4)
    seconds(1)
    local r7 = drawn.rects seconds(1)
    check(drawn.rects == r7, "joystick axis ended the AFK cinematic")
    -- noise below the deadband doesn't count
    seconds(125)
    for i = 1, 200 do lib.mock_set_axis(3, 0.4 + (i % 2) * 0.01) frame(1 / 30) end
    local r8 = drawn.rects seconds(0.5)
    check(drawn.rects > r8, "axis noise doesn't end it")
    lib.mock_set_button(17, 1)
    seconds(1)
    local r9 = drawn.rects seconds(1)
    check(drawn.rects == r9, "joystick button ended it")
end

-- 12. + and - zoom an outside shot without ending an AFK cinematic
if lib then
    set_mode("outside")
    MOUSE_X = MOUSE_X + 40
    seconds(1)
    seconds(125)
    check(CVt.active and CVt.reason == "afk", "AFK started for the zoom test")
    seconds(2)
    check(CVt.shot.def.kind == "outside", "outside shot running")
    -- Hold a key for `duration` seconds the way X-Plane sends it: a press,
    -- then (after the repeat delay) key repeats, which FlyWithLua reports as
    -- "released" (style "released") or "pressed", or no repeats at all
    -- ("none"); then the real release. Records the zoom shown every frame.
    local function hold(vk, duration, style, interval)
        interval = interval or 1 / 30
        local trace = {}
        local t0 = T
        check(key(vk, "pressed") == true, "zoom key taken (" .. style .. ")")
        local next_repeat = t0 + 0.4
        while T - t0 < duration do
            frame(1 / 60)
            if style ~= "none" and T >= next_repeat and T - t0 < duration then
                key(vk, style)
                next_repeat = next_repeat + interval
            end
            trace[#trace + 1] = CVt.user_zoom
        end
        key(vk, "released")
        local released_at = T
        local stopped_at
        local last_target = CVt.zoom_target
        while T - released_at < 1.5 do
            frame(1 / 60)
            if CVt.zoom_target ~= last_target then stopped_at = nil else stopped_at = stopped_at or T end
            last_target = CVt.zoom_target
            trace[#trace + 1] = CVt.user_zoom
        end
        return trace, (stopped_at or T) - released_at
    end
    local function smooth_trace(trace, dir, label, limit)
        local worst = 0
        for i = 2, #trace do
            local step = math.log(trace[i] / trace[i - 1]) * dir
            check(step > -1e-9, label .. ": zoom never jumps back")
            worst = math.max(worst, step)
        end
        check(worst < (limit or 0.03), label .. ": no frame-to-frame jumps (largest step " .. worst .. ")")
    end
    for _, style in ipairs({ "released", "pressed", "none" }) do
        local from = CVt.zoom_target
        local trace, stop_delay = hold(0xB0, 1.0, style)
        local ratio = CVt.zoom_target / from
        check(ratio > 1.6 and ratio < 2.3, style .. " repeats: holding = for a second zooms about 2x: " .. ratio)
        check(stop_delay < 0.3, style .. " repeats: stops within 0.3 s of letting go: " .. stop_delay)
        check(math.abs(CVt.user_zoom - CVt.zoom_target) < 0.01, style .. " repeats: the zoom shown settles on it")
        smooth_trace(trace, 1, style .. " repeats")
        hold(0xB1, 1.0, style) -- back out
    end
    -- slow key repeats (2 a second) still count as one long hold
    local from = CVt.zoom_target
    hold(0xB0, 2.0, "released", 0.5)
    check(CVt.zoom_target / from > 2.5, "slow key repeats still hold the zoom: " .. CVt.zoom_target / from)
    hold(0xB1, 2.0, "released", 0.5)
    -- a tap makes a small smooth step
    from = CVt.zoom_target
    local before_tap = CVt.user_zoom
    key(0xB0, "pressed")
    frame(1 / 60) frame(1 / 60)
    key(0xB0, "released")
    local tap_trace = { before_tap }
    for _ = 1, 60 do frame(1 / 60) tap_trace[#tap_trace + 1] = CVt.user_zoom end
    check(math.abs(CVt.zoom_target / from - 1.1) < 0.01, "a tap zooms a 10% step: " .. CVt.zoom_target / from)
    smooth_trace(tap_trace, 1, "tap")
    check(cam.zoom >= CVt.user_zoom * 0.84 * ((CVt.shot and CVt.shot.wide) or 1), "camera zoom includes it: " .. cam.zoom)
    local zoomed = CVt.zoom_target
    hold(0x6D, 0.5, "released") -- keypad -
    check(CVt.zoom_target < zoomed, "keypad - zooms out")
    -- the mouse wheel: a step a notch, eased in, without ending the cinematic
    local function wheel(notches)
        MOUSE_WHEEL_CLICKS, MOUSE_WHEEL_NUMBER, RESUME_MOUSE_WHEEL = notches, 0, false
        run(chunks.wheel)
        return RESUME_MOUSE_WHEEL
    end
    local before_wheel = CVt.zoom_target
    check(wheel(2) == true, "the wheel is taken by the cinematic camera")
    check(math.abs(CVt.zoom_target / before_wheel - 1.12 ^ 2) < 1e-6, "two notches zoom 1.25x: " .. CVt.zoom_target / before_wheel)
    MOUSE_X = MOUSE_X + 2 -- the hand on the mouse moves it a little
    local wheel_trace = { CVt.user_zoom }
    for _ = 1, 60 do frame(1 / 60) wheel_trace[#wheel_trace + 1] = CVt.user_zoom end
    -- two notches at once (a 25% step) spread over frames: none takes a fifth of it
    smooth_trace(wheel_trace, 1, "wheel", math.log(1.12 ^ 2) / 5)
    check(math.abs(CVt.user_zoom - CVt.zoom_target) < 0.01, "the zoom settles on it")
    wheel(-2)
    seconds(1)
    check(math.abs(CVt.zoom_target - before_wheel) < 1e-6, "and back out")
    check(CVt.active, "scrolling didn't end the AFK cinematic")
    -- a joystick button that runs one of our commands isn't input either
    lib.mock_set_button(40, 1)
    run({ commands["FlyWithLua/forza_views/next_shot"] })
    seconds(0.2)
    lib.mock_set_button(40, 0)
    run({ command_ends["FlyWithLua/forza_views/next_shot"] })
    seconds(1)
    check(CVt.active, "a joystick button bound to next shot doesn't end it")
    -- in the cockpit, + and - go on to X-Plane's own zoom
    set_mode("cockpit")
    seconds(2)
    check(CVt.shot.def.kind == "cockpit", "cockpit shot running")
    check(key(0xB0, "pressed") == false, "= goes on to X-Plane in the cockpit")
    key(0xB0, "released")
    -- and the wheel runs X-Plane's zoom (rather than turning a knob under the pointer)
    local function wheel_commands(notches, label)
        local from = #command_log
        check(wheel(notches) == true, label .. ": the wheel is taken in the cockpit")
        local zoom_in = held_commands["sim/general/zoom_in"]
        local zoom_out = held_commands["sim/general/zoom_out"]
        check((notches > 0 and zoom_in and not zoom_out) or (notches < 0 and zoom_out and not zoom_in),
            label .. ": it holds X-Plane's zoom " .. (notches > 0 and "in" or "out"))
        local start = T
        while held_commands["sim/general/zoom_in"] or held_commands["sim/general/zoom_out"] do
            frame(1 / 60)
            if T - start > 2 then break end
        end
        return T - start, from
    end
    local held = wheel_commands(1, "one notch")
    check(held > 0.08 and held < 0.2, "one notch zooms as long as a tap: " .. held)
    held = wheel_commands(3, "three notches")
    check(held > 0.3 and held < 0.45, "three notches zoom three times as long: " .. held)
    wheel(2)
    frame(1 / 60)
    local _, from = wheel_commands(-1, "turning back")
    check(command_log[from + 1] == "end sim/general/zoom_in" and command_log[from + 2] == "begin sim/general/zoom_out",
        "turning the wheel back lets go of zooming in first")
    wheel(1)
    MOUSE_WHEEL_CLICKS, MOUSE_WHEEL_NUMBER, RESUME_MOUSE_WHEEL = 1, 1, false
    run(chunks.wheel)
    check(RESUME_MOUSE_WHEEL == false, "a sideways wheel goes on to X-Plane")
    seconds(0.5)
    check(CVt.active, "and neither ends the cinematic")
    check(not next(held_commands), "nothing left held down")
    wheel(5)
    tap(0x41)
    seconds(0.5)
    check(not CVt.active, "other keys still end it")
    check(not next(held_commands), "and ending it lets go of X-Plane's zoom")
    set_mode("mixed")
    -- when it isn't running, the wheel is input like any other
    local idle_from = CVt.last_input
    seconds(2)
    MOUSE_WHEEL_CLICKS, MOUSE_WHEEL_NUMBER, RESUME_MOUSE_WHEEL = 1, 0, false
    run(chunks.wheel)
    seconds(0.1)
    check(CVt.last_input > idle_from + 1.5 and RESUME_MOUSE_WHEEL == false, "the wheel counts as input when not running")
end

-- 13. keys set in the settings window
command("settings")
local wnd = next(windows)
check(wnd and wnd.builder == "ForzaViews_build_settings", "settings window opened")
local function build()
    _G[wnd.builder](wnd, 0, 0)
    check(ui.colors == 0 and ui.vars == 0 and ui.disabled == 0 and ui.tabbar == 0 and ui.tabitem == 0,
        string.format("window frame balanced (colours %d, styles %d, disabled %d, tabs %d/%d)",
            ui.colors, ui.vars, ui.disabled, ui.tabbar, ui.tabitem))
end
local function click(label) imgui_clicks[label] = true build() imgui_clicks = {} end
widgets = {}
build()
local labels = table.concat(widgets, "|")
check(labels:find("Running", 1, true) == nil or not labels:find("Running %(.-%):"), "no shot names in the status line")
for _, l in ipairs({ "Cycle shot types", "Zoom in", "Zoom out", "never starts", "while the sim is paused",
    "Further back", "Nearer window" }) do
    check(not labels:find(l, 1, true), "window no longer has " .. l)
end
for _, l in ipairs({ "Start / stop", "Next shot", "Hold shot", "Auto-start on/off", "This window",
    "Camera speed", "Panning speed", "Letterbox bars", "Fades", "Cockpit shots in cloud",
    "Glide between some shots", "Only when the autopilot's on, or parked", "Wide-angle close-ups" }) do
    check(labels:find(l, 1, true), "window shows " .. l)
end
check(not labels:find("Caption"), "no captions option")
do
    local st = upvalue(upvalue(upvalue(ForzaViews_build_settings, "fn"), "header"), "settings")
    local was = {}
    for k, v in pairs(st) do was[k] = v end
    -- the explanations: only when pointed at
    check(not labels:find("quick shots of its parts", 1, true) and labels:find("(?)", 1, true), "explanations are out of the way")
    ui.hover = true build() ui.hover = false
    check(table.concat(tips, "|"):find("quick shots of its parts", 1, true), "and there when pointed at")
    for _, t in ipairs({ "MIX", "LENGTH", "EXTRAS" }) do check(labels:find("|" .. t .. "|", 1, true), "the Shots tab has " .. t) end
    -- the mix bar: always the full width and 100%
    for _, m in ipairs({ "mixed", "outside", "cockpit" }) do
        for _, c in ipairs({ 0, 1, 33, 100 }) do for _, h in ipairs({ 0, 1, 50, 99, 100 }) do
            st.mode, st.cockpit_share, st.showcase_share = m, c, h
            widgets, ui.bars = {}, {} build()
            local w = 2 * (#ui.bars - 1)
            for _, b in ipairs(ui.bars) do check(b >= 1, "each part of the bar shows") w = w + b end
            check(w == 424, "the bar fills the window: " .. w)
            local sum = 0
            for _, l in ipairs(widgets) do sum = sum + (tonumber(l:match("^%a+ (%d+)%%$")) or 0) end
            check(sum == 100, "the shares add up: " .. sum)
        end end
    end
    -- reset: asked twice, and it leaves the keys and aircraft sizes
    local ac_sizes = upvalue(upvalue(tick_fn or upvalue(ForzaViews_tick, "fn"), "save_settings"), "aircraft_sizes")
    ac_sizes["reset test.acf"] = 33
    st.camera_pace, st.letterbox, st.bind_hold, st.joystick_deadband, st.mode = 1.7, false, "72 0 H", 0.2, "outside"
    click("Reset to defaults##reset")
    check(st.camera_pace == 1.7, "one click only asks")
    seconds(5)
    click("Click again to reset##reset")
    check(st.camera_pace == 1.7, "and it stops asking after a while")
    click("Reset to defaults##reset") click("Click again to reset##reset")
    check(st.camera_pace == 0.5 and st.letterbox and st.mode == "mixed" and st.showcase_share == 50, "the second resets")
    check(st.bind_hold == "72 0 H" and st.joystick_deadband == 0.2 and ac_sizes["reset test.acf"] == 33, "but not the keys or sizes")
    ac_sizes["reset test.acf"] = nil
    -- the small window and back, the corner staying put, in X-Plane and popped out
    for _, scale in ipairs({ 1, 2 }) do
        wnd.geo = { 300, 800, 300 + 500 * scale, 800 - 600 * scale } ui.width = 500
        click("Mini##mini") frame(1 / 30)
        check(st.mini and wnd.geo[1] == 300 and wnd.geo[2] == 800 and wnd.geo[3] == 300 + 380 * scale and wnd.geo[2] - wnd.geo[4] < 100 * scale, "it shrinks in place")
        ui.width, widgets = 380, {} build()
        local small = table.concat(widgets, "|")
        check(small:find("Next shot", 1, true) and small:find("Hold shot", 1, true) and small:find("Start##startstop", 1, true)
            and not small:find("Camera speed", 1, true) and not small:find("Reset", 1, true), "just the buttons: " .. small)
        click("Full##mini") frame(1 / 30)
        check(not st.mini and wnd.geo[3] == 300 + 500 * scale and wnd.geo[4] == 800 - 600 * scale, "and comes back the size it was")
        ui.width = nil
    end
    for k, v in pairs(was) do st[k] = v end
end
for _, l in ipairs(checkboxes) do check(not l:find("paused"), "no option to start while paused") end
check(not labels:find("shake"), "no camera shake option")
check(labels:find("AIRCRAFT", 1, true) and labels:find("|Size|", 1, true), "window shows the aircraft size")
for _, l in ipairs({ "Camera", "Shots", "Auto-start", "Keys", "MOVEMENT", "PICTURE", "Start cinematic##startstop",
    "Mixed##mode", "Outside##mode", "Inside##mode" }) do
    check(labels:find(l, 1, true), "window has " .. l)
end
check(labels:find("Auto-start in", 1, true) or labels:find("Ready", 1, true), "status line shows the countdown or readiness")
-- Start and Stop from the window
click("Start cinematic##startstop")
check(CVt.active and CVt.reason == "manual", "Start cinematic starts it")
seconds(1)
widgets = {}
build()
check(table.concat(widgets, "|"):find("Stop##startstop", 1, true), "the button turns into Stop")
click("Stop##startstop")
check(not CVt.active, "Stop stops it")
seconds(1)
click("Set##set_toggle")
check(CVt.capturing == "toggle", "waiting for a key")
check(tap(0x78, { ctrl = true }) == true, "the key being set is swallowed")
check(CVt.capturing == nil, "captured")
seconds(2)
check(ini_text():find("bind_toggle = 120 2 Ctrl+F9", 1, true), "Ctrl+F9 saved for start/stop:\n" .. ini_text())
check(tap(0x78, { ctrl = true }) == true, "Ctrl+F9 is ours now")
seconds(1)
check(CVt.active and CVt.reason == "manual", "Ctrl+F9 starts the cinematic")
key(0x78, "pressed", { ctrl = true })
key(0x78, "pressed", { ctrl = true }) -- auto-repeat
key(0x78, "pressed", { ctrl = true })
key(0x78, "released", { ctrl = true })
seconds(1)
check(not CVt.active, "Ctrl+F9 stops it, holding it doesn't flip it back")
check(tap(0x78) == false, "plain F9 isn't bound")
click("Set##set_next_shot")
tap(0x1B)
check(CVt.capturing == nil and not ini_text():find("bind_next_shot = %d"), "Esc cancels")
click("Set##set_next_shot")
tap(0x78, { ctrl = true })
seconds(2)
check(ini_text():find("bind_next_shot = 120 2 Ctrl+F9", 1, true) and ini_text():find("bind_toggle = \n", 1, true),
    "a key set on another action moves there:\n" .. ini_text())
click("Clear##clear_next_shot")
seconds(2)
check(ini_text():find("bind_next_shot = \n", 1, true), "Clear removes it")
-- a held key set for Next shot cuts once, however long it's held
click("Set##set_next_shot")
tap(0x4E) -- N
command("toggle")
seconds(2)
do -- (from the start of a shot, so it doesn't end by itself meanwhile)
    local waited = 0
    repeat frame(1 / 30) waited = waited + 1 until (CVt.shot and not CVt.trans and T - CVt.shot.t0 < 0.6) or waited > 30 * 30
end
local shots_before = #shot_log
check(key(0x4E, "pressed") == true, "N is ours now")
for _ = 1, 20 do
    seconds(1 / 30)
    key(0x4E, "released") -- key repeats, as FlyWithLua reports them
end
key(0x4E, "released")
seconds(1.2) -- (time for a fade)
check(#shot_log - shots_before == 1, "holding N cut to the next shot once: " .. (#shot_log - shots_before))
command("toggle")
click("Clear##clear_next_shot")

-- 13. the shot buttons: choosing one shows it, starting a cinematic if none is running
check(not CVt.active, "not running before choosing shots")
click("Outside##mode")
check(CVt.active and CVt.reason == "manual", "choosing Outside starts a cinematic")
seconds(2)
check(CVt.shot and CVt.shot.def.kind ~= "cockpit", "of outside shots: " .. tostring(CVt.shot and CVt.shot.def.id))
click("Inside##mode")
seconds(1.5)
check(CVt.active and CVt.shot and CVt.shot.def.kind == "cockpit", "Cockpit, while it runs, switches straight to the cockpit")
click("Inside##mode")
check(CVt.active, "choosing the one already chosen leaves it running")
click("Mixed##mode")
seconds(2)
check(ini_text():find("mode = mixed", 1, true), "the choice is saved")
command("toggle")
seconds(1)
check(not CVt.active, "and it stops as usual")

-- 13a. holding a shot
command("toggle")
seconds(2)
local held = CVt.shot
command("hold")
check(CVt.hold, "Hold shot holds it")
seconds(40)
check(CVt.shot == held, "a held shot goes on past its length")
widgets = {}
build()
local held_labels = table.concat(widgets, "|")
check(held_labels:find("Holding##hold", 1, true) and held_labels:find("holding this shot", 1, true), "the window shows it's holding")
command("hold")
seconds(1)
check(not CVt.hold and CVt.shot ~= held, "let go of, it moves on")
click("Hold shot##hold")
check(CVt.hold, "the window's Hold shot button holds it too")
held = CVt.shot
click("Next shot")
seconds(1)
check(not CVt.hold and CVt.shot ~= held, "Next shot lets go and cuts")
click("Hold shot##hold")
command("toggle")
check(not CVt.hold, "stopping lets go")
click("Set##set_hold")
tap(0x48) -- H
command("toggle")
seconds(1)
check(tap(0x48) == true and CVt.hold, "a key set for Hold shot holds it")
seconds(0.5)
tap(0x48)
check(not CVt.hold, "and lets go")
command("toggle")
click("Clear##clear_hold")

-- 14. camera speed
imgui_clicks["##camera_pace"] = 2 build() imgui_clicks = {}
command("toggle")
seconds(40)
check(CVt.shot and CVt.shot.pace == 2, "shots use the camera speed")
command("toggle")
imgui_clicks["##camera_pace"] = 0.1 build() imgui_clicks = {}
command("toggle")
seconds(40)
check(CVt.shot and CVt.shot.pace == 0.1, "slow camera speed too")
command("toggle")
imgui_clicks["##camera_pace"] = 0.5 build() imgui_clicks = {}

-- 14a. panning speed, separately
imgui_clicks["##pan_pace"] = 2 build() imgui_clicks = {}
command("toggle")
seconds(40)
check(CVt.shot and CVt.shot.pan == 2 and CVt.shot.pace == 0.5, "shots use the panning speed, apart from the camera speed")
command("toggle")
imgui_clicks["##pan_pace"] = 0.1 build() imgui_clicks = {}
command("toggle")
seconds(40)
check(CVt.shot and CVt.shot.pan == 0.1, "slow panning too")
command("toggle")
imgui_clicks["##pan_pace"] = 0.5 build() imgui_clicks = {}
seconds(2)
check(ini_text():find("pan_pace = 0.5", 1, true) and not ini_text():find("shake"), "panning speed saved, no shake setting")

-- 14b. aircraft size, kept for this aircraft
local auto_size = CVt.size
imgui_clicks["##size"] = 60 build() imgui_clicks = {}
check(CVt.size == 60, "the aircraft size slider sets the size")
seconds(2)
check(ini_text():find("size:Test A320.acf = 60.0", 1, true), "and it's saved for this aircraft:\n" .. ini_text())
command("toggle")
seconds(30)
check(stats.too_close == 0, "cameras keep clear of the bigger aircraft too")
command("toggle")
click("Auto##size")
check(math.abs(CVt.size - auto_size) < 1e-6, "Auto goes back to the worked-out size")
seconds(2)
check(not ini_text():find("size:Test A320.acf", 1, true), "and forgets the setting")

-- 14c. cockpit shots stay in the cockpit: none from the cabin (no window seats)
set_mode("cockpit")
local first_cockpit = #cockpit_shots
command("toggle")
seconds(600)
check(CVt.active, "the cockpit run kept going")
command("toggle")
local in_cabin = 0
for i = first_cockpit + 1, #cockpit_shots do
    local sh = cockpit_shots[i]
    -- (the pilot's head, back over the shoulder at most, or the other pilot's seat)
    if sh.window or sh.dz > 0.4 or sh.dz < -0.1 or math.abs(sh.dx) > 2 * math.abs(CVt.eye.x) + 0.21 then
        in_cabin = in_cabin + 1
    end
end
check(#cockpit_shots - first_cockpit > 20 and in_cabin == 0,
    string.format("cockpit shots all from the pilots' seats (%d shots, %d in the cabin)", #cockpit_shots - first_cockpit, in_cabin))
-- ... wherever the head was when it started: back in the cabin (a cabin view,
-- a walk round), the cockpit shots are still from the pilot's seat; in the
-- other seat, from there
do
    local function near(a, b) return math.abs(a - b) < 1e-4 end
    local function start_with_head(x, y, z)
        set_f("sim/graphics/view/pilots_head_x", x)
        set_f("sim/graphics/view/pilots_head_y", y)
        set_f("sim/graphics/view/pilots_head_z", z)
        CVt.eye = nil
        command("toggle")
        local worst = 0
        for _ = 1, 30 * 40 do
            frame(1 / 30)
            if get_i("sim/graphics/view/view_type") == 1026 then
                worst = math.max(worst, get_f("sim/graphics/view/pilots_head_z") - (-16.5))
            end
        end
        local e = CVt.eye
        command("toggle")
        seconds(2)
        return e, worst
    end
    for _, at in ipairs({ { "back in the cabin", -0.55, 2.0, -9.0 }, { "far back in the cabin", 0.4, 1.8, 4.0 },
        { "up in the crew rest", 0, 3.4, -14.2 }, { "out by the wing", 12, 0, 0 } }) do
        local e, worst = start_with_head(at[2], at[3], at[4])
        check(e and near(e.x, -0.55) and near(e.y, 2.3) and near(e.z, -16.5) and worst < 0.4,
            string.format("head %s when it starts: cockpit shots from the pilot's seat (%s, %.2f m aft at most)", at[1],
                e and string.format("%.2f %.2f %.2f", e.x, e.y, e.z) or "none", worst))
        check(math.abs(get_f("sim/graphics/view/pilots_head_z") - at[4]) < 1e-4, "and the head goes back there after")
    end
    local e = start_with_head(0.55, 2.3, -16.4)
    check(e and near(e.x, 0.55) and e.seat == 1 and near(e.z, -16.4), "head in the other seat: cockpit shots from there")
    e = start_with_head(-0.5, 2.25, -16.3)
    check(e and near(e.x, -0.55) and near(e.z, -16.5), "head a little off the eye point: from the eye point")
    start_with_head(-0.55, 2.3, -16.5)
end

-- 14c2. window seats: an aircraft whose windows are in its files, 1.9 m out
-- and 0.62 m up, in a model that isn't placed at its centre. Every shot is
-- just inside one, and looks out through the middle of it
do
    local dir = os.getenv("TMPDIR_TEST") .. "/windowed"
    os.execute('mkdir -p "' .. dir .. '/objects"')
    local function write(path, text) local f = assert(io.open(path, "wb")) f:write(text) f:close() end
    local FT, cg, off = 0.3048, { 2, 100 }, { 5, 60 } -- feet: up, aft
    write(dir .. "/windowed.acf", table.concat({ "I", "1200 Version", "ACF", "", "P acf/_cgY " .. cg[1], "P acf/_cgZ " .. cg[2],
        "P acf/_pe_xyz/0 -1.8", "P acf/_pe_xyz/1 " .. 2.3 / FT + cg[1], "P acf/_pe_xyz/2 " .. -16.5 / FT + cg[2],
        "P _obja/0/_obj_flags 8194", "P _obja/0/_v10_att_file_stl glass.obj",
        "P _obja/0/_v10_att_y_acf_prt_ref " .. off[1], "P _obja/0/_v10_att_z_acf_prt_ref " .. off[2], "" }, "\n"))
    local v, idx, true_z = {}, {}, {}
    for _, side in ipairs({ -1, 1 }) do for i = 1, 30 do
        local z, at = -13 + 0.54 * i, #v
        if side == 1 then true_z[i] = z end
        for _, c in ipairs({ { 1.9, -0.17, -0.13 }, { 1.9, -0.17, 0.13 }, { 1.94, 0.17, 0.13 }, { 1.94, 0.17, -0.13 } }) do
            v[#v + 1] = string.format("VT %.4f %.4f %.4f 1 0 0 0 0", side * c[1], 1.9 + c[2] - (off[1] - cg[1]) * FT, z + c[3] - (off[2] - cg[2]) * FT)
        end
        for _, k in ipairs({ 0, 1, 2, 0, 2, 3 }) do idx[#idx + 1] = "IDX " .. at + k end
    end end
    write(dir .. "/objects/glass.obj", "I\n800\nOBJ\n\n" .. table.concat(v, "\n") .. "\n" .. table.concat(idx, "\n") .. "\nTRIS 0 " .. #idx .. "\n")
    local was = AIRCRAFT_FILENAME
    AIRCRAFT_PATH, AIRCRAFT_FILENAME = dir .. "/", "windowed.acf"
    seconds(5)
    widgets = {}
    build()
    check(table.concat(widgets, "|"):find("Windows found: 30 left, 30 right.", 1, true), "the loaded aircraft's windows are found by themselves")
    local seen, wrong, turned, sides, used, inside = 0, 0, 0, {}, {}, 0
    local function watch(secs)
        local last_psi, last_shot
        for _ = 1, 30 * secs do
            frame(1 / 30)
            local shot = CVt.shot
            if shot and shot.def.kind == "cockpit" and shot ~= last_shot then inside = inside + 1 end
            if shot and shot.def.id == "window_seat" and shot ~= last_shot then
                seen = seen + 1 -- (the head moves from the next frame)
                last_psi = nil
            elseif shot and shot.def.id == "window_seat" then
                local x, y, z = get_f("sim/graphics/view/pilots_head_x"), get_f("sim/graphics/view/pilots_head_y"), get_f("sim/graphics/view/pilots_head_z")
                local psi, the = math.rad(get_f("sim/graphics/view/pilots_head_psi")), math.rad(get_f("sim/graphics/view/pilots_head_the"))
                -- where the line of sight meets the glass
                local dx, dy, dz = math.cos(the) * math.sin(psi), math.sin(the), -math.cos(the) * math.cos(psi)
                local side = dx > 0 and 1 or -1
                local k = (side * 1.9 - x) / dx
                local best, which = 9, nil
                for i, w in ipairs(true_z) do local d = math.abs(z + dz * k - w) if d < best then best, which = d, i end end
                if best > 0.02 or math.abs(y + dy * k - 1.9) > 0.02 or math.abs(side * 1.9 - x - side * 0.28) > 0.01 then wrong = wrong + 1 end
                sides[side], used[which] = true, true
                if last_psi then turned = math.max(turned, math.abs(math.deg(psi) - last_psi) * 30) end
                last_psi = math.deg(psi)
            end
            last_shot = shot
        end
    end
    set_mode("cockpit")
    CVt.eye = nil
    command("toggle")
    watch(2400)
    local n = 0
    for _ in pairs(used) do n = n + 1 end
    check(seen > 40 and wrong == 0, string.format("window seats look out through the middle of a window (%d shots, %d frames wrong)", seen, wrong))
    check(sides[1] and sides[-1] and n > 12, "from both sides, and all along (" .. n .. " windows)")
    check(seen / inside > 0.2 and seen / inside < 0.5, string.format("as often as asked (%.2f of inside shots)", seen / inside))
    check(turned < 5 * 0.5 * 1.5 * 1.6, string.format("turning slowly (%.1f degrees a second)", turned))
    command("toggle")
    seconds(2)
    check(math.abs(get_f("sim/graphics/view/pilots_head_z") + 16.5) < 1e-4, "and the head goes back to the pilot's seat")
    -- Preview, from a standstill, holds one; again for another
    click("Preview##seat")
    seconds(1)
    local first = CVt.shot
    check(CVt.active and first and first.def.id == "window_seat" and CVt.hold, "Preview holds a window seat")
    imgui_clicks["##window_gap"] = 50
    build()
    imgui_clicks = {}
    seconds(1)
    check(math.abs(math.abs(get_f("sim/graphics/view/pilots_head_x")) - 1.4) < 0.01, "and the distance moves it as you watch")
    click("Preview##seat")
    check(CVt.shot ~= first and CVt.shot.def.id == "window_seat", "pressed again, another one")
    command("toggle")
    seconds(3)
    check(ini_text():find("gap:windowed.acf = 50", 1, true), "the distance is saved for this aircraft")
    -- turned off, or in another aircraft, none
    click("Window seat shots")
    local before = seen
    command("toggle")
    watch(400)
    command("toggle")
    check(seen == before, "none when they're turned off")
    click("Window seat shots")
    AIRCRAFT_PATH, AIRCRAFT_FILENAME = nil, was
    seconds(2)
    command("toggle")
    watch(400)
    command("toggle")
    seconds(2)
    check(seen == before, "none in an aircraft without windows that can be found")
end
set_mode("mixed")

-- 14d. auto-start waits until it's safe: the autopilot flying, or parked
ac.y, ac.agl, ac.vx, ac.vy, ac.vz, ac.onground = 3000, 3000, 120, 0, 0, false
set_i("sim/cockpit2/autopilot/servos_on", 0)
MOUSE_X = MOUSE_X + 40
seconds(126)
check(not CVt.active, "hand-flying, it doesn't start by itself")
widgets = {}
build()
check(table.concat(widgets, "|"):find("waiting for the autopilot, or parking", 1, true), "and the window says what it's waiting for")
set_i("sim/cockpit2/autopilot/servos_on", 1)
seconds(2) -- (input in its first second doesn't end it)
check(CVt.active and CVt.reason == "afk", "with the autopilot on, it starts")
tap(0x41)
seconds(1)
set_i("sim/cockpit2/autopilot/servos_on", 0)
set_i("sim/cockpit/autopilot/autopilot_mode", 1)
seconds(126)
check(not CVt.active, "the flight director alone isn't the autopilot")
set_i("sim/cockpit/autopilot/autopilot_mode", 2)
seconds(2)
check(CVt.active, "the older autopilot mode dataref counts too")
tap(0x41)
seconds(1)
set_i("sim/cockpit/autopilot/autopilot_mode", 0)
ac.y, ac.agl, ac.vx, ac.onground = 2.5, 2.5, 0, true
seconds(126)
check(CVt.active, "parked, it starts")
tap(0x41)
seconds(1)
ac.y, ac.agl, ac.vx, ac.onground = 3000, 3000, 120, false
click("Only when the autopilot's on, or parked")
seconds(126)
check(CVt.active, "with that turned off, it starts while hand-flying too")
tap(0x41)
seconds(1)
click("Only when the autopilot's on, or parked")
set_i("sim/cockpit2/autopilot/servos_on", 1)
seconds(2)
check(ini_text():find("afk_safe_only = true", 1, true), "the option is saved")
ac.y, ac.agl, ac.vx, ac.onground = 2.5, 2.5, 0, true
command("settings")

-- 14e. screenshots: X-Plane's screenshot key doesn't end a cinematic, and the
-- window and messages step out of the picture while it's taken
if lib then do
    local SHOT, SHOT_KEY, SHOT_MODS = "sim/operation/screenshot", 0x20, { shift = true }
    local SNAPt = upvalue(upvalue(ForzaViews_tick, "fn"), "SNAP")
    local taken = {}
    harness_xp_screenshot = function()
        local w = next(windows)
        table.insert(taken, { T = T, wnd = w and w.visible or false, strings = drawn.last_strings })
    end
    -- the user presses X-Plane's screenshot key (or a joystick button for it):
    -- FlyWithLua sees the key, then X-Plane runs the command
    local function press(button)
        if button then lib.mock_set_button(button, 1) else key(SHOT_KEY, "pressed", SHOT_MODS) end
        local now_taken = lib.mock_command(SHOT, 0) == 1
        if now_taken then harness_xp_screenshot() end
        for _ = 1, button and 9 or 2 do frame(1 / 30) end -- (a button held long enough to be seen)
        if button then lib.mock_set_button(button, 0) else key(SHOT_KEY, "released", SHOT_MODS) end
        lib.mock_command(SHOT, 2)
        return now_taken
    end
    MOUSE_X = MOUSE_X + 10 -- (input: no auto-start meanwhile)
    if next(windows) then command("settings") end
    if CVt.active then command("toggle") end
    seconds(4) -- (no messages left)
    check(lib.mock_handlers(SHOT) == 1 and lib.mock_loops() == 1 and lib.mock_loops_active() == 1,
        "a handler on X-Plane's screenshot command, with its watchdog")

    -- nothing of ours on screen: X-Plane takes it straight away
    local n0 = #taken
    check(press() and #taken == n0 + 1, "with nothing of ours on screen, X-Plane takes it at once")
    seconds(1)
    check(#taken == n0 + 1, "just the once")

    -- the window open: it goes, X-Plane takes it, it comes back
    command("settings")
    local w = next(windows)
    seconds(0.5)
    n0 = #taken
    key(SHOT_KEY, "pressed", SHOT_MODS)
    check(lib.mock_command(SHOT, 0) == 0 and #taken == n0, "with the window open, the screenshot waits")
    check(w.visible == false, "while the window goes")
    local before = 0
    for i = 1, 10 do
        frame(1 / 30)
        if i == 2 then
            key(SHOT_KEY, "released", SHOT_MODS)
            check(lib.mock_command(SHOT, 2) == 0, "(the key's release waits with it)")
        end
        if #taken == n0 then
            before = before + 1
            check(not w.visible, "frames drawn without the window")
        end
    end
    check(#taken == n0 + 1, "then X-Plane takes it, once: " .. (#taken - n0))
    check(taken[#taken] and taken[#taken].wnd == false, "without the window in it")
    check(before >= 2 and before <= 3, "a couple of frames later: " .. before)
    seconds(0.5)
    check(w.visible and next(windows) == w and SNAPt.state == nil, "and then the window's back")

    -- popped out into a window of its own, it's not in X-Plane's picture: nothing to wait for
    w.popped = true
    n0 = #taken
    check(press() and w.visible, "a popped-out window stays, and the screenshot doesn't wait")
    w.popped = nil
    seconds(1)

    -- a FlyWithLua that closes a window once it's hidden: it opens again afterwards
    FlyWithLua_closes_hidden = true
    n0 = #taken
    press()
    seconds(1)
    FlyWithLua_closes_hidden = nil
    local w2 = next(windows)
    check(#taken == n0 + 1 and taken[#taken].wnd == false, "screenshot taken")
    check(w2 and w2 ~= w and w2.visible, "the window closed by FlyWithLua opens again")
    command("settings")
    check(next(windows) == nil, "(and closes as usual)")

    -- a message on screen: it goes too, and comes back
    command("toggle_afk")
    seconds(0.3)
    check(drawn.last_strings > 0, "a message on screen")
    n0 = #taken
    key(SHOT_KEY, "pressed", SHOT_MODS)
    check(lib.mock_command(SHOT, 0) == 0, "with a message on screen, the screenshot waits")
    local strings = 0
    for i = 1, 6 do
        frame(1 / 30)
        if #taken == n0 then strings = strings + drawn.last_strings end
    end
    key(SHOT_KEY, "released", SHOT_MODS)
    lib.mock_command(SHOT, 2)
    check(#taken == n0 + 1 and taken[#taken].strings == 0 and strings == 0, "then is taken without the message")
    seconds(0.5)
    check(drawn.last_strings > 0, "which comes back")
    command("toggle_afk")
    seconds(3)

    -- the key doesn't end a cinematic, even one that any input ends
    command("toggle")
    CVt.reason = "afk"
    seconds(2)
    press()
    seconds(1)
    check(CVt.active, "X-Plane's screenshot key doesn't end a cinematic")
    press(21)
    seconds(1)
    check(CVt.active, "nor a joystick button for it")
    -- holding a shot with the window's button, then a screenshot of it
    CVt.reason = "manual"
    command("settings")
    click("Hold shot##hold")
    local held = CVt.shot
    seconds(1)
    n0 = #taken
    press()
    seconds(1)
    check(#taken == n0 + 1 and taken[#taken].wnd == false, "a held shot, taken without the window")
    check(CVt.active and CVt.hold and CVt.shot == held and next(windows) and next(windows).visible,
        "the shot still held, the window back")
    click("Hold shot##hold")
    command("settings")
    CVt.reason = "afk"
    tap(0x41)
    seconds(1)
    check(not CVt.active, "any other key still ends it")

    -- FlyWithLua stops (another script's error): the handler mustn't be left
    -- for X-Plane to call once FlyWithLua closes Lua on the next reload
    command("settings")
    seconds(1)
    local function stalled(n) for _ = 1, n do T = T + 1 / 30 lib.mock_set_time(T) lib.mock_run_loops() end end
    -- drawing, but no frame loop (as if a pause stopped it): no waiting either
    for _ = 1, 20 do
        T = T + 1 / 30 lib.mock_set_time(T)
        in_draw = true run(chunks.draw) in_draw = false
    end
    check(lib.mock_command(SHOT, 0) == 1 and next(windows).visible, "no frame loop running: a screenshot doesn't wait")
    lib.mock_command(SHOT, 2)
    seconds(1)
    stalled(20)
    n0 = #taken
    local passed = lib.mock_command(SHOT, 0) == 1
    check(passed and next(windows) and next(windows).visible, "stopped, a screenshot doesn't wait for frames that won't come")
    lib.mock_command(SHOT, 2)
    stalled(40)
    check(lib.mock_handlers(SHOT) == 0 and lib.mock_loops_active() == 0,
        "stopped for a second or so: the handler goes, and the watchdog sleeps")
    check(lib.mock_loops() == 1, "(still there for when the frames come back)")
    seconds(1)
    check(lib.mock_handlers(SHOT) == 1 and lib.mock_loops_active() == 1, "frames back, the handler's back")
    command("settings")
    check(next(windows) == nil, "window closed")
    harness_xp_screenshot = nil
end end

-- 15. settings window
command("settings")
wnd = next(windows)
build()
check(#widgets > 10, "settings window built")
imgui_clicks["##afk_timeout"] = 300
imgui_clicks["Inside##mode"] = true
build()
imgui_clicks = {}
click("Start when I'm away from the controls")
imgui_clicks["##afk_timeout"] = 500 -- disabled now: no effect
build()
imgui_clicks = {}
seconds(3)
local ini = ini_text()
check(ini:find("afk_enabled = false") and ini:find("afk_timeout = 300") and ini:find("mode = cockpit"), "settings saved:\n" .. ini)
command("settings")
check(next(windows) == nil, "settings window closed")

-- 16. exit hook
run({ commands["FlyWithLua/forza_views/toggle"] })
seconds(2)
-- (FlyWithLua runs everyone's on-exit code in one go, an error stopping the rest)
check(not pcall(assert(loadstring(DO_ON_EXIT_LUA_CODE))), "an earlier script's exit code fails")
check(lib == nil or (lib.mock_handlers("sim/operation/screenshot") == 0 and lib.mock_loops() == 0),
    "but the screenshot handler and its watchdog were let go first")
run(exit_code)
check(lib == nil or lib.mock_camera_controlled() == 0, "camera released on exit")

-- 17. the old version (cinematic_view.lua) loaded too: this one stands down and says so
do
    ForzaViews_tick = nil
    CinematicView_tick = function() end
    local frames_before, draws_before, logs_before = #chunks.frame, #chunks.draw, #logs
    local ok2, err2 = pcall(dofile, script)
    check(ok2, "loads beside the old version: " .. tostring(err2))
    check(#chunks.frame == frames_before and #chunks.draw == draws_before + 1 and ForzaViews_tick == nil,
        "with the old version running, it stands down")
    check(#logs == logs_before + 1 and logs[#logs]:find("remove cinematic_view.lua", 1, true), "and says to remove the old one")
    in_draw = true
    run({ chunks.draw[#chunks.draw] })
    in_draw = false
    check(drawn.strings[#drawn.strings] and drawn.strings[#drawn.strings]:find("cinematic_view.lua", 1, true), "on screen too")
    CinematicView_tick = nil
end

-- 18. two copies of the script loaded (FlyWithLua loads every .lua in Scripts):
-- the one loaded last takes over, and whichever can says so, in its first frames
do
    local V = assert(io.open(script)):read("*a"):match('local VERSION = "([^"]+)"')
    local function load_copy(what)
        local ok3, err3 = pcall(dofile, script)
        check(ok3, what .. ": loads: " .. tostring(err3))
        return #logs
    end
    local function says(what, l0, pattern)
        local n0 = #drawn.strings
        in_draw = true
        for _ = 1, 12 do run({ "ForzaViews_copy_check()" }) end
        in_draw = false
        local s, n = drawn.strings[#drawn.strings], 0
        for i = l0 + 1, #logs do if logs[i]:find(pattern or "cop", 1, true) then n = n + 1 end end
        if pattern then
            check(#drawn.strings == n0 + 12 and s and s:find(pattern, 1, true), what .. ": on screen: " .. tostring(s))
            check(n == 1, what .. ": once in Log.txt (" .. n .. ")")
        else
            check(#drawn.strings == n0 and n == 0, what .. ": nothing said (" .. n .. " in Log.txt)")
        end
    end
    -- just the one
    ForzaViews_tick, ForzaViews_version = nil, nil
    says("one copy", load_copy("one copy"))
    -- an older copy, without the check, loaded after this one: its functions replace ours
    ForzaViews_tick, ForzaViews_version = nil, nil
    local l0 = load_copy("an older copy after")
    ForzaViews_tick = function() end
    says("an older copy after", l0, "an older copy is loaded too, and running instead of " .. V)
    -- this version loaded after an older one
    ForzaViews_tick, ForzaViews_version = function() end, nil
    says("after an older copy", load_copy("after an older copy"),
        "two copies are loaded (an older version and " .. V .. ", which is running)")
    -- and after a copy of itself
    says("after a copy of itself", load_copy("after a copy of itself"),
        "two copies are loaded (" .. V .. " and " .. V .. ", which is running)")
    run(exit_code)
end

if mode == "ffi" then
    local sectors, zoomed, wide, el_lo, el_hi = {}, false, false, 90, -90
    local nsec = 0
    for _, sh in ipairs(orbiting_shots) do
        local sec = math.floor((sh.az0 % 360) / 45)
        if not sectors[sec] then sectors[sec] = true nsec = nsec + 1 end
        if sh.zoom > 1 then zoomed = true else wide = true end
        el_lo, el_hi = math.min(el_lo, sh.el0), math.max(el_hi, sh.el0)
    end
    print(string.format("  %d orbiting shots generated: %d of 8 directions, elevations %.0f..%.0f", #orbiting_shots, nsec, el_lo, el_hi))
    check(#orbiting_shots >= 20 and nsec >= 6, "orbiting shots come from all round the aircraft")
    check(zoomed and wide, "with long lenses and wide ones")
    check(el_hi - el_lo > 40, "from low and high")
end
for i = #cockpit_shots, 1, -1 do if cockpit_shots[i].def.id ~= "cockpit" then table.remove(cockpit_shots, i) end end -- (window seats: 14c2)
local bobbing = 0
for _, sh in ipairs(cockpit_shots) do
    local _, y0, _, _, the0 = sh.def.update(sh, CVt.eye or { x = -0.55, seat = -1 }, 0)
    for i = 1, 10 do
        local _, y, _, _, the = sh.def.update(sh, CVt.eye or { x = -0.55, seat = -1 }, sh.duration * i / 10)
        if math.abs(y - y0) > 1e-9 or math.abs(the - the0) > 1e-9 then bobbing = bobbing + 1 end
    end
end
check(#cockpit_shots > 5 and bobbing == 0, "cockpit shots hold the head steady (" .. #cockpit_shots .. " shots)")
local fast_pans = 0
for _, sh in ipairs(cockpit_shots) do
    if math.abs(sh.dpsi) > math.min(5 * sh.pan * sh.duration * 1.5, 40) + 1e-6 then fast_pans = fast_pans + 1 end
end
check(fast_pans == 0, "cockpit pans keep to the panning speed")
for id, ps in pairs(per_shot) do
    print(string.format("  %-9s frames %5d  max off-axis (x zoom) %5.1f deg  dist %6.1f..%6.1f m  zoom<=%.2f  |roll|<=%.1f",
        id, ps.n, ps.ang, ps.dmin, ps.dmax, ps.zmax, ps.rollmax))
    check(ps.ang < 40, id .. " keeps the aircraft in frame")
end
if mode == "ffi" then
    check(stats.glides > 0, "glides came up")
    check(stats.glide_over == 0, "glides keep to their pace (fastest " .. stats.glide_rate .. " of it)")
    check(stats.glide_jump < 0.1, "and never jump in or out: " .. stats.glide_jump)
end
check(stats.overzoom == 0, "zooming past 4x stops at the aircraft three times the picture's width (" .. stats.overzoom .. " frames over)")
check(stats.cockpit_all > 300, "cockpit shots ran")
check(stats.head_moved, "head moved in cockpit shots")
local kinds = 0
for _ in pairs(shots_seen) do kinds = kinds + 1 end
check(kinds >= 3, "several kinds of shot (" .. kinds .. ")")
for _, l in ipairs(logs) do if l:find("error") then print("log: " .. l) check(false, "no errors logged") end end
print(string.format("%s: %d checks, %d failed", mode, checks, fails))
os.exit(fails == 0 and 0 or 1)
