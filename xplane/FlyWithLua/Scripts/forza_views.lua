--[[
    Forza Views for X-Plane 12
    A FlyWithLua NG+ script

    A self-directing camera in the spirit of Forza Horizon's garage camera
    and the Need for Speed games' attract modes. Every shot is generated as it
    starts rather than picked from a list, in two families. Showcase sequences
    show the aircraft off: quick shots of its parts (nose, wingtip, intake,
    wheels, fin...), cut straight from one to the next, camera and target both
    gliding along the airframe, ending on a hero shot. The others suit what
    the aircraft is doing: a walkaround parked, a follow car taxiing, a chase
    car on the runway, departures and approaches, formation in cruise, a
    spotter at the airport on the ground and low, cameras moving round it or
    standing by its path. Then there's the pilot's view in the cockpit, a
    passenger's from a window seat (where the aircraft's windows can be found
    in its files), and letterbox bars and fades. At sunrise and sunset cameras line up with the
    low sun; at night they stay close; terrain never hides the aircraft for
    long; in thick cloud the shots move into the cockpit.

    Where the parts are, and so where cameras can go, is read from the
    aircraft's own .acf file (never changed).

    It can be switched on and off by hand, and it starts by itself after a
    while with no keyboard, mouse or joystick input (any input ends it again).
    X-Plane's zoom keys (+ and -) and the mouse wheel zoom the cinematic
    camera (in every shot, cockpit included). X-Plane's screenshot key
    doesn't end it, and the window and messages step out of the screenshot,
    as X-Plane's own windows do.

    Install: copy this file to X-Plane 12/Resources/plugins/FlyWithLua/Scripts/
    It used to be called cinematic_view.lua: remove that file if it's there
    (with both, this one stands down and says so). Settings carry over;
    joystick buttons need assigning to the new commands below.

    Everything is in one window: Plugins > FlyWithLua > FlyWithLua Macros >
    Forza Views. It starts and stops the cinematic, holds all the settings
    and lets you set a key for each action. Settings and keys are saved next
    to this script in forza_views.ini.

    Each action is also an X-Plane command, for joystick buttons (Settings >
    Joystick, search for "forza"):
        FlyWithLua/forza_views/toggle       start/stop
        FlyWithLua/forza_views/next_shot    cut to the next shot
        FlyWithLua/forza_views/hold         hold the shot / let it go on
        FlyWithLua/forza_views/toggle_afk   auto-start when away on/off
        FlyWithLua/forza_views/settings     show/hide the window

    How it moves the camera: outside shots take control of X-Plane's camera
    through the plugin SDK (XPLMControlCamera, called through LuaJIT's FFI),
    and cockpit and window seat shots move the pilot's head in the 3D cockpit. If the SDK
    library can't be loaded, outside shots fall back to X-Plane's own chase,
    circle and flyby views.
--]]

local VERSION = "4.3"

-- The earlier version of this script, cinematic_view.lua, still in the
-- Scripts folder (FlyWithLua loads it first): two would fight over the
-- camera and the keys, so this one stands down, and says why in Log.txt and
-- on screen for a while.
if ForzaViews_old_version_warning == nil and CinematicView_tick ~= nil then
    local text = "Forza Views: remove cinematic_view.lua (its old version) from FlyWithLua's Scripts folder, then reload the scripts"
    if logMsg then logMsg(text) end
    local frames = 0
    function ForzaViews_old_version_warning()
        frames = frames + 1
        if frames < 60 * 30 and draw_string then draw_string(40, (SCREEN_HEIGHT or 1080) - 60, text, 1, 0.75, 0.3) end
    end
    if do_every_draw then do_every_draw("ForzaViews_old_version_warning()") end
    do return end
end

-- Another copy of this script loaded too (FlyWithLua loads every .lua file
-- in Scripts: an update saved beside the old file as "forza_views (1).lua",
-- say). The copy loaded last takes over, so the old one can be running
-- without it showing. Each copy notes whether one was here first, and a
-- check below says so, in Log.txt and on screen for a while.
local EARLIER_COPY = ForzaViews_tick ~= nil and (ForzaViews_version or "an older version") or nil
ForzaViews_version = VERSION

------------------------------------------------------------------------------
-- Settings
------------------------------------------------------------------------------

local DEFAULTS = {
    afk_enabled = true,           -- start by itself when you're away
    afk_timeout = 120,            -- seconds without input before it starts
    afk_safe_only = true,         -- start by itself only with the autopilot on, or parked
    mode = "mixed",               -- "mixed", "outside" or "cockpit"
    cockpit_share = 30,           -- % of the time in the cockpit in mixed mode
    showcase_share = 50,          -- % of the time outside showing off the aircraft (the rest suits what it's doing)
    shot_min = 7,                 -- shortest shot, seconds (showcase shots are quicker: about 5.5)
    shot_max = 14,                -- longest shot, seconds
    camera_pace = 0.5,            -- camera speed: how fast cameras move (0.1 to 2)
    pan_pace = 0.5,               -- panning speed: how fast cameras turn (0.1 to 2)
    letterbox = true,             -- cinema bars top and bottom
    fades = true,                 -- dip to black between some shots
    glide = true,                 -- now and then fly from one outside shot to the next
    wide_angle = true,            -- some hero shots and close-ups on a wide-angle lens
    window_seat = true,           -- shots from the cabin windows, where they can be found
    window_share = 35,            -- % of the inside shots that are from a window seat
    cloud_cockpit = true,         -- in thick cloud, cockpit shots until out of it
    manual_exit_on_input = false, -- any input also ends a cinematic you started yourself
    joystick_deadband = 0.03,     -- how far an axis must move to count as input
    -- keys, as "<virtual key> <modifiers> <name>" (modifiers: 1 shift, 2 ctrl, 4 alt); empty for none
    bind_toggle = "",
    bind_next_shot = "",
    bind_hold = "",
    bind_toggle_afk = "",
    bind_settings = "",
    mini = false,                 -- the window in its small form: just the buttons
    -- learned, not set: X-Plane's number for its chase view, so views can be
    -- switched without X-Plane announcing each change (0 until learned)
    chase_view = 0,
    -- which version's defaults the file was saved with
    defaults = 4,
}

local MODES = { "mixed", "outside", "cockpit" }

local settings = {}
for k, v in pairs(DEFAULTS) do settings[k] = v end

-- Aircraft sizes set by hand, by aircraft file, saved in the ini as
-- "size:<file> = <metres>".
local aircraft_sizes = {}

-- How far window seat shots are from the glass, where it's been set by hand:
-- by aircraft file, saved in the ini as "gap:<file> = <centimetres>".
local window_gaps = {}

local function settings_path(name)
    local dir = SCRIPT_DIRECTORY or ""
    local last = dir:sub(-1)
    if dir ~= "" and last ~= "/" and last ~= "\\" then dir = dir .. "/" end
    return dir .. (name or "forza_views.ini")
end

local function sanitize_settings()
    local s = settings
    if s.mode ~= "mixed" and s.mode ~= "outside" and s.mode ~= "cockpit" then s.mode = "mixed" end
    s.afk_timeout = math.max(10, math.min(3600, math.floor(s.afk_timeout + 0.5)))
    s.cockpit_share = math.max(0, math.min(100, math.floor(s.cockpit_share + 0.5)))
    s.showcase_share = math.max(0, math.min(100, math.floor(s.showcase_share + 0.5)))
    s.window_share = math.max(0, math.min(100, math.floor(s.window_share + 0.5)))
    s.shot_min = math.max(3, math.min(60, s.shot_min))
    s.shot_max = math.max(s.shot_min, math.min(90, s.shot_max))
    s.camera_pace = math.max(0.1, math.min(2, s.camera_pace))
    s.pan_pace = math.max(0.1, math.min(2, s.pan_pace))
    s.chase_view = math.max(0, math.floor(s.chase_view))
    s.joystick_deadband = math.max(0.001, math.min(0.5, s.joystick_deadband))
    for k, v in pairs(s) do
        if k:match("^bind_") and v ~= "" and not v:match("^%d+ %d+ .+$") then s[k] = "" end
    end
end

-- Reads the settings; "old" if they came from the file the script used
-- under its earlier name, cinematic_view.ini.
local function load_settings()
    local f = io.open(settings_path(), "r")
    local from = "new"
    if not f then
        f, from = io.open(settings_path("cinematic_view.ini"), "r"), "old"
    end
    if not f then return end
    settings.defaults = 3 -- (files saved before 4.0 don't say)
    for line in f:lines() do
        local plane, metres = line:match("^size:(.-)%s*=%s*([%d%.]+)%s*$")
        if plane and tonumber(metres) then aircraft_sizes[plane] = tonumber(metres) end
        local seat, cm = line:match("^gap:(.-)%s*=%s*([%d%.]+)%s*$")
        if seat and tonumber(cm) then window_gaps[seat] = math.max(10, math.min(80, tonumber(cm))) end
        local key, value = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
        local default = key and DEFAULTS[key]
        if default ~= nil then
            if type(default) == "boolean" then
                settings[key] = (value == "true")
            elseif type(default) == "number" then
                settings[key] = tonumber(value) or default
            else
                settings[key] = value
            end
        end
    end
    f:close()
    -- the Showcase default went from 35 to 50 in 4.0: someone still on the old
    -- default gets the new one; a share they chose is kept
    if settings.defaults < 4 and settings.showcase_share == 35 then settings.showcase_share = DEFAULTS.showcase_share end
    settings.defaults = DEFAULTS.defaults
    sanitize_settings()
    return from
end

local function save_settings()
    local f = io.open(settings_path(), "w")
    if not f then return end
    f:write("# Forza Views settings (written by forza_views.lua)\n")
    local keys = {}
    for k in pairs(DEFAULTS) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do f:write(k, " = ", tostring(settings[k]), "\n") end
    for _, kept in ipairs({ { "size:", aircraft_sizes, "%.1f" }, { "gap:", window_gaps, "%.0f" } }) do
        local planes = {}
        for plane in pairs(kept[2]) do planes[#planes + 1] = plane end
        table.sort(planes)
        for _, plane in ipairs(planes) do f:write(kept[1], plane, " = ", string.format(kept[3], kept[2][plane]), "\n") end
    end
    f:close()
end

------------------------------------------------------------------------------
-- Math helpers
------------------------------------------------------------------------------

local M = {}
local sin, cos, sqrt, atan2 = math.sin, math.cos, math.sqrt, math.atan2
local rad, deg, abs = math.rad, math.deg, math.abs

function M.clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
function M.lerp(a, b, k) return a + (b - a) * k end
function M.ease(k) k = M.clamp(k, 0, 1) return k * k * (3 - 2 * k) end
-- Through a shot at a steady speed: it's moving at the cut in and still moving
-- at the cut out. Held past its end, it coasts to a stop a little further on.
function M.steady(k)
    if k <= 1 then return math.max(k, 0) end
    return 1 + 0.2 * (1 - math.exp((1 - k) / 0.2))
end
function M.wrap180(a) return (a + 180) % 360 - 180 end
function M.rand(lo, hi) return lo + (hi - lo) * math.random() end
function M.sign() return math.random() < 0.5 and -1 or 1 end
-- Fraction to move toward a target this frame for a lag of tau seconds.
function M.smooth(dt, tau) return 1 - math.exp(-dt / tau) end
function M.approach_angle(cur, target, k) return cur + M.wrap180(target - cur) * k end

-- Rotates a vector from aircraft axes (x right, y up, z aft) into X-Plane's
-- local OpenGL axes (x east, y up, z south), for heading psi, pitch theta and
-- roll phi in degrees: the same rotations X-Plane draws the aircraft with.
function M.body_to_world(x, y, z, psi, the, phi)
    local a = rad(-phi)
    local ca, sa = cos(a), sin(a)
    x, y = x * ca - y * sa, x * sa + y * ca
    a = rad(the)
    ca, sa = cos(a), sin(a)
    y, z = y * ca - z * sa, y * sa + z * ca
    a = rad(-psi)
    ca, sa = cos(a), sin(a)
    x, z = x * ca + z * sa, -x * sa + z * ca
    return x, y, z
end

-- And back: X-Plane's local axes into aircraft axes.
function M.world_to_body(x, y, z, psi, the, phi)
    local a = rad(psi)
    local ca, sa = cos(a), sin(a)
    x, z = x * ca + z * sa, -x * sa + z * ca
    a = rad(-the)
    ca, sa = cos(a), sin(a)
    y, z = y * ca - z * sa, y * sa + z * ca
    a = rad(phi)
    ca, sa = cos(a), sin(a)
    x, y = x * ca - y * sa, x * sa + y * ca
    return x, y, z
end

-- Heading and pitch (degrees) of a camera at c looking at t.
function M.look_at(cx, cy, cz, tx, ty, tz)
    local dx, dy, dz = tx - cx, ty - cy, tz - cz
    return deg(atan2(dx, -dz)), deg(atan2(dy, sqrt(dx * dx + dz * dz)))
end

-- Roll (degrees) that turns a camera with this heading and pitch so that its
-- up direction matches the world vector u.
function M.roll_for(h, p, ux, uy, uz)
    h, p = rad(h), rad(p)
    local r = ux * cos(h) + uz * sin(h)
    local u = -ux * sin(p) * sin(h) + uy * cos(p) + uz * sin(p) * cos(h)
    return deg(atan2(r, u))
end

------------------------------------------------------------------------------
-- X-Plane access: the plugin SDK through LuaJIT's FFI when it can be loaded,
-- FlyWithLua's own dataref functions otherwise
------------------------------------------------------------------------------

local XP = { lib = nil, ffi = nil, camera_ok = false }

do
    local ok, ffi = pcall(require, "ffi")
    if ok and ffi then
        XP.ffi = ffi
        -- Each declaration on its own, so one another script already made
        -- doesn't stop the rest. Pointers are void * so they match any
        -- earlier declaration too.
        local function cdef(s) pcall(ffi.cdef, s) end
        XP.cdef = cdef
        cdef("typedef struct { float x, y, z, pitch, heading, roll, zoom; } forza_views_cam_t;")
        cdef("typedef int (*forza_views_cam_f)(forza_views_cam_t *, int, void *);")
        cdef([[typedef struct { int structSize; float locationX, locationY, locationZ;
            float normalX, normalY, normalZ; float velocityX, velocityY, velocityZ;
            int is_wet; } forza_views_probe_t;]])
        cdef("void *XPLMFindDataRef(const char *);")
        cdef("void *XPLMFindCommand(const char *);")
        cdef("int XPLMGetDatai(void *);")
        cdef("void XPLMSetDatai(void *, int);")
        cdef("float XPLMGetDataf(void *);")
        cdef("void XPLMSetDataf(void *, float);")
        cdef("void XPLMSetDatad(void *, double);")
        cdef("double XPLMGetDatad(void *);")
        cdef("int XPLMGetDatavf(void *, float *, int, int);")
        cdef("int XPLMGetDatavi(void *, int *, int, int);")
        cdef("float XPLMGetElapsedTime(void);")
        cdef("void XPLMControlCamera(int, void *, void *);")
        cdef("void XPLMDontControlCamera(void);")
        cdef("typedef int (*forza_views_cmd_f)(void *, int, void *);")
        cdef("typedef float (*forza_views_loop_f)(float, float, int, void *);")
        cdef("void XPLMRegisterCommandHandler(void *, void *, int, void *);")
        cdef("void XPLMUnregisterCommandHandler(void *, void *, int, void *);")
        cdef("void XPLMRegisterFlightLoopCallback(void *, float, void *);")
        cdef("void XPLMUnregisterFlightLoopCallback(void *, void *);")
        cdef("void XPLMSetFlightLoopCallbackInterval(void *, float, int, void *);")
        cdef("void *XPLMCreateProbe(int);")
        cdef("void XPLMDestroyProbe(void *);")
        cdef("int XPLMProbeTerrainXYZ(void *, float, float, float, void *);")

        local names = {}
        local root = type(SYSTEM_DIRECTORY) == "string" and SYSTEM_DIRECTORY or ""
        if SYSTEM == "IBM" then
            names = { "XPLM_64", "XPLM" }
        elseif SYSTEM == "LIN" then
            names = { "Resources/plugins/XPLM_64.so", root .. "Resources/plugins/XPLM_64.so" }
        elseif SYSTEM == "APL" then
            names = { "Resources/plugins/XPLM.framework/XPLM", root .. "Resources/plugins/XPLM.framework/XPLM" }
        end
        for _, name in ipairs(names) do
            local loaded, lib = pcall(ffi.load, name)
            if loaded and lib then
                local works = pcall(function()
                    return lib.XPLMFindDataRef("sim/graphics/view/view_type") ~= nil
                        and lib.XPLMGetElapsedTime() >= 0
                end)
                if works then XP.lib = lib break end
            end
        end
    end
end

function XP.find(name)
    if XP.lib then
        local r = XP.lib.XPLMFindDataRef(name)
        if r == nil then return nil end -- a NULL pointer is truthy in Lua
        return r
    end
    if XPLMFindDataRef then return XPLMFindDataRef(name) end
    return nil
end

if XP.lib then
    local lib = XP.lib
    XP.geti = function(r) return lib.XPLMGetDatai(r) end
    XP.getf = function(r) return lib.XPLMGetDataf(r) end
    XP.getd = function(r) return lib.XPLMGetDatad(r) end
    XP.seti = function(r, v) lib.XPLMSetDatai(r, v) end
    XP.setf = function(r, v) lib.XPLMSetDataf(r, v) end
    XP.setd = function(r, v) lib.XPLMSetDatad(r, v) end
else
    XP.geti = function(r) return XPLMGetDatai(r) end
    XP.getf = function(r) return XPLMGetDataf(r) end
    XP.getd = function(r) return XPLMGetDatad(r) end
    XP.seti = function(r, v) XPLMSetDatai(r, v) end
    XP.setf = function(r, v) XPLMSetDataf(r, v) end
    XP.setd = function(r, v) XPLMSetDatad(r, v) end
end

local R = {}
do
    local list = {
        x = "sim/flightmodel/position/local_x",
        y = "sim/flightmodel/position/local_y",
        z = "sim/flightmodel/position/local_z",
        psi = "sim/flightmodel/position/psi",
        the = "sim/flightmodel/position/theta",
        phi = "sim/flightmodel/position/phi",
        vx = "sim/flightmodel/position/local_vx",
        vy = "sim/flightmodel/position/local_vy",
        vz = "sim/flightmodel/position/local_vz",
        agl = "sim/flightmodel/position/y_agl",
        elev = "sim/flightmodel/position/elevation",
        sun_pitch = "sim/graphics/scenery/sun_pitch_degrees",
        sun_heading = "sim/graphics/scenery/sun_heading_degrees",
        paused = "sim/time/paused",
        frame_period = "sim/operation/misc/frame_rate_period",
        view_type = "sim/graphics/view/view_type",
        head_x = "sim/graphics/view/pilots_head_x",
        head_y = "sim/graphics/view/pilots_head_y",
        head_z = "sim/graphics/view/pilots_head_z",
        head_psi = "sim/graphics/view/pilots_head_psi",
        head_the = "sim/graphics/view/pilots_head_the",
        head_phi = "sim/graphics/view/pilots_head_phi",
        eye_x = "sim/aircraft/view/acf_peX",
        eye_y = "sim/aircraft/view/acf_peY",
        eye_z = "sim/aircraft/view/acf_peZ",
        size_x = "sim/aircraft/view/acf_size_x",
        size_z = "sim/aircraft/view/acf_size_z",
        m_max = "sim/aircraft/weight/acf_m_max",
        vr = "sim/graphics/VR/enabled",
        onground = "sim/flightmodel/failures/onground_any",
        -- where the gear and engines are, for the close shots
        tire_x = "sim/flightmodel/parts/tire_x_no_deflection",
        tire_y = "sim/flightmodel/parts/tire_y_no_deflection",
        tire_z = "sim/flightmodel/parts/tire_z_no_deflection",
        gear_down = "sim/flightmodel2/gear/deploy_ratio",
        num_engines = "sim/aircraft/engine/acf_num_engines",
        eng_x = "sim/flightmodel2/engines/location_x_mtr",
        eng_y = "sim/flightmodel2/engines/location_y_mtr",
        eng_z = "sim/flightmodel2/engines/location_z_mtr",
        fov = "sim/graphics/view/field_of_view_deg",
        axes = "sim/joystick/joystick_axis_values",
        buttons = "sim/joystick/joystick_button_values",
    }
    for key, name in pairs(list) do R[key] = XP.find(name) end
    -- older names for some of them
    local older = {
        tire_x = "sim/aircraft/parts/acf_gear_xnodef",
        tire_y = "sim/aircraft/parts/acf_gear_ynodef",
        tire_z = "sim/aircraft/parts/acf_gear_znodef",
    }
    for key, name in pairs(older) do R[key] = R[key] or XP.find(name) end
end

local function gi(r, default) if r then return XP.geti(r) end return default or 0 end
local function gf(r, default) if r then return XP.getf(r) end return default or 0 end
local function gd(r, default) if r then return XP.getd(r) end return default or 0 end

local VIEW_3D_COCKPIT = 1026
local CMD_COCKPIT = "sim/view/3d_cockpit_cmnd_look"
local CMD_CHASE = "sim/view/chase"

------------------------------------------------------------------------------
-- State
------------------------------------------------------------------------------

local CV = {
    active = false,
    reason = nil,           -- "manual" or "afk"
    started_at = 0,
    shot = nil,             -- the running shot: { def, t0, duration, ... }
    trans = nil,            -- a fade in progress: { phase, t0, def }
    fade = 0,               -- black overlay, 0..1
    bars = 0,               -- letterbox, 0..1
    settle = 0,             -- frames to wait for a view change to take effect
    expected_view = nil,    -- view_type while a shot runs; a change means the user picked a view
    base_view = nil,        -- "chase", "cockpit" or a built-in view command
    recent = {},            -- ids of the last few shots
    saved_view = nil,
    saved_head = nil,
    eye = nil,              -- cockpit eye point for this cinematic
    restore_frames = 0,
    restore_view_check = 0,
    cam_active = false,
    cam_lost = false,
    cam_releasing = false,
    cam_error = nil,
    cam_last = nil,
    heartbeat = 0,
    last_tick = 0,
    fclock = 0,             -- frame-time clock when the SDK timer isn't available
    last_input = 0,
    input_flag = false,
    input_stop_at = -100,
    afk_armed = true,
    mx = nil, my = nil,
    joy_t = 0,
    head_prev = nil,
    toast_text = nil, toast_until = 0,
    dirty = false, dirty_t = 0,
    errors = 0, disabled = false, logged = {},
    draw_last = nil,
    tick_last = nil,
    size = 15,
    user_zoom = 1,          -- zoom set with + and - during a cinematic, as shown (eased)
    zoom_target = 1,        -- where the zoom is heading
    zoom_limit = 4,         -- how far + and - may zoom in on this camera
    zoom_from = 1,          -- the target when this zoom began, so a tap still makes a step
    zoom_dir = 0,           -- +1 zooming in, -1 zooming out
    zoom_held = 0,          -- seconds this zoom has been held; it ramps up
    taken = {},             -- keys we're holding on to, by virtual key (see take_key)
    taken_recent = {},      -- keys let go of in the last second
    view_target = nil,      -- a view being switched to, checked once it has settled
    view_before = nil,
    view_by_command = false,
    learned_views = {},     -- X-Plane's numbers for its own views, by command
    capturing = nil,        -- action waiting for its new key in the settings window
    ignore_buttons_until = 0, -- joystick buttons that just ran one of our commands aren't "input"
    wheel_t = -100,         -- when the mouse wheel last turned
    wheel_cmd = false,      -- X-Plane's zoom command the wheel is holding down,
    wheel_until = 0,        -- until then
    xp_zoom = false,        -- X-Plane has the zoom commands + and - run
    hold = false,           -- the shot is held: it goes on until let go of
    light = "day",          -- "day", "golden" (the sun low) or "night"
    sun_h = 0, sun_p = 45,  -- the sun's heading (degrees true) and height
    in_cloud = false,       -- the aircraft is inside a cloud layer
    prefer_close = false,   -- terrain hid the last outside shot: a close one next
    glide = nil,            -- a glide from the last shot's camera to this one's: { from, t0, dur }
    last_cam = nil,         -- where the outside camera last was, to glide from
    reel = nil,             -- the rest of a showcase reel: { { def, dur }, ... }
    accel = 0,              -- how fast it's speeding up along the ground (m/s/s)
    gs_prev = nil,
}

local function now()
    if XP.lib then return XP.lib.XPLMGetElapsedTime() end
    return CV.fclock
end

local function log(msg)
    if logMsg then logMsg("Forza Views: " .. msg) end
end

local function toast(text, seconds)
    CV.toast_text = text
    CV.toast_until = now() + (seconds or 2.5)
end

local function mark_dirty()
    CV.dirty = true
    CV.dirty_t = now()
end

local function view_type() return gi(R.view_type, 0) end

local function vr_on() return gi(R.vr, 0) ~= 0 end

local function read_head()
    return {
        x = gf(R.head_x), y = gf(R.head_y), z = gf(R.head_z),
        psi = gf(R.head_psi), the = gf(R.head_the), phi = gf(R.head_phi),
    }
end

local function write_head(x, y, z, psi, the, phi)
    if R.head_x then XP.setf(R.head_x, x) end
    if R.head_y then XP.setf(R.head_y, y) end
    if R.head_z then XP.setf(R.head_z, z) end
    if R.head_psi then XP.setf(R.head_psi, psi) end
    if R.head_the then XP.setf(R.head_the, the) end
    if R.head_phi then XP.setf(R.head_phi, phi) end
end

------------------------------------------------------------------------------
-- The aircraft's shape: where its nose, wings, tail and engines are, how big
-- it is, and where a camera would be inside it. All in metres from its centre
-- of gravity, in its own axes: x right, y up, z aft.
--
-- It comes from the aircraft's own file (the .acf, which describes each part
-- of the airframe, in feet from Plane Maker's origin), read once and never
-- changed. Where that can't be read, or doesn't agree with what X-Plane says
-- about the aircraft, it's estimated from its size, and cameras keep further
-- off.
--
-- A shape is:
--   size, span, len, nose, tail, reach   (reach: its furthest point)
--   tubes   the fuselage first, then nacelles, tanks and so on: each at x,
--           with stations { z, half-width, bottom, top } from front to back
--   segs    the flying surfaces, in pieces: leading edge at each end
--           (x0, y0, z0 and x1, y1, z1) and chord (c0, c1)
--   wing    the right wing's pieces, from the root out
--   fin, tailplane   one piece of each
--   margin  how far cameras keep off it
------------------------------------------------------------------------------

local SHAPE = {}
do
local FT = 0.3048

local function pilots_eye()
    local x, y, z = gf(R.eye_x), gf(R.eye_y), gf(R.eye_z)
    if (x ~= 0 or y ~= 0 or z ~= 0) and abs(x) < 3 and abs(y) < 15 and abs(z) < 50 then return x, y, z end
end

-- About how big an aircraft this heavy is (metres).
local function weight_guess()
    local m = gf(R.m_max)
    return m > 100 and 0.9 * m ^ (1 / 3) or 15
end

local WANTED = {
    _part_x = true, _part_y = true, _part_z = true, _semilen_SEG = true, _Croot = true, _Ctip = true,
    _sweep_design = true, _dihed_design = true, _is_right_mult = true,
}

-- The parts in an aircraft file. X-Plane 12's lists them as _body and _wing;
-- X-Plane 11's as _part, numbered: propellers to 7, flying surfaces to 55,
-- bodies from 56.
local function read_parts(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local bodies, wings, acf, numbered = {}, {}, {}, false
    local function item(t, i)
        t[i] = t[i] or { rows = {} }
        return t[i]
    end
    for line in f:lines() do
        local b = line:byte(4)
        if (b == 98 or b == 119 or b == 112) and line:sub(1, 3) == "P _" then -- _body, _wing, _part
            local i, row, point, axis, v
            if b ~= 119 then i, row, point, axis, v = line:match("^P _%a+/(%d+)/_geo_xyz/(%d+),(%d+),(%d) (%S+)") end
            if i then
                i = tonumber(i) - (b == 112 and 56 or 0)
                if i >= 0 then
                    local rows = item(bodies, i).rows
                    rows[row] = rows[row] or {}
                    rows[row][point] = rows[row][point] or { 0, 0, 0 }
                    rows[row][point][tonumber(axis) + 1] = tonumber(v) or 0
                end
            else
                local kind, n, key, value = line:match("^P _(%a+)/(%d+)/(_%a[%a_]*) (%S+)")
                if key and WANTED[key] then
                    n = tonumber(n)
                    if kind == "part" then numbered = true end
                    local t = kind == "body" and item(bodies, n) or kind == "wing" and item(wings, n)
                        or kind == "part" and (n >= 56 and item(bodies, n - 56) or item(wings, n))
                    if t then t[key] = tonumber(value) end
                end
            end
        elseif b == 99 and line:sub(1, 7) == "P acf/_" then
            local key, value = line:match("^P acf/(_%S+) (%S+)")
            if key == "_cgY" or key == "_cgZ" or (key and key:match("^_pe_xyz/%d$")) then acf[key] = tonumber(value) end
        end
    end
    f:close()
    if numbered then for i = 0, 7 do wings[i] = nil end end
    return bodies, wings, acf
end

-- A body as a tube: its cross-section at each station along it. Dips between
-- wider stations are filled in: some files leave odd ones, and a camera has
-- no business in one.
local function tube_of(b, cy, cz)
    if not (b._part_x and b._part_y and b._part_z) then return nil end
    local st = {}
    for _, row in pairs(b.rows) do
        local z, n, w, lo, hi, used = 0, 0, 0, math.huge, -math.huge, false
        for _, p in pairs(row) do
            z, n, w = z + p[3], n + 1, math.max(w, abs(p[1]))
            lo, hi = math.min(lo, p[2]), math.max(hi, p[2])
            used = used or abs(p[1]) + abs(p[2]) + abs(p[3]) > 1e-4
        end
        if used then
            st[#st + 1] = { (z / n + b._part_z - cz) * FT, w * FT, (lo + b._part_y - cy) * FT, (hi + b._part_y - cy) * FT }
        end
    end
    if #st < 3 then return nil end
    table.sort(st, function(p, q) return p[1] < q[1] end)
    local after = {}
    local w, lo, hi = 0, math.huge, -math.huge
    for i = #st, 1, -1 do
        w, lo, hi = math.max(w, st[i][2]), math.min(lo, st[i][3]), math.max(hi, st[i][4])
        after[i] = { w, lo, hi }
    end
    w, lo, hi = 0, math.huge, -math.huge
    for i = 1, #st do
        w, lo, hi = math.max(w, st[i][2]), math.min(lo, st[i][3]), math.max(hi, st[i][4])
        st[i][2], st[i][3], st[i][4] = math.min(w, after[i][1]), math.max(lo, after[i][2]), math.min(hi, after[i][3])
    end
    if w < 0.1 or st[#st][1] - st[1][1] < 0.4 then return nil end
    return { x = b._part_x * FT, st = st, z0 = st[1][1], z1 = st[#st][1], w = w }
end

-- A flying surface's piece: its length runs along the quarter-chord line.
local function seg_of(w, cy, cz)
    local len, c0, c1 = w._semilen_SEG, w._Croot, w._Ctip
    if not (len and c0 and c1 and w._part_x and w._part_y and w._part_z) or len * FT < 0.15 or c0 <= 0 then return nil end
    local sw, dih = rad(w._sweep_design or 0), rad(w._dihed_design or 0)
    local side = (w._is_right_mult or 1) < 0 and -1 or 1
    local x0, y0, z0 = w._part_x * FT, (w._part_y - cy) * FT, (w._part_z - cz) * FT
    c0, c1, len = c0 * FT, c1 * FT, len * FT
    return { x0 = x0, y0 = y0, z0 = z0, c0 = c0, c1 = c1, dih = deg(dih),
        x1 = x0 + side * len * cos(sw) * cos(dih), y1 = y0 + len * cos(sw) * sin(dih),
        z1 = z0 + 0.25 * c0 + len * sin(sw) - 0.25 * c1 }
end

-- A shape's tube at a station: half-width, bottom, top (its ends beyond them).
local function tube_at(tube, z)
    local st = tube.st
    if z <= st[1][1] then return st[1][2], st[1][3], st[1][4] end
    for i = 2, #st do
        local a, b = st[i - 1], st[i]
        if z <= b[1] then
            local k = (z - a[1]) / math.max(b[1] - a[1], 1e-6)
            return M.lerp(a[2], b[2], k), M.lerp(a[3], b[3], k), M.lerp(a[4], b[4], k)
        end
    end
    local e = st[#st]
    return e[2], e[3], e[4]
end
function SHAPE.fuselage_at(sh, z) return tube_at(sh.tubes[1], z) end

-- A shape worked out from sizes alone: a tube the length of the aircraft
-- with the cockpit near the front, a wing, a fin and a tailplane.
local function estimate(size, span, len)
    local _, ey, ez = pilots_eye()
    local jet = size > 25
    local r = 0.055 * len + 0.35
    local nose = ez and math.min(ez - 0.06 * len - 1, -0.3 * len) or -0.45 * len
    local tail = nose + 1.03 * len
    local mid = ey and M.clamp(ey - 0.3 * r, -0.6 * r, 0.06 * len) or 0
    local lo, hi = math.min(mid - r, -0.7 * r), mid + r
    local function station(z, k, lift) return { z, k * r, mid + (lo - mid) * k + lift * r, mid + (hi - mid) * k + lift * r } end
    local fuselage = { x = 0, z0 = nose, z1 = tail, w = r, st = { station(nose, 0.15, 0), station(nose + 0.03 * len, 0.55, 0),
        station(nose + 0.1 * len, 1, 0), station(nose + 0.62 * len, 1, 0), station(tail, 0.3, 0.3) } }
    local half = span / 2
    local sweep = jet and 0.47 or 0
    local wing = { x0 = 0.5 * r, y0 = -0.3 * r, z0 = (jet and -0.12 or -0.07) * len, c0 = 0.19 * len, c1 = (jet and 0.06 or 0.14) * len, dih = 4 }
    wing.x1, wing.y1, wing.z1 = half, wing.y0 + 0.07 * half, wing.z0 + sweep * half
    local fin = { x0 = 0, y0 = mid + 0.6 * r, z0 = tail - 0.2 * len, c0 = 0.16 * len, c1 = 0.07 * len, dih = 90 }
    fin.x1, fin.y1, fin.z1 = 0, 0.24 * len, fin.z0 + (jet and 0.13 or 0.06) * len
    local plane = { x0 = 0.2 * r, y0 = mid + 0.4 * r, z0 = tail - 0.12 * len, c0 = 0.12 * len, c1 = 0.06 * len, dih = 0 }
    plane.x1, plane.y1, plane.z1 = 0.17 * len, plane.y0, plane.z0 + (jet and 0.07 or 0.02) * len
    local function mirrored(g)
        local m = {}
        for k, v in pairs(g) do m[k] = v end
        m.x0, m.x1 = -g.x0, -g.x1
        return m
    end
    return { known = false, size = size, span = span, len = len, nose = nose, tail = tail, tubes = { fuselage },
        segs = { wing, mirrored(wing), fin, plane, mirrored(plane) }, wing = { wing }, fin = fin, tailplane = plane,
        reach = math.max(-nose, tail, half), margin = 0.35 + 0.02 * size }
end

-- The right wing, from the piece that reaches furthest out back to the root;
-- the fin; and the tailplane.
local function find_surfaces(sh)
    local tip
    for _, g in ipairs(sh.segs) do
        if g.x1 > g.x0 and (not tip or g.x1 > tip.x1) then tip = g end
    end
    if not tip then return false end
    local wing, used, cur = { tip }, { [tip] = true }, tip
    local near = math.max(0.06 * tip.x1, 0.4)
    while cur.x0 > 0.3 do
        local inner
        for _, g in ipairs(sh.segs) do
            if not used[g] and g.x1 > g.x0 and abs(g.x1 - cur.x0) < near and abs(g.y1 - cur.y0) < 2 * near
                and abs(g.z1 - cur.z0) < g.c1 + near then inner = g end
        end
        if not inner then break end
        table.insert(wing, 1, inner)
        used[inner], cur = true, inner
    end
    while #wing > 1 and abs(wing[#wing].dih) > 50 do wing[#wing] = nil end -- (winglets aren't the wing's edge)
    sh.wing = wing
    for _, g in ipairs(sh.segs) do
        if not used[g] and g.x1 > g.x0 - 0.01 and (g.z0 + g.z1) / 2 > 0.2 * sh.tail then
            local up, out = g.y1 - g.y0, g.x1 - g.x0
            if up > 0.4 * out and abs(g.x0) < 0.25 * tip.x1 and (not sh.fin or g.y1 > sh.fin.y1) then sh.fin = g end
            if out > abs(up) and out > 0.05 * tip.x1 and (not sh.tailplane or g.x1 > sh.tailplane.x1) then sh.tailplane = g end
        end
    end
    return true
end

-- The shape in an aircraft file, or nil and why not.
local function from_file(path)
    local bodies, wings, acf = read_parts(path)
    if not bodies then return nil, "it can't be opened" end
    local cy, cz = acf._cgY, acf._cgZ
    if not (cy and cz) then return nil, "it's in an older format" end
    local tubes, longest = {}, 0
    for i, b in pairs(bodies) do
        local t = tube_of(b, cy, cz)
        if t then
            t.i = i
            tubes[#tubes + 1] = t
            if abs(t.x) < 0.2 then longest = math.max(longest, t.z1 - t.z0) end
        end
    end
    -- the fuselage: Plane Maker's first body, unless a much longer one is
    table.sort(tubes, function(a, b) return a.i < b.i end)
    local body
    for i, t in ipairs(tubes) do
        if abs(t.x) < 0.2 and t.z1 - t.z0 > 0.5 * longest then body = i break end
    end
    if not body then return nil, "it has no fuselage" end
    table.insert(tubes, 1, table.remove(tubes, body))
    local f = tubes[1]
    local sh = { known = true, tubes = tubes, segs = {}, nose = f.z0, tail = f.z1, margin = 0.7 }
    for _, w in pairs(wings) do sh.segs[#sh.segs + 1] = seg_of(w, cy, cz) end
    local half, top = 0, 0
    for _, g in ipairs(sh.segs) do
        half, top = math.max(half, abs(g.x0), abs(g.x1)), math.max(top, g.y1)
        sh.tail = math.max(sh.tail, g.z0 + g.c0, g.z1 + g.c1)
    end
    sh.len, sh.span = sh.tail - sh.nose, 2 * math.max(half, f.w)
    sh.size = math.max(sh.len, sh.span)
    sh.reach = 0
    for _, t in ipairs(tubes) do sh.reach = math.max(sh.reach, -t.z0, t.z1) end
    for _, g in ipairs(sh.segs) do
        for _, z in ipairs({ g.z1, g.z1 + g.c1 }) do sh.reach = math.max(sh.reach, sqrt(g.x1 ^ 2 + g.y1 ^ 2 + z ^ 2)) end
    end
    -- does it make sense, and is it the aircraft X-Plane is flying?
    local guess = weight_guess()
    if sh.size < 0.35 * guess or sh.size > 4 * guess then return nil, string.format("%.0f m long doesn't fit its weight", sh.len) end
    local ex, ey, ez = pilots_eye()
    if ex then
        local fy, fz = (acf["_pe_xyz/1"] or 0) - cy, (acf["_pe_xyz/2"] or 0) - cz
        if abs(fy * FT - ey) > 1.5 or abs(fz * FT - ez) > 1.5 then return nil, "its cockpit isn't where X-Plane says" end
        if ez < sh.nose - 0.5 or ez > sh.tail then return nil, "its cockpit is outside its fuselage" end
    end
    local rough = estimate(sh.size, sh.span, sh.len)
    if not find_surfaces(sh) then sh.wing = rough.wing end
    sh.fin, sh.tailplane = sh.fin or rough.fin, sh.tailplane or rough.tailplane
    return sh
end

-- The aircraft's file, from FlyWithLua (its folder, or the file itself).
local function acf_path()
    local path, name = AIRCRAFT_PATH, AIRCRAFT_FILENAME
    if type(path) ~= "string" or path == "" then return nil end
    if path:lower():match("%.acf$") then return path end
    if type(name) ~= "string" or name == "" then return nil end
    return path .. (path:match("[/\\]$") and "" or "/") .. name
end
SHAPE.acf_path, SHAPE.pilots_eye = acf_path, pilots_eye

local file = { path = false, shape = nil }
local function file_shape()
    local path = acf_path()
    if path ~= file.path then
        file.path, file.shape = path, nil
        local ok, sh, why = false, nil, "X-Plane doesn't say which it is"
        if path then
            ok, sh, why = pcall(from_file, path)
            if not ok then sh, why = nil, tostring(sh) end
        end
        file.shape = sh
        if sh then
            log(string.format("read the aircraft's shape from its file: %.1f m long, %.1f m across, %d bodies, %d wing pieces",
                sh.len, sh.span, #sh.tubes, #sh.segs))
        else
            log("couldn't use the aircraft's file for its shape (" .. why .. "): estimating it from its size")
        end
    end
    return file.shape
end

-- Its size in metres: the longer of its span and its length. X-Plane's own
-- figures for these (which it uses for shadows) are half of each, from the
-- middle out. Where they don't fit its weight, a guess from that.
local function sizes()
    local sh = file_shape()
    if sh then return sh.size, sh.span, sh.len end
    local guess = weight_guess()
    local span, len = 2 * gf(R.size_x), 2 * 0.95 * gf(R.size_z) -- (the length has a little added)
    local s = math.max(span, len)
    if s > 4 and s < 120 and s > 0.4 * guess and s < 3.5 * guess then
        return s, span > 0.25 * s and span or s, len > 0.25 * s and len or s
    end
    guess = M.clamp(guess, 8, 70)
    return guess, guess, guess
end
function SHAPE.size() return M.clamp((sizes()), 4, 100) end

local rough = { size = nil }
-- The shape for now: from the file, or estimated for the size in use.
function SHAPE.current()
    local sh = file_shape()
    if sh then return sh end
    local _, ey, ez = pilots_eye()
    if rough.size ~= CV.size or rough.ey ~= ey or rough.ez ~= ez then
        -- (a size set by hand can make it bigger, never smaller: that's for framing)
        local s, span, len = sizes()
        local k = math.max(CV.size / s, 1)
        rough = { size = CV.size, ey = ey, ez = ez, shape = estimate(s * k, span * k, len * k) }
    end
    return rough.shape
end

-- A point on the right wing's leading edge a fraction of the way out: x, y,
-- z, the chord there, and which way the edge runs.
function SHAPE.wing_at(sh, u)
    local first, last = sh.wing[1], sh.wing[#sh.wing]
    local x = M.lerp(first.x0, last.x1, u)
    local g = last
    for i = #sh.wing, 1, -1 do if x <= sh.wing[i].x1 then g = sh.wing[i] end end
    local k = M.clamp((x - g.x0) / math.max(g.x1 - g.x0, 0.01), 0, 1)
    return x, M.lerp(g.y0, g.y1, k), M.lerp(g.z0, g.z1, k), M.lerp(g.c0, g.c1, k),
        { g.x1 - g.x0, g.y1 - g.y0, g.z1 - g.z0 }
end

-- The nacelle (or other tube off the centre) round a point: its front, back
-- and half-width.
function SHAPE.nacelle_at(sh, x, y, z)
    local best, d
    for i = 2, #sh.tubes do
        local t = sh.tubes[i]
        local dz = math.max(t.z0 - z, z - t.z1, 0)
        local _, lo, hi = tube_at(t, z)
        local off = sqrt((t.x - x) ^ 2 + ((lo + hi) / 2 - y) ^ 2 + dz * dz)
        if off < math.max(1.2 * t.w, 0.8) and t.z1 - t.z0 < 0.45 * sh.len and (not d or off < d) then best, d = t, off end
    end
    if best then return best.z0, best.z1, best.w end
end

local function in_tube(t, x, y, z, m)
    if z < t.z0 - m or z > t.z1 + m then return false end
    local w, lo, hi = tube_at(t, z)
    return ((x - t.x) / math.max(w + m, 0.01)) ^ 2 + ((y - (lo + hi) / 2) / math.max((hi - lo) / 2 + m, 0.01)) ^ 2 < 1
end

local function in_seg(g, x, y, z, m)
    local dx, dy = g.x1 - g.x0, g.y1 - g.y0
    local len = sqrt(dx * dx + dy * dy)
    if len < 0.01 then return false end
    local u = ((x - g.x0) * dx + (y - g.y0) * dy) / (len * len)
    if u < -m / len or u > 1 + m / len then return false end
    u = M.clamp(u, 0, 1)
    local c, z0 = M.lerp(g.c0, g.c1, u), M.lerp(g.z0, g.z1, u)
    if z < z0 - m or z > z0 + c + m then return false end
    return abs((x - g.x0) * dy - (y - g.y0) * dx) / len < 0.06 * c + m
end

-- Whether a point is at least m metres clear of the airframe.
function SHAPE.clear(sh, x, y, z, m)
    for _, t in ipairs(sh.tubes) do if in_tube(t, x, y, z, m) then return false end end
    for _, g in ipairs(sh.segs) do if in_seg(g, x, y, z, m) then return false end end
    return true
end

-- Whether the airframe is out of the way between a camera and what it looks
-- at, up to `keep` metres short of it.
function SHAPE.sees(sh, cx, cy, cz, tx, ty, tz, keep)
    local d = sqrt((tx - cx) ^ 2 + (ty - cy) ^ 2 + (tz - cz) ^ 2)
    local n = 24
    for i = 1, n do
        local k = i / n
        if d * (1 - k) < keep then return true end
        if not SHAPE.clear(sh, cx + (tx - cx) * k, cy + (ty - cy) * k, cz + (tz - cz) * k, 0) then return false end
    end
    return true
end

-- For a point inside the fuselage, or against it: how far out to the side
-- it has to go (its new x), or nil.
function SHAPE.outside_x(sh, x, y, z)
    local t, m = sh.tubes[1], 0.5
    if not in_tube(t, x, y, z, m) then return nil end
    local w, lo, hi = tube_at(t, z)
    local k = (y - (lo + hi) / 2) / ((hi - lo) / 2 + m)
    return t.x + (x < t.x and -1 or 1) * (w + m) * sqrt(math.max(1 - k * k, 0)) * 1.001
end
end

------------------------------------------------------------------------------
-- Cabin windows: where they are, for window seat shots. X-Plane doesn't say,
-- but in many aircraft's model files each is a separate piece of glass. The
-- loaded aircraft's are looked for by themselves, and every aircraft's at a
-- button in the window. It only reads files, a little of each frame.
------------------------------------------------------------------------------

;(function()
local NEED = 5 -- windows a side, evenly spaced, to call it a cabin row
local FT = 0.3048
local budget = 0.005 -- seconds of each frame it may use
local job, message = nil, nil
local slice = 0
-- the loaded aircraft's: which file, what was found, and its windows, from
-- its centre (as the pilot's head is measured)
local mine = { path = false, status = nil, windows = nil }

local function breathe() if os.clock() - slice > budget then coroutine.yield() end end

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
    message = "Looking for aircraft (" .. #found .. " so far)"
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

-- The model files an aircraft lists, where each is placed, and which are
-- marked as glass; and its centre and pilot's eye (all in the file's feet).
local function models(path)
    local f = io.open(path, "rb")
    if not f then return nil, "couldn't open it" end
    local first = f:read(64) or ""
    if not first:find("^%s*[IA]%s") or first:find("%z") then f:close() return nil, "an old or protected .acf" end
    f:seek("set", 0)
    local by, n, acf = {}, 0, {}
    for line in f:lines() do
        n = n + 1
        if n % 2000 == 0 then breathe() end
        if line:sub(1, 7) == "P acf/_" then
            local key, value = line:match("^P acf/(_%S+) (%S+)")
            if key == "_cgY" or key == "_cgZ" or key == "_pe_xyz/1" or key == "_pe_xyz/2" then acf[key] = tonumber(value) end
        end
        local i, key, value = line:match("^P _obja/(%d+)/([%w_]+) (.-)%s*$")
        if i then by[i] = by[i] or {} by[i][key] = value end
    end
    f:close()
    local out = {}
    for _, o in pairs(by) do
        local file, flags = o._v10_att_file_stl, tonumber(o._obj_flags) or 0
        if file and file ~= "" then
            local function at(k) return tonumber(o["_v10_att_" .. k]) or 0 end
            out[#out + 1] = { file = file, x = at("x_acf_prt_ref"), y = at("y_acf_prt_ref"), z = at("z_acf_prt_ref"),
                turned = abs(at("phi_ref")) + abs(at("psi_ref")) + abs(at("the_ref")) > 0.5, glass = math.floor(flags / 8192) % 2 == 1,
                named = file:lower():find("glass") ~= nil or file:lower():find("window") ~= nil }
        end
    end
    table.sort(out, function(a, b) return a.file < b.file end)
    return out, acf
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
-- height, each no more than 2.5 m on from the last (past a door, or a wing
-- exit). How many, and which.
local function row(all, side)
    local t = {}
    for _, p in ipairs(all) do
        if p.x * side > 0.4 and p.h > 0.15 and p.h < 0.8 and p.l > 0.12 and p.l < 0.8 and p.w < 0.5 then t[#t + 1] = p end
    end
    table.sort(t, function(a, b) return a.z < b.z end)
    local best = {}
    for i = 1, #t do
        if i % 50 == 0 then breathe() end
        local run, last = { t[i] }, t[i]
        for j = i + 1, #t do
            local d = t[j].z - last.z
            if d > 2.5 then break end
            -- (a second pane of the same window doesn't count again)
            if d > 0.3 and abs(t[j].y - last.y) < 0.15 and abs(t[j].x - last.x) < 0.35 then last = t[j] run[#run + 1] = last end
        end
        if #run > #best then best = run end
    end
    -- how far out each window's glass starts: its innermost pane's inner face
    local out = {}
    for i, p in ipairs(best) do
        local inner = abs(p.x) - p.w / 2
        for _, q in ipairs(t) do
            if abs(q.z - p.z) < 0.12 and abs(q.y - p.y) < 0.12 and abs(q.x - p.x) < 0.35 then inner = math.min(inner, abs(q.x) - q.w / 2) end
        end
        out[i] = { x = side * inner, y = p.y, z = p.z }
    end
    return #out, out
end

local function look_at(acf)
    local list_, why = models(join(acf.dir, acf.name))
    if not list_ then return "CAN'T TELL", why, {} end
    local at = why -- (its centre and pilot's eye)
    local notes, best_l, best_r, unread, glass = {}, 0, 0, 0, 0
    local rows = {}
    local function try(m)
        local path = m.file:find("^%.%./") and join(acf.dir, m.file:sub(4)) or join(join(acf.dir, "objects"), m.file)
        local all, bad = pieces(path)
        if not all then
            unread = unread + 1
            notes[#notes + 1] = m.file .. ": " .. bad
            return
        end
        local l, lw = row(all, -1)
        local r, rw = row(all, 1)
        if l > best_l then rows[1] = { m = m, w = lw } end
        if r > best_r then rows[2] = { m = m, w = rw } end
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
    if math.min(best_l, best_r) >= NEED then return "YES", found, notes, rows, at end
    if unread > 0 then return "CAN'T TELL", unread .. " model file(s) couldn't be read", notes end
    if #list_ == 0 then return "NO", "it lists no model files", notes end
    return "NO", "no row of cabin windows (" .. found .. ", " .. glass .. " glass model files)", notes
end

-- The windows found, measured from the aircraft's centre: a model sits where
-- the aircraft file puts it, in feet. Nil and why, if they can't be placed.
local function place(rows, at)
    if not (at._cgY and at._cgZ) then return nil, "its file doesn't say where its centre is" end
    local ey, ez = (at["_pe_xyz/1"] or 0) - at._cgY, (at["_pe_xyz/2"] or 0) - at._cgZ
    ey, ez = ey * FT, ez * FT
    local _, y, z = SHAPE.pilots_eye()
    if y and (abs(ey - y) > 1.5 or abs(ez - z) > 1.5) then return nil, "its cockpit isn't where X-Plane says" end
    local out = {}
    for _, r in pairs(rows) do
        if r.m.turned then return nil, "its window model is turned" end
        for _, w in ipairs(r.w) do
            local p = { x = w.x + r.m.x * FT, y = w.y + (r.m.y - at._cgY) * FT, z = w.z + (r.m.z - at._cgZ) * FT }
            -- (behind the pilots, and at a passenger's height or a deck either way)
            if p.z > ez + 0.5 and abs(p.y - ey) < 4 then out[#out + 1] = p end
        end
    end
    if #out < NEED then return nil, "they aren't where a cabin would be" end
    return out
end

local function scan()
    local found = find_acf(join(SYSTEM_DIRECTORY, "Aircraft"), 0, {})
    table.sort(found, function(a, b) return a.dir .. a.name < b.dir .. b.name end)
    local lines, details, count = {}, {}, {}
    for i, acf in ipairs(found) do
        message = string.format("Checking %d of %d: %s", i, #found, acf.name)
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
    local path = settings_path("forza_views_windows.txt")
    local f = assert(io.open(path, "w"), "couldn't write " .. path)
    f:write(string.format("Forza Views window check: %d aircraft files. Cabin windows found: %d yes, %d no, %d can't tell.\n\n",
        #found, count.YES or 0, count.NO or 0, count["CAN'T TELL"] or 0))
    f:write(table.concat(lines, "\n"), "\n\nDetails\n-------\n", table.concat(details, "\n"), "\n")
    f:close()
    message = string.format("%d of %d aircraft have cabin windows it can find. The list is forza_views_windows.txt, in FlyWithLua's Scripts folder.",
        count.YES or 0, #found)
    toast("Window check finished", 4)
end

-- Just the aircraft that's loaded.
local function scan_this()
    mine.status = "Looking for this aircraft's windows..."
    coroutine.yield()
    local dir, name = (mine.path or ""):match("^(.*)[/\\]([^/\\]+)$")
    if not dir then mine.status = "X-Plane doesn't say which file this aircraft is." return end
    local verdict, why, _, rows, at = look_at({ dir = dir, name = name })
    local text
    if verdict == "YES" then
        local windows, bad = place(rows, at)
        mine.windows = windows
        text = windows and "Windows found: " .. why .. "." or "Windows found (" .. why .. "), but " .. bad .. ", so there are no shots from them."
    else
        text = (verdict == "NO" and "No windows found for this aircraft: " or "Can't tell for this aircraft: ") .. why .. "."
    end
    mine.status = text
    collectgarbage()
    log("cabin windows, " .. name .. ": " .. text)
end

local function begin(what, seconds)
    if not job then job, budget = coroutine.create(what), seconds end
end

-- A window seat shot: a head close behind one window, looking out through it,
-- mostly at the wing, and turning slowly. It turns round the middle of the
-- window, not on the spot, so the view stays out of the glass, never round
-- into the cabin.
local GAP = 28 -- centimetres from the glass
local SEAT = { id = "window_seat", kind = "cockpit" }
function SEAT.init(s, e)
    local sh = SHAPE.current()
    local _, wy, wz, chord = SHAPE.wing_at(sh, 0.5)
    local half = sh.wing[#sh.wing].x1 / 2
    -- the angle back (+) or forward (-) from straight out to the wing's middle
    local function to_wing(w) return deg(atan2(wz + chord / 2 - w.z, math.max(half - abs(w.x), 1))) end
    local near, all = {}, mine.windows
    for _, w in ipairs(all) do if abs(to_wing(w)) < 40 then near[#near + 1] = w end end
    local from = #near > 0 and math.random() < 0.75 and near or all
    local w = from[math.random(#from)]
    local side = w.x < 0 and -1 or 1
    local turn = math.min(SHAPE.MOTION_RATE * s.pan * s.duration * 1.5, 16)
    s.window, s.side = w, side
    s.dback = M.sign() * turn
    s.back = M.clamp(to_wing(w) + M.rand(-6, 6), -28, 28) - s.dback / 2
    s.the = M.clamp(deg(atan2(wy - w.y, math.max(half - abs(w.x), 1))) + M.rand(-2, 3), -14, -3)
end
function SEAT.update(s, e, t)
    local w, back = s.window, M.clamp(s.back + s.dback * M.ease(t / s.duration), -36, 36)
    local gap = SHAPE.windows.gap() / 100
    local x, y, z = w.x - s.side * gap, w.y - gap * math.tan(rad(s.the)) / cos(rad(back)), w.z - gap * math.tan(rad(back))
    return x - e.x, y - e.y, z - e.z, s.side * (90 + back), s.the, 0
end

SHAPE.windows = {
    shot = SEAT,
    GAP = GAP,
    this = function()
        if job then return end
        mine = { path = SHAPE.acf_path() }
        begin(scan_this, 0.005)
    end,
    all = function() begin(scan, 0.005) end,
    busy = function() return job ~= nil end,
    text = function() return message end,
    status = function() return mine.status end,
    found = function() return mine.windows end,
    ready = function() return mine.windows ~= nil and mine.path == SHAPE.acf_path() end,
    can_list = function() return directory_to_table ~= nil and SYSTEM_DIRECTORY ~= nil end,
    step = function()
        -- another aircraft: look for its windows, a little at a time
        if settings.window_seat and not job and mine.path ~= SHAPE.acf_path() then
            mine = { path = SHAPE.acf_path() }
            begin(scan_this, 0.002)
        end
        if not job then return end
        slice = os.clock()
        local ok, err = coroutine.resume(job)
        if not ok then
            message = "The check stopped: " .. tostring(err)
            if mine.status and not mine.windows then mine.status = message end
            log(message)
        end
        if not ok or coroutine.status(job) == "dead" then job = nil end
    end,
}
end)()


-- Which aircraft this is, for its size setting.
local function aircraft_key()
    local key = (type(AIRCRAFT_FILENAME) == "string" and AIRCRAFT_FILENAME ~= "" and AIRCRAFT_FILENAME)
        or (type(PLANE_ICAO) == "string" and PLANE_ICAO ~= "" and PLANE_ICAO) or "aircraft"
    return (key:gsub("[\r\n=]", ""))
end

-- How far window seat shots are from the glass (centimetres).
function SHAPE.windows.gap() return window_gaps[aircraft_key()] or SHAPE.windows.GAP end

-- The size shots are framed by: set for this aircraft, or worked out.
local function current_size()
    local set = aircraft_sizes[aircraft_key()]
    if set then return M.clamp(set, 4, 100) end
    return SHAPE.size()
end

-- The cockpit eye point. X-Plane's default eye point, unless the head is
-- somewhere else in the cockpit (in the other seat, say): then there. A head
-- anywhere else (back in the cabin, from a cabin view or a walk round) is
-- ignored, so cockpit shots never start from it. Where X-Plane gives no
-- plausible eye point, wherever the head is.
local function find_eye()
    local head = CV.saved_head or read_head()
    local ex, ey, ez = gf(R.eye_x), gf(R.eye_y), gf(R.eye_z)
    local eye_ok = (ex ~= 0 or ey ~= 0 or ez ~= 0) and abs(ex) < 3 and abs(ey) < 15 and abs(ez) < 40
    local head_ok = (head.x ~= 0 or head.y ~= 0 or head.z ~= 0)
    local d = sqrt((head.x - ex) ^ 2 + (head.y - ey) ^ 2 + (head.z - ez) ^ 2)
    local in_cockpit = abs(head.z - ez) < 0.8 and abs(head.y - ey) < 0.6 and abs(head.x) < abs(ex) + 0.8
    local x, y, z = head.x, head.y, head.z
    if eye_ok and (d < 1.0 or not head_ok or not in_cockpit) then x, y, z = ex, ey, ez end
    local seat = 0
    if x < -0.12 then seat = -1 elseif x > 0.12 then seat = 1 end
    return { x = x, y = y, z = z, seat = seat }
end

------------------------------------------------------------------------------
-- Terrain
------------------------------------------------------------------------------

local function terrain_y(x, y, z)
    if not XP.probe then return nil end
    local info = XP.probe_info
    info[0].structSize = XP.ffi.sizeof("forza_views_probe_t")
    if XP.lib.XPLMProbeTerrainXYZ(XP.probe, x, y, z, info) ~= 0 then return nil end -- 0: hit terrain
    return info[0].locationY
end

-- Keeps a camera position at least this far above the ground.
local function above_ground(x, y, z, margin)
    local g = terrain_y(x, y, z)
    if g and y < g + margin then return g + margin end
    return y
end

-- Whether terrain hides a point from a camera: the ground, sampled along the
-- line between them, rising above it. It's sampled every few metres close to
-- the camera, where a rise in the ground hides the most (a camera standing
-- on a hillside, or set down on a ridge), then evenly. (Terrain only:
-- X-Plane's probe doesn't see buildings.)
local NEAR_SAMPLES = { 0.5, 1, 1.5, 2.5, 4, 6, 9, 13, 19, 27, 38 } -- metres from the camera

local function terrain_blocks(cx, cy, cz, tx, ty, tz)
    if not XP.probe then return false end
    local len = sqrt((tx - cx) ^ 2 + (ty - cy) ^ 2 + (tz - cz) ^ 2)
    if len < 1 then return false end
    local function hidden_at(k)
        local y = cy + (ty - cy) * k
        local g = terrain_y(cx + (tx - cx) * k, y, cz + (tz - cz) * k)
        return g ~= nil and g > y
    end
    for _, m in ipairs(NEAR_SAMPLES) do
        if m < len * 0.5 and hidden_at(m / len) then return true end
    end
    for i = 1, 23 do
        if hidden_at(i / 24) then return true end
    end
    return false
end

-- What a camera has to see of the aircraft: its top.
local function aircraft_top(c) return c.y + 0.1 * c.size + 1 end

------------------------------------------------------------------------------
-- Light: where the sun is. When it's low (golden hour), outside cameras often
-- line up with it: across the aircraft looking towards the sun, so it stands
-- against the light, or with the sun behind them, lighting it. At night, when
-- all there is to see is what the aircraft's own lights show, shots stay close.
------------------------------------------------------------------------------

local light, light_plan, light_side, find_cloud_layers, read_floats, watch_cloud, cloud_keeps_inside
do
local GOLDEN_LOW, GOLDEN_HIGH = -6, 14 -- sun heights (degrees) for golden hour; night below

-- "golden", "night" or "day", with the sun's heading (degrees true) and height.
function light()
    if not (R.sun_pitch and R.sun_heading) then return "day", 0, 45 end
    local h, p = gf(R.sun_heading), gf(R.sun_pitch)
    if p < GOLDEN_LOW then return "night", h, p end
    if p <= GOLDEN_HIGH then return "golden", h, p end
    return "day", h, p
end

-- In golden hour, for most outside shots: where the camera goes for the
-- light, as its bearing from the aircraft, and whether it looks into the sun.
function light_plan()
    if CV.light ~= "golden" or math.random() > 0.65 then return nil end
    if math.random() < 0.55 then return { bearing = CV.sun_h + 180, into_sun = true } end
    return { bearing = CV.sun_h, into_sun = false }
end

-- Which side of the flight path (1 right, -1 left) a camera standing by it takes.
function light_side(c)
    local plan = light_plan()
    local right = plan and sin(rad(plan.bearing - c.track)) or 0
    if abs(right) < 0.2 then return M.sign() end
    return right > 0 and 1 or -1
end

------------------------------------------------------------------------------
-- Cloud: outside shots in thick cloud show nothing but grey, so while the
-- aircraft is inside a layer that (nearly) covers the sky, the shots move
-- into the cockpit (a setting turns this off). The layers come from X-Plane's
-- weather datarefs, from whichever of these sets this version of X-Plane
-- has; each time it goes into or out of cloud, Log.txt says which layer.
------------------------------------------------------------------------------

local CLOUD_SETS = {
    -- bases, tops, cover (metres above sea level), and what full cover reads
    { "sim/weather/aircraft/cloud_base_msl_m", "sim/weather/aircraft/cloud_tops_msl_m",
        "sim/weather/aircraft/cloud_coverage_percent", 1 },
    { "sim/weather/region/cloud_base_msl_m", "sim/weather/region/cloud_tops_msl_m",
        "sim/weather/region/cloud_coverage_percent", 1 },
    { "sim/weather/cloud_base_msl_m", "sim/weather/cloud_tops_msl_m", "sim/weather/cloud_coverage", 6 },
}
local CLOUD = { check_t = -100 }

function find_cloud_layers()
    for _, set in ipairs(CLOUD_SETS) do
        local b, t, c = XP.find(set[1]), XP.find(set[2]), XP.find(set[3])
        if b and t and c then
            CLOUD.base, CLOUD.tops, CLOUD.cover, CLOUD.full = b, t, c, set[4]
            log("checks for cloud with " .. set[1]:gsub("_base_msl_m$", "_*"))
            return
        end
    end
    log("found no cloud layers to check, so outside shots don't avoid cloud")
end

do
local float_buf

-- Up to n (at most 16) values of a float array dataref, from index 0.
function read_floats(ref, n)
    local out = {}
    n = math.min(n, 16)
    if XP.lib then
        float_buf = float_buf or XP.ffi.new("float[16]")
        local got = XP.lib.XPLMGetDatavf(ref, float_buf, 0, n)
        for i = 0, got - 1 do out[i] = float_buf[i] end
    elseif XPLMGetDatavf then
        local t = XPLMGetDatavf(ref, 0, n)
        if t then for i = 0, n - 1 do out[i] = t[i] end end
    end
    return out
end
end

local THICK_CLOUD = 0.8 -- cover that counts: 7/8 or overcast (X-Plane 12 draws broken cloud with plenty of gaps)

-- The cloud layer the aircraft is inside, if it's thick: its number, base,
-- top and cover, and the aircraft's height (metres above sea level); nil
-- otherwise. Layers that make no sense are left out.
local function cloud_around()
    local base, tops, cover = read_floats(CLOUD.base, 3), read_floats(CLOUD.tops, 3), read_floats(CLOUD.cover, 3)
    local alt = gd(R.elev)
    for i = 0, 2 do
        local b, t, c = base[i], tops[i], cover[i]
        if b and t and c and b > -500 and t < 25000 then
            c = c / CLOUD.full
            if c > 1.5 then c = c / 100 end -- (a percentage after all)
            if c >= THICK_CLOUD and c <= 1.05 and t - b > 50 and alt > b + 20 and alt < t - 20 then
                return { layer = i + 1, base = b, tops = t, cover = c, alt = alt }
            end
        end
    end
end

-- Each frame: in cloud once it has been inside for 2 s, out after 3 s clear.
function watch_cloud(t)
    if not CLOUD.base or t - CLOUD.check_t < 0.5 then return end
    CLOUD.check_t = t
    local around = cloud_around()
    local inside = around ~= nil
    if inside == CV.in_cloud then
        CLOUD.since = nil
    else
        CLOUD.since = CLOUD.since or t
        if t - CLOUD.since >= (inside and 2 or 3) then
            CV.in_cloud = inside
            CLOUD.since = nil
            if around then
                log(string.format("in cloud (layer %d, %.0f to %.0f m, cover %.2f; the aircraft at %.0f m)%s",
                    around.layer, around.base, around.tops, around.cover, around.alt,
                    settings.cloud_cockpit and ": cockpit shots until it's out" or ""))
            else
                log("out of cloud")
            end
        end
    end
end

-- Whether cloud is keeping the shots in the cockpit.
function cloud_keeps_inside() return CV.in_cloud and settings.cloud_cockpit end
end

------------------------------------------------------------------------------
-- Shots, generated
--
-- No fixed list: every shot is made up as it starts, from random choices
-- within limits that suit what the aircraft is doing. Outside there are three
-- kinds, and each covers a whole family of shots:
--   orbiting   a camera moving around the aircraft, in a frame that turns
--              with its heading: where it starts (round, up, how far), how it
--              moves (round, up or down, in or out), the lens, how it lags
--              turns. Chase, tracking, orbit, crane, pass-by, drone and
--              long-lens shots are all versions of it.
--   trackside  a camera standing still by the flight path, on the ground or
--              in the air, that the aircraft passes, comes towards or leaves.
--   mounted    a camera fixed just off the airframe, rolling and pitching
--              with it.
-- Inside, the pilot's head looks somewhere and pans slowly, holding still
-- otherwise.
--
-- Two settings limit how fast the picture moves. Camera speed: how far an
-- orbiting camera travels over a shot. Panning speed: how fast cameras turn,
-- trackside ones following the aircraft (so they stand further back from fast
-- aircraft), mounted ones drifting and the pilot's head panning. Zooming in
-- magnifies motion, so a zoomed-in camera moves less.
--
-- Cameras keep outside a sphere round the aircraft that takes in all of it
-- (part shots, which go nearer, check their way past it instead), and none is
-- ever drawn from inside the fuselage.
------------------------------------------------------------------------------

-- Weights for: parked, taxiing, takeoff or landing roll, low (below about
-- 2000 ft), cruise. (X-Plane's own views, without the SDK, use these.)
local function W(parked, taxi, roll, low, cruise)
    return { parked = parked, taxi = taxi, roll = roll, low = low, cruise = cruise }
end

local MOTION_RATE = 5 -- degrees a second of camera movement or panning at speed 1
SHAPE.MOTION_RATE = MOTION_RATE

-- Point at an offset from the aircraft in a frame turned only by heading.
local function yaw_point(c, hdg, ox, oy, oz)
    local wx, wy, wz = M.body_to_world(ox, oy, oz, hdg, 0, 0)
    return c.x + wx, c.y + wy, c.z + wz
end

-- Point at an offset from the aircraft in its own axes.
local function body_point(c, ox, oy, oz)
    local wx, wy, wz = M.body_to_world(ox, oy, oz, c.psi, c.the, c.phi)
    return c.x + wx, c.y + wy, c.z + wz
end

-- Cameras stay outside this distance from the aircraft's centre, close-ups
-- aside: beyond the ends of it, however small the size setting.
local function clearance(c) return math.max(0.65 * c.size, c.shape.reach) + 2 end

local function keep_clear(c, x, y, z)
    local dx, dy, dz = x - c.x, y - c.y, z - c.z
    local d = sqrt(dx * dx + dy * dy + dz * dz)
    local r = clearance(c)
    if d >= r then return x, y, z end
    if d < 0.01 then dx, dy, dz, d = 0, 1, 0, 1 end
    return c.x + dx * r / d, c.y + dy * r / d, c.z + dz * r / d
end

-- Keeps a camera that will also be lifted clear of the ground outside the
-- clearance sphere: lifted first, then moved out (level) if the lift brought
-- it inside (a low camera, near the aircraft on the ground).
local function keep_clear_lifted(c, x, y, z)
    x, y, z = keep_clear(c, x, y, z)
    local ly = above_ground(x, y, z, 1.0)
    if ly == y then return x, y, z end
    local dx, dz, dy = x - c.x, z - c.z, ly - c.y
    local r, h = clearance(c), sqrt(dx * dx + dz * dz)
    local need = sqrt(math.max(r * r - dy * dy, 0))
    if h < need and h > 0.01 then x, z = c.x + dx * need / h, c.z + dz * need / h end
    return x, ly, z
end

local function aim(out, cx, cy, cz, tx, ty, tz, roll, zoom, margin)
    cy = above_ground(cx, cy, cz, margin or 1.0)
    out.x, out.y, out.z = cx, cy, cz
    out.heading, out.pitch = M.look_at(cx, cy, cz, tx, ty, tz)
    out.roll = roll or 0
    out.zoom = zoom or 1
end

-- A camera bolted to the airframe: it pitches and rolls with the aircraft.
local function mounted(out, c, ox, oy, oz, tx, ty, tz)
    local cx, cy, cz = body_point(c, ox, oy, oz)
    local px, py, pz = body_point(c, tx, ty, tz)
    cy = above_ground(cx, cy, cz, 0.8)
    local h, p = M.look_at(cx, cy, cz, px, py, pz)
    local ux, uy, uz = M.body_to_world(0, 1, 0, c.psi, c.the, c.phi)
    out.x, out.y, out.z = cx, cy, cz
    out.heading, out.pitch, out.roll = h, p, M.roll_for(h, p, ux, uy, uz)
    out.zoom = 1
end

-- A tilted horizon now and then.
local function maybe_dutch(chance, most)
    if math.random() < chance then return M.sign() * M.rand(most * 0.4, most) end
    return 0
end

-- Tangent of half X-Plane's horizontal field of view, for framing.
local function fov_tan()
    local fov = gf(R.fov, 60)
    if fov < 20 or fov > 140 then fov = 60 end
    return math.tan(rad(fov) / 2)
end

-- The distance at normal zoom, and the zoom at a distance, at which the
-- aircraft fills fraction f of the picture's width.
local function framing_distance(S, f) return S / (2 * f * fov_tan()) end
local function framing_zoom(S, d, f) return 2 * d * f * fov_tan() / S end

-- A round-the-aircraft direction (0 behind, 90 right, 180 ahead) away from
-- the last few shots'.
local function fresh_azimuth()
    local az
    for _ = 1, 8 do
        az = M.rand(0, 360)
        if not CV.last_az or abs(M.wrap180(az - CV.last_az)) > 60 then break end
    end
    return az
end

local ELEVATION = { parked = { 3, 35 }, taxi = { 2, 30 }, roll = { 1, 20 }, low = { -12, 35 }, cruise = { -25, 60 } }
local LONG_LENS = { parked = 0.1, taxi = 0.15, roll = 0.25, low = 0.25, cruise = 0.3 }

local ORBITING = {
    id = "orbiting", kind = "outside",
    init = function(s, c)
        local S = c.size
        local phase = CV.phase or "cruise"
        local el = ELEVATION[phase]
        local plan = not s.def.reveal and light_plan()
        s.f = M.rand(0.4, 0.75) -- how much of the picture's width the aircraft fills
        s.zoom = math.random() < LONG_LENS[phase] and M.rand(2.5, 6) or 1
        if CV.light == "night" then
            s.f, s.zoom = M.rand(0.6, 0.85), 1 -- close, where its own lights show it
        end
        s.d0 = math.max(framing_distance(S, s.f) * s.zoom, clearance(c) + 3)
        s.az0 = s.def.reveal and (180 + M.rand(-40, 40)) or fresh_azimuth()
        s.el0 = M.rand(el[1], el[2])
        if (phase == "cruise" or phase == "parked") and not s.def.reveal and not plan and math.random() < 0.12 then
            s.el0 = M.rand(50, 72) -- now and then from high above
        end
        -- lined up with the low sun: looking into it, the camera's height puts
        -- the sun a little above the aircraft, inside the letterbox; with the
        -- sun behind it, not from high up
        -- gliding in from the last shot: starting not far round from it
        local g = CV.glide
        if g and g.az and not plan and not s.def.reveal then
            s.az0 = g.az + M.sign() * M.rand(25, 70)
            s.el0 = M.clamp(g.el + M.rand(-15, 15), el[1], el[2])
        end
        if plan and plan.into_sun then
            local vt = deg(math.atan(fov_tan() / 2.39 / s.zoom)) -- half the picture's height
            s.el0 = M.clamp(M.rand(0.1, 0.5) * vt - CV.sun_p, el[1], 30)
        elseif plan then
            s.el0 = M.clamp(s.el0, el[1], 25)
        end
        -- the movement this shot has, shared between going round, up or down,
        -- and in or out
        local B = MOTION_RATE * s.pace * s.duration / s.zoom
        local wa, we, wd = math.random(), math.random() * 0.6, math.random() * 0.5
        if s.def.reveal then wa, we, wd = 1, 0.15, 0.1 end
        if plan then wa, we, wd = 0.25, 0.1, 1 end -- mostly in or out, so the light stays put
        local sum = wa + we + wd
        s.daz = M.sign() * B * wa / sum
        s.del = M.clamp(s.el0 + M.sign() * B * we / sum, math.min(el[1], s.el0), 75) - s.el0
        s.kd = math.exp(M.sign() * (B * wd / sum) / 50)
        if plan then
            -- round to the light, halfway through the shot: into the sun, it
            -- sits beside the aircraft, within the picture
            local ht = deg(math.atan(fov_tan() / s.zoom)) -- half the picture's width
            local off = plan.into_sun and M.rand(0.15, 0.5) * ht or M.rand(10, 45)
            s.az0 = M.wrap180(c.track + 180 - plan.bearing - M.sign() * off) - s.daz / 2
            if plan.into_sun then s.del = 0 end
            s.light = plan.into_sun and "into_sun" or "lit"
        end
        s.tau = M.rand(0.4, 1.8) -- how much it lags the aircraft's turns
        s.behind = abs(M.wrap180(s.az0)) < 50 and s.zoom == 1
        s.bank = s.behind and M.rand(0, 0.25) or 0
        s.lead = M.rand(0, 0.25) * S -- aim a little ahead, leaving room in front
        s.offh, s.offp = M.rand(-4, 4) / s.zoom, M.rand(-2, 2) / s.zoom
        s.dutch = maybe_dutch(0.2, 5)
        s.hdg = c.track
        s.gs, s.acc = c.gs, 0
        CV.last_az = s.az0 + s.daz / 2
    end,
    update = function(s, c, t, out)
        s.hdg = M.approach_angle(s.hdg, c.track, M.smooth(c.dt, s.tau))
        if c.dt > 0 then
            s.acc = s.acc + ((c.gs - s.gs) / c.dt - s.acc) * M.smooth(c.dt, 0.6)
        end
        s.gs = c.gs
        local k = M.steady(t / s.duration)
        local d = s.d0 * s.kd ^ k
        if s.behind then d = d + M.clamp(s.acc * 1.5, -4, 10) end -- springs back as it accelerates
        local a, e = rad(s.az0 + s.daz * k), rad(s.el0 + s.del * k)
        local cx, cy, cz = yaw_point(c, s.hdg, sin(a) * cos(e) * d, sin(e) * d, cos(a) * cos(e) * d)
        cx, cy, cz = keep_clear_lifted(c, cx, cy, cz)
        local fx, fz = sin(rad(c.track)), -cos(rad(c.track))
        aim(out, cx, cy, cz, c.x + fx * s.lead, c.y, c.z + fz * s.lead, s.dutch + c.phi * s.bank, s.zoom)
        out.heading = out.heading + s.offh
        out.pitch = out.pitch + s.offp
    end,
}

-- The opening shot: from ahead, swinging round.
local REVEAL = setmetatable({ reveal = true }, { __index = ORBITING })

-- When no spot by the flight path can see past the terrain: an orbiting shot.
local function orbit_instead(s, c)
    s.def = ORBITING
    ORBITING.init(s, c)
end

-- The fastest a camera at (px, py, pz) turns to follow the aircraft over the
-- next t seconds, in degrees a second.
local function peak_turn(c, px, py, pz, t)
    local peak, lh, lp = 0, nil, nil
    local n = 40
    for i = 0, n do
        local tt = t * i / n
        local h, p = M.look_at(px, py, pz, c.x + c.vx * tt, c.y + c.vy * tt, c.z + c.vz * tt)
        if lh then peak = math.max(peak, sqrt(M.wrap180(h - lh) ^ 2 + (p - lp) ^ 2) * n / t) end
        lh, lp = h, p
    end
    return peak
end

-- Whether a camera at the planned spot sees the aircraft over the terrain at
-- the start, the middle and the end of the shot.
local function trackside_sees(s, c)
    local below = c.y - c.agl -- (the ground under the aircraft now)
    for i = 0, 3 do
        local t = s.duration * i / 3
        -- where it will be, not underground: it flares rather than flying into the runway
        local ax, az = c.x + c.vx * t, c.z + c.vz * t
        local ay = math.max(c.y + c.vy * t, below + 0.3 * c.size) + 0.1 * c.size + 1
        local g = terrain_y(s.px, c.y, s.pz) or below
        local py = s.ground and g + s.height or math.max(s.py, g + 1)
        if terrain_blocks(s.px, py, s.pz, ax, ay, az) then return false end
    end
    return true
end

-- Stands the camera beside where the aircraft will be in T seconds, lat
-- metres to the right of its track (left if negative) and ahead metres along
-- it, on the ground or at its height; then moves it further out until it
-- never has to turn faster than the pan limit. If terrain would hide the
-- aircraft from there it tries the other side, then (a camera that was to
-- stand on the ground) in the air; false if it can't see it from anywhere.
local function plan_trackside(s, c, T, lat, ahead, ground)
    local tr = rad(c.track)
    local fx, fz, rx, rz = sin(tr), -cos(tr), cos(tr), sin(tr)
    local side = lat < 0 and -1 or 1
    local lat0 = M.clamp(abs(lat), clearance(c) + 10, 700)
    s.height = s.height or M.rand(1.2, 3.0)
    local rise = M.rand(-0.3, 0.6) * c.size
    local tries = { { side, ground }, { -side, ground } }
    if ground then tries[3], tries[4] = { side, false }, { -side, false } end
    for _, try in ipairs(tries) do
        local sd, gnd = try[1], try[2]
        s.ground = gnd
        lat = lat0
        for _ = 1, 12 do
            s.px = c.x + c.vx * T + rx * lat * sd + fx * ahead
            s.pz = c.z + c.vz * T + rz * lat * sd + fz * ahead
            s.py = not gnd and (c.y + c.vy * T + rise) or nil
            local py = s.py or (c.y - c.agl + s.height)
            if lat >= 700 or peak_turn(c, s.px, py, s.pz, s.duration) <= s.pan_cap then break end
            lat = math.min(700, lat * 1.3)
        end
        if trackside_sees(s, c) then return true end
    end
    return false
end

-- Trackside cameras follow the aircraft and zoom to keep it a similar size,
-- but zoom out when they're turning fast (or about to), so the picture never
-- sweeps faster than the pan limit.
local function trackside_update(s, c, t, out)
    local py = s.py
    if s.ground then
        local g = terrain_y(s.px, c.y, s.pz) or (c.y - c.agl)
        py = g + s.height
    end
    local d = sqrt((c.x - s.px) ^ 2 + (c.y - py) ^ 2 + (c.z - s.pz) ^ 2)
    local h, p = M.look_at(s.px, py, s.pz, c.x, c.y, c.z)
    if s.lh and c.dt > 0 then
        local turn = sqrt(M.wrap180(h - s.lh) ^ 2 + (p - s.lp) ^ 2) / c.dt
        s.turn = s.turn and (s.turn + (turn - s.turn) * M.smooth(c.dt, 0.2)) or turn
    end
    s.lh, s.lp = h, p
    local turn = math.max(s.turn or 0, peak_turn(c, s.px, py, s.pz, 0.6))
    local zoom = framing_zoom(c.size, d, s.f)
    if turn > 0.01 then zoom = math.min(zoom, s.pan_cap / turn) end
    zoom = M.clamp(zoom, 1, 10)
    -- out quickly, in gently
    local tau = (s.zoom and zoom < s.zoom) and 0.12 or 0.4
    s.zoom = s.zoom and (s.zoom + (zoom - s.zoom) * M.smooth(c.dt, tau)) or zoom
    aim(out, s.px, py, s.pz, c.x + c.vx * 0.1, c.y, c.z + c.vz * 0.1, s.dutch or 0, s.zoom)
end

-- How fast (degrees a second) trackside cameras may turn to follow.
local function pan_cap(s) return M.clamp(40 * s.pan, 4, 80) end

local TRACKSIDE = {
    id = "trackside", kind = "outside", min_gs = 5,
    init = function(s, c)
        local v = math.max(c.gs, 1)
        s.pan_cap = pan_cap(s)
        s.f = M.rand(0.3, 0.55)
        local ground = c.agl < 300 and CV.phase ~= "cruise"
        local r, T, lat = math.random()
        if r < 0.5 then
            -- the aircraft passes the camera
            T = M.rand(3, 6)
            lat = v / rad(s.pan_cap)
            s.duration = T + M.rand(2, 4)
        elseif r < 0.8 then
            -- it comes towards the camera, and the shot ends before it passes
            T = M.rand(8, 12)
            lat = v * T * math.tan(rad(M.rand(4, 10)))
            s.duration = M.rand(4, T - 3)
        else
            -- it leaves the camera behind
            T = -M.rand(1.5, 3)
            lat = M.rand(0.5, 1.0) * v
            s.duration = M.rand(5, 8)
        end
        if not plan_trackside(s, c, T, light_side(c) * lat, 0, ground) then return orbit_instead(s, c) end
        s.dutch = maybe_dutch(0.35, 4)
    end,
    update = trackside_update,
}

-- Mount points just off the airframe (azimuth from the nose, elevation) and
-- where each looks, in spans from the centre.
local MOUNTS = {
    { az = { 150, 210 }, el = { 10, 35 }, look = { 0, 0.03, -0.8 } },          -- above and behind the tail
    { az = { 60, 120 }, el = { -5, 15 }, look = { 0, 0.03, -0.25 }, sides = true }, -- off a wingtip
    { az = { -25, 25 }, el = { 0, 20 }, look = { 0, 0.03, 0.3 } },             -- ahead of the nose, looking back
    { az = { 30, 150 }, el = { -25, -10 }, look = { 0, 0, 0 }, sides = true, airborne = true }, -- below, off to one side
}

local MOUNTED = {
    id = "mounted", kind = "outside",
    init = function(s, c)
        local pool = {}
        for _, m in ipairs(MOUNTS) do
            if not (m.airborne and c.onground) then pool[#pool + 1] = m end
        end
        local m = pool[math.random(#pool)]
        local az, el = M.rand(m.az[1], m.az[2]), M.rand(m.el[1], m.el[2])
        if m.sides then az = az * M.sign() end
        local r = clearance(c) * M.rand(1.0, 1.15)
        local a, e = rad(az), rad(el)
        s.mx, s.my, s.mz = sin(a) * cos(e) * r, sin(e) * r, -cos(a) * cos(e) * r
        s.lx, s.ly, s.lz = m.look[1] * c.size, m.look[2] * c.size, m.look[3] * c.size
        -- the look point drifts sideways a little over the shot
        local reach = sqrt((s.mx - s.lx) ^ 2 + (s.my - s.ly) ^ 2 + (s.mz - s.lz) ^ 2)
        s.drift = M.sign() * math.tan(rad(math.min(MOTION_RATE * s.pan * s.duration * 0.5, 15))) * reach
    end,
    update = function(s, c, t, out)
        local k = M.steady(t / s.duration) - 0.5
        mounted(out, c, s.mx, s.my, s.mz, s.lx + s.drift * k, s.ly, s.lz)
    end,
}

------------------------------------------------------------------------------
-- Two families of outside shots, mixed by the Showcase setting (a share of
-- the time):
--
--   showcase  the aircraft shown off as Forza Horizon's garage shows a car: a
--             sequence of shots of about 5.5 seconds, cut straight from one
--             to the next, most of them of one part (the nose, a wingtip, an
--             intake, a wheel, the fin...), with the camera and what it looks
--             at both gliding along the airframe, already moving at each cut;
--             a shot of the whole aircraft among them, and a hero shot to
--             end on. A dozen shots parked, fewer on the move.
--   flight    shots suited to what it's doing: a walkaround at head height
--             parked, a follow car taxiing, a chase car on the runway, a
--             departure from behind climbing out, a long lens head-on on the
--             way down, a photo ship in formation in cruise, a spotter at the
--             airport (at the fence, under the approach, past the runway
--             end) on the ground and low, and orbiting,
--             trackside, mounted and from-below shots weighted by phase.
--
-- Both are picked as one shot ends, like any other: none cuts in when
-- something happens.
--
-- The part shots are cameras bolted to the airframe. Where the parts are
-- comes from the aircraft's shape (above) and, for the gear and engines, from
-- X-Plane. Each is made up as it starts and checked along its whole path: the
-- camera clear of the airframe and the ground, with nothing in the way of
-- what it looks at. One that doesn't fit is made up again.
------------------------------------------------------------------------------

local SHOTS
do
-- A part position X-Plane gives that's plausible for an aircraft this size.
local function part_ok(x, y, z, S)
    return x ~= nil and y ~= nil and z ~= nil and (x ~= 0 or y ~= 0 or z ~= 0)
        and abs(x) <= 0.7 * S and abs(y) <= 0.4 * S and abs(z) <= 1.2 * S
end

-- A main gear leg on one side (1 right, -1 left), and the nose gear's z if there is one.
local function main_gear(S, side)
    if R.tire_x and R.tire_y and R.tire_z then
        local xs, ys, zs = read_floats(R.tire_x, 10), read_floats(R.tire_y, 10), read_floats(R.tire_z, 10)
        local best, nose
        for i = 0, 9 do
            local x, y, z = xs[i], ys[i], zs[i]
            if part_ok(x, y, z, S) then
                if x * side > 0.02 * S and (not best or abs(z) < abs(best[3])) then best = { x, y, z } end
                if abs(x) <= 0.02 * S and z < -0.1 * S then nose = z end
            end
        end
        if best then return best[1], best[2], best[3], nose end
    end
    return side * 0.11 * S, -0.1 * S, 0.04 * S, nil
end

-- Where engine i is.
local function engine_at(i, S)
    if R.eng_x and R.eng_y and R.eng_z then
        local x, y, z = read_floats(R.eng_x, 16)[i], read_floats(R.eng_y, 16)[i], read_floats(R.eng_z, 16)[i]
        if part_ok(x, y, z, S) then return x, y, z end
    end
    local n = math.max(1, gi(R.num_engines, 1))
    local e = CV.eye or { y = 1, z = -0.2 * S }
    if n == 1 then return 0, e.y - 0.4, e.z - 0.12 * S - 1 end -- in the nose
    -- along the wings, from the left
    local k = (i % n) / (n - 1) * 2 - 1
    return k * (n >= 4 and 0.33 or 0.17) * S, -0.06 * S, -0.08 * S
end

-- Now and then (for a hero shot or a part shot) a wide-angle lens: wider than
-- X-Plane's own field of view, the camera nearer to keep the framing, so
-- what's nearest looms large. Never wider than about 95 degrees across, so
-- with a wide field of view already it widens less, or not at all. The zoom,
-- or nil for the usual lens.
local WIDE_CHANCE, WIDEST = 0.4, math.tan(rad(47.5))
local function wide_lens()
    if not settings.wide_angle or math.random() > WIDE_CHANCE then return nil end
    local z = math.max(M.rand(0.65, 0.8), fov_tan() / WIDEST)
    if z > 0.95 then return nil end
    return z
end

-- A part shot, from a description of what it shows: a point on the airframe
-- (x, y, z) and how wide a piece of it to show (size), where the camera is
-- from there (az, 0 ahead of it to 180 behind, on the side it's on, and el
-- up), which way the camera glides, how far what it looks at follows (of the
-- way the camera goes), and how much of the airframe round the point to
-- look through (keep). True if one was found that fits.
local LENSES = { 1, 1, 1.35, 1.8 }
local TRAVEL = 1.25 -- how far they go, to other cameras' at the same speed

local function frame_part(s, c, describe)
    local sh = c.shape
    local ground = terrain_y(c.x, c.y, c.z) or c.y - c.agl
    local floor = ground - c.y + 0.9
    local travel = math.min(MOTION_RATE * s.pace * s.duration * TRAVEL, 28)
    local turn = MOTION_RATE * s.pan * s.duration * TRAVEL
    if math.random() < 0.45 then CV.part_side = -(CV.part_side or 1) end
    CV.part_side = CV.part_side or M.sign()
    for try = 1, 40 do
        if try % 10 == 0 then CV.part_side = -CV.part_side end
        local side = CV.part_side
        local p = describe(c, sh, side)
        if not p then return false end
        side = p.side or side
        local wide = wide_lens()
        local lens = wide or LENSES[math.random(#LENSES)]
        -- (the more tries, the wider it looks for somewhere to be)
        local az = rad(M.rand(p.az[1], p.az[2]) + M.rand(-1, 1) * try)
        local el = rad(M.rand(p.el[1], p.el[2]) + M.rand(-0.4, 1) * try)
        local d = math.max(p.size * lens / (2 * M.rand(0.7, 0.95) * fov_tan()), p.near or 2.2, p.keep + 1.5)
        local ox, oy, oz = side * sin(az) * cos(el) * d, sin(el) * d, -cos(az) * cos(el) * d
        local gx, gy, gz = p.go[1], p.go[2], p.go[3]
        local n = d * math.tan(rad(travel) / 2) * M.sign() / math.max(sqrt(gx * gx + gy * gy + gz * gz), 0.01)
        gx, gy, gz = gx * n, gy * n, gz * n -- (half the way it glides)
        local follow = math.max(p.follow, 1 - turn / travel)
        local at = { p.x, p.y, p.z, gx * follow, gy * follow, gz * follow }
        -- (never aimed into the ground: X-Plane gives the wheels' places with
        -- the struts unloaded, lower than they are with its weight on them)
        at[2] = math.max(at[2], ground - c.y + 0.4 + abs(at[5]))
        local from = { p.x + ox, p.y + oy, p.z + oz, gx, gy, gz }
        local low = math.min(from[2] - abs(gy), from[2] + 1.4 * gy)
        if low < floor then from[2] = from[2] + floor - low end
        local fits = true
        for i = 0, 6 do
            local k = i * 0.2 * 2 - 1 -- (from its start to as far as it goes when held)
            local cx, cy, cz = from[1] + k * from[4], from[2] + k * from[5], from[3] + k * from[6]
            if not SHAPE.clear(sh, cx, cy, cz, sh.margin)
                or not SHAPE.sees(sh, cx, cy, cz, at[1] + k * at[4], at[2] + k * at[5], at[3] + k * at[6], p.keep) then
                fits = false
                break
            end
        end
        if fits then
            s.from, s.at, s.lens, s.wide = from, at, lens, wide
            return true
        end
    end
    return false
end

local function part_update(s, c, t, out)
    local k = M.steady(t / s.duration) * 2 - 1
    local f, a = s.from, s.at
    local ax, ay, az = a[1] + k * a[4], a[2] + k * a[5], a[3] + k * a[6]
    mounted(out, c, f[1] + k * f[4], f[2] + k * f[5], f[3] + k * f[6], ax, ay, az)
    out.zoom = s.lens
    s.aim_x, s.aim_y, s.aim_z = body_point(c, ax, ay, az) -- (for focus)
end

local PARTS = {}
local function part(id, spot, describe, can)
    PARTS[#PARTS + 1] = {
        id = id, spot = spot, kind = "outside", close = true, can = can,
        init = function(s, c)
            if frame_part(s, c, describe) then return end
            s.def = SHOTS.hero -- (nowhere to see it from: the whole aircraft instead)
            s.def.init(s, c)
        end,
        update = part_update,
    }
end

local function airborne(cond) return not cond.onground end
local function gear_down(cond)
    if cond.onground or not R.gear_down then return true end
    local down = read_floats(R.gear_down, 3)
    return math.max(down[0] or 0, down[1] or 0, down[2] or 0) > 0.5
end
-- one range of angles or the other
local function either(a, b) return math.random() < 0.5 and a or b end
-- (what's looked at is inside a body this wide: see through it to there)
local function through(sh, w) return 1.15 * w + (sh.known and 0.2 or 0.6) end

------ the nose, the windscreen
part("nose", "profile", function(c, sh, side)
    local z = sh.nose + M.rand(0.07, 0.12) * sh.len
    local w, lo, hi = SHAPE.fuselage_at(sh, z)
    return { x = side * 0.6 * w, y = (lo + hi) / 2, z = z, size = math.max(0.2 * sh.len, 2), az = { 50, 100 }, el = { -6, 14 },
        go = { 0, 0, 1 }, follow = 0.5, keep = through(sh, 0.6 * w) }
end)
part("nose", "head-on", function(c, sh)
    local z = sh.nose + 0.04 * sh.len
    local w, lo, hi = SHAPE.fuselage_at(sh, z)
    local full = SHAPE.fuselage_at(sh, sh.nose + 0.15 * sh.len)
    return { x = 0, y = (lo + hi) / 2, z = z, size = math.max(3 * full, 2), az = { 8, 32 }, el = { -8, 8 },
        go = { 1, 0, 0 }, follow = 0.25, keep = through(sh, w) + 0.04 * sh.len }
end)
part("nose", "windscreen", function(c, sh, side)
    local e = CV.eye or { y = 0.05 * sh.len, z = sh.nose + 0.08 * sh.len }
    local w = SHAPE.fuselage_at(sh, e.z)
    return { x = side * 0.2 * w, y = e.y - 0.05, z = e.z - 0.6, size = math.max(2.6 * w, 1.8), az = { 20, 55 }, el = { 4, 22 },
        go = { 0.8, 0.35, 0 }, follow = 0.35, keep = through(sh, w) + 0.6 }
end)

------ the wings: along the leading edge, the trailing edge, over the top, the tip
part("wing", "leading edge", function(c, sh, side)
    local x, y, z, chord, along = SHAPE.wing_at(sh, M.rand(0.35, 0.6))
    return { x = side * x, y = y, z = z + 0.1 * chord, size = math.max(0.15 * sh.span, 2.2), az = { 10, 50 },
        el = either({ 8, 26 }, { -14, -5 }), go = { side * along[1], along[2], along[3] }, follow = 0.65, keep = 0.4 + 0.15 * chord }
end)
part("wing", "flaps", function(c, sh, side)
    local x, y, z, chord, along = SHAPE.wing_at(sh, M.rand(0.25, 0.5))
    return { x = side * x, y = y, z = z + 0.92 * chord, size = math.max(0.16 * sh.span, 2.2), az = { 130, 165 },
        el = either({ 10, 30 }, { -20, -8 }), go = { side * along[1], along[2], 0 }, follow = 0.6, keep = 0.4 + 0.15 * chord }
end)
part("wing", "over the wing", function(c, sh, side)
    local x, y, z, chord = SHAPE.wing_at(sh, M.rand(0.45, 0.6))
    return { x = side * x, y = y, z = z + 0.4 * chord, size = math.max(0.27 * sh.span, 3), az = { 150, 178 }, el = { 18, 32 },
        go = { side, 0, 0 }, follow = 0.5, keep = 0.4 + 0.2 * chord }
end)
part("wing", "wingtip", function(c, sh, side)
    local x, y, z, chord = SHAPE.wing_at(sh, 1)
    return { x = side * x, y = y, z = z + 0.5 * chord, size = math.max(0.14 * sh.span, 2), az = either({ 25, 75 }, { 110, 155 }),
        el = { -4, 22 }, go = { 0, 0, 1 }, follow = 0.4, keep = 0.5 + 0.3 * chord }
end)

------ an engine: the intake or propeller from ahead, along the side of it
local function engine_for(c, sh)
    local n = M.clamp(gi(R.num_engines, 1), 1, 16)
    local x, y, z = engine_at(math.random(0, n - 1), c.size)
    local z0, z1, w = SHAPE.nacelle_at(sh, x, y, z)
    local side = abs(x) > 0.02 * c.size and (x > 0 and 1 or -1) or nil
    if not z0 then
        w = 0.028 * sh.len + 0.25
        z0, z1 = z - 0.05 * sh.len, z + 0.06 * sh.len
        if not side and z < 0 then z0, z1 = sh.nose, sh.nose + 0.18 * sh.len end -- in the nose
    end
    return x, y, z0, z1, w, side
end
part("engine", "intake", function(c, sh)
    local x, y, z0, _, w, side = engine_for(c, sh)
    return { x = x, y = y, z = z0 + 0.15 * w, side = side, size = math.max(3.4 * w, 2), az = { 10, 40 }, el = { -12, 14 },
        go = { 1, 0, 0 }, follow = 0.2, keep = through(sh, w) }
end)
part("engine", "cowling", function(c, sh, side)
    local x, y, z0, z1, w, own = engine_for(c, sh)
    side = own or side
    return { x = x + side * 0.7 * w, y = y, z = (z0 + z1) / 2, side = side, size = math.max(1.15 * (z1 - z0), 2), az = { 55, 115 },
        el = { -6, 18 }, go = { 0, 0, 1 }, follow = 0.5, keep = through(sh, w) }
end)

------ the wheels, when they're out
part("gear", "main gear", function(c, sh, side)
    local x, y, z = main_gear(c.size, side)
    return { x = x, y = 0.82 * y, z = z, size = M.clamp(1.8 * abs(y), 1.6, 7), az = either({ 15, 70 }, { 110, 160 }), el = { -3, 8 },
        go = { 0, 0, 1 }, follow = 0.45, near = 1.8, keep = 0.35 * abs(y) + 0.4 }
end, gear_down)
part("gear", "nose gear", function(c, sh, side)
    local _, y, _, nose = main_gear(c.size, side)
    if not nose then return nil end
    return { x = 0, y = 0.82 * y, z = nose, size = M.clamp(1.8 * abs(y), 1.6, 7), az = { 15, 65 }, el = { -3, 6 },
        go = { 1, 0, 0 }, follow = 0.3, near = 1.8, keep = 0.35 * abs(y) + 0.4 }
end, gear_down)

------ the tail: up the fin, the tailplane, from right behind
part("tail", "fin", function(c, sh)
    local g = sh.fin
    local up = g.y1 - g.y0
    return { x = (g.x0 + g.x1) / 2, y = g.y0 + 0.5 * up, z = (g.z0 + g.z1) / 2 + 0.25 * (g.c0 + g.c1), size = math.max(1.9 * up, 2),
        az = { 95, 150 }, el = { -14, 4 }, go = { 0, 1, -0.2 }, follow = 0.55, keep = 0.5 }
end)
part("tail", "tailplane", function(c, sh, side)
    local g = sh.tailplane
    return { x = side * M.lerp(abs(g.x0), abs(g.x1), 0.6), y = M.lerp(g.y0, g.y1, 0.6), z = M.lerp(g.z0, g.z1, 0.6) + 0.5 * M.lerp(g.c0, g.c1, 0.6),
        size = math.max(1.3 * abs(g.x1 - g.x0), 1.8), az = { 125, 170 }, el = { 6, 26 }, go = { 1, 0, 0 }, follow = 0.4,
        keep = 0.4 + 0.3 * g.c0 }
end)
part("tail", "from behind", function(c, sh)
    local z = sh.nose + 0.92 * sh.len
    local w, lo, hi = SHAPE.fuselage_at(sh, z)
    return { x = 0, y = (lo + hi) / 2 + 0.03 * sh.len, z = z, size = math.max(0.3 * sh.len, 3), az = { 140, 175 }, el = { -8, 8 },
        go = { 1, 0.15, 0 }, follow = 0.3, keep = through(sh, math.max(w, 0.05 * sh.len)) }
end)

------ along the fuselage: its side, its back, its belly
part("side", "sweep", function(c, sh, side)
    local z = sh.nose + M.rand(0.22, 0.6) * sh.len
    local w, lo, hi = SHAPE.fuselage_at(sh, z)
    return { x = side * 0.8 * w, y = (lo + hi) / 2 + 0.1 * (hi - lo), z = z, size = 0.26 * sh.len, near = 0.12 * sh.len,
        az = either({ 50, 72 }, { 108, 130 }), el = { -2, 14 }, go = { 0, 0, 1 }, follow = 0.8, keep = through(sh, 0.5 * w) }
end)
part("side", "spine", function(c, sh)
    local z = sh.nose + 0.3 * sh.len
    local _, _, hi = SHAPE.fuselage_at(sh, z)
    return { x = 0, y = hi, z = z, size = 0.38 * sh.len, az = { 6, 38 }, el = { 20, 36 }, go = { 0, 0.3, 1 }, follow = 0.55,
        keep = 0.05 * sh.len + 0.5 }
end)
part("side", "belly", function(c, sh)
    local z = sh.nose + M.rand(0.3, 0.5) * sh.len
    local _, lo = SHAPE.fuselage_at(sh, z)
    return { x = 0, y = lo, z = z, size = 0.34 * sh.len, az = either({ 20, 70 }, { 110, 160 }), el = { -55, -28 },
        go = { 0, 0, 1 }, follow = 0.6, keep = 0.05 * sh.len + 0.5 }
end, airborne)

-- Behind and below, in a frame that turns with the aircraft's track, the
-- camera level: in a turn, the bank shows against the horizon. It eases a
-- little way round over the shot. (In the air only.)
local BELOW = {
    id = "below", kind = "outside",
    init = function(s, c)
        s.d = math.max(framing_distance(c.size, M.rand(0.4, 0.55)), clearance(c) + 3)
        s.az, s.el = M.rand(-18, 18), -M.rand(5, 9)
        s.daz = M.sign() * math.min(MOTION_RATE * s.pace * s.duration * 0.5, 12)
        s.hdg = c.track
    end,
    update = function(s, c, t, out)
        s.hdg = M.approach_angle(s.hdg, c.track, M.smooth(c.dt, 0.5))
        local a, e = rad(s.az + s.daz * (M.steady(t / s.duration) - 0.5)), rad(s.el)
        local cx, cy, cz = yaw_point(c, s.hdg, sin(a) * cos(e) * s.d, sin(e) * s.d, cos(a) * cos(e) * s.d)
        cx, cy, cz = keep_clear(c, cx, cy, cz)
        aim(out, cx, cy, cz, c.x, c.y, c.z, 0, 1)
    end,
}

-- A hero shot: close and low from a front three-quarter, easing in a little
-- and turning slowly towards the side (lined up with a low sun instead, when
-- the light calls for it), now and then on a wide-angle lens.
local HERO = {
    id = "hero", kind = "outside",
    init = function(s, c)
        ORBITING.init(s, c)
        local S = c.size
        s.f, s.zoom = M.rand(0.65, 0.9), wide_lens() or 1
        s.d0 = math.max(framing_distance(S, s.f) * s.zoom, clearance(c) + 3) -- (nearer on a wide lens)
        s.wide = s.zoom < 1 and s.zoom or nil
        s.lead, s.dutch, s.bank, s.behind = 0.08 * S, 0, 0, false
        s.offh, s.offp = M.rand(-3, 3), M.rand(-1.5, 1.5)
        if not s.light then
            local B = MOTION_RATE * s.pace * s.duration
            local side = M.sign()
            s.az0, s.el0 = side * (s.def.rear and M.rand(25, 60) or M.rand(115, 155)), M.rand(-6, 4)
            s.daz, s.del = (s.def.rear and side or -side) * B * 0.8, M.rand(-0.1, 0.1) * B
            s.kd = math.exp(-(B * 0.2) / 50)
            CV.last_az = s.az0 + s.daz / 2
        end
    end,
    update = ORBITING.update,
}
-- And from a rear one, among a showcase sequence.
local HERO_REAR = setmetatable({ rear = true }, { __index = HERO })

-- A crane reveal: from low and close, rising and pulling back.
local CRANE = {
    id = "crane", kind = "outside",
    init = function(s, c)
        ORBITING.init(s, c)
        local S = c.size
        local B = MOTION_RATE * s.pace * s.duration
        s.f, s.zoom, s.light = M.rand(0.45, 0.6), 1, nil
        s.d0 = math.max(framing_distance(S, s.f) * 0.85, clearance(c) + 3)
        s.az0, s.el0 = M.sign() * M.rand(30, 150), M.rand(-5, 3)
        s.del, s.daz = math.min(B * 0.75, 50), M.sign() * B * 0.2
        s.kd = math.exp((B * 0.3) / 50)
        s.lead, s.dutch, s.bank, s.behind, s.offh, s.offp = 0.05 * S, 0, 0, false, 0, 0
        CV.last_az = s.az0 + s.daz / 2
    end,
    update = ORBITING.update,
}

-- A sweep along the side: out past the wingtip, sliding slowly from nose to
-- tail or tail to nose, looking across at the aircraft a little behind
-- itself, so it slides past.
local DOLLY = {
    id = "dolly", kind = "outside",
    init = function(s, c)
        local S = c.size
        s.side, s.lat, s.up = M.sign(), clearance(c) + 0.05 * S + 2, M.rand(-0.02, 0.06) * S
        local half = s.lat * math.tan(rad(math.min(MOTION_RATE * s.pace * s.duration, 40) / 2))
        local mid, dir = M.rand(-0.15, 0.15) * S, M.sign()
        s.z0, s.z1 = mid - dir * half, mid + dir * half
        s.hdg = c.track
    end,
    update = function(s, c, t, out)
        s.hdg = M.approach_angle(s.hdg, c.track, M.smooth(c.dt, 0.6))
        local z = M.lerp(s.z0, s.z1, M.steady(t / s.duration))
        local cx, cy, cz = yaw_point(c, s.hdg, s.side * s.lat, s.up, z)
        local tx, ty, tz = yaw_point(c, s.hdg, 0, 0, z * 0.55)
        aim(out, cx, cy, cz, tx, ty, tz, 0, 1)
    end,
}

-- Parked: walking round it at head height.
local WALKAROUND = {
    id = "walkaround", kind = "outside",
    init = function(s, c)
        s.d = math.max(M.rand(0.7, 0.95) * c.size, clearance(c) + 3)
        s.az0, s.daz = M.rand(0, 360), M.sign() * math.min(MOTION_RATE * s.pace * s.duration, 40)
        s.eye, s.hdg = M.rand(1.6, 1.8), c.psi
    end,
    update = function(s, c, t, out)
        local a = rad(s.az0 + s.daz * M.steady(t / s.duration))
        local cx, _, cz = yaw_point(c, s.hdg, sin(a) * s.d, 0, cos(a) * s.d)
        aim(out, cx, (terrain_y(cx, c.y, cz) or c.y - c.agl) + s.eye, cz, c.x, c.y, c.z, 0, 1)
    end,
}

-- Taxiing: a follow car behind it, a little to one side.
local FOLLOW = {
    id = "follow", kind = "outside",
    init = function(s, c)
        local S = c.size
        s.back, s.side = math.max(M.rand(0.9, 1.3) * S, clearance(c) + 4), M.rand(-0.25, 0.25) * S
        s.h, s.hdg, s.tau = M.rand(1.4, 2.0), c.track, M.rand(1.0, 1.8)
    end,
    update = function(s, c, t, out)
        s.hdg = M.approach_angle(s.hdg, c.track, M.smooth(c.dt, s.tau))
        local cx, _, cz = yaw_point(c, s.hdg, s.side, 0, s.back)
        local fx, fz = sin(rad(c.track)), -cos(rad(c.track))
        aim(out, cx, (terrain_y(cx, c.y, cz) or c.y - c.agl) + s.h, cz,
            c.x + fx * 0.15 * c.size, c.y, c.z + fz * 0.15 * c.size, 0, 1)
    end,
}

-- On the runway: a chase car alongside, creeping up on it.
local CHASE = {
    id = "chase", kind = "outside",
    init = function(s, c)
        local S = c.size
        s.lat = M.sign() * math.max(0.75 * S, clearance(c) + 5)
        local creep = abs(s.lat) * math.tan(rad(math.min(MOTION_RATE * s.pace * s.duration, 30)))
        s.aft0 = M.rand(0.1, 0.45) * S
        s.aft1, s.h, s.hdg = s.aft0 - creep * M.rand(0.5, 1), M.rand(1.2, 2.2), c.track
    end,
    update = function(s, c, t, out)
        s.hdg = M.approach_angle(s.hdg, c.track, M.smooth(c.dt, 0.4))
        local cx, _, cz = yaw_point(c, s.hdg, s.lat, 0, M.lerp(s.aft0, s.aft1, M.steady(t / s.duration)))
        aim(out, cx, (terrain_y(cx, c.y, cz) or c.y - c.agl) + s.h, cz, c.x, c.y, c.z, 0, 1)
    end,
}

-- In cruise: a photo ship in formation, off to one side, holding station
-- but for a gentle drift up and down, in and out.
local FORMATION = {
    id = "formation", kind = "outside",
    init = function(s, c)
        s.zoom = M.rand(1.3, 2.2)
        s.d = math.max(framing_distance(c.size, M.rand(0.4, 0.6)) * s.zoom, clearance(c) + 3)
        s.az, s.el = M.sign() * M.rand(60, 125), M.rand(-6, 8)
        s.daz = M.sign() * math.min(MOTION_RATE * s.pace * s.duration * 0.5, 10) / s.zoom
        s.period, s.ph, s.hdg, s.tau = M.rand(7, 11), M.rand(0, 6.28), c.track, M.rand(1.5, 2.5)
    end,
    update = function(s, c, t, out)
        s.hdg = M.approach_angle(s.hdg, c.track, M.smooth(c.dt, s.tau))
        local w = 2 * math.pi * t / s.period
        local d = s.d * (1 + 0.02 * sin(w + s.ph))
        local a, e = rad(s.az + s.daz * M.steady(t / s.duration)), rad(s.el)
        local bob = 0.02 * c.size * sin(w * 0.77 + s.ph * 1.3)
        local cx, cy, cz = yaw_point(c, s.hdg, sin(a) * cos(e) * d, sin(e) * d + bob, cos(a) * cos(e) * d)
        cx, cy, cz = keep_clear(c, cx, cy, cz)
        aim(out, cx, cy, cz, c.x, c.y, c.z, c.phi * 0.3, s.zoom)
    end,
}

-- On the way down: a long lens almost head-on, ahead on its path at its
-- height, the shot ending well before it gets there.
local APPROACH = {
    id = "approach", kind = "outside", min_gs = 20,
    init = function(s, c)
        s.pan_cap, s.f = pan_cap(s), M.rand(0.35, 0.5)
        local lat = M.sign() * (clearance(c) + 10 + M.rand(0, 0.3) * c.size)
        if not plan_trackside(s, c, s.duration + M.rand(4, 7), lat, 0, false) then return orbit_instead(s, c) end
        s.dutch = 0
    end,
    update = trackside_update,
}

-- Climbing out: from behind, almost on its path (on the ground when it's
-- still low), watching it climb away.
local DEPARTURE = {
    id = "departure", kind = "outside", min_gs = 20,
    init = function(s, c)
        s.pan_cap, s.f = pan_cap(s), M.rand(0.3, 0.45)
        local lat = M.sign() * (clearance(c) + 10 + M.rand(0, 0.3) * c.size)
        if not plan_trackside(s, c, -M.rand(2, 4), lat, 0, c.agl < 300) then return orbit_instead(s, c) end
        s.dutch = 0
    end,
    update = trackside_update,
}

-- A spotter at the airport (taxiing, on the runway, low): standing at head
-- height with a long lens, following the aircraft by hand, a fraction late.
-- Where it stands:
--   fence  beside where the aircraft will pass during the shot, 100-300 m
--          out (40-120 m from a taxiway);
--   under  on the way down, almost under the approach, as it comes over;
--   end    on the takeoff roll, past the end of the run, watching it come
--          and lift off (the shot ending before it gets there).
-- The lens is fixed, the aircraft filling much of the picture where it comes
-- closest, so it grows as it comes; it never lets it shrink to a speck far
-- off, and zooms out when following it would turn faster than the panning
-- speed allows.
local function spotter_fence(s, c)
    local T = s.duration * M.rand(0.55, 0.75)
    local lat = (c.onground and c.gs < 15) and M.rand(40, 120) or M.rand(100, 300)
    lat = math.max(lat, math.max(c.gs, 1) / rad(s.pan_cap))
    if not plan_trackside(s, c, T, light_side(c) * lat, 0, true) or not s.ground then return false end
    local g = terrain_y(s.px, c.y, s.pz) or (c.y - c.agl)
    local ay = math.max(c.y + c.vy * T, c.y - c.agl)
    s.variant = "fence"
    s.closest = sqrt((c.x + c.vx * T - s.px) ^ 2 + (ay - g - s.height) ^ 2 + (c.z + c.vz * T - s.pz) ^ 2)
    return true
end

local function spotter_under(s, c)
    local T = s.duration * M.rand(0.55, 0.75)
    local h = c.agl + c.vy * T -- (its height above the ground as it comes over)
    if h < 30 then return false end
    local lat, need = math.max(40, 0.4 * h), math.max(c.gs, 1) / rad(s.pan_cap)
    if h * h + lat * lat < need * need then lat = sqrt(need * need - h * h) end
    if lat > 250 then return false end
    local tr, side = rad(c.track), M.sign()
    s.px, s.pz = c.x + c.vx * T + cos(tr) * lat * side, c.z + c.vz * T + sin(tr) * lat * side
    s.ground, s.py = true, nil
    if not trackside_sees(s, c) then return false end
    s.variant, s.closest = "under", sqrt(h * h + lat * lat)
    return true
end

local function spotter_end(s, c)
    local a = M.clamp(CV.accel, 0.5, 4)
    local function along(t) return c.gs * t + 0.5 * a * t * t end
    local T = s.duration + M.rand(4, 7) -- (it gets there well after the shot)
    local lat = clearance(c) + M.rand(20, 60)
    local tr, side = rad(c.track), M.sign()
    s.px = c.x + sin(tr) * along(T) + cos(tr) * lat * side
    s.pz = c.z - cos(tr) * along(T) + sin(tr) * lat * side
    s.ground, s.py = true, nil
    if not trackside_sees(s, c) then return false end
    s.variant, s.closest = "end", sqrt((along(T) - along(s.duration)) ^ 2 + lat * lat) -- (where the shot ends)
    return true
end

local function spotter_update(s, c, t, out)
    local py = (terrain_y(s.px, c.y, s.pz) or (c.y - c.agl)) + s.height
    local dx, dy, dz = c.x - s.px, c.y - py, c.z - s.pz
    local d = math.max(sqrt(dx * dx + dy * dy + dz * dz), 0.01)
    dx, dy, dz = dx / d, dy / d, dz / d
    -- followed by hand: the look catches up a fraction late
    if s.lx then
        local k = M.smooth(c.dt, 0.25)
        local lx, ly, lz = s.lx + (dx - s.lx) * k, s.ly + (dy - s.ly) * k, s.lz + (dz - s.lz) * k
        local n = math.max(sqrt(lx * lx + ly * ly + lz * lz), 1e-6)
        lx, ly, lz = lx / n, ly / n, lz / n
        if c.dt > 0 then
            local turn = deg(math.acos(M.clamp(lx * s.lx + ly * s.ly + lz * s.lz, -1, 1))) / c.dt
            s.turn = s.turn and (s.turn + (turn - s.turn) * M.smooth(c.dt, 0.2)) or turn
        end
        s.lx, s.ly, s.lz = lx, ly, lz
    else
        s.lx, s.ly, s.lz = dx, dy, dz
    end
    local zoom = math.max(s.lens, framing_zoom(c.size, d, 0.12))
    local turn = math.max(s.turn or 0, peak_turn(c, s.px, py, s.pz, 0.6))
    if turn > 0.01 then zoom = math.min(zoom, s.pan_cap / turn) end
    zoom = M.clamp(zoom, 1, 10)
    local tau = (s.zoom and zoom < s.zoom) and 0.12 or 0.6 -- (out quickly, in gently)
    s.zoom = s.zoom and (s.zoom + (zoom - s.zoom) * M.smooth(c.dt, tau)) or zoom
    out.x, out.y, out.z = s.px, py, s.pz
    out.heading, out.pitch = M.look_at(0, 0, 0, s.lx, s.ly, s.lz)
    out.roll, out.zoom = 0, s.zoom
end

local SPOTTER = {
    id = "spotter", kind = "outside", min_gs = 5,
    init = function(s, c)
        s.pan_cap, s.height, s.f = pan_cap(s), M.rand(1.65, 1.75), M.rand(0.55, 0.8)
        local landing = not c.onground and c.vy < -1.5
        local takeoff = c.onground and CV.accel > 0.5 and c.gs > 20
        local r = math.random()
        local placed = (landing and r < 0.5 and spotter_under(s, c)) or (takeoff and r < 0.5 and spotter_end(s, c))
            or spotter_fence(s, c)
        if not placed then return orbit_instead(s, c) end
        s.lens = M.clamp(framing_zoom(c.size, s.closest, s.f), 1, 10)
    end,
    update = spotter_update,
}

-- A showcase sequence: picked like a shot, played as one after another (see
-- make_reel).
local REEL = { id = "reel", kind = "outside", reel = true }

-- Each kind with how much it comes up parked, taxiing, on the runway, low
-- and in cruise; how much more (or less) at night; and when it can.
local function MIX(def, parked, taxi, roll, low, cruise, night, can)
    return { def = def, w = { parked = parked, taxi = taxi, roll = roll, low = low, cruise = cruise },
        night = night or 1, can = can }
end
SHOTS = {
    flight = {
        MIX(ORBITING, 0.5, 0.4, 0.3, 0.35, 0.6),
        MIX(TRACKSIDE, 0, 0.2, 0.35, 0.35, 0.15, 0.3),
        MIX(MOUNTED, 0.15, 0.15, 0.15, 0.15, 0.15, 2.5),
        MIX(BELOW, 0, 0, 0, 0.1, 0.1),
        MIX(WALKAROUND, 0.6, 0, 0, 0, 0),
        MIX(FOLLOW, 0, 0.6, 0, 0, 0, 1, function(c) return c.gs > 2 end),
        MIX(CHASE, 0, 0, 0.6, 0, 0, 1, function(c) return c.gs > 15 end),
        MIX(DEPARTURE, 0, 0, 0, 0.5, 0, 1, function(c) return c.vy > 1.5 end),
        MIX(APPROACH, 0, 0, 0, 0.5, 0, 1.5, function(c) return c.vy < -1.5 end),
        MIX(FORMATION, 0, 0, 0, 0, 0.6),
        MIX(SPOTTER, 0, 0.4, 0.45, 0.45, 0, 1.2),
    },
    showcase = REEL,
    parts = PARTS,
    whole = { HERO_REAR, CRANE, DOLLY }, -- (the whole aircraft, among them)
    hero = HERO,                         -- (and to end on)
    -- how many shots a sequence has, by what the aircraft is doing
    length = { parked = 12, taxi = 6, roll = 4, low = 6, cruise = 8 },
}
end

-- Used when the plugin SDK can't be loaded: X-Plane's own outside views.
local BUILTIN_SHOTS = {
    { id = "xp_chase", command = "sim/view/chase", w = W(1, 2, 3, 3, 3) },
    { id = "xp_circle", command = "sim/view/circle", w = W(3, 1, 0, 1, 2) },
    { id = "xp_spot", command = "sim/view/still_spot", w = W(0, 1, 3, 3, 2), min_gs = 15 },
    { id = "xp_linear", command = "sim/view/linear_spot", w = W(0, 1, 2, 2, 2), min_gs = 15 },
}
for _, d in ipairs(BUILTIN_SHOTS) do d.kind = "builtin" end

-- Inside: where the pilot's head is (dx, dy, dz from the eye point: right,
-- up, aft, metres) and a slow pan from one heading to another, at a steady
-- pitch. No bobbing.
local COCKPIT = {
    id = "cockpit", kind = "cockpit",
    init = function(s, e)
        local side = e.seat ~= 0 and e.seat or M.sign() -- the pilot's side: -1 left
        s.dx, s.dy, s.dz = 0, 0, 0
        local r = math.random()
        if r < 0.3 then
            -- forward through the windscreen
            s.psi0, s.the = M.rand(-15, 15), M.rand(-8, -2)
        elseif r < 0.5 then
            -- out of the side window
            s.psi0, s.the = side * M.rand(55, 95), M.rand(-10, 0)
        elseif r < 0.65 then
            -- across the panel
            s.psi0, s.the = M.rand(-20, 20), M.rand(-32, -20)
            s.dy, s.dz = -0.03, -0.05
        elseif r < 0.82 then
            -- over the shoulder
            s.dx, s.dy, s.dz = -side * M.rand(0.12, 0.2), M.rand(0.08, 0.14), M.rand(0.25, 0.38)
            s.psi0, s.the = M.rand(-10, 10), M.rand(-10, -4)
        elseif e.seat ~= 0 and abs(e.x) >= 0.2 then
            -- from the other seat, looking across
            s.dx = -2 * e.x
            s.psi0, s.the = side * M.rand(10, 35), M.rand(-10, -4)
        else
            s.psi0, s.the = -side * M.rand(20, 45), M.rand(-10, -4)
        end
        local B = math.min(MOTION_RATE * s.pan * s.duration * 1.5, 40)
        s.dpsi = M.sign() * B
        s.psi0 = s.psi0 - s.dpsi / 2
    end,
    update = function(s, e, t)
        return s.dx, s.dy, s.dz, s.psi0 + s.dpsi * M.ease(t / s.duration), s.the, 0
    end,
}

------------------------------------------------------------------------------
-- Camera control
------------------------------------------------------------------------------

------------------------------------------------------------------------------
-- Focus: X-Plane 12's own depth of field can't tell where a plugin's camera
-- is, so its auto-focus misses the aircraft in outside shots. While one runs,
-- the script pauses that auto-focus and sets the focus distance itself, to
-- the distance from its camera to the aircraft, then puts both back. The
-- settings are looked for by name when the script loads (in X-Plane's list of
-- datarefs), and Log.txt says what was found. X-Plane 12's list as of early
-- 2025 has none, and then this does nothing.
------------------------------------------------------------------------------

local FOCUS = { dist = nil, auto = nil, held = false }

local function name_has(name, ...)
    for _, part in ipairs({ ... }) do
        if not name:find(part, 1, true) then return false end
    end
    return true
end

local function find_focus_settings()
    if not XP.lib then return end
    local ffi = XP.ffi
    XP.cdef("typedef struct { int structSize; const char *name; int type; int writable; int owner; } forza_views_drinfo_t;")
    XP.cdef("int XPLMCountDataRefs(void);")
    XP.cdef("void XPLMGetDataRefsByIndex(int, int, void *);")
    XP.cdef("void XPLMGetDataRefInfo(void *, void *);")
    local total = XP.lib.XPLMCountDataRefs() -- (X-Plane 12 and later; an error before)
    local refs = ffi.new("void *[256]")
    local info = ffi.new("forza_views_drinfo_t[1]")
    local found = {}
    for offset = 0, total - 1, 256 do
        local count = math.min(256, total - offset)
        XP.lib.XPLMGetDataRefsByIndex(offset, count, refs)
        for i = 0, count - 1 do
            if refs[i] ~= nil then
                info[0].structSize = ffi.sizeof("forza_views_drinfo_t")
                info[0].name = nil
                XP.lib.XPLMGetDataRefInfo(refs[i], info)
                if info[0].name ~= nil then
                    local name = ffi.string(info[0].name)
                    local lower = name:lower()
                    if lower:find("focus", 1, true) or lower:find("dof", 1, true)
                        or lower:find("depth_of_field", 1, true) then
                        local d = { ref = refs[i], name = name, lower = lower, type = info[0].type,
                            writable = info[0].writable ~= 0 }
                        found[#found + 1] = d
                        local number = d.type % 8 >= 2 -- float or double
                        if d.writable and number and name_has(lower, "focus") and
                            (lower:find("dist", 1, true)) and (not FOCUS.dist or lower:sub(1, 4) == "sim/") then
                            FOCUS.dist = d
                        elseif d.writable and d.type % 2 == 1 and name_has(lower, "focus", "auto") then
                            FOCUS.auto = d
                        end
                    end
                end
            end
        end
    end
    if #found > 0 then
        local names = {}
        for i = 1, math.min(#found, 30) do
            names[i] = found[i].name .. (found[i].writable and "" or " (read-only)")
        end
        log("focus-related datarefs: " .. table.concat(names, ", "))
    end
    log(FOCUS.dist and ("focusing outside shots with " .. FOCUS.dist.name
        .. (FOCUS.auto and (", pausing " .. FOCUS.auto.name) or ""))
        or "found no focus distance setting to drive")
end

local function focus_get(d)
    if d.type % 8 >= 4 then return XP.getd(d.ref) end
    if d.type % 4 >= 2 then return XP.getf(d.ref) end
    return XP.geti(d.ref)
end

local function focus_set(d, v)
    if d.type % 8 >= 4 then XP.setd(d.ref, v)
    elseif d.type % 4 >= 2 then XP.setf(d.ref, v)
    else XP.seti(d.ref, math.floor(v + 0.5)) end
end

-- Each frame of an outside shot: focus on the aircraft.
local function focus_on(distance)
    if not FOCUS.dist then return end
    if not FOCUS.held then
        FOCUS.saved_dist = focus_get(FOCUS.dist)
        if FOCUS.auto then
            FOCUS.saved_auto = focus_get(FOCUS.auto)
            focus_set(FOCUS.auto, 0)
        end
        FOCUS.held = true
    end
    focus_set(FOCUS.dist, math.max(distance, 1))
end

-- And when it isn't one: X-Plane's own focus back.
local function focus_release()
    if not FOCUS.held then return end
    FOCUS.held = false
    focus_set(FOCUS.dist, FOCUS.saved_dist)
    if FOCUS.auto and FOCUS.saved_auto then focus_set(FOCUS.auto, FOCUS.saved_auto) end
end

local update_zoom -- (below, with the rest of the zoom)
local CAM_ZOOM_MAX = 30 -- the most the camera zooms: the shot's own zoom and + and - together
local cam_ctx = {}
local cam_out = { x = 0, y = 0, z = 0, heading = 0, pitch = 0, roll = 0, zoom = 1 }

------------------------------------------------------------------------------
-- Glides: now and then, instead of cutting from one outside shot to the
-- next, the camera flies there: round the aircraft (in a frame that turns
-- with it) and in or out, easing in and out, its look and lens blending from
-- the old shot's into the new one's. Only between shots that keep their
-- distance (orbiting, mounted, from below), only when the way round isn't
-- too far for the camera speed setting, and never through the aircraft or
-- the ground.
------------------------------------------------------------------------------

local GLIDES = { orbiting = true, mounted = true, below = true, hero = true, crane = true, formation = true }
local GLIDE_CHANCE = 0.6
local glide_camera, remember_camera, glide_start
do
local GLIDE_RATE = 40               -- degrees a second round the aircraft, on average, at camera speed 1
local GLIDE_MIN, GLIDE_MAX = 1.5, 6 -- seconds

-- An offset from the aircraft, in the frame that turns with its track:
-- right, up, aft.
local function track_frame(dx, dy, dz, track)
    local h = rad(track)
    return dx * cos(h) + dz * sin(h), dy, -dx * sin(h) + dz * cos(h)
end

-- A camera in round-the-aircraft terms: distance, azimuth (0 behind, 90
-- right), elevation, and how far its look is off the aircraft.
local function glide_terms(x, y, z, heading, pitch, ax, ay, az, track)
    local r, u, a = track_frame(x - ax, y - ay, z - az, track)
    local d = math.max(sqrt(r * r + u * u + a * a), 0.01)
    local h, p = M.look_at(x, y, z, ax, ay, az)
    return { d = d, az = deg(atan2(r, a)), el = deg(math.asin(M.clamp(u / d, -1, 1))),
        dh = M.wrap180(heading - h), dp = pitch - p }
end

-- A glide from where the camera was, starting now (with where that was round
-- the aircraft, for the next shot to start not far from it).
function glide_start(from)
    local f = glide_terms(from.x, from.y, from.z, from.heading, from.pitch, from.ax, from.ay, from.az, from.track)
    return { from = from, t0 = now(), az = f.az, el = f.el, v_az = from.v_az or 0, v_el = from.v_el or 0, v_d = from.v_d or 0 }
end

-- Where the camera was drawn, to glide from, and how it was moving round the
-- aircraft (degrees a second, and in or out).
function remember_camera(c)
    local l = CV.last_cam or {}
    CV.last_cam = l
    local o = cam_out
    local g, prev = glide_terms(o.x, o.y, o.z, o.heading, o.pitch, c.x, c.y, c.z, c.track), l.terms
    if prev and l.shot == CV.shot and c.dt > 0 then
        local k = M.smooth(c.dt, 0.15)
        l.v_az = l.v_az + (M.clamp(M.wrap180(g.az - prev.az) / c.dt, -8, 8) - l.v_az) * k
        l.v_el = l.v_el + (M.clamp((g.el - prev.el) / c.dt, -8, 8) - l.v_el) * k
        l.v_d = l.v_d + (M.clamp(math.log(g.d / prev.d) / c.dt, -0.15, 0.15) - l.v_d) * k
    elseif not prev or l.shot ~= CV.shot then
        l.v_az, l.v_el, l.v_d = 0, 0, 0
    end
    l.terms, l.shot = g, CV.shot
    l.x, l.y, l.z, l.heading, l.pitch = cam_out.x, cam_out.y, cam_out.z, cam_out.heading, cam_out.pitch
    l.roll, l.zoom, l.ax, l.ay, l.az, l.track, l.t = cam_out.roll, cam_out.zoom, c.x, c.y, c.z, c.track, now()
end

-- Each frame of a glide: the new shot's camera (in cam_out) replaced by one
-- part of the way there from the old.
function glide_camera(s, c, t)
    local g, o = CV.glide, cam_out
    local to = glide_terms(o.x, o.y, o.z, o.heading, o.pitch, c.x, c.y, c.z, c.track)
    if not g.dur then
        local f = g.from
        g.f = glide_terms(f.x, f.y, f.z, f.heading, f.pitch, f.ax, f.ay, f.az, f.track)
        g.roll, g.zoom = f.roll, f.zoom
        -- how far it flies: round (at its widest) and up or down
        g.way = M.wrap180(to.az - g.f.az)
        local round = abs(g.way) * math.max(cos(rad(g.f.el)), cos(rad(to.el)))
        local path = sqrt(round * round + (to.el - g.f.el) ^ 2)
        local ratio = math.max(g.f.d / to.d, to.d / g.f.d)
        g.dur = math.max(GLIDE_MIN, path / (GLIDE_RATE * s.pace))
        if g.dur > GLIDE_MAX or ratio > 6 then -- too far round, or in or out: a cut after all
            CV.glide = nil
            return
        end
        -- nor into the ground on the way: sampled every 8 m or so along it,
        -- where the aircraft will be
        local f = g.from
        local n = M.clamp(math.ceil(sqrt((f.x - o.x) ^ 2 + (f.y - o.y) ^ 2 + (f.z - o.z) ^ 2) / 8), 8, 48)
        local ahead = {}
        for i = 1, n do
            local k = M.ease(i / n)
            local t_ahead = g.dur * i / n
            ahead.x, ahead.y, ahead.z = c.x + c.vx * t_ahead, c.y + c.vy * t_ahead, c.z + c.vz * t_ahead
            local d = math.exp(M.lerp(math.log(g.f.d), math.log(to.d), k))
            local a, e = rad(g.f.az + M.wrap180(to.az - g.f.az) * k), rad(M.lerp(g.f.el, to.el, k))
            local px, py, pz = yaw_point(ahead, c.track, sin(a) * cos(e) * d, sin(e) * d, cos(a) * cos(e) * d)
            local ground = terrain_y(px, py, pz)
            if ground and ground > py - 1 then
                CV.glide = nil
                return
            end
        end
    end
    local k = (t - g.t0) / g.dur
    if k >= 1 then
        CV.glide = nil
        return
    end
    k = M.ease(k)
    local f = g.f
    -- (the movement the last shot had dies away, rather than stopping dead)
    local on = 0.6 * (1 - math.exp((g.t0 - t) / 0.6))
    local faz, fel = f.az + g.v_az * on, f.el + g.v_el * on
    local d = math.exp(M.lerp(math.log(f.d) + g.v_d * on, math.log(to.d), k))
    -- (on round the way it set off, though the new shot's camera may drift past
    -- the far side, where the other way round becomes the shorter)
    g.way = g.way + M.wrap180(to.az - faz - g.way)
    local a, e = rad(faz + g.way * k), rad(M.lerp(fel, to.el, k))
    local cx, cy, cz = yaw_point(c, c.track, sin(a) * cos(e) * d, sin(e) * d, cos(a) * cos(e) * d)
    cx, cy, cz = keep_clear(c, cx, cy, cz)
    aim(o, cx, cy, cz, c.x, c.y, c.z, g.roll + M.wrap180(o.roll - g.roll) * k,
        math.exp(M.lerp(math.log(g.zoom), math.log(o.zoom), k)))
    o.heading = o.heading + f.dh + M.wrap180(to.dh - f.dh) * k
    o.pitch = o.pitch + M.lerp(f.dp, to.dp, k)
end
end

local function on_ground(agl)
    if R.onground then return gi(R.onground) ~= 0 end
    return agl < math.max(3, 0.15 * CV.size)
end

-- What the aircraft is doing, for choosing shots.
local function flight_phase(gs, agl, onground)
    if onground then
        if gs < 2 then return "parked" end
        if gs < 15 then return "taxi" end
        return "roll"
    end
    if agl < 600 then return "low" end
    return "cruise"
end

local function read_aircraft(c)
    c.x, c.y, c.z = gd(R.x), gd(R.y), gd(R.z)
    c.psi, c.the, c.phi = gf(R.psi), gf(R.the), gf(R.phi)
    c.vx, c.vy, c.vz = gf(R.vx), gf(R.vy), gf(R.vz)
    c.gs = sqrt(c.vx * c.vx + c.vz * c.vz)
    c.agl = gf(R.agl, 100)
    c.track = c.gs > 3 and deg(atan2(c.vx, -c.vz)) or c.psi
    c.size = CV.size
    c.shape = SHAPE.current()
    c.onground = on_ground(c.agl)
end

-- Called by X-Plane every frame while we hold the camera.
local function camera_func(pos, losing)
    if losing ~= 0 then
        CV.cam_active = false
        if not CV.cam_releasing then CV.cam_lost = true end
        return 0
    end
    local t_now = now()
    local s = CV.shot
    -- Give the camera back if the script has stopped running (a FlyWithLua
    -- error elsewhere, say) or the shot isn't an outside one.
    if CV.disabled or not CV.active or t_now - CV.heartbeat > 2.5 or not s or s.def.kind ~= "outside" then
        CV.cam_active = false
        return 0
    end
    if pos == nil then return 1 end
    local c = cam_ctx
    read_aircraft(c)
    c.dt = M.clamp(t_now - (CV.cam_last or t_now), 0, 0.1)
    CV.cam_last = t_now
    if not s.inited then
        s.def.init(s, c)
        s.inited = true
    end
    s.def.update(s, c, t_now - s.t0, cam_out)
    if CV.glide then glide_camera(s, c, t_now) end
    -- whatever the shot, never from inside the fuselage: out to the side of it
    do
        local x, y, z = M.world_to_body(cam_out.x - c.x, cam_out.y - c.y, cam_out.z - c.z, c.psi, c.the, c.phi)
        local out = SHAPE.outside_x(c.shape, x, y, z)
        if out then cam_out.x, cam_out.y, cam_out.z = body_point(c, out, y, z) end
    end
    -- terrain in the way: once it has hidden the aircraft for a moment, the
    -- shot is cut short (in the tick)
    if t_now - (s.view_t or -1) >= 0.2 then
        s.view_t = t_now
        local tx, ty, tz = s.aim_x or c.x, s.aim_y or aircraft_top(c), s.aim_z or c.z
        -- (a wheel is right at the ground: that's not the ground hiding it)
        if s.aim_y then ty = math.max(ty, (terrain_y(tx, ty, tz) or ty - 1) + 0.4) end
        if terrain_blocks(cam_out.x, cam_out.y, cam_out.z, tx, ty, tz) then
            s.hidden_t = s.hidden_t or t_now
            if t_now - s.hidden_t >= 0.6 then s.hidden = true end
        else
            s.hidden_t = nil
        end
    end
    pos.x, pos.y, pos.z = cam_out.x, cam_out.y, cam_out.z
    pos.heading, pos.pitch, pos.roll = cam_out.heading, cam_out.pitch, cam_out.roll
    local dist = sqrt((cam_out.x - c.x) ^ 2 + (cam_out.y - c.y) ^ 2 + (cam_out.z - c.z) ^ 2)
    update_zoom(c.dt, c.size, dist, cam_out.zoom)
    -- (focused on the aircraft, or on the part a close camera looks at)
    focus_on(s.aim_x and sqrt((cam_out.x - s.aim_x) ^ 2 + (cam_out.y - s.aim_y) ^ 2 + (cam_out.z - s.aim_z) ^ 2) or dist)
    pos.zoom = M.clamp(cam_out.zoom * CV.user_zoom, 0.4, CAM_ZOOM_MAX)
    remember_camera(c)
    return 1
end

if XP.lib then
    local ok = pcall(function()
        local ffi = XP.ffi
        XP.cam_cb = ffi.cast("forza_views_cam_f", function(pos, losing, refcon)
            local fine, keep = pcall(camera_func, pos, losing)
            if fine then return keep end
            CV.cam_error = tostring(keep)
            CV.cam_active = false
            return 0
        end)
        XP.cam_ptr = ffi.cast("void *", XP.cam_cb)
        XP.probe = XP.lib.XPLMCreateProbe(0) -- xplm_ProbeY
        if XP.probe == nil then XP.probe = nil end
        XP.probe_info = ffi.new("forza_views_probe_t[1]")
    end)
    XP.camera_ok = ok and XP.cam_cb ~= nil
end

-- Kept out of JIT-compiled code: X-Plane may call back into Lua from these.
local function sdk_control_camera() XP.lib.XPLMControlCamera(2, XP.cam_ptr, nil) end -- xplm_ControlCameraForever
local function sdk_release_camera() XP.lib.XPLMDontControlCamera() end
if jit and jit.off then
    jit.off(sdk_control_camera)
    jit.off(sdk_release_camera)
end

local function take_camera()
    if CV.cam_active then return true end
    if not XP.camera_ok then return false end
    CV.cam_lost = false
    CV.cam_last = nil
    if pcall(sdk_control_camera) then CV.cam_active = true end
    return CV.cam_active
end

local function release_camera()
    if not CV.cam_active then return end
    CV.cam_releasing = true
    pcall(sdk_release_camera)
    CV.cam_releasing = false
    CV.cam_active = false
end

------------------------------------------------------------------------------
-- Screenshots: like X-Plane's own windows, ours and our messages step aside
-- for X-Plane's screenshot, and the key that takes one isn't input that ends
-- a cinematic. A handler on X-Plane's command holds the screenshot back while
-- they go, for a couple of frames, then sends it on.
------------------------------------------------------------------------------

local SNAP = { ok = false, hooked = false, state = nil }
do
    local CMD = "sim/operation/screenshot"
    local HIDDEN_FRAMES = 2 -- frames drawn without them before the screenshot
    local BACK_AFTER = 0.3  -- seconds after it before the window comes back
    local STALE = 1.0       -- seconds without a frame: FlyWithLua has stopped

    -- our window, if it's in X-Plane's picture (not popped out into a
    -- window of its own, or in VR)
    local function window_in_picture()
        local w = CV.wnd
        if not (w and float_wnd_get_visible and float_wnd_set_visible) then return nil end
        if not float_wnd_get_visible(w) then return nil end
        if float_wnd_is_popped and float_wnd_is_popped(w) then return nil end
        if float_wnd_is_vr and float_wnd_is_vr(w) then return nil end
        return w
    end

    local function bring_back(s)
        if not (s and s.wnd) then return end
        if CV.wnd == s.wnd then
            float_wnd_set_visible(s.wnd, true)
        elseif s.reopen and CV.wnd == nil and SNAP.open_window then
            SNAP.open_window() -- (a FlyWithLua that closes hidden windows)
        end
    end

    -- X-Plane calls this before its own handler, for each phase of the
    -- command: 1 lets X-Plane take the screenshot, 0 holds it back
    local function handler(phase)
        CV.snap_seen = true -- (the key or button that sent it isn't input)
        CV.ignore_buttons_until = math.max(CV.ignore_buttons_until, now() + 0.5)
        -- (with no frame loop to send it on, it can't wait: XPLMGetElapsedTime
        -- counts on while paused, so this also covers a pause that stopped it)
        if SNAP.sending or now() - CV.last_tick > 0.5 then return 1 end
        if phase == 0 then
            local s = SNAP.state
            if s and s.taken then
                s.back_at = now() + BACK_AFTER -- (another, while they're still away)
                SNAP.held = false
            elseif s then
                SNAP.held = true -- (one's already waiting: this is it)
            else
                local w = window_in_picture()
                SNAP.held = w ~= nil or (CV.toast_text ~= nil and now() < CV.toast_until)
                if SNAP.held then
                    SNAP.state = { frames = 0, wnd = w }
                    if w then float_wnd_set_visible(w, false) end
                end
            end
        end
        return SNAP.held and 0 or 1
    end

    -- Kept out of JIT-compiled code: X-Plane calls back into Lua from it.
    local function send()
        SNAP.sending = true
        pcall(command_once, CMD)
        SNAP.sending = false
    end
    if jit and jit.off then jit.off(send) end

    local function unhook()
        if SNAP.hooked then
            SNAP.hooked = false
            pcall(XP.lib.XPLMUnregisterCommandHandler, SNAP.cmd, SNAP.cb_ptr, 1, nil)
        end
        local s = SNAP.state
        SNAP.state, SNAP.held = nil, false
        pcall(bring_back, s)
    end

    if XP.lib then
        SNAP.ok = pcall(function()
            local ffi = XP.ffi
            SNAP.cmd = XP.lib.XPLMFindCommand(CMD)
            assert(SNAP.cmd ~= nil, "no screenshot command")
            SNAP.cb = ffi.cast("forza_views_cmd_f", function(cmd, phase, refcon)
                local fine, r = pcall(handler, phase)
                if fine then return r end
                return 1 -- (never stand in the way of X-Plane's screenshot)
            end)
            SNAP.cb_ptr = ffi.cast("void *", SNAP.cb)
            -- The watchdog: X-Plane mustn't call into Lua after FlyWithLua
            -- closes it, and if a script's error has stopped FlyWithLua, it
            -- closes it on the next reload without our exit code. So if the
            -- frames stop, the handler goes; they start again, it's back.
            SNAP.loop_cb = ffi.cast("forza_views_loop_f", function()
                local fine, again = pcall(function()
                    if now() - CV.heartbeat <= STALE then return 0.25 end
                    unhook()
                    return 0 -- (and sleep until the frames wake it)
                end)
                if fine then return again end
                pcall(unhook)
                return 0
            end)
            SNAP.loop_ptr = ffi.cast("void *", SNAP.loop_cb)
        end)
    end

    -- Each frame: the handler and its watchdog in place, and a screenshot
    -- that's waiting sent when they're out of the picture.
    function SNAP.step()
        if CV.snap_seen then
            CV.snap_seen = false
            CV.input_flag = false
        end
        if SNAP.ok and not SNAP.hooked then
            SNAP.ok = pcall(function()
                if SNAP.loop_on then
                    XP.lib.XPLMSetFlightLoopCallbackInterval(SNAP.loop_ptr, 0.25, 1, nil)
                else
                    XP.lib.XPLMRegisterFlightLoopCallback(SNAP.loop_ptr, 0.25, nil)
                    SNAP.loop_on = true
                end
                XP.lib.XPLMRegisterCommandHandler(SNAP.cmd, SNAP.cb_ptr, 1, nil)
                SNAP.hooked = true
            end)
        end
        local s = SNAP.state
        if not s then return end
        s.frames = s.frames + 1
        if not s.taken then
            if s.frames > HIDDEN_FRAMES then
                s.taken, s.frames, s.back_at = true, 0, now() + BACK_AFTER
                send()
            end
        elseif s.frames >= 3 and now() >= s.back_at then
            SNAP.state = nil
            bring_back(s)
        end
    end

    -- Our window closed while hidden (only a FlyWithLua that closes hidden
    -- windows does that): open it again afterwards.
    function SNAP.window_closed()
        local s = SNAP.state
        if s and s.wnd then s.reopen = true end
    end

    -- On exit, and first of everyone's on-exit code: let go of X-Plane.
    function SNAP.release()
        unhook()
        if SNAP.loop_on then
            SNAP.loop_on = false
            pcall(XP.lib.XPLMUnregisterFlightLoopCallback, SNAP.loop_ptr, nil)
        end
        SNAP.ok = false
    end
end

------------------------------------------------------------------------------
-- Choosing and running shots
------------------------------------------------------------------------------

local function conditions()
    local vx, vz = gf(R.vx), gf(R.vz)
    local gs, agl = sqrt(vx * vx + vz * vz), gf(R.agl, 100)
    local ground = on_ground(agl)
    return {
        gs = gs, agl = agl, vy = gf(R.vy), onground = ground,
        paused = gi(R.paused, 0) ~= 0, phase = flight_phase(gs, agl, ground),
    }
end

local function eligible(def, cond)
    if (def.w[cond.phase] or 0) <= 0 then return false end
    if def.min_gs and (cond.paused or cond.gs < def.min_gs) then return false end
    if def.ground_only and not cond.onground then return false end
    if def.side_by_side and (not CV.eye or CV.eye.seat == 0 or abs(CV.eye.x) < 0.2) then return false end
    return true
end

local function pick_from(pool, cond)
    local candidates, fresh = {}, {}
    for _, def in ipairs(pool) do
        if eligible(def, cond) then
            candidates[#candidates + 1] = def
            local used = false
            for _, id in ipairs(CV.recent) do if id == def.id then used = true end end
            if not used then fresh[#fresh + 1] = def end
        end
    end
    if #fresh > 0 then candidates = fresh end
    local total = 0
    for _, def in ipairs(candidates) do total = total + def.w[cond.phase] end
    local r = math.random() * total
    for _, def in ipairs(candidates) do
        r = r - def.w[cond.phase]
        if r <= 0 then return def end
    end
    return candidates[#candidates]
end

-- One kind from a family, by its weights for now (nil if none can).
local function pick_kind(family, cond)
    local weights, total = {}, 0
    for i, m in ipairs(family) do
        local w = (m.w[cond.phase] or 0) * (CV.light == "night" and m.night or 1)
        if m.def.min_gs and (cond.paused or cond.gs < m.def.min_gs) then w = 0 end
        if m.can and not m.can(cond) then w = 0 end
        if CV.recent[1] == m.def.id and CV.recent[2] == m.def.id then w = 0 end -- not three in a row
        weights[i] = w
        total = total + w
    end
    if total <= 0 then return nil end
    local r = math.random() * total
    for i, m in ipairs(family) do
        r = r - weights[i]
        if r <= 0 and weights[i] > 0 then return m.def end
    end
end

-- Shot lengths, in seconds: a flight shot's range for now (quicker cuts on
-- takeoff and landing, longer shots in the calm), and a showcase shot's.
local PART_TIME = { 4.9, 6.1 }
local function shot_range()
    local lo, hi = settings.shot_min, settings.shot_max
    local mid = (lo + hi) / 2
    if CV.phase == "roll" or CV.phase == "low" then return lo, mid end
    return mid, hi
end

-- The chances of a cockpit shot, a showcase sequence and a flight shot next.
-- The settings are shares of the time, and a sequence lasts as long as
-- several shots, so it comes up that much less often.
local function chances(phase)
    local lo, hi = shot_range()
    local one = (lo + hi) / 2
    local sequence = (SHOTS.length[phase] or 6) * math.min((PART_TIME[1] + PART_TIME[2]) / 2, settings.shot_max)
    local inside = settings.mode == "mixed" and settings.cockpit_share / 100 or 0
    local show = XP.camera_ok and settings.showcase_share / 100 or 0
    local a, b, c = inside / one, (1 - inside) * show / sequence, (1 - inside) * (1 - show) / one
    local sum = a + b + c
    return a / sum, b / sum, c / sum
end

-- Which kind of outside shot to generate next: a sequence showing off the
-- aircraft, or a shot suited to what it's doing.
local function pick_outside(cond)
    if not XP.camera_ok then return pick_from(BUILTIN_SHOTS, cond) end
    if CV.prefer_close then
        CV.prefer_close = false
        return MOUNTED -- terrain hid the last one: a camera close to the aircraft
    end
    local _, showcase, flight = chances(cond.phase)
    if math.random() * (showcase + flight) < showcase then return SHOTS.showcase end
    return pick_kind(SHOTS.flight, cond) or ORBITING
end

-- An inside shot: from the cockpit, or a window seat where there is one.
function SHOTS.inside()
    if settings.window_seat and SHAPE.windows.ready() and math.random() * 100 < settings.window_share then return SHAPE.windows.shot end
    return COCKPIT
end

local function pick_shot()
    if not CV.eye then CV.eye = find_eye() end
    local cond = conditions()
    if cloud_keeps_inside() then return COCKPIT end -- nothing to see outside
    if CV.first_shot then
        CV.first_shot = false
        if XP.camera_ok and settings.mode ~= "cockpit" then return REVEAL end -- open with a reveal
    end
    if settings.mode == "cockpit" or math.random() < (chances(cond.phase)) then return SHOTS.inside() end
    return pick_outside(cond)
end

-- Views are switched by setting X-Plane's view number directly where it's
-- known, rather than with the view commands, so X-Plane doesn't announce each
-- change on screen. The chase view's number is learned the first time (with
-- its command) and remembered; a direct switch that doesn't take falls back
-- to the command.
local function view_number(kind)
    if kind == "cockpit" then return VIEW_3D_COCKPIT end
    if kind == "chase" then return settings.chase_view > 0 and settings.chase_view or nil end
    return CV.learned_views[kind]
end

local function view_command(kind)
    if kind == "cockpit" then return CMD_COCKPIT end
    if kind == "chase" then return CMD_CHASE end
    return kind
end

local function switch_view(kind)
    local known = view_number(kind)
    local vt = view_type()
    if known and vt == known then return end
    CV.view_target, CV.view_before = kind, vt
    if known and R.view_type then
        XP.seti(R.view_type, known)
        CV.view_by_command = false
    else
        command_once(view_command(kind))
        CV.view_by_command = true
    end
end

local function begin_shot(def, duration)
    CV.glide = nil
    local s = {
        def = def, t0 = now(), duration = duration or M.rand(shot_range()),
        pace = settings.camera_pace, pan = settings.pan_pace, inited = false,
    }
    CV.view_target = nil
    if def.kind ~= "outside" then focus_release() end
    if def.kind == "cockpit" then
        release_camera()
        switch_view("cockpit")
        CV.base_view = "cockpit"
        def.init(s, CV.eye)
        s.inited = true
    elseif def.kind == "outside" then
        if CV.base_view ~= "chase" then switch_view("chase") end
        CV.base_view = "chase"
        take_camera()
    else
        release_camera()
        switch_view(def.command)
        CV.base_view = def.command
    end
    CV.shot = s
    CV.settle = 3
    CV.expected_view = nil
    table.insert(CV.recent, 1, def.id)
    while #CV.recent > 3 do table.remove(CV.recent) end
end

local FADE_TIME = 0.4

-- A hard cut (when terrain hides the aircraft there's nothing to fade from).
local function cut_to(def)
    CV.trans = nil
    CV.fade = 0
    CV.reel = nil
    begin_shot(def.reel and SHOTS.hero or def)
end

-- A showcase sequence, for what the aircraft is doing: part shots, one of the
-- whole aircraft halfway through a long one, and a hero shot to end on. The
-- parts are dealt from a shuffled pack, dealt again once it runs out, so
-- every one comes round, and never the same part of the aircraft twice
-- running.
local function make_reel()
    local cond = conditions()
    local n = SHOTS.length[cond.phase] or 6
    local reel = { phase = cond.phase }
    local function deal(last)
        for round = 1, 2 do
            CV.pack = CV.pack or {}
            for i, d in ipairs(CV.pack) do
                if d.id ~= last and (not d.can or d.can(cond)) then return table.remove(CV.pack, i) end
            end
            local pack = {}
            for i, d in ipairs(SHOTS.parts) do pack[i] = d end
            for i = #pack, 2, -1 do
                local j = math.random(i)
                pack[i], pack[j] = pack[j], pack[i]
            end
            CV.pack = pack
        end
        return SHOTS.hero
    end
    local last = nil
    for i = 1, n - 1 do
        local def = (n >= 8 and i == math.ceil(n / 2)) and SHOTS.whole[math.random(#SHOTS.whole)] or deal(last)
        last = def.id
        reel[i] = { def = def, dur = math.min(M.rand(PART_TIME[1], PART_TIME[2]), settings.shot_max) }
    end
    reel[n] = { def = SHOTS.hero, dur = math.min(M.rand(6, 7.5), settings.shot_max) }
    return reel
end

local function next_shot(force_fade)
    -- the next shot of a sequence under way: a straight cut. (A sequence stops
    -- there if the aircraft has moved on to something else.)
    local reel = CV.reel
    if reel and reel[1] and not force_fade and settings.mode ~= "cockpit" and reel.phase == CV.phase and not cloud_keeps_inside() then
        local item = table.remove(reel, 1)
        CV.trans, CV.fade = nil, 0
        begin_shot(item.def, item.dur)
        return
    end
    CV.reel = nil
    local def, dur = pick_shot()
    if not def then return end
    if def.reel then
        CV.reel = make_reel()
        local first = table.remove(CV.reel, 1)
        def, dur = first.def, first.dur
    end
    local switching = CV.shot == nil or CV.shot.def.kind ~= def.kind
    if settings.fades and (force_fade or switching or math.random() < 0.2) then
        CV.trans = { phase = "out", t0 = now(), def = def, dur = dur }
    else
        CV.trans = nil
        CV.fade = 0
        -- (a glide instead of a cut, now and then, between shots it suits)
        local from = CV.last_cam
        local glide = settings.glide and not force_fade and CV.shot and GLIDES[CV.shot.def.id] and GLIDES[def.id]
            and CV.cam_active and from and now() - from.t < 0.5 and math.random() < GLIDE_CHANCE
        begin_shot(def, dur)
        if glide then CV.glide = glide_start(from) end
    end
end

------------------------------------------------------------------------------
-- Zoom: in outside shots the camera is ours, so the script zooms it; in the
-- cockpit and X-Plane's own views, X-Plane's zoom does
------------------------------------------------------------------------------

local function outside_shot()
    return CV.active and CV.shot ~= nil and CV.shot.def.kind == "outside"
end

local ZOOM_MIN, ZOOM_MAX = 0.5, 4
local ZOOM_FILL = 3    -- past 4x, + zooms on until the aircraft is this many times the picture's width
local ZOOM_RATE = 0.7  -- while held: about 2x a second once it has ramped up
local ZOOM_STEP = 1.1  -- the least a tap zooms
local WHEEL_STEP = 1.12 -- each notch of the mouse wheel

local function zoom_end()
    if CV.zoom_dir ~= 0 then
        -- a tap still makes a step (eased in like the rest)
        local step = math.log(CV.zoom_target / CV.zoom_from) * CV.zoom_dir
        if step < math.log(ZOOM_STEP) then
            CV.zoom_target = M.clamp(CV.zoom_from * ZOOM_STEP ^ CV.zoom_dir, ZOOM_MIN, CV.zoom_limit)
        end
    end
    CV.zoom_dir = 0
end

local function zoom_begin(dir)
    zoom_end()
    CV.zoom_dir = dir
    CV.zoom_held = 0
    CV.zoom_from = CV.zoom_target
end

-- A step for each notch of the mouse wheel (eased in like the rest).
local function zoom_wheel(notches)
    CV.zoom_target = M.clamp(CV.zoom_target * WHEEL_STEP ^ notches, ZOOM_MIN, CV.zoom_limit)
end

-- Where X-Plane's zoom is the one that works (the cockpit and X-Plane's own
-- views), the wheel runs X-Plane's zoom commands, the ones + and - run: each
-- notch holds one down as long as a tap of the key would. Left to X-Plane,
-- the wheel would turn whatever cockpit control is under the pointer.
local XP_ZOOM = { [1] = "sim/general/zoom_in", [-1] = "sim/general/zoom_out" }
local WHEEL_TAP = 0.12     -- seconds of X-Plane's zoom for each notch
local WHEEL_TAP_MAX = 0.8  -- the most that can be queued up

local function find_zoom_commands()
    CV.xp_zoom = true
    if XP.lib then
        for _, name in pairs(XP_ZOOM) do
            if XP.lib.XPLMFindCommand(name) == nil then CV.xp_zoom = false end
        end
    end
    if not CV.xp_zoom then log("didn't find X-Plane's zoom commands, so the wheel only zooms outside shots") end
end

local function wheel_xp_end()
    if CV.wheel_cmd then
        command_end(CV.wheel_cmd)
        CV.wheel_cmd = false
    end
end

local function wheel_xp(notches)
    local cmd = XP_ZOOM[notches > 0 and 1 or -1]
    local t = now()
    if CV.wheel_cmd ~= cmd then
        wheel_xp_end()
        command_begin(cmd)
        CV.wheel_cmd, CV.wheel_until = cmd, t
    end
    CV.wheel_until = math.min(math.max(CV.wheel_until, t) + WHEEL_TAP * abs(notches), t + WHEEL_TAP_MAX)
end

-- Each frame of an outside shot: the target moves while a zoom is held,
-- ramping up over a quarter of a second, and the zoom shown eases after it,
-- so starting and stopping are smooth.
-- How far in + and - may zoom: 4x on any camera, and further on one far
-- enough off that the aircraft is still small at 4x (a trackside camera
-- hundreds of metres away, say), until it's ZOOM_FILL times the picture's
-- width. It moves with the camera's distance, and a zoom past it (carried
-- over from a far camera to a close one) comes back to it.
function update_zoom(dt, size, dist, shot_zoom)
    local shot = math.max(shot_zoom, 0.01)
    CV.zoom_limit = math.max(ZOOM_MAX, math.min(framing_zoom(size, dist, ZOOM_FILL), CAM_ZOOM_MAX) / shot)
    if CV.zoom_dir ~= 0 then
        CV.zoom_held = CV.zoom_held + dt
        local rate = ZOOM_RATE * math.min(1, CV.zoom_held / 0.25)
        CV.zoom_target = M.clamp(CV.zoom_target * math.exp(CV.zoom_dir * rate * dt), ZOOM_MIN, CV.zoom_limit)
    end
    CV.zoom_target = math.min(CV.zoom_target, CV.zoom_limit)
    CV.user_zoom = CV.user_zoom + (CV.zoom_target - CV.user_zoom) * M.smooth(dt, 0.12)
    CV.user_zoom = math.min(CV.user_zoom, CV.zoom_limit)
end

local function start(reason)
    if CV.active or CV.disabled then return end
    if vr_on() then
        toast("Forza Views isn't available in VR")
        return
    end
    CV.active = true
    CV.reason = reason
    CV.started_at = now()
    CV.saved_view = view_type()
    CV.saved_head = read_head()
    CV.restore_frames = 0
    CV.restore_view_check = 0
    CV.size = current_size()
    CV.eye = find_eye()
    CV.base_view = (CV.saved_view == VIEW_3D_COCKPIT) and "cockpit" or nil
    CV.recent = {}
    CV.shot = nil
    CV.first_shot = true
    CV.input_flag = false
    CV.hold = false
    CV.prefer_close = false
    CV.glide, CV.last_cam, CV.reel = nil, nil, nil
    zoom_end()
    CV.user_zoom, CV.zoom_target, CV.zoom_from, CV.zoom_limit = 1, 1, 1, ZOOM_MAX
    next_shot(true)
end

local function stop(reason)
    if not CV.active then return end
    CV.active = false
    CV.trans = nil
    CV.fade = 0
    CV.shot = nil
    CV.settle = 0
    CV.expected_view = nil
    CV.hold = false
    CV.glide, CV.reel = nil, nil
    zoom_end()
    wheel_xp_end()
    release_camera()
    focus_release()
    -- put the user back in the view they were in, unless they just picked one
    if reason ~= "view" and CV.saved_view and CV.saved_view ~= 0 and view_type() ~= CV.saved_view then
        if R.view_type then XP.seti(R.view_type, CV.saved_view) end
        CV.restore_view_check = 3
    end
    CV.restore_frames = 4 -- and the head where it was, for the next time they're in the cockpit
    CV.base_view = nil
    CV.last_input = now()
    if reason == "input" or reason == "view" then CV.input_stop_at = now() end
end

------------------------------------------------------------------------------
-- Input and idle detection
------------------------------------------------------------------------------

local JOY = {}

local function joystick_setup()
    if XP.lib then
        local ffi = XP.ffi
        if R.axes then
            JOY.axes_n = math.min(XP.lib.XPLMGetDatavf(R.axes, nil, 0, 0), 1024)
            if JOY.axes_n > 0 then
                JOY.axes = ffi.new("float[?]", JOY.axes_n)
                JOY.axes_ref = ffi.new("float[?]", JOY.axes_n)
                XP.lib.XPLMGetDatavf(R.axes, JOY.axes_ref, 0, JOY.axes_n)
            end
        end
        if R.buttons then
            JOY.buttons_n = math.min(XP.lib.XPLMGetDatavi(R.buttons, nil, 0, 0), 8192)
            if JOY.buttons_n > 0 then
                JOY.buttons = ffi.new("int[?]", JOY.buttons_n)
                JOY.buttons_prev = ffi.new("int[?]", JOY.buttons_n)
                XP.lib.XPLMGetDatavi(R.buttons, JOY.buttons_prev, 0, JOY.buttons_n)
            end
        end
    else
        if R.axes and XPLMGetDatavf then JOY.axes_ref = XPLMGetDatavf(R.axes, 0, 100) end
        if button then
            JOY.buttons_prev = {}
            for i = 0, 3199 do JOY.buttons_prev[i] = button(i) end
        end
    end
end

-- Axes count once they move past the deadband from where they last counted,
-- so sensor noise never does but a slow, steady push still does.
local function joystick_moved()
    local moved = false
    local band = settings.joystick_deadband
    local skip_buttons = now() < CV.ignore_buttons_until
    if XP.lib then
        if JOY.axes then
            local n = XP.lib.XPLMGetDatavf(R.axes, JOY.axes, 0, JOY.axes_n)
            for i = 0, n - 1 do
                local v = JOY.axes[i]
                if abs(v - JOY.axes_ref[i]) > band then
                    moved = true
                    JOY.axes_ref[i] = v
                end
            end
        end
        if JOY.buttons then
            local n = XP.lib.XPLMGetDatavi(R.buttons, JOY.buttons, 0, JOY.buttons_n)
            for i = 0, n - 1 do
                if JOY.buttons[i] ~= JOY.buttons_prev[i] then
                    moved = moved or not skip_buttons
                    JOY.buttons_prev[i] = JOY.buttons[i]
                end
            end
        end
    else
        if JOY.axes_ref and XPLMGetDatavf then
            local values = XPLMGetDatavf(R.axes, 0, 100)
            for i = 0, 99 do
                local v, ref = values[i], JOY.axes_ref[i]
                if v and ref and abs(v - ref) > band then
                    moved = true
                    JOY.axes_ref[i] = v
                end
            end
        end
        if JOY.buttons_prev then
            for i = 0, 3199 do
                local b = button(i)
                if b ~= JOY.buttons_prev[i] then
                    moved = moved or not skip_buttons
                    JOY.buttons_prev[i] = b
                end
            end
        end
    end
    return moved
end

local function had_input(t)
    local any = CV.input_flag
    CV.input_flag = false
    -- mouse movement
    local mx, my = MOUSE_X or 0, MOUSE_Y or 0
    -- (a hand on the mouse to turn the wheel moves it a little: not input)
    if CV.mx and abs(mx - CV.mx) + abs(my - CV.my) >= 3 and t - CV.wheel_t > 0.4 then any = true end
    CV.mx, CV.my = mx, my
    -- joystick, ten times a second
    if t - CV.joy_t >= 0.1 then
        CV.joy_t = t
        if joystick_moved() then any = true end
    end
    -- looking around the cockpit (hat switch, head tracking) while not in a cinematic
    if not CV.active and CV.restore_frames == 0 and view_type() == VIEW_3D_COCKPIT then
        local psi, the = gf(R.head_psi), gf(R.head_the)
        local prev = CV.head_prev
        if prev and abs(M.wrap180(psi - prev.psi)) + abs(the - prev.the) > 0.5 then any = true end
        CV.head_prev = { psi = psi, the = the }
    else
        CV.head_prev = nil
    end
    return any
end

------------------------------------------------------------------------------
-- The per-frame tick
------------------------------------------------------------------------------

local function report_error(where, err)
    local msg = where .. ": " .. tostring(err)
    if not CV.logged[msg] then
        CV.logged[msg] = true
        log("error in " .. msg)
    end
    CV.errors = CV.errors + 1
    if CV.errors >= 20 and not CV.disabled then
        CV.disabled = true
        CV.active = false
        release_camera()
        log("too many errors, cinematic view switched off until scripts are reloaded")
    end
end

local function update_cockpit_shot(s, t)
    local dx, dy, dz, psi, the, phi = s.def.update(s, CV.eye, t)
    local e = CV.eye
    write_head(e.x + dx, e.y + dy, e.z + dz, psi, the, phi)
end

-- Each frame: what the aircraft is doing, how fast it's speeding up, and the light.
local function watch_flight(dt)
    local cond = conditions()
    CV.phase = cond.phase
    CV.light, CV.sun_h, CV.sun_p = light()
    if CV.gs_prev and dt > 0 then
        CV.accel = CV.accel + ((cond.gs - CV.gs_prev) / dt - CV.accel) * M.smooth(dt, 1.0)
    end
    CV.gs_prev = cond.gs
    return cond
end

local function watch_view()
    if CV.settle > 0 then
        CV.settle = CV.settle - 1
        if CV.settle == 0 and CV.shot then
            local vt = view_type()
            local kind = CV.view_target
            if kind then
                local switched = (kind == "cockpit") and vt == VIEW_3D_COCKPIT or (kind ~= "cockpit" and vt ~= CV.view_before)
                if not switched and not CV.view_by_command then
                    -- setting the view directly didn't take: use the command
                    command_once(view_command(kind))
                    CV.view_by_command = true
                    CV.settle = 3
                    return
                end
                if switched and CV.view_by_command and kind ~= "cockpit" and vt ~= VIEW_3D_COCKPIT then
                    -- remember the number, to switch directly from now on
                    if kind == "chase" then
                        if settings.chase_view ~= vt then
                            settings.chase_view = vt
                            mark_dirty()
                        end
                    else
                        CV.learned_views[kind] = vt
                    end
                end
                CV.view_target = nil
            end
            CV.expected_view = vt
        end
    elseif CV.expected_view and view_type() ~= CV.expected_view then
        stop("view") -- the user picked another view: leave them in it
    end
end

-- Auto-start can wait until it's safe: the autopilot flying, or parked.
-- X-Plane's own autopilot says so in its datarefs, and a few popular
-- aircraft with autopilots of their own are understood too.
local AP_REFS = {}
local function find_autopilot()
    for _, name in ipairs({ "sim/cockpit2/autopilot/servos_on", "sim/cockpit/autopilot/autopilot_mode",
        "AirbusFBW/AP1Engage", "AirbusFBW/AP2Engage",
        "laminar/B738/autopilot/cmd_a_status", "laminar/B738/autopilot/cmd_b_status" }) do
        local r = XP.find(name)
        if r then AP_REFS[#AP_REFS + 1] = { ref = r, mode = name == "sim/cockpit/autopilot/autopilot_mode" } end
    end
end

local function autopilot_on()
    for _, a in ipairs(AP_REFS) do
        if a.mode then
            if gi(a.ref) == 2 then return true end -- (0 off, 1 flight director only, 2 on)
        elseif gi(a.ref) ~= 0 or gf(a.ref) ~= 0 then
            return true
        end
    end
    return false
end

local function safe_to_start()
    return not settings.afk_safe_only or CV.phase == "parked" or autopilot_on()
end

local check_taken_keys -- (below, with the keys)

local function tick()
    if not XP.lib then CV.fclock = CV.fclock + gf(R.frame_period, 1 / 30) end
    local t = now()
    local dt = M.clamp(t - (CV.tick_last or t), 0, 0.1)
    CV.tick_last = t
    CV.heartbeat = t
    CV.last_tick = t

    if CV.disabled then return end
    SNAP.step()
    SHAPE.windows.step()

    if CV.cam_error then
        report_error("camera", CV.cam_error)
        CV.cam_error = nil
        stop("error")
    end

    local input = had_input(t)
    if input then
        CV.last_input = t
        CV.afk_armed = true
    end
    local cond = watch_flight(dt)
    watch_cloud(t)
    check_taken_keys(t)
    if CV.wheel_cmd and (t >= CV.wheel_until or not CV.active or outside_shot()) then wheel_xp_end() end

    -- after a cinematic: put the head back where it was and check the view
    if not CV.active then
        if CV.restore_frames > 0 and CV.saved_head then
            local h = CV.saved_head
            write_head(h.x, h.y, h.z, h.psi, h.the, h.phi)
            CV.restore_frames = CV.restore_frames - 1
        end
        if CV.restore_view_check > 0 then
            CV.restore_view_check = CV.restore_view_check - 1
            if CV.restore_view_check == 0 and view_type() ~= CV.saved_view then
                if CV.saved_view == VIEW_3D_COCKPIT then command_once(CMD_COCKPIT) end
            end
        end
    end

    if CV.active then
        local grace = t - CV.started_at > 1.0
        local exits_on_input = CV.reason == "afk" or settings.manual_exit_on_input
        if input and grace and exits_on_input then
            stop("input")
            return
        end
        if vr_on() then
            stop("vr")
            return
        end
        if CV.shot and CV.shot.def.kind == "outside" and not CV.cam_active then
            if CV.cam_lost then
                -- another plugin took the camera; don't fight it
                stop("lost")
                CV.afk_armed = false
                return
            end
            take_camera()
        end

        watch_view()
        if not CV.active then return end

        -- fades
        local tr = CV.trans
        if tr then
            local e = t - tr.t0
            if tr.phase == "out" then
                CV.fade = M.clamp(e / FADE_TIME, 0, 1)
                if e >= FADE_TIME then
                    begin_shot(tr.def, tr.dur)
                    tr.phase = "in"
                    tr.t0 = t
                end
            else
                if CV.settle > 0 then tr.t0 = t end -- stay black until the view has switched
                CV.fade = 1 - M.clamp((t - tr.t0) / FADE_TIME, 0, 1)
                if t - tr.t0 >= FADE_TIME then
                    CV.trans = nil
                    CV.fade = 0
                end
            end
        end

        -- the next shot: when this one is over, or sooner if terrain hides the
        -- aircraft or it's flown into cloud; a held shot goes on regardless
        local s = CV.shot
        if s then
            if s.def.kind == "cockpit" then update_cockpit_shot(s, t - s.t0) end
            if not CV.trans and not CV.hold then
                if s.hidden then
                    CV.prefer_close = true
                    local def = pick_shot()
                    if def then cut_to(def) end -- (no fade: there's nothing to see)
                elseif cloud_keeps_inside() and s.def ~= COCKPIT then
                    next_shot(true)
                elseif t - s.t0 >= s.duration then
                    next_shot(false)
                end
            end
        end
    elseif settings.afk_enabled and CV.afk_armed and t - CV.last_input >= settings.afk_timeout then
        local paused = gi(R.paused, 0) ~= 0
        if not vr_on() and not paused and safe_to_start() then start("afk") end
    end

    if CV.wnd_resize then
        CV.wnd_resize = nil
        SNAP.resize_window()
    end

    if CV.dirty and t - CV.dirty_t > 1.5 then
        CV.dirty = false
        save_settings()
    end
end

------------------------------------------------------------------------------
-- Drawing: letterbox, fades, messages
------------------------------------------------------------------------------

local function text_width(text)
    if measure_string then
        local w = measure_string(text)
        if type(w) == "number" then return w end
    end
    return #text * 7
end

local function draw_text(x, y, text)
    draw_string(math.floor(x), math.floor(y), text, 1, 1, 1)
end

local function draw()
    local t = now()
    CV.heartbeat = t
    local dt = M.clamp(t - (CV.draw_last or t), 0, 0.1)
    CV.draw_last = t
    -- the letterbox slides in and out
    local target = (CV.active and settings.letterbox) and 1 or 0
    if CV.bars < target then
        CV.bars = math.min(target, CV.bars + dt / 0.6)
    elseif CV.bars > target then
        CV.bars = math.max(target, CV.bars - dt / 0.35)
    end
    local toast_on = CV.toast_text and t < CV.toast_until and not SNAP.state -- (not in screenshots)
    -- if the frame loop has stopped, draw nothing rather than risk a stuck black screen
    local ticking = t - CV.last_tick < 1.0
    local fade = (CV.active and ticking) and CV.fade or 0
    if CV.bars <= 0 and fade <= 0 and not toast_on then return end

    local w, h = SCREEN_WIDTH or 1920, SCREEN_HEIGHT or 1080
    XPLMSetGraphicsState(0, 0, 0, 1, 1, 0, 0)

    local bar = 0
    if CV.bars > 0 then
        bar = math.max(0, (h - w / 2.39) / 2) * M.ease(CV.bars)
        if bar > 0 then
            glColor4f(0, 0, 0, 1)
            glRectf(0, 0, w, bar)
            glRectf(0, h - bar, w, h)
        end
    end

    if fade > 0 then
        glColor4f(0, 0, 0, fade)
        glRectf(0, 0, w, h)
    end

    if toast_on then
        local tw = text_width(CV.toast_text)
        local x, y = (w - tw) / 2, math.max(bar, 0) + 60
        glColor4f(0, 0, 0, 0.6)
        glRectf(x - 16, y - 12, x + tw + 16, y + 26)
        draw_text(x, y, CV.toast_text)
    end
end

------------------------------------------------------------------------------
-- Settings window
------------------------------------------------------------------------------

SNAP.window = { full = { 440, 560 }, mini = { 380, 84 } } -- sizes, width and height

-- Between the full window and the small one, its top left corner staying put.
-- (Asked for by a button in the window, done between frames.)
function SNAP.resize_window()
    local WINDOW = SNAP.window
    local w, to = CV.wnd, settings.mini and WINDOW.mini or WINDOW.full
    if not (w and float_wnd_get_geometry and float_wnd_set_geometry) then return end
    if float_wnd_is_vr and float_wnd_is_vr(w) then
        float_wnd_set_geometry(w, to[1], to[2])
        return
    end
    local left, top, right, bottom = float_wnd_get_geometry(w)
    -- (popped out, it's measured in the screen's pixels, not X-Plane's units)
    local scale = CV.wnd_w and CV.wnd_w > 0 and (right - left) / CV.wnd_w or 1
    if scale <= 0 then return end
    -- the size it was dragged to is the one to come back to
    if settings.mini then WINDOW.full = { (right - left) / scale, (top - bottom) / scale } end
    float_wnd_set_geometry(w, math.floor(left), math.floor(top), math.floor(left + to[1] * scale + 0.5),
        math.floor(top - to[2] * scale + 0.5))
end

local function toggle_settings()
    CV.capturing = nil
    if CV.wnd then
        if SNAP.state then SNAP.state.wnd = nil end -- (closed for good, not for a screenshot)
        float_wnd_destroy(CV.wnd)
        CV.wnd = nil
        return
    end
    if not float_wnd_create then
        toast("The settings window needs FlyWithLua NG+; edit forza_views.ini instead", 4)
        return
    end
    local size = settings.mini and SNAP.window.mini or SNAP.window.full
    CV.wnd = float_wnd_create(math.floor(size[1]), math.floor(size[2]), 1, true)
    float_wnd_set_title(CV.wnd, "Forza Views " .. VERSION)
    float_wnd_set_imgui_builder(CV.wnd, "ForzaViews_build_settings")
    float_wnd_set_onclose(CV.wnd, "ForzaViews_settings_closed")
end
SNAP.open_window = toggle_settings

------------------------------------------------------------------------------
-- Actions and their keys
------------------------------------------------------------------------------

local function toggle_cinematic()
    if CV.active then
        stop("manual")
    elseif now() - CV.input_stop_at > 0.5 then
        -- (the key that just ended a cinematic shouldn't start it again)
        start("manual")
    end
end

local function toggle_afk()
    settings.afk_enabled = not settings.afk_enabled
    mark_dirty()
    toast(settings.afk_enabled
        and string.format("Forza Views starts after %d s away", settings.afk_timeout)
        or "Forza Views won't start by itself")
end

-- Next shot, asked for: lets go of a held shot too.
local function user_next_shot()
    if not CV.active then return end
    CV.hold = false
    next_shot(false)
end

local function hold_shot()
    if CV.active then CV.hold = not CV.hold end
end

-- id: the X-Plane command (FlyWithLua/forza_views/<id>) and the ini key (bind_<id>)
local ACTIONS = {
    { id = "toggle", label = "Start / stop", desc = "start/stop", press = toggle_cinematic },
    { id = "next_shot", label = "Next shot", desc = "cut to the next shot", press = user_next_shot },
    { id = "hold", label = "Hold shot", desc = "hold the shot / let it go on", press = hold_shot },
    { id = "toggle_afk", label = "Auto-start on/off", desc = "auto-start when away on/off", press = toggle_afk },
    { id = "settings", label = "This window", desc = "show/hide the settings window", press = toggle_settings },
}
local ACTION_BY_ID = {}
for _, a in ipairs(ACTIONS) do ACTION_BY_ID[a.id] = a end

local KEY_NAMES = {
    [0x08] = "Backspace", [0x09] = "Tab", [0x0D] = "Return", [0x20] = "Space",
    [0x21] = "Page Up", [0x22] = "Page Down", [0x23] = "End", [0x24] = "Home",
    [0x25] = "Left", [0x26] = "Up", [0x27] = "Right", [0x28] = "Down", [0x2D] = "Insert", [0x2E] = "Delete",
    [0x6A] = "Num *", [0x6B] = "Num +", [0x6D] = "Num -", [0x6E] = "Num .", [0x6F] = "Num /",
    [0xB0] = "=", [0xB1] = "-", [0xB2] = "]", [0xB3] = "[", [0xB4] = "'", [0xB5] = ";", [0xB6] = "\\",
    [0xB7] = ",", [0xB8] = "/", [0xB9] = ".", [0xBA] = "`", [0xBB] = "Enter", [0xBC] = "Num Enter", [0xBD] = "Num =",
}

-- mods: 1 shift, 2 ctrl, 4 alt
local function key_name(vk, mods)
    local name = KEY_NAMES[vk]
    if not name then
        if (vk >= 0x30 and vk <= 0x39) or (vk >= 0x41 and vk <= 0x5A) then
            name = string.char(vk)
        elseif vk >= 0x60 and vk <= 0x69 then
            name = "Num " .. (vk - 0x60)
        elseif vk >= 0x70 and vk <= 0x87 then
            name = "F" .. (vk - 0x6F)
        else
            name = "Key " .. vk
        end
    end
    local prefix = ""
    if math.floor(mods / 2) % 2 == 1 then prefix = prefix .. "Ctrl+" end
    if math.floor(mods / 4) % 2 == 1 then prefix = prefix .. "Alt+" end
    if mods % 2 == 1 then prefix = prefix .. "Shift+" end
    return prefix .. name
end

-- A key as stored in the ini: "<virtual key> <modifiers> <name>".
local function parse_bind(v)
    local vk, mods, name = (v or ""):match("^(%d+) (%d+) (.+)$")
    if vk then return tonumber(vk), tonumber(mods), name end
end

local function action_for_key(vk, mods)
    for _, a in ipairs(ACTIONS) do
        local bvk, bmods = parse_bind(settings["bind_" .. a.id])
        if bvk == vk and bmods == mods then return a end
    end
end

-- One key does one thing: setting it here takes it off any other action.
local function set_bind(id, vk, mods)
    for _, a in ipairs(ACTIONS) do
        local bvk, bmods = parse_bind(settings["bind_" .. a.id])
        if bvk == vk and bmods == mods then settings["bind_" .. a.id] = "" end
    end
    settings["bind_" .. id] = string.format("%d %d %s", vk, mods, key_name(vk, mods))
    mark_dirty()
end

local function press_action(a, from_command)
    if from_command then
        -- whatever ran the command (a key X-Plane maps to it, a joystick
        -- button) isn't "input" that ends the cinematic
        CV.input_flag = false
        CV.ignore_buttons_until = now() + 0.5
    end
    a.press()
end

-- (a joystick button let go of after running one of our commands)
local function release_action(a, from_command)
    if from_command then CV.ignore_buttons_until = now() + 0.5 end
end

-- X-Plane's zoom keys: = and - on the main keyboard, + and - on the keypad.
local ZOOM_KEYS = { [0xB0] = 1, [0x6B] = 1, [0xB1] = -1, [0x6D] = -1 }

-- Keys we take (bound keys, and + and - while they zoom our camera) stay ours
-- until they're let go. FlyWithLua reports X-Plane's key repeats as releases,
-- so a release doesn't mean the key is up: a key counts as held until it's
-- let go quickly after the press (a tap) or its events stop coming.

local function take_key(vk, on_end, on_resume)
    local t = now()
    CV.taken[vk] = { t0 = t, last = t, events = 0, gap = 0.2, on_end = on_end, on_resume = on_resume }
    CV.taken_recent[vk] = nil
end

local function let_go(vk)
    local k = CV.taken[vk]
    if not k then return end
    CV.taken[vk] = nil
    CV.taken_recent[vk] = { t = now(), k = k }
    if k.on_end then k.on_end() end
end

-- An event for a key we've taken (true), or for none (false).
local function taken_key_event(vk, pressed)
    local t = now()
    local k = CV.taken[vk]
    if not k then
        -- events just after we let go: the real release, or slow key repeats
        -- (in which case the key is still held after all)
        local r = CV.taken_recent[vk]
        if pressed or not r or t - r.t > 1.0 then return false end
        if r.k.on_resume then
            local k2 = r.k
            CV.taken[vk], CV.taken_recent[vk] = k2, nil
            k2.gap = M.clamp(2.5 * (t - k2.last), 0.12, 1.5)
            k2.last = t
            k2.events = k2.events + 1
            k2.on_resume()
        end
        return true
    end
    if not pressed and k.events == 0 and t - k.t0 < 0.2 then -- (key repeats never start this soon after a press)
        let_go(vk)
        return true
    end
    -- the gap that means "let go": a few key repeats' worth
    if k.events >= 1 then k.gap = M.clamp(2.5 * (t - k.last), 0.12, 1.5) end
    k.events = k.events + 1
    k.last = t
    return true
end

-- Each frame: let go of keys whose events have stopped.
function check_taken_keys(t)
    for vk, k in pairs(CV.taken) do
        if (k.events > 0 and t - k.last > k.gap) or t - k.last > 8 then let_go(vk) end
    end
    for vk, r in pairs(CV.taken_recent) do
        if t - r.t > 1.0 then CV.taken_recent[vk] = nil end
    end
end

local function on_key()
    local vk = VKEY or 0
    if vk < 0 then vk = vk + 256 end -- FlyWithLua passes it as a signed char
    local mods = (SHIFT_KEY and 1 or 0) + (CONTROL_KEY and 2 or 0) + (OPTION_KEY and 4 or 0)
    local pressed = KEY_ACTION == "pressed"
    if taken_key_event(vk, pressed) then
        RESUME_KEY = true
        return
    end
    if not pressed then return end

    if CV.capturing then
        if vk ~= 0x1B then set_bind(CV.capturing, vk, mods) end -- Esc cancels
        CV.capturing = nil
        RESUME_KEY = true
        return
    end

    local a = action_for_key(vk, mods)
    if a then
        RESUME_KEY = true -- ours, not X-Plane's
        take_key(vk) -- (so holding it doesn't repeat the action)
        press_action(a, false)
        return
    end

    -- zooming doesn't end the cinematic
    if ZOOM_KEYS[vk] and CV.active and not CONTROL_KEY and not OPTION_KEY then
        if outside_shot() then
            RESUME_KEY = true -- X-Plane's zoom can't move our camera, so we zoom it
            local dir = ZOOM_KEYS[vk]
            take_key(vk, zoom_end, function() if outside_shot() then CV.zoom_dir = dir end end)
            zoom_begin(dir)
        end
        return
    end

    CV.input_flag = true
end

------------------------------------------------------------------------------
-- What's in the settings window: a header (status, a countdown to auto-start,
-- Start/Stop and Next shot, the shot mix) over tabs for everything else
------------------------------------------------------------------------------

local build_settings
do
local UI = {
    amber = "#E8A33D", amber_hi = "#F2B95F", red = "#E05A4F", red_hi = "#EA7A70",
    dark = "#1A1C20", tab = "#22252A", frame = "#2C3036", frame_hi = "#383D44", frame_on = "#42474F",
    line = "#34383F", cap = "#5A5F68", muted = "#A2A6AD", blue = "#7FB2E5", green = "#8CC58A",
    help_w = 32, -- room for a (?) at the end of a row
    label_w = 130, -- where a control starts after its label
    mode_short = { mixed = "Mixed", outside = "Outside", cockpit = "Inside" },
}

-- A colour as imgui packs it (0xAABBGGRR).
local function abgr(hex, alpha)
    local r, g, b = tonumber(hex:sub(2, 3), 16), tonumber(hex:sub(4, 5), 16), tonumber(hex:sub(6, 7), 16)
    return math.floor((alpha or 1) * 255 + 0.5) * 16777216 + b * 65536 + g * 256 + r
end

-- An imgui constant by name, trying each (older FlyWithLua versions name some
-- differently); nil if it has none of them, and that bit of styling is skipped.
local function ui_const(group, names)
    local c = imgui.constant and imgui.constant[group]
    if not c then return nil end
    for _, name in ipairs(names) do
        if c[name] then return c[name] end
    end
end

-- Push a colour or style setting; each returns how many it pushed (0 or 1).
local function push_color(names, hex, alpha)
    local idx = ui_const("Col", type(names) == "table" and names or { names })
    if not idx then return 0 end
    imgui.PushStyleColor(idx, abgr(hex, alpha))
    return 1
end

local function push_var(name, a, b)
    local idx = ui_const("StyleVar", { name })
    if not idx then return 0 end
    if b then imgui.PushStyleVar_2(idx, a, b) else imgui.PushStyleVar(idx, a) end
    return 1
end

local function pop_vars(n)
    for _ = 1, n do imgui.PopStyleVar() end
end

local function push_theme()
    local c = push_color("FrameBg", UI.frame) + push_color("FrameBgHovered", UI.frame_hi)
        + push_color("FrameBgActive", UI.frame_on) + push_color("SliderGrab", UI.amber)
        + push_color("SliderGrabActive", UI.amber_hi) + push_color("CheckMark", UI.amber)
        + push_color("Button", UI.frame) + push_color("ButtonHovered", UI.frame_hi)
        + push_color("ButtonActive", UI.frame_on) + push_color("Separator", UI.line)
        + push_color("Tab", UI.tab) + push_color("TabHovered", UI.frame_hi)
        + push_color({ "TabSelected", "TabActive" }, UI.frame) + push_color("TabSelectedOverline", UI.amber)
    local v = push_var("FrameRounding", 4) + push_var("GrabRounding", 3) + push_var("TabRounding", 4)
        + push_var("FramePadding", 8, 5) + push_var("ItemSpacing", 8, 8)
    return c, v
end

-- A button in a colour of its own (amber or red), with dark text.
local function push_button(base, hover)
    return push_color("Button", base) + push_color("ButtonHovered", hover)
        + push_color("ButtonActive", base) + push_color("Text", UI.dark)
end

local function muted_text(text, wrapped)
    local n = push_color("Text", UI.muted)
    if wrapped then imgui.TextWrapped(text) else imgui.TextUnformatted(text) end
    imgui.PopStyleColor(n)
end

local function section(title)
    local n = push_color("Text", UI.muted)
    imgui.SeparatorText(title)
    imgui.PopStyleColor(n)
end

-- A (?) after a control, that explains it when pointed at.
local function help(text)
    imgui.SameLine()
    muted_text("(?)")
    if imgui.IsItemHovered() and imgui.BeginTooltip() ~= false then
        imgui.PushTextWrapPos(320)
        imgui.TextUnformatted(text)
        imgui.PopTextWrapPos()
        imgui.EndTooltip()
    end
end

local function checkbox(label, key, about)
    local changed, v = imgui.Checkbox(label, settings[key])
    if changed then
        settings[key] = v
        mark_dirty()
    end
    if about then help(about) end
end

-- A label, then a slider filling the rest of the row (minus `room` for what
-- comes after it). Returns imgui's changed, value.
local function slider_row(label, id, value, lo, hi, fmt, int, room)
    imgui.AlignTextToFramePadding()
    imgui.TextUnformatted(label)
    imgui.SameLine(UI.label_w)
    imgui.SetNextItemWidth(-(room or UI.help_w))
    if int then return imgui.SliderInt("##" .. id, value, lo, hi, fmt) end
    return imgui.SliderFloat("##" .. id, value, lo, hi, fmt)
end

-- What it's doing, a detail, a colour, and how far the countdown to
-- auto-start has run (0 to 1).
local function status_parts()
    if CV.disabled then return "Switched off after errors", "see X-Plane's Log.txt", UI.red, 0 end
    if CV.active then
        local why = CV.hold and "holding this shot" or cloud_keeps_inside() and "in cloud: cockpit shots"
            or (CV.reason == "afk" and "you were away" or "started by you")
        return "Running", why, UI.red, 1
    end
    if not settings.afk_enabled then return "Ready", "auto-start is off", UI.muted, 0 end
    if vr_on() then return "Ready", "not available in VR", UI.muted, 0 end
    if gi(R.paused, 0) ~= 0 then return "Ready", "won't start while paused", UI.muted, 0 end
    if not CV.afk_armed then return "Ready", "auto-start waits for you", UI.muted, 0 end
    local idle = now() - CV.last_input
    if idle >= settings.afk_timeout and not safe_to_start() then
        return "Ready", "waiting for the autopilot, or parking", UI.muted, 1
    end
    local left = math.ceil(math.max(0, settings.afk_timeout - idle))
    return string.format("Auto-start in %d:%02d", math.floor(left / 60), left % 60),
        string.format("no input for %d s", math.floor(idle)), UI.amber, M.clamp(idle / settings.afk_timeout, 0, 1)
end


-- To the small window or back.
function UI.size_button(label, w, h)
    if not (float_wnd_get_geometry and float_wnd_set_geometry) then return end
    if imgui.Button(label .. "##mini", w, h) then
        settings.mini = not settings.mini
        CV.wnd_resize = true
        CV.capturing = nil
        mark_dirty()
    end
end

local function header()
    local status, detail, color, progress = status_parts()
    local n = push_color("Text", color)
    imgui.Bullet()
    imgui.PopStyleColor(n)
    imgui.SameLine()
    imgui.TextUnformatted(status)
    local dw = imgui.CalcTextSize(detail)
    imgui.SameLine(math.max(UI.label_w, imgui.GetWindowWidth() - dw - 12))
    muted_text(detail)
    n = push_color("PlotHistogram", color)
    imgui.ProgressBar(progress, -1, 4, "")
    imgui.PopStyleColor(n)
    if not settings.mini then imgui.Spacing() end

    local avail = imgui.GetContentRegionAvail()
    local high = 34
    if settings.mini then avail, high = avail - 62, 28 end -- (room for Full)
    local big = math.floor((avail - 16) * (settings.mini and 0.38 or 0.46))
    local small = math.floor((avail - 16 - big) / 2)
    n = CV.active and push_button(UI.red, UI.red_hi) or push_button(UI.amber, UI.amber_hi)
    if imgui.Button((CV.active and "Stop" or settings.mini and "Start" or "Start cinematic") .. "##startstop", big, high) then
        if CV.active then stop("manual") else start("manual") end
    end
    imgui.PopStyleColor(n)
    imgui.SameLine()
    imgui.BeginDisabled(not CV.active)
    if imgui.Button("Next shot", small, high) then user_next_shot() end
    imgui.SameLine()
    n = CV.hold and push_button(UI.amber, UI.amber_hi) or 0
    if imgui.Button((CV.hold and "Holding" or "Hold shot") .. "##hold", avail - big - small - 16, high) then hold_shot() end
    imgui.PopStyleColor(n)
    imgui.EndDisabled()
    if settings.mini then
        imgui.SameLine()
        UI.size_button("Full", 54, high)
        return
    end

    -- the shots: choosing one shows it, starting a cinematic if none is
    -- running (reaching for the window ends one that started by itself) or
    -- switching the running one straight to it
    local w = (avail - 8) / 3
    for i, mode in ipairs(MODES) do
        if i > 1 then imgui.SameLine(0, 4) end
        local k = (settings.mode == mode) and push_button(UI.amber, UI.amber_hi) or 0
        if imgui.Button(UI.mode_short[mode] .. "##mode", w, 26) then
            local changed = settings.mode ~= mode
            if changed then
                settings.mode = mode
                mark_dirty()
            end
            CV.hold = false
            if not CV.active then
                start("manual")
            elseif changed then
                next_shot(true)
            end
        end
        imgui.PopStyleColor(k)
    end
    imgui.Spacing()
end

local function tab_camera()
    section("MOVEMENT")
    local changed, v = slider_row("Camera speed", "camera_pace", settings.camera_pace, 0.1, 2, "%.2fx")
    if changed then settings.camera_pace = v; mark_dirty() end
    help("How fast cameras travel. Takes effect from the next shot.")
    changed, v = slider_row("Panning speed", "pan_pace", settings.pan_pace, 0.1, 2, "%.2fx")
    if changed then settings.pan_pace = v; mark_dirty() end
    help("How fast cameras turn. Takes effect from the next shot.")

    section("AIRCRAFT")
    local set = aircraft_sizes[aircraft_key()] ~= nil
    changed, v = slider_row("Size", "size", CV.size, 4, 100, set and "%.0f m" or "%.0f m (auto)", false, 72 + UI.help_w)
    if changed then
        aircraft_sizes[aircraft_key()] = v
        CV.size = v
        mark_dirty()
    end
    imgui.SameLine()
    imgui.BeginDisabled(not set)
    if imgui.Button("Auto##size", 64, 0) then
        aircraft_sizes[aircraft_key()] = nil
        CV.size = current_size()
        mark_dirty()
    end
    imgui.EndDisabled()
    help("Its length or wingspan, whichever is longer. Raise it for cameras further off. It's kept for this aircraft; "
        .. "Auto goes back to the worked-out size.")

    section("PICTURE")
    checkbox("Letterbox bars", "letterbox")
    checkbox("Fades", "fades", "Dip to black between inside and outside, and now and then between other shots.")
    if not XP.camera_ok then
        imgui.Spacing()
        muted_text("The X-Plane SDK couldn't be loaded, so outside shots use X-Plane's own chase, orbit and flyby views.", true)
    end
end

-- How the time is shared out, as a bar in three colours with a key under it.
function UI.mix_bar()
    local inside = settings.mode == "cockpit" and 100 or settings.mode == "outside" and 0 or settings.cockpit_share
    local show = XP.camera_ok and math.floor((100 - inside) * settings.showcase_share / 100 + 0.5) or 0
    local parts = { { "Inside", inside, UI.blue }, { "Showcase", show, UI.amber }, { "Flight", 100 - inside - show, UI.green } }
    local shown, last = 0, nil
    for i, p in ipairs(parts) do if p[2] > 0 then shown, last = shown + 1, i end end
    local avail = imgui.GetContentRegionAvail()
    local room, left = avail - 2 * (shown - 1), avail
    for i, p in ipairs(parts) do
        if p[2] > 0 then
            local w = i == last and left or math.max(math.floor(room * p[2] / 100), 2)
            local n = push_color("PlotHistogram", p[3])
            imgui.ProgressBar(1, w, 10, "")
            imgui.PopStyleColor(n)
            left = left - w - 2
            if i ~= last then imgui.SameLine(0, 2) end
        end
    end
    for i, p in ipairs(parts) do
        if i > 1 then imgui.SameLine(0, 18) end
        local n = push_color("Text", p[2] > 0 and p[3] or UI.cap)
        imgui.TextUnformatted(string.format("%s %d%%", p[1], p[2]))
        imgui.PopStyleColor(n)
    end
end

local function tab_shots()
    section("MIX")
    imgui.BeginDisabled(settings.mode ~= "mixed")
    local changed, v = slider_row("Inside", "cockpit_share", settings.cockpit_share, 0, 100, "%d%%", true)
    if changed then settings.cockpit_share = v; mark_dirty() end
    imgui.EndDisabled()
    help("How much of the time goes on shots from inside (the cockpit and window seats), when showing Mixed.")
    imgui.BeginDisabled(settings.mode == "cockpit")
    changed, v = slider_row("Showcase", "showcase_share", settings.showcase_share, 0, 100, "%d%%", true)
    if changed then settings.showcase_share = v; mark_dirty() end
    imgui.EndDisabled()
    help("How much of the time outside goes on showing off the aircraft: quick shots of its parts, one after "
        .. "another, ending on a hero shot. The rest (Flight) suits what it's doing: a walkaround parked, a follow car "
        .. "taxiing, a chase car on the runway, departures, approaches, formation in cruise, a spotter.")
    UI.mix_bar()

    section("LENGTH")
    changed, v = slider_row("Shortest shot", "shot_min", settings.shot_min, 3, 30, "%.0f s")
    if changed then
        settings.shot_min = v
        settings.shot_max = math.max(settings.shot_max, v)
        mark_dirty()
    end
    help("Shots are quicker on takeoff and landing, and longer in cruise. Showcase shots last about 5 or 6 s.")
    changed, v = slider_row("Longest shot", "shot_max", settings.shot_max, 3, 45, "%.0f s")
    if changed then
        settings.shot_max = v
        settings.shot_min = math.min(settings.shot_min, v)
        mark_dirty()
    end

    section("EXTRAS")
    checkbox("Wide-angle close-ups", "wide_angle", "Some hero shots and close-ups on a wide-angle lens, for drama.")
    checkbox("Glide between some shots", "glide", "Now and then the camera flies from one outside shot to the next "
        .. "instead of cutting, as fast as the camera speed allows.")
    checkbox("Cockpit shots in cloud", "cloud_cockpit", "Inside thick cloud there's nothing to see outside but grey, so "
        .. "shots stay in the cockpit until you're out of it, even showing outside shots only.")
end

-- Hold a window seat shot, starting the cinematic if need be: another one at
-- each press.
function UI.preview_seat()
    if not CV.active then start("manual") end
    if not CV.active then return end
    cut_to(SHAPE.windows.shot)
    CV.hold = true
end

function UI.tab_window()
    local W = SHAPE.windows
    checkbox("Window seat shots", "window_seat", "Views out of the cabin windows, mostly at the wing. They're among "
        .. "the inside shots, so they show in Mixed and Inside, not in Outside.")
    muted_text(settings.window_seat and (W.status() or "Waiting to look for this aircraft's windows.") or W.status()
        or "Turn them on to look for this aircraft's windows.", true)
    imgui.Spacing()
    imgui.BeginDisabled(not (settings.window_seat and W.ready()))
    local changed, v = slider_row("How often", "window_share", settings.window_share, 0, 100, "%d%%", true)
    if changed then settings.window_share = v; mark_dirty() end
    help("How many of the inside shots are from a window seat. The rest are from the cockpit.")
    changed, v = slider_row("From the glass", "window_gap", W.gap(), 10, 80, "%.0f cm")
    if changed then window_gaps[aircraft_key()] = v; mark_dirty() end
    help("How far back from the window the view is. Further back shows more of the cabin wall round it; if there's "
        .. "wall in the way, come closer. It's kept for this aircraft.")
    imgui.Spacing()
    if imgui.Button("Preview##seat", 170, 0) then UI.preview_seat() end
    help("Shows a window seat and holds it, so you can set the distance. Press it again for another window; Hold shot "
        .. "lets it go.")
    imgui.EndDisabled()

    section("OTHER AIRCRAFT")
    imgui.BeginDisabled(W.busy() or not W.can_list())
    if imgui.Button("Check them all##windows", 170, 0) then W.all() end
    imgui.EndDisabled()
    help("Looks for windows in every aircraft you have, which can take a few minutes, and writes a list next to the "
        .. "script. It only reads the files.")
    if W.text() then muted_text(W.text(), true) end
end

local function tab_auto()
    checkbox("Start when I'm away from the controls", "afk_enabled")
    imgui.BeginDisabled(not settings.afk_enabled)
    local changed, v = slider_row("Away for", "afk_timeout", settings.afk_timeout, 15, 900, "%d s", true)
    if changed then settings.afk_timeout = v; mark_dirty() end
    checkbox("Only when the autopilot's on, or parked", "afk_safe_only")
    imgui.EndDisabled()
    help("So it never takes over while you're hand-flying. An aircraft whose autopilot X-Plane doesn't know "
        .. "about may not say when it's on: then it waits until you're parked.")
    checkbox("Any input also ends a cinematic I started", "manual_exit_on_input")
end

local function tab_keys()
    local buttons_x = imgui.GetWindowWidth() - 124
    for _, a in ipairs(ACTIONS) do
        local _, _, name = parse_bind(settings["bind_" .. a.id])
        local capturing = CV.capturing == a.id
        imgui.AlignTextToFramePadding()
        imgui.TextUnformatted(a.label)
        imgui.SameLine(UI.label_w + 20)
        if capturing then
            local n = push_color("Text", UI.amber)
            imgui.TextUnformatted("Press a key...")
            imgui.PopStyleColor(n)
        elseif name then
            -- the key, drawn as a keycap
            local n = push_color("Button", UI.dark) + push_color("ButtonHovered", UI.dark)
                + push_color("ButtonActive", UI.dark) + push_color("Border", UI.cap)
            local s = push_var("FrameBorderSize", 1)
            imgui.SmallButton(name .. "##cap_" .. a.id)
            pop_vars(s)
            imgui.PopStyleColor(n)
        else
            muted_text("not set")
        end
        imgui.SameLine(buttons_x)
        if imgui.Button((capturing and "Cancel" or "Set") .. "##set_" .. a.id, 54, 0) then
            CV.capturing = (not capturing) and a.id or nil
        end
        if name and not capturing then
            imgui.SameLine()
            if imgui.Button("Clear##clear_" .. a.id, 54, 0) then
                settings["bind_" .. a.id] = ""
                mark_dirty()
            end
        end
    end
    imgui.Spacing()
    muted_text("Press Set, then the key (Esc cancels).")
    help("Keys set here take priority over X-Plane's own. + and - zoom during a cinematic. For joystick buttons, "
        .. "assign the FlyWithLua/forza_views commands under Settings > Joystick.")
end

-- Everything the window sets back to how it came, but for the keys, the
-- aircraft sizes, and what's to do with this computer rather than taste.
UI.kept = { joystick_deadband = true, chase_view = true, defaults = true, mini = true }
function UI.reset_settings()
    for k, v in pairs(DEFAULTS) do
        if not UI.kept[k] and not k:match("^bind_") then settings[k] = v end
    end
    mark_dirty()
end

-- Under the tabs: back to the defaults (asked twice), and the small window.
function UI.footer()
    imgui.Separator()
    local asked = CV.reset_asked and now() - CV.reset_asked < 4
    local n = asked and push_button(UI.red, UI.red_hi) or 0
    if imgui.Button((asked and "Click again to reset" or "Reset to defaults") .. "##reset", 170, 0) then
        if asked then UI.reset_settings() end
        CV.reset_asked = not asked and now() or nil
    end
    imgui.PopStyleColor(n)
    help("Puts the settings in these tabs, and Mixed / Outside / Inside, back to how they came. Your keys, "
        .. "aircraft sizes and window distances stay.")
    imgui.SameLine(imgui.GetWindowWidth() - 98)
    UI.size_button("Mini", 90, 0)
end

-- Camera first: it's the tab people come back to.
local TABS = { { "Camera", tab_camera }, { "Shots", tab_shots }, { "Window seat", UI.tab_window }, { "Auto-start", tab_auto }, { "Keys", tab_keys } }

function build_settings()
    local colors, vars = push_theme()
    CV.wnd_w = imgui.GetWindowWidth()
    header()
    if not settings.mini and imgui.BeginTabBar("cinematic_tabs") then
        for _, t in ipairs(TABS) do
            if imgui.BeginTabItem(t[1]) then
                imgui.Spacing()
                t[2]()
                imgui.EndTabItem()
            end
        end
        imgui.EndTabBar()
        UI.footer()
    end
    pop_vars(vars)
    imgui.PopStyleColor(colors)
end
end

------------------------------------------------------------------------------
-- Global entry points for FlyWithLua (commands, menu, callbacks)
------------------------------------------------------------------------------

local function guarded(name, fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then report_error(name, err) end
    end
end

ForzaViews_tick = guarded("frame", tick)
ForzaViews_draw = guarded("draw", draw)
ForzaViews_on_key = guarded("keyboard", on_key)

ForzaViews_command = guarded("command", function(id, down)
    local a = ACTION_BY_ID[id]
    if not a then return end
    if down then press_action(a, true) else release_action(a, true) end
end)

ForzaViews_toggle_settings = guarded("settings", toggle_settings)
ForzaViews_build_settings = guarded("settings window", build_settings)
function ForzaViews_settings_closed()
    pcall(SNAP.window_closed)
    CV.wnd = nil
    CV.capturing = nil
end

ForzaViews_on_mouse = guarded("mouse", function()
    CV.input_flag = true
end)

-- During a cinematic the mouse wheel zooms, like + and -, instead of ending
-- it: our camera in outside shots (X-Plane's zoom can't move it), X-Plane's
-- own zoom elsewhere.
ForzaViews_on_wheel = guarded("mouse wheel", function()
    CV.wheel_t = now()
    if not CV.active then
        CV.input_flag = true
        return
    end
    local notches = MOUSE_WHEEL_CLICKS or 0
    if (MOUSE_WHEEL_NUMBER or 0) ~= 0 or notches == 0 then return end
    if outside_shot() then
        zoom_wheel(notches)
        RESUME_MOUSE_WHEEL = true
    elseif CV.xp_zoom then
        wheel_xp(notches)
        RESUME_MOUSE_WHEEL = true
    end
end)

function ForzaViews_release_hooks() pcall(SNAP.release) end

function ForzaViews_on_exit()
    ForzaViews_release_hooks()
    pcall(function()
        if CV.active then stop("exit") end
        if CV.saved_head and CV.restore_frames > 0 then
            local h = CV.saved_head
            write_head(h.x, h.y, h.z, h.psi, h.the, h.phi)
        end
    end)
    pcall(zoom_end)
    pcall(wheel_xp_end)
    pcall(release_camera)
    pcall(focus_release)
    if XP.probe then
        pcall(function() XP.lib.XPLMDestroyProbe(XP.probe) end)
        XP.probe = nil
    end
    if CV.dirty then pcall(save_settings) end
end

------------------------------------------------------------------------------
-- Start up
------------------------------------------------------------------------------

math.randomseed(os.time())
math.random(); math.random()
if load_settings() == "old" then save_settings() end -- (carried over to forza_views.ini)
pcall(joystick_setup)
if not pcall(find_zoom_commands) then CV.xp_zoom = false end
pcall(find_cloud_layers)
pcall(find_autopilot)
if #AP_REFS == 0 then log("found no autopilot to watch, so with 'only when safe' on, auto-start waits until parked") end
if XP.camera_ok then
    local guessed = {}
    if not (R.tire_x and R.tire_y and R.tire_z) then guessed[#guessed + 1] = "gear" end
    if not (R.eng_x and R.eng_y and R.eng_z) then guessed[#guessed + 1] = "engines" end
    if #guessed > 0 then
        log("X-Plane doesn't say where the " .. table.concat(guessed, " and ") .. " are, so close shots guess from the aircraft's size")
    end
end
if not (R.sun_pitch and R.sun_heading) then log("found no sun position, so shots don't follow the light") end
if not pcall(find_focus_settings) then
    log("couldn't list X-Plane's datarefs to find its focus setting")
end
CV.last_input = now()
CV.heartbeat = now()
CV.last_tick = now()
CV.size = current_size()

do_every_frame("ForzaViews_tick()")
do_every_draw("ForzaViews_draw()")
do_on_keystroke("ForzaViews_on_key()")
do_on_mouse_click("ForzaViews_on_mouse()")
do_on_mouse_wheel("ForzaViews_on_wheel()")
do_on_exit("ForzaViews_on_exit()")
-- and the screenshot handler let go first of everyone's on-exit code, so an
-- error in another script's can't leave X-Plane calling into a closed Lua
if type(DO_ON_EXIT_LUA_CODE) == "string" then
    DO_ON_EXIT_LUA_CODE = "pcall(ForzaViews_release_hooks)\n" .. DO_ON_EXIT_LUA_CODE
end

-- every action as an X-Plane command too, for joystick buttons (the release
-- is handled for all of them, so letting go of the button isn't "input")
for _, a in ipairs(ACTIONS) do
    create_command("FlyWithLua/forza_views/" .. a.id, "Forza Views: " .. a.desc,
        string.format('ForzaViews_command("%s", true)', a.id), "",
        string.format('ForzaViews_command("%s", false)', a.id))
end

-- one menu entry: the window has everything else
add_macro("Forza Views", "ForzaViews_toggle_settings()")

-- Two copies loaded (see EARLIER_COPY): this one says so if it came second,
-- or if one without this check (older) came after it and took over. (All
-- scripts load before the first frame, so after a few with nothing to say,
-- it stops looking.)
do
    local mine, frames, text = ForzaViews_tick, 0, nil
    function ForzaViews_copy_check()
        frames = frames + 1
        if not text then
            if frames > 10 then return end
            if EARLIER_COPY then
                text = string.format("Forza Views: two copies are loaded (%s and %s, which is running): keep just one in "
                    .. "FlyWithLua's Scripts folder, then reload the scripts", EARLIER_COPY, VERSION)
            elseif ForzaViews_tick ~= mine then
                text = string.format("Forza Views: an older copy is loaded too, and running instead of %s: remove it from "
                    .. "FlyWithLua's Scripts folder, then reload the scripts", VERSION)
            else
                return
            end
            if logMsg then logMsg(text) end
            frames = 1
        end
        if frames < 60 * 30 and draw_string then draw_string(40, (SCREEN_HEIGHT or 1080) - 60, text, 1, 0.75, 0.3) end
    end
end
do_every_draw("ForzaViews_copy_check()")

log(string.format("version %s loaded (%s)", VERSION,
    XP.camera_ok and "custom outside cameras" or "X-Plane's built-in outside views"))
