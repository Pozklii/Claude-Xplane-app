-- Flies every outside shot of forza_views.lua round aircraft of known shape
-- and checks where the cameras go: never inside the fuselage, clear of the
-- wings, the aircraft the right size in the picture. Each aircraft is flown
-- with its .acf file (written here, in X-Plane 12's layout and 11's), and
-- without it, from the sizes X-Plane gives. Run through run.sh.
-- usage: luajit airframes.lua <script> ffi   (from the directory holding Resources/plugins/XPLM_64.so)
--
-- The simulated X-Plane is harness.lua's: the part of it up to its first
-- test runs first, then what's below.
local function read(path) local f = assert(io.open(path, "rb")) local s = f:read("*a") f:close() return s end
local dir = arg[0]:match("^(.*)/") or "."
local setup = read(dir .. "/harness.lua")
setup = setup:sub(1, assert(setup:find("\n-- 1. nothing happens", 1, true)))
local tests = read(arg[0]):match("%-%-%[==%[\n(.*)%]==%]")
assert(loadstring(setup .. tests, "=airframes"))()

--[==[
local FT = 0.3048
local rad, sin, cos = math.rad, math.sin, math.cos

-- Aircraft, in metres from the centre of gravity: the fuselage from nose to
-- tail (its radius and the height of its middle), and flying surfaces' right
-- halves, in pieces that carry on from one another.
local function piece(x, y, z, len, sweep, dih, c0, c1)
    local s, d = rad(sweep), rad(dih)
    return { x = x, y = y, z = z, len = len, sweep = sweep, dih = dih, c0 = c0, c1 = c1,
        x1 = x + len * cos(s) * cos(d), y1 = y + len * cos(s) * sin(d), z1 = z + 0.25 * c0 + len * sin(s) - 0.25 * c1 }
end
local function carry_on(p, len, sweep, dih, c1) return piece(p.x1, p.y1, p.z1, len, sweep, dih, p.c1, c1) end
local AIRCRAFT = {}
do -- an airliner, about an A320's size
    local w1 = piece(0, -0.2, -4, 7, 24, 6, 7.4, 4) local w2 = carry_on(w1, 13, 26, 5, 1.6) local w3 = carry_on(w2, 2.4, 40, 70, 0.7)
    AIRCRAFT.airliner = { nose = -15.8, tail = 21.7, r = 2.0, mid = 1.2, eye = { -0.5, 1.95, -13.2 }, mass = 78000, cg = 3.6,
        wing = { w1, w2, w3 }, others = { piece(0.5, 1.9, 16.8, 6.8, 29, 6, 3.8, 1.4) }, fin = piece(0, 2.8, 14, 7.6, 40, 90, 6.2, 1.9),
        pods = { { x = 5.75, y = -1.1, z0 = -5.2, z1 = -0.6, r = 1.15 } }, eng = { { -5.75, -1.1, -3 }, { 5.75, -1.1, -3 } },
        tires = { { 0, -3.4, -11 }, { -3.8, -3.4, 1.6 }, { 3.8, -3.4, 1.6 } } }
end
do -- a light aircraft that sits low, about a PA-28's
    AIRCRAFT.light = { nose = -2.4, tail = 4.9, r = 0.6, mid = 0.05, eye = { -0.28, 0.42, 0.15 }, mass = 1160, cg = 1.0,
        wing = { piece(0.3, -0.45, -0.6, 5.0, 0, 6, 1.6, 1.4) }, others = { piece(0, 0.05, 4.1, 2.0, 2, 0, 0.8, 0.7) },
        fin = piece(0, 0.3, 3.9, 1.25, 30, 90, 1.1, 0.6), pods = {}, eng = { { 0, 0, -2.2 } },
        tires = { { 0, -1.0, -1.7 }, { -1.55, -1.0, 0.3 }, { 1.55, -1.0, 0.3 } } }
end
do -- and a wide-body, about a 747's
    local w1 = piece(0, -0.6, -14, 12, 38, 6, 16, 9) local w2 = carry_on(w1, 25, 38, 6, 4)
    AIRCRAFT.widebody = { nose = -31.8, tail = 38, r = 3.4, mid = 1.6, eye = { -0.55, 4.4, -27.8 }, mass = 377000, cg = 5.2,
        wing = { w1, w2 }, others = { piece(0.6, 2.6, 28, 13, 37, 7, 9, 2.6) }, fin = piece(0, 4.6, 24, 13.5, 45, 90, 12, 4),
        pods = { { x = 12, y = -2.2, z0 = -10, z1 = -4, r = 1.4 }, { x = 21, y = -1.4, z0 = -2, z1 = 4, r = 1.4 } },
        eng = { { -21, -1.4, 0 }, { -12, -2.2, -8 }, { 12, -2.2, -8 }, { 21, -1.4, 0 } },
        tires = { { 0, -4.8, -23 }, { -5.5, -4.8, 3 }, { 5.5, -4.8, 3 } } }
end
-- the fuselage's radius along it (as a fraction): round at the nose, tapering to the tail
local PROFILE = { { 0, 0.05 }, { 0.01, 0.3 }, { 0.03, 0.6 }, { 0.07, 0.85 }, { 0.12, 1 }, { 0.4, 1 }, { 0.68, 1 }, { 0.8, 0.8 }, { 0.92, 0.45 }, { 1, 0.12 } }
local function radius_at(a, z)
    local k = (z - a.nose) / (a.tail - a.nose)
    if k < 0 or k > 1 then return nil end
    for i = 2, #PROFILE do
        local p, q = PROFILE[i - 1], PROFILE[i]
        if k <= q[1] then return a.r * (p[2] + (q[2] - p[2]) * (k - p[1]) / (q[1] - p[1])) end
    end
end
for _, a in pairs(AIRCRAFT) do
    local tip, back = 0, a.tail
    for _, w in ipairs(a.wing) do tip = math.max(tip, w.x1) end
    for _, list in ipairs({ a.wing, a.others, { a.fin } }) do for _, w in ipairs(list) do back = math.max(back, w.z + w.c0, w.z1 + w.c1) end end
    a.span, a.len = 2 * tip, back - a.nose
    a.size = math.max(a.span, a.len)
end

-- How far inside the aircraft a point is allowed to be (its own axes): inside
-- the fuselage, or in a wing, tailplane, fin or nacelle.
local function in_fuselage(a, x, y, z, m)
    local r = radius_at(a, z)
    return r ~= nil and x * x + (y - a.mid) ^ 2 < (r + m) ^ 2
end
local function in_surface(w, x, y, z, m)
    local dx, dy = w.x1 - w.x, w.y1 - w.y
    local l2 = dx * dx + dy * dy
    local u = ((x - w.x) * dx + (y - w.y) * dy) / l2
    if u < 0 or u > 1 then return false end
    local c, z0 = w.c0 + (w.c1 - w.c0) * u, w.z + (w.z1 - w.z) * u
    return z > z0 - m and z < z0 + c + m and math.abs((x - w.x) * dy - (y - w.y) * dx) / math.sqrt(l2) < 0.05 * c + m
end
local function in_parts(a, x, y, z, m)
    x = math.abs(x)
    for _, w in ipairs(a.wing) do if in_surface(w, x, y, z, m) then return true end end
    for _, w in ipairs(a.others) do if in_surface(w, x, y, z, m) then return true end end
    if in_surface(a.fin, x, y, z, m) then return true end
    for _, p in ipairs(a.pods) do if z > p.z0 - m and z < p.z1 + m and (x - p.x) ^ 2 + (y - p.y) ^ 2 < (p.r + m) ^ 2 then return true end end
    return false
end

-- Writes an aircraft's file as Plane Maker lays it out: feet, from an origin
-- of its own. X-Plane 11's numbers its parts instead.
local function write_acf(path, a, version)
    local cy, cz = -3, 55
    local f = assert(io.open(path, "w"))
    local function P(key, v) f:write("P ", key, " ", type(v) == "number" and string.format("%.9f", v) or v, "\n") end
    f:write("I\n", version, " Version\nACF\n\nPROPERTIES_BEGIN\n")
    P("acf/_cgY", cy) P("acf/_cgZ", cz) P("acf/_name", "Test aircraft") P("acf/_descrip", "for forza_views.lua's tests")
    for i = 1, 3 do P("acf/_pe_xyz/" .. i - 1, a.eye[i] / FT + (i == 2 and cy or i == 3 and cz or 0)) end
    local old = version < 1200
    local function body(n, x, y, z0, stations)
        local name = old and "_part/" .. n + 56 or "_body/" .. n
        for i, s in ipairs(stations) do
            for j = 0, 17 do
                local t = 2 * math.pi * j / 17
                local at = { s[2] * sin(t), s[2] * cos(t), s[1] - z0 }
                for k = 1, 3 do P(string.format("%s/_geo_xyz/%d,%d,%d", name, i - 1, j, k - 1), at[k] / FT) end
            end
        end
        -- (stations not used are left at zero)
        for j = 0, 17 do for k = 0, 2 do P(string.format("%s/_geo_xyz/%d,%d,%d", name, #stations, j, k), 0) end end
        P(name .. "/_geo_xyz/i_count", 20)
        P(name .. "/_part_x", x / FT) P(name .. "/_part_y", y / FT + cy) P(name .. "/_part_z", z0 / FT + cz)
    end
    local stations = {}
    for i, p in ipairs(PROFILE) do stations[i] = { a.nose + p[1] * (a.tail - a.nose), a.r * p[2] } end
    body(0, 0, a.mid, a.nose, stations)
    for i, p in ipairs(a.pods) do
        for _, side in ipairs({ -1, 1 }) do
            body(20 + 2 * i + (side + 1) / 2, side * p.x, p.y, p.z0, { { p.z0, 0.8 * p.r }, { p.z0 + 1, p.r }, { p.z1, 0.6 * p.r } })
        end
    end
    local n = old and 8 or 0
    local function wing(w, side)
        local at = (old and "_part/" or "_wing/") .. n
        P(at .. "/_part_x", side * w.x / FT) P(at .. "/_part_y", w.y / FT + cy) P(at .. "/_part_z", w.z / FT + cz)
        local name = "_wing/" .. n
        P(name .. "/_semilen_SEG", w.len / FT) P(name .. "/_Croot", w.c0 / FT) P(name .. "/_Ctip", w.c1 / FT)
        P(name .. "/_sweep_design", w.sweep) P(name .. "/_dihed_design", w.dih) P(name .. "/_is_right_mult", side)
        P(name .. "/_geo_xyz/0,0,0", 1) -- (not read)
        n = n + 1
    end
    for _, list in ipairs({ a.wing, a.others }) do for _, w in ipairs(list) do wing(w, -1) wing(w, 1) end end
    wing(a.fin, 1)
    f:write("PROPERTIES_END\n")
    f:close()
end

local tick_fn = upvalue(ForzaViews_tick, "fn")
local Mt, next_fn = upvalue(tick_fn, "M"), upvalue(tick_fn, "next_shot")
local begin_shot = upvalue(next_fn, "begin_shot")
local SH = upvalue(upvalue(upvalue(next_fn, "pick_shot"), "pick_outside"), "SHOTS")
local current_size = upvalue(upvalue(tick_fn, "start"), "current_size")
local shots = {}
for _, m in ipairs(SH.flight) do shots[#shots + 1] = m.def end
for _, d in ipairs(SH.parts) do shots[#shots + 1] = d end
for _, d in ipairs(SH.whole) do shots[#shots + 1] = d end
shots[#shots + 1] = SH.hero
set_mode("outside")

local function load_aircraft(a, path)
    set_f("sim/aircraft/weight/acf_m_max", a.mass)
    set_f("sim/aircraft/view/acf_size_x", a.span / 2) set_f("sim/aircraft/view/acf_size_z", 1.04 * a.len / 2)
    for i, n in ipairs({ "X", "Y", "Z" }) do
        set_f("sim/aircraft/view/acf_pe" .. n, a.eye[i])
        set_f("sim/graphics/view/pilots_head_" .. n:lower(), a.eye[i])
    end
    for i = 0, 9 do lib.mock_set_tire(i, 0, 0, 0) end
    for i, t in ipairs(a.tires) do lib.mock_set_tire(i - 1, t[1], t[2], t[3]) end
    for i = 0, 15 do lib.mock_set_engine_at(i, 0, 0, 0) end
    for i, e in ipairs(a.eng) do lib.mock_set_engine_at(i - 1, e[1], e[2], e[3]) end
    set_i("sim/aircraft/engine/acf_num_engines", #a.eng)
    AIRCRAFT_PATH, AIRCRAFT_FILENAME = path, "Test.acf"
    return current_size()
end

-- Every shot, a number of times, on the ground (its struts squashed this far)
-- and in the air. The ground is flat, so nothing should hide the aircraft.
local function fly(a, times, squash)
    local r = { frames = 0, inside = 0, clipped = 0, where = {}, fill = {}, fell = {}, hidden = {} }
    local sits = a.cg - (squash or 0)
    for _, air in ipairs({ false, true }) do
        ac.x, ac.y, ac.z, ac.agl, ac.onground = 0, air and 900 or sits, 0, air and 900 or sits, not air
        ac.vx, ac.vy, ac.vz, ac.psi, ac.the, ac.phi = 0, 0, 0, 90, 0, air and 12 or 0
        command("toggle")
        seconds(0.5, 0.1)
        for _, def in ipairs(shots) do
            for _ = 1, times do
                CVt.trans, CVt.reel, CVt.glide = nil, nil, nil
                ac.vx = air and 90 or (def.min_gs or def.id == "chase") and 40 or 0
                begin_shot(def, 5.5)
                local shot = CVt.shot
                for _ = 1, 11 do
                    frame(0.5)
                    if CVt.shot ~= shot then break end
                    local v = { cam.x - ac.x, cam.y - ac.y, cam.z - ac.z }
                    local p = {}
                    for i, e in ipairs({ { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }) do
                        local ex, ey, ez = Mt.body_to_world(e[1], e[2], e[3], ac.psi, ac.the, ac.phi)
                        p[i] = v[1] * ex + v[2] * ey + v[3] * ez
                    end
                    r.frames = r.frames + 1
                    local name = def.id .. (def.spot and "/" .. def.spot or "")
                    if in_fuselage(a, p[1], p[2], p[3], 0.2) then r.inside, r.where[name] = r.inside + 1, true end
                    if in_parts(a, p[1], p[2], p[3], 0.1) then r.clipped, r.where[name .. " (a wing or an engine)"] = r.clipped + 1, true end
                    -- how much of the picture's width the aircraft fills
                    if def.id == "hero" or (def.id == "orbiting" and shot.zoom == 1) then
                        local lo, hi = 1e9, -1e9
                        local h, pt = rad(cam.heading), rad(cam.pitch)
                        for _, q in ipairs({ { 0, a.mid, a.nose }, { 0, a.mid, a.tail }, { a.span / 2, 0, a.wing[1].z1 }, { -a.span / 2, 0, a.wing[1].z1 } }) do
                            local x, y, z = Mt.body_to_world(q[1], q[2], q[3], ac.psi, ac.the, ac.phi)
                            x, y, z = x - v[1], y - v[2], z - v[3]
                            local ahead = x * cos(pt) * sin(h) + y * sin(pt) - z * cos(pt) * cos(h)
                            local across = (x * cos(h) + z * sin(h)) / math.max(ahead, 0.1) * cam.zoom / math.tan(rad(30)) / 2
                            lo, hi = math.min(lo, across), math.max(hi, across)
                        end
                        r.fill[#r.fill + 1] = hi - lo
                    end
                end
                if shot.hidden then r.hidden[#r.hidden + 1] = def.id .. (def.spot and "/" .. def.spot or "") end
                if def.close and CVt.shot == shot and not shot.from then r.fell[#r.fell + 1] = def.spot end
            end
        end
        command("toggle")
        seconds(1, 0.1)
    end
    table.sort(r.fill)
    local names = {}
    for n in pairs(r.where) do names[#names + 1] = n end
    r.where = table.concat(names, ", ")
    return r
end

local TIMES = 12
for name, a in pairs(AIRCRAFT) do
    local file12, file11 = SCRIPT_DIRECTORY .. "/" .. name .. "12.acf", SCRIPT_DIRECTORY .. "/" .. name .. "11.acf"
    write_acf(file12, a, 1200)
    write_acf(file11, a, 1100)
    for _, case in ipairs({ { "X-Plane 12's file", file12, true }, { "X-Plane 11's file", file11, true }, { "no file", nil, false } }) do
        local n = #logs
        local size = load_aircraft(a, case[2])
        local what = name .. ", " .. case[1] .. ": "
        check(math.abs(size / a.size - 1) < (case[3] and 0.03 or 0.06), string.format("%s%.1f m, really %.1f m", what, size, a.size))
        local said = logs[#logs] or ""
        check(#logs == n + 1 and said:find(case[3] and "read the aircraft's shape" or "estimating it", 1, true), what .. "Log.txt says which: " .. said)
        local r = fly(a, TIMES)
        local typical = r.fill[math.floor(#r.fill / 2)]
        print(string.format("  %s%d frames, %d inside, %d clipping; fills %.0f to %.0f%% of the picture's width, typically %.0f%%; %d part shots didn't fit",
            what, r.frames, r.inside, r.clipped, 100 * r.fill[1], 100 * r.fill[#r.fill], 100 * typical, #r.fell))
        check(r.frames > 5000, what .. "flown")
        check(#r.hidden == 0, what .. "no shot cut short as if the ground hid the aircraft: " .. table.concat(r.hidden, ", "))
        -- the wheels' places are given with the struts unloaded: parked, the
        -- real ones are higher, and those can be under the ground
        local low = fly(a, 4, a.cg + 0.65 * a.tires[1][2])
        check(#low.hidden == 0, what .. "nor with its struts squashed: " .. table.concat(low.hidden, ", "))
        check(low.inside == 0, what .. "nor inside it then: " .. low.inside .. " frames, in " .. low.where)
        check(r.inside == 0, what .. "no camera inside the fuselage: " .. r.inside .. " frames, in " .. r.where)
        if case[3] then
            check(r.clipped == 0, what .. "nor in a wing or an engine: " .. r.clipped .. " frames, in " .. r.where)
            check(#r.fell <= 0.02 * TIMES * 2 * #SH.parts, what .. "nearly every part shot finds somewhere to be: " .. table.concat(r.fell, ", "))
        end
        -- (on the wide-angle lens a wingtip near the camera can reach past the edge)
        check(typical > 0.35 and typical < 0.85, what .. "the whole aircraft in the picture, and a good size in it: " .. typical)
        -- a size set by hand far too small brings cameras nearer, but not inside
        if case[2] ~= file11 then
            local sizes = upvalue(current_size, "aircraft_sizes")
            sizes["Test.acf"] = 0.35 * a.size
            r = fly(a, 3)
            check(r.inside == 0, what .. "nor with the size set far too small: " .. r.inside .. " frames, in " .. r.where)
            sizes["Test.acf"] = nil
        end
    end
end

-- Files that can't be trusted are left alone: another aircraft's, one with
-- nothing in it, one in the old binary format, one that isn't there.
do
    local a = AIRCRAFT.airliner
    local function refused(path, why)
        load_aircraft(a, path)
        local said = logs[#logs]
        check(said:find(why, 1, true) and said:find("estimating it", 1, true), "refused (" .. why .. "): " .. said)
        CVt.size = current_size()
        check(math.abs(CVt.size / a.size - 1) < 0.06, "and the size X-Plane gives used: " .. CVt.size)
    end
    refused(SCRIPT_DIRECTORY .. "/light12.acf", "doesn't fit its weight")
    local moved = {}
    for k, v in pairs(a) do moved[k] = v end
    moved.eye = { -0.5, 1.95, -8 }
    write_acf(SCRIPT_DIRECTORY .. "/moved.acf", moved, 1200)
    refused(SCRIPT_DIRECTORY .. "/moved.acf", "its cockpit isn't where X-Plane says")
    local f = assert(io.open(SCRIPT_DIRECTORY .. "/old.acf", "wb"))
    f:write("i", string.char(0x04, 0x03, 0, 0):rep(5000), "\n", string.char(0, 255, 10, 13, 80, 32, 95):rep(3000))
    f:close()
    refused(SCRIPT_DIRECTORY .. "/old.acf", "older format")
    refused(SCRIPT_DIRECTORY .. "/nowhere.acf", "can't be opened")
    -- FlyWithLua may give the folder rather than the file
    load_aircraft(a, nil)
    AIRCRAFT_PATH, AIRCRAFT_FILENAME = SCRIPT_DIRECTORY, "airliner12.acf"
    current_size()
    check(logs[#logs]:find("read the aircraft's shape", 1, true), "found from its folder and name: " .. logs[#logs])
end

for _, l in ipairs(logs) do check(not l:find("error", 1, true), "no errors: " .. l) end
print(string.format("airframes: %d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
]==]
