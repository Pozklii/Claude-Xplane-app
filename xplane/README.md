# Forza Views for X-Plane 12

A [FlyWithLua NG+](https://forums.x-plane.org/index.php?/files/file/82888-flywithlua-ng-next-generation-plus-edition-for-x-plane-12-win-lin-mac/) script that turns X-Plane's camera into a self-directing cinematic camera, in the spirit of Forza Horizon's garage camera and the Need for Speed games' attract modes. It cuts between shots outside the aircraft and inside the cockpit, with letterbox bars and fades. The shots aren't picked from a fixed list: each one is generated as it starts, and they follow the light (lined up with a low sun at sunrise and sunset, close at night), keep terrain from hiding the aircraft, and move into the cockpit while you're in cloud.

It can be switched on and off whenever you like, and it starts by itself after a while with no input (two minutes by default). Pressing a key, moving the mouse or touching the joystick ends it and puts you back in the view you were in. X-Plane's zoom keys (+ and -) and the mouse wheel zoom the cinematic camera without ending it.

## Install

1. Install FlyWithLua NG+ for X-Plane 12 if you don't have it.
2. Copy [`FlyWithLua/Scripts/forza_views.lua`](FlyWithLua/Scripts/forza_views.lua) to `X-Plane 12/Resources/plugins/FlyWithLua/Scripts/`.
3. Start X-Plane, or choose **Plugins → FlyWithLua → Reload all Lua script files**.

**Updating:** replace the old `forza_views.lua` rather than saving the new one beside it (as `forza_views (1).lua`, say). FlyWithLua runs every `.lua` file in Scripts, and the copy it loads last takes over, so the old one could be what's running. With two copies there, it says so on screen and in `Log.txt` (from version 3.9). The window's title shows which version is running.

**Upgrading from Cinematic View:** the script used to be `cinematic_view.lua`. Delete that file from the Scripts folder: with both there, Forza Views stands down and says so on screen and in `Log.txt`, rather than have two fight over the camera. Your settings, keys and aircraft sizes carry over from `cinematic_view.ini` to `forza_views.ini` the first time it runs. Joystick buttons need assigning again, to the new `FlyWithLua/forza_views/…` commands.

## Use

Everything is in one window: **Plugins → FlyWithLua → FlyWithLua Macros → Forza Views**.

- **At the top:** what it's doing (with a bar counting down to auto-start), a big **Start cinematic** / **Stop** button, **Next shot**, **Hold shot**, and **Mixed / Outside / Inside** to choose the shots. Choosing one shows it straight away: it starts a cinematic of those shots if none is running, or switches the running one to them. (Reaching for the window ends a cinematic that started while you were away, so choosing then starts a new one.) The choice is also what auto-start uses.
- **Tabs below:** **Camera** (camera speed, panning speed, aircraft size, letterbox bars, fades), **Shots** (the mix of inside, showcase and flight shots, with a bar showing how the time is shared out; shot lengths; wide-angle close-ups, glides, cockpit shots in cloud), **Window seat** (shots out of the cabin windows: on or off, how often, how far from the glass, and a preview), **Auto-start** (whether and when it starts by itself, and whether only when it's safe) and **Keys** (a key for each action). Point at a **(?)** for what a setting does.
- **At the bottom:** **Reset to defaults** (click it twice) puts the settings back to how they came, but keeps your keys, aircraft sizes and `joystick_deadband`. **Mini** shrinks the window to just the status, Start/Stop, Next shot and Hold shot; **Full** brings the rest back.

- **Start/stop by hand:** with the button, or a key you set in the window. A cinematic you start yourself keeps running while you use the controls (the autopilot is a good idea) until you stop it or pick another view.
- **When you're away:** after the away time (2 minutes by default) with no keyboard, mouse, joystick or head-tracking input, it starts by itself, but never while the sim is paused, and (unless you turn this off in the **Auto-start** tab) only when it's safe: with the autopilot on, or parked. Hand-flying, it waits, and the window says so (*waiting for the autopilot, or parking*). It knows X-Plane's own autopilot and those of the ToLiss Airbuses and the Zibo 737; an aircraft with an autopilot of its own that X-Plane doesn't know about may not say when it's on, so with that aircraft it waits until you're parked. Any input ends it, except zooming (the zoom keys or the mouse wheel) and the keys you've set for the cinematic.
- **Zoom:** hold **=** / **+** to zoom in and **-** to zoom out (main keyboard or keypad). In outside shots this zooms the cinematic camera smoothly: it speeds up gently when you press, eases to a stop when you let go, and a tap makes a small step. It goes in to 4× on any camera, and further on a camera far enough off that the aircraft is still small (a trackside camera hundreds of metres away, say): on until the aircraft is about three times the picture's width, up to 30× in all. The zoom carries on into the next outside shots until the cinematic ends. In the cockpit the keys go to X-Plane's own zoom.
- **Mouse wheel zoom:** the mouse wheel zooms as well as + and -, in every shot: scroll up to zoom in, down to zoom out, a step for each notch. It doesn't end the cinematic (nor does the small mouse movement of a hand on the wheel), and in cockpit shots it zooms rather than turning a knob under the pointer. Once the cinematic is over the wheel is X-Plane's again.
- **Focus:** if you use X-Plane's depth of field (screenshot controls), the script tries to keep outside shots focused on the aircraft, but only where X-Plane has a focus setting that plugins can change. Its published list from early 2025 has none, so this may do nothing in your version: `Log.txt` says (see *How it works*).
- **Hold shot:** when a shot looks great, press **Hold shot** (or its key) and it carries on until you press it again: nothing cuts it short, not even cloud. **Next shot** lets go of it too. Cameras that move round the aircraft come to rest and follow it; a camera standing by the runway keeps watching as it flies away.
- **Screenshots:** X-Plane's screenshot key doesn't end a cinematic (nor does a joystick button set to it), and the window and any message on screen step out of the picture, as X-Plane's own windows do: they go for a couple of frames, X-Plane takes the screenshot, and the window comes back a moment later. So you can hold a shot with the window's **Hold shot** button, then take the screenshot with the window still open. (A window popped out of X-Plane isn't in its screenshots anyway, so it stays.) This only works with X-Plane's own screenshot; tools outside X-Plane (Print Screen, Steam, graphics card overlays) capture whatever's on screen.

### Keys

In the window's **Keys** tab, press **Set** next to an action, then the key you want (with Ctrl, Alt or Shift if you like; Esc cancels). **Clear** removes it. A key set here takes priority over whatever X-Plane does with it, and setting a key on one action takes it off any other.

| Action | Does |
| --- | --- |
| Start / stop | Start or stop the cinematic |
| Next shot | Cut to the next shot now |
| Hold shot | Keep the shot going until pressed again |
| Auto-start on/off | Turn starting when you're away on or off |
| This window | Show or hide the window |

For joystick buttons, each action is also an X-Plane command, under **Settings → Joystick** (search for "forza"): `FlyWithLua/forza_views/toggle`, `next_shot`, `hold`, `toggle_afk` and `settings`. Pressing one of these buttons doesn't count as the input that ends a cinematic.

## Shots

There's no fixed list of shots. Each one is generated as it starts, from random choices within limits, so the same shot rarely comes round twice. Outside shots come in two families, and the **Showcase** slider in the **Shots** tab sets how much of the time outside goes to each (half and half by default). Both are picked as a shot ends; none cuts in because something happened.

**Showcase** sequences show the aircraft off, whatever it's doing. They're modelled on Forza Horizon's garage camera (see *What it's modelled on*): shots of about 5.5 seconds, cut straight from one to the next, nearly all of one part of the aircraft, with the camera and what it's looking at both gliding along the airframe, already moving at each cut. A sequence is 12 shots parked (a bit over a minute), 8 in cruise, 6 taxiing or flying low, and 4 on the runway; if the aircraft moves on to something else, it ends with the shot that's running. The parts are dealt like cards, so all of them come round before any comes back, and never the same part twice running:

- **Nose** — in profile, sliding along it; from ahead, crossing in front; and up at the windscreen.
- **Wings** — along the leading edge, along the flaps, over the wing from behind, and past the wingtip.
- **Engines** — the intake or propeller from ahead, and along the cowling.
- **Wheels** — a main gear leg and the nose gear, from low down (not in the air with the gear up).
- **Tail** — up or down the fin, over the tailplane, and across the tail from behind.
- **Fuselage** — along its side, down its back from above the nose, and (in the air) under its belly.
- **The whole aircraft** — a **hero** shot to end on, close and low from a front three-quarter (lined up with a low sun instead, at sunrise and sunset), and in the longer sequences one of these halfway: a low rear three-quarter, a **crane** shot rising and pulling back, or a **sweep** along its side.

Each part shot is made up as it starts: which side, from where, which way it glides, and the lens, from a wide-angle to a longish one, with the camera nearer or further to keep the part the same size. Then it's checked along its whole path, and made up again if the camera would touch the aircraft or the ground, or something would be in the way.

About two hero and part shots in five are on a **wide-angle** lens: 0.65× to 0.8× X-Plane's own zoom, the camera nearer to keep the framing, so what's nearest looms large. They're never wider than about 95° across, so with a wide field of view already set in X-Plane they widen less, or not at all past about 100°. **Wide-angle close-ups** in the **Shots** tab turns them off.

**Flight** shots suit what the aircraft is doing:

- **Walkaround** (parked) — walking slowly round it at head height.
- **Follow car** (taxiing) — behind it, a little to one side, low.
- **Chase car** (takeoff or landing roll) — alongside at runway level, creeping up on it.
- **Departure** (climbing out) — from behind, almost on its path, on the ground while it's still low, watching it climb away.
- **Approach** (on the way down) — a long lens almost head-on from ahead on its path, the shot ending well before it gets there.
- **Formation** (cruise) — a photo ship off to one side, about level, holding station but for a gentle drift up and down and in and out.
- **Spotter** (taxiing, on the runway, low) — a plane spotter at the airport, standing at head height with a long lens and following the aircraft by hand, a fraction late. They stand at the fence beside where it'll pass during the shot (100 to 300 m out; 40 to 120 m from a taxiway), or, on the way down, almost under the approach as it comes in over them, or, on the takeoff roll, past the end of the run, watching it come and lift off (the shot ends a few seconds before it gets there). The lens stays put, set so the aircraft fills much of the picture where it comes closest, so it grows as it comes; far off it zooms in enough that the aircraft is never a speck, and it zooms out when following would mean turning faster than the **Panning speed** setting allows. The script can't see where runways are (X-Plane doesn't tell plugins), so spots are worked out from the aircraft's path.
- **Orbiting** — a camera moving around the aircraft, in a frame that turns with its heading. The script picks where it starts (from any direction round the aircraft, from low or high, near or far), how it moves over the shot (round the aircraft, up or down, in or out, or a mix), the lens (wide, or a long lens from further away), how much it lags the aircraft's turns and leans with its bank, and where the aircraft sits in the picture. Chase, tracking, orbit, crane, pass-by, drone and long-lens shots all come out of this.
- **Trackside** — a camera standing still by the flight path, on the ground when you're low or in the air when you're high, that the aircraft passes, comes towards or leaves behind, zooming to keep it a similar size. Only while moving.
- **Mounted** — a camera fixed just off the airframe (above and behind the tail, off a wingtip, ahead of the nose looking back, or below to one side), rolling and pitching with it.
- **From below** — a camera behind and below the aircraft that turns with it, kept level, so when it banks the bank shows against the horizon. In the air only.

The walkaround, follow car, chase car, departure, approach and formation shots come up most in their phase (a quarter to a half of flight shots), and spotters about one in four on the ground and low, with orbiting, trackside, mounted and from-below shots weighted by phase.

### Where the parts are

Forza's camera is placed by markers on each car's parts. The nearest thing X-Plane has is the aircraft's own file, the `.acf`: it lists the fuselage's cross-sections, each piece of the wings, fin and tailplane, and the nacelles. The script reads it once when the aircraft loads (it never changes it), in X-Plane 12's layout or 11's, which takes a few hundredths of a second. `Log.txt` says so: `Forza Views: read the aircraft's shape from its file: 38.5 m long, 35.8 m across…`. The gear and engines' positions come from X-Plane (`sim/flightmodel/parts/tire_*_no_deflection`, `sim/flightmodel2/engines/location_*_mtr`).

If the file can't be read (older ones are in another format), or doesn't agree with what X-Plane says about the aircraft's weight and cockpit, the shape is estimated from the aircraft's size, part shots keep further off, and `Log.txt` says why (`couldn't use the aircraft's file for its shape`). The file describes the aircraft X-Plane flies; an add-on's 3D model can differ from it a little, so a part shot may be slightly off its part, or closer to it than planned.

**Cameras stay outside the aircraft.** Part shots check their whole path, other cameras stay beyond the ends of the aircraft, and as a last resort any camera about to be drawn from inside the fuselage is moved out to the side of it.

Inside the cockpit, the pilot's head is placed somewhere (the pilot's seat, over the shoulder, leaning towards the panel, or the other seat in a side-by-side cockpit), looks somewhere (forward, out of the side window, at the panel, across the cockpit) and pans slowly. It holds still otherwise: no bobbing.

All of these are from the pilots' seats; window seats, below, are separate. The pilot's seat is X-Plane's eye point for the aircraft (`sim/aircraft/view/acf_pe*`), or where your head is if that's elsewhere in the cockpit when the cinematic starts (the other seat, say). If your head is anywhere else then, back in the cabin from a cabin view or a walk round, it's ignored. (Before 3.9, a head more than a metre from the eye point was taken as the seat, so with the head in the cabin every cockpit shot was in the cabin.)

### How shots are generated

- **By what you're doing.** Parked, it's mostly orbiting shots from low to fairly high. Taxiing and on the takeoff or landing roll, cameras stay low and trackside cameras stand on the ground. Flying low, trackside shots from the ground are as likely as orbiting ones. In cruise there are more long lenses, shots from below and high above, and trackside cameras in the air.
- **Variety.** Each orbiting shot starts from a different direction from the last, and the same kind of shot never comes three times running (a showcase sequence counts its shots).
- **Moving at the cut.** Outside cameras travel at a steady speed through a shot rather than easing in from rest and stopping at the end; a held shot coasts to a stop.
- **Faster cutting when it's busy.** On the takeoff or landing roll and flying low, flight shots come from the short half of your shot-length range; parked and in cruise, from the long half.
- **A reveal to open with.** A cinematic starts with an orbiting shot from ahead, swinging round (unless it's cockpit-only).
- **Glides.** Now and then, instead of cutting from one outside shot to the next (never within a showcase sequence), the camera flies there: round the aircraft and in or out, easing in and out, its look and lens blending into the new shot's. When it's gliding, the next orbiting shot starts a modest way round from where the camera is. Glides only go between shots that keep their distance from the aircraft (orbiting, hero, crane, formation, mounted, from below), and only when the way there isn't too far for the **Camera speed** setting (about 20° a second round the aircraft at the default, taking 1.5 to 6 seconds) and doesn't pass through the ground; otherwise it's a cut. They're quicker than a shot's own movement, being a way between shots. **Glide between some shots** in the **Shots** tab turns them off.
- **Tilted horizons** now and then.
- **Cameras never go below the ground.**
- **Following the light.** When the sun is low (from 6° below the horizon to 14° above), about two outside shots in three line up with it. Some look into the sun from across the aircraft, framed so the sun sits just beside it, inside the letterbox, and the aircraft stands out against it. Others have the sun behind the camera, lighting the aircraft. Those shots move mostly in or out, so the light stays put. Trackside cameras pick the side of the flight path that does the same.
- **At night** (the sun more than 6° down), when there's little to see but what the aircraft's own lights show, orbiting shots come in close without long lenses, mounted shots come up more and distant trackside shots less.
- **Terrain doesn't hide the aircraft.** A trackside camera checks its view over the terrain before it stands somewhere, trying the other side of the flight path, then the air, and an orbiting shot instead if nowhere works. Any outside shot that loses sight of the aircraft behind terrain for more than about half a second is cut short for a camera close to it. This only knows about terrain, not buildings: X-Plane's terrain probe doesn't see objects.
- **In cloud.** Inside a thick cloud layer (7/8 cover or overcast), outside shots show only grey, so after 2 seconds in it the shots move into the cockpit, even showing outside shots only, until you've been out of it for 3 seconds. The window's status line says so (*in cloud: cockpit shots*), and `Log.txt` notes each time it goes in, with the layer (`Forza Views: in cloud (layer 2, 2500 to 3600 m, cover 0.90; the aircraft at 3000 m)…`), and out. Scattered or broken cloud, which X-Plane 12 draws with plenty of gaps, doesn't count, nor does flying above the tops. If outside shots stop when they shouldn't, that log line shows what it took for cloud; **Cockpit shots in cloud** in the **Shots** tab turns this off.

### Camera speed and panning speed

Two sliders limit how fast the picture moves, each from 0.1 to 2 (default 0.5):

- **Camera speed** is how fast cameras travel: an orbiting camera going round the aircraft, up or down, in or out (about 2.5° a second at the default, 0.5° at the slowest). A zoomed-in camera moves less, since zoom magnifies motion. Part shots glide at about the same rate round the part they're looking at (about 3° a second at the default).
- **Panning speed** is how fast cameras turn:
  - Trackside cameras stand far enough from the flight path that they never have to turn faster than the limit to follow the aircraft (about 20° a second at the default, 4° at the slowest), and zoom out as it passes so the picture doesn't sweep faster than that.
  - Mounted cameras' slow drift across the aircraft, and the pilot's head panning in cockpit shots (about 3.75° a second at the default), keep to it too.

Both take effect from the next shot.

### Aircraft size

Shots are framed by the aircraft's size: its length or its wingspan, whichever is longer. That comes from its file (above), or from the sizes X-Plane gives for its shadow, or failing those a guess from its maximum weight. To have cameras further off or closer, change **Size** in the window; it's kept for that aircraft (by its file), and **Auto** goes back to the worked-out size. However small it's set, cameras still stay outside the aircraft.

(Before 4.0, X-Plane's figures were taken as the whole wingspan, but they're half of it: measured from the middle out. With most aircraft everything was framed for one about half the size, so cameras were too close, and now and then inside the nose. If you'd raised the size of an aircraft to make up for that, press **Auto**.)

### Window seats

Views out of the cabin windows, mostly at the wing, among the inside shots (35% of them unless you change it), in aircraft whose windows the script can find. X-Plane doesn't say where windows are, but in many aircraft's model files each is a separate piece of glass, so the script looks for a row of at least five a side when an aircraft loads, a couple of milliseconds of each frame, only reading the files. The **Window seat** tab says what it found. Where it finds none, there are no window seat shots.

- The camera sits just behind one window and turns slowly round the middle of it, so it always looks out through the glass, never round into the cabin.
- **From the glass** is how far back it sits (28 cm to start with, kept for each aircraft). If there's cabin wall in the way, come closer. **Preview** holds a window seat while you set it; press it again for another window.
- *Can't tell* means model files that are protected or missing. An aircraft can have windows and no cabin modelled behind them: then the view is out at the wing with nothing round it.
- **Check them all** goes through everything in X-Plane's `Aircraft` folder and lists the results in `forza_views_windows.txt` next to the script.

## What it's modelled on

The reference for the showcase sequences is the camera Forza Horizon plays round a car in its garage. Two modding projects have taken Forza Horizon 2's and 3's camera files apart ([FH2_IdleCamera](https://github.com/suderek22/FH2_IdleCamera) and [FH3_IdleCamera](https://github.com/suderek22/FH3_IdleCamera)), and the notes with the first describe Forza Horizon 2's as a 71-second loop of 13 cameras with 12 cuts, each camera with a moving target, most of them placed on parts of the car. What this script takes from that is the form: the pace, the straight cuts, the parts, and camera and target both moving. The angles, lenses and speeds are its own, chosen to suit aircraft; nothing is copied from the games. No such description of the Need for Speed games' attract modes turned up, so nothing here is based on details of those.

## Settings

Changed in the window, or in `forza_views.ini` next to the script (written when you change something):

| Setting | Default | |
| --- | --- | --- |
| `afk_enabled` | `true` | Start by itself when you're away |
| `afk_timeout` | `120` | Seconds without input before it starts |
| `afk_safe_only` | `true` | Start by itself only with the autopilot on, or parked |
| `mode` | `mixed` | `mixed`, `outside` or `cockpit` |
| `cockpit_share` | `30` | Percent of the time in the cockpit in mixed mode |
| `showcase_share` | `50` | Percent of the time outside spent showing off the aircraft; the rest suits what it's doing (it was `35`, of shots, before 4.0: a file still on that moves to `50`) |
| `shot_min`, `shot_max` | `7`, `14` | Shot length range, seconds (showcase shots are quicker: about 5.5 s, or `shot_max` if that's shorter) |
| `camera_pace` | `0.5` | Camera speed: how fast cameras travel, from `0.1` to `2` (replaces the old `camera_speed`, so earlier settings start at the new slower default) |
| `pan_pace` | `0.5` | Panning speed: how fast cameras turn, from `0.1` to `2` |
| `letterbox` | `true` | Cinema bars top and bottom |
| `fades` | `true` | Dip to black when switching between inside and outside, and now and then between other shots |
| `glide` | `true` | Now and then fly from one outside shot to the next instead of cutting |
| `wide_angle` | `true` | Some hero shots and close-ups on a wide-angle lens |
| `cloud_cockpit` | `true` | In thick cloud, cockpit shots until out of it |
| `manual_exit_on_input` | `false` | Any input also ends a cinematic you started yourself |
| `joystick_deadband` | `0.03` | How far an axis must move to count as input (raise it for noisy hardware) |
| `bind_toggle`, `bind_next_shot`, `bind_hold`, `bind_toggle_afk`, `bind_settings` | empty | The keys set in the window, as `<virtual key code> <modifiers> <name>` (modifiers: 1 Shift, 2 Ctrl, 4 Alt); easiest set from the window |
| `mini` | `false` | The window in its small form |
| `defaults` | `4` | Not a setting: which version's defaults the file was saved with |
| `chase_view` | `0` | Not a setting: X-Plane's number for its chase view, learned the first time it's needed (see below) |
| `size:<aircraft file>` | none | An aircraft size set in the window, in metres, one line per aircraft |

## How it works

- **Outside shots** take control of X-Plane's camera through the plugin SDK's `XPLMControlCamera`, called from Lua through LuaJIT's FFI, which FlyWithLua NG+ includes. The camera is worked out in X-Plane's camera callback from where the aircraft is that frame, so it keeps up with the aircraft at speed, and terrain probes keep it above the ground. The view underneath is X-Plane's chase view, so you hear the outside sounds.
- **Inside shots** switch to the 3D cockpit and move the pilot's head (`sim/graphics/view/pilots_head_*`), so cockpit lighting, sounds and reflections stay right.
- **Zoom:** X-Plane's own zoom can't act on a camera a plugin controls, so in outside shots the script catches + and - and zooms its camera itself. FlyWithLua reports X-Plane's key repeats (while a key is held) as releases, so the script treats a key as held until it's let go quickly after the press (a tap) or its events stop coming, which also copes with slow key-repeat settings. The zoom ramps up over a quarter of a second and the camera eases after it. How far in it goes is worked out each frame from the camera's distance and its own zoom: 4× at least, and past that until the aircraft would be three times the picture's width, with the camera's zoom in all at most 30×. A zoom carried over from a far camera to a close one comes back to the close one's limit. In the cockpit the keys go straight through to X-Plane's own zoom. The mouse wheel does the same: in outside shots the script zooms its camera (a 12% step a notch, eased in like the keys), and in the cockpit (and X-Plane's own views, if the SDK library can't be loaded) it runs X-Plane's zoom commands, `sim/general/zoom_in` and `sim/general/zoom_out` (the ones + and - run), holding one down for 0.12 s a notch, like a tap of the key. If X-Plane doesn't have those commands, the script says so in `Log.txt` and leaves the wheel to X-Plane there.
- **Focus:** X-Plane's depth of field can't tell where a plugin's camera is, so its auto-focus misses the aircraft in outside shots. During one, the script pauses that auto-focus and sets the focus distance itself each frame, to the distance from its camera to the aircraft, then puts both settings back as the shot ends (cockpit shots and X-Plane's own views keep X-Plane's focus). It looks for the settings by name when it loads, in X-Plane's list of datarefs (X-Plane 12's SDK can list them all), and writes what it found to X-Plane's `Log.txt`: a line starting `Forza Views: focus-related datarefs:`, then `Forza Views: focusing outside shots with …` or `Forza Views: found no focus distance setting to drive`. X-Plane 12's list as of early 2025 has no focus or depth of field setting at all, so expect the last of those unless a later version adds one; then the script leaves focus alone, and X-Plane's auto-focus will miss the aircraft in outside shots.
- **The autopilot**, for starting only when it's safe: X-Plane's `sim/cockpit2/autopilot/servos_on`, or `sim/cockpit/autopilot/autopilot_mode` at 2 (on, not just the flight director), and if they're loaded `AirbusFBW/AP1Engage` and `AP2Engage` (ToLiss) and `laminar/B738/autopilot/cmd_a_status` and `cmd_b_status` (Zibo 737). `Log.txt` says if it finds none (`found no autopilot to watch`).
- **Light and weather** come from X-Plane's datarefs: the sun's position from `sim/graphics/scenery/sun_pitch_degrees` and `sun_heading_degrees`, and cloud layers (bases, tops and cover) from X-Plane 12's weather at the aircraft, `sim/weather/aircraft/cloud_*`, or the region's or the older `sim/weather/cloud_*` ones if those aren't there, checked against the aircraft's height above sea level. `Log.txt` says which cloud datarefs it uses (`Forza Views: checks for cloud with …`), or that it found none (`found no cloud layers to check`), and if there's no sun position (`found no sun position`) shots simply don't follow the light.
- **Terrain checks** sample X-Plane's terrain probe along the line from the camera to the top of the aircraft, five times a second during outside shots.
- **Switching views quietly:** X-Plane announces a view change on screen when its view commands are used, so the script switches views by setting X-Plane's view number (`sim/graphics/view/view_type`) directly. The 3D cockpit's number is fixed; the chase view's (used under the outside shots) is learned the first time with X-Plane's chase command, so you may see its name that once, and kept in `forza_views.ini` as `chase_view`. If a direct switch doesn't take, the script falls back to the command.
- **Keys** set in the window are caught with FlyWithLua's keyboard sniffer, which runs before X-Plane's own key bindings.
- **Screenshots:** the script puts a handler on X-Plane's `sim/operation/screenshot` command (through the FFI, like the camera), run before X-Plane's own. If the window or a message is in the picture, the handler holds the screenshot back, hides them, and two frames later sends the command on; the window comes back 0.3 s after. If the script's frame loop isn't running to send it on (FlyWithLua stopped by an error, say), it lets the screenshot straight through instead. Whatever sent the command (key or joystick button) isn't counted as input. Since X-Plane would call that handler however FlyWithLua is getting on, the script lets go of it on exit (first of all the scripts' exit code, so another script's error there can't stop it), and a watchdog checks four times a second that the script's frames are still running: if a script's error stops FlyWithLua, the handler goes within about a second, before the scripts can be reloaded.
- If the SDK library can't be loaded, outside shots fall back to X-Plane's own chase, circle and flyby (still spot/linear spot) views.
- **Ending a cinematic** puts back the view and head position you had. If you pick a view yourself during one, it stops and leaves you in that view.
- **Being a good neighbour:** if another plugin (X-Camera, say) takes the camera, it stops rather than fighting for it, and won't start by itself again until you're back. If FlyWithLua stops running scripts, the camera is handed back to X-Plane within a few seconds. Not available in VR.

## Testing without X-Plane

[`test/run.sh`](test/run.sh) builds a mock of X-Plane's SDK library (`test/xplm_mock.c`), runs the script in a simulated FlyWithLua with and without the SDK, flying a simulated aircraft through cruise, a landing, a takeoff, low flying and parked-and-paused, flies every outside shot round aircraft of known shape (`test/airframes.lua`), and checks the camera math against X-Plane's conventions. It needs `luajit` and a C compiler:

```bash
xplane/test/run.sh
```

It checks each family's shots come up where they should (walkarounds parked, a follow car taxiing, a chase car on the runway, departures climbing, approaches descending, formation in cruise, spotters on the ground and low, showcase shots whatever the phase, in the Showcase share), spotters at head height on a fixed lens by a taxiway, under the approach as the aircraft comes over, and past the runway end on a long lens with the aircraft growing as it comes and the shot ending before it arrives, all turning within the panning speed, with their cameras where they should be (head height, behind, alongside, ahead on a long lens, a low front three-quarter, rising, sliding past), that every part shot is at its part, with the camera and its target both gliding at a steady speed from cut to cut and coming to rest if held, that a showcase sequence has the right number of shots, deals every part as often, never the same one twice running, plays through on straight cuts and ends on a hero shot, that the showcase and cockpit settings come out as shares of the time, that some hero shots and close-ups are on a wide-angle lens (nearer, never wider than 95°, none when turned off), that moving the gear and flaps, banking or starting an engine doesn't cut to any shot, that window seat shots look out through the middle of a real window, from both sides, as often as asked, and never in an aircraft without them, and that cockpit shots are all from the pilots' seats, wherever the head was when the cinematic started (in the cabin, the crew rest or outside, from the eye point; in the other seat, from there); that X-Plane's screenshot key or button doesn't end a cinematic, and the window and messages are out of the screenshot and come back after (with a popped-out window left alone, and a window FlyWithLua closes opened again), and that the screenshot handler is let go of when FlyWithLua stops or the scripts exit; it checks glides fly from one shot to the next without a jump (half way round the aircraft too), at their pace, and not with gliding off, and that auto-start waits for the autopilot or parking unless that's turned off; and it flies low until trackside cameras on the ground come up. It flies beside a ridge to check terrain never hides the aircraft for long, at golden hour to check the sun is in the picture when shots look into it (and behind the camera when they don't), at night for closer shots, and into, through and above cloud. Round an airliner, a light aircraft and a wide-body, each with an `.acf` in X-Plane 12's layout, one in 11's and none, it checks the size comes out right, no camera is ever inside the fuselage (even with the size set far too small), nor in a wing or an engine when there's a file, that the whole aircraft is a good size in the picture, that no shot is cut short as if the ground hid the aircraft (parked with its struts compressed, too), and that files that don't fit are refused. It checks that generated shots come from all round the aircraft with a mix of lenses and heights, that cameras stay outside the aircraft's clearance sphere, that orbiting and trackside cameras move within the camera speed limit, and that cockpit shots hold the head steady. It can't show what the shots look like in X-Plane, only that they keep the aircraft in frame, never go below the ground, that the window's reset, mix bar and small form work, and that starting, stopping, input, view changes, zoom (keys and mouse wheel), focus, holding a shot, keys and settings behave, that settings carry over from `cinematic_view.ini`, that it stands down if the old `cinematic_view.lua` is loaded too, and that with two copies of the script loaded, whichever can says so (and with one, nothing).
