#!/bin/sh
# Tests forza_views.lua outside X-Plane: builds a mock XPLM library, then
# runs the script under a simulated FlyWithLua with the SDK (ffi) and without
# it (fallback), flies its shots round aircraft of known shape (airframes),
# and checks the camera math and the window check. Needs luajit and a C compiler.
set -e
here=$(cd "$(dirname "$0")" && pwd)
script="$here/../FlyWithLua/Scripts/forza_views.lua"
work=$(mktemp -d)
mkdir -p "$work/Resources/plugins" "$work/ffi" "$work/fallback" "$work/airframes" "$work/math" "$work/windows"
cc -shared -fPIC -O1 -o "$work/Resources/plugins/XPLM_64.so" "$here/xplm_mock.c"
cd "$work"
TMPDIR_TEST="$work/ffi" luajit "$here/harness.lua" "$script" ffi
TMPDIR_TEST="$work/fallback" luajit "$here/harness.lua" "$script" fallback
TMPDIR_TEST="$work/airframes" luajit "$here/airframes.lua" "$script" ffi
TMPDIR_TEST="$work/math" luajit "$here/mathtest.lua" "$script"
TMPDIR_TEST="$work/windows" luajit "$here/windows.lua" "$script"
echo "Test files left in $work"
