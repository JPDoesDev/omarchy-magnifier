#!/bin/bash
# The plugin keeps its state files only in $XDG_RUNTIME_DIR. Without one there
# is no fallback to /tmp: the Hyprland side does not load, and the command
# line tool and the uninstall leave shared directories alone.

source "$(dirname "${BASH_SOURCE[0]}")/base.sh"

scratch_env
require_command "${LUA:-lua}"

# hypr/init.lua with a bare `hl` that allows exec_cmd only: any other call
# (a bind, a timer, a config change) would mean a module was loaded.
load_without_runtime() {
  "${LUA:-lua}" - <<'LUA'
local notes = {}
hl = setmetatable({ exec_cmd = function(cmd) notes[#notes + 1] = cmd end }, {
  __index = function(_, key) error("hl." .. tostring(key) .. " was used") end,
})
local result = dofile(os.getenv("ROOT") .. "/hypr/init.lua")
assert(result == nil, "init.lua returned a plugin table")
assert(OmarchyMagnifier == nil, "the OmarchyMagnifier API was created")
assert(#notes == 1 and notes[1]:find("XDG_RUNTIME_DIR", 1, true), "expected one notification that names XDG_RUNTIME_DIR")
assert(not notes[1]:find("'.*'.*'"), "the notification is one quoted shell word")
LUA
}

output=$(env -u XDG_RUNTIME_DIR bash -c "$(declare -f load_without_runtime); load_without_runtime" 2>&1) \
  || fail "init.lua does not load without XDG_RUNTIME_DIR" "$output"
pass "init.lua does not load without XDG_RUNTIME_DIR and says why"

output=$(XDG_RUNTIME_DIR=tmp bash -c "$(declare -f load_without_runtime); load_without_runtime" 2>&1) \
  || fail "init.lua does not load with a relative XDG_RUNTIME_DIR" "$output"
pass "init.lua does not load with a relative XDG_RUNTIME_DIR"

# Set is not enough: a directory others can use (as /tmp is) is refused.
mkdir -m 755 "$MAG_TEST_TMP/open-runtime"
output=$(XDG_RUNTIME_DIR="$MAG_TEST_TMP/open-runtime" bash -c "$(declare -f load_without_runtime); load_without_runtime" 2>&1) \
  || fail "init.lua does not load with a runtime directory that is not mode 700" "$output"
pass "init.lua does not load with a runtime directory that is not mode 700"

output=$(XDG_RUNTIME_DIR=/tmp bash -c "$(declare -f load_without_runtime); load_without_runtime" 2>&1) \
  || fail "init.lua does not load with XDG_RUNTIME_DIR=/tmp" "$output"
pass "init.lua does not load with XDG_RUNTIME_DIR=/tmp"

output=$(XDG_RUNTIME_DIR="$MAG_TEST_TMP/missing" bash -c "$(declare -f load_without_runtime); load_without_runtime" 2>&1) \
  || fail "init.lua does not load with a runtime directory that does not exist" "$output"
pass "init.lua does not load with a runtime directory that does not exist"

if output=$(XDG_RUNTIME_DIR="$MAG_TEST_TMP/open-runtime" bash "$ROOT/bin/omarchy-magnifier" status 2>&1); then
  fail "the CLI refuses a runtime directory that is not mode 700" "$output"
fi
pass "the CLI refuses a runtime directory that is not mode 700"

if grep -nE '"/tmp"|:-/tmp\}' "$ROOT"/hypr/*.lua "$ROOT/bin/omarchy-magnifier" "$ROOT/install.sh" "$ROOT"/*.qml "$ROOT"/*.js; then
  fail "no /tmp fallback is left in the plugin"
fi
pass "no /tmp fallback is left in the plugin"

# The command line tool.
cli="$ROOT/bin/omarchy-magnifier"
if output=$(env -u XDG_RUNTIME_DIR bash "$cli" status 2>&1); then
  fail "the CLI refuses to run without XDG_RUNTIME_DIR" "$output"
fi
[[ $output == *XDG_RUNTIME_DIR* ]] || fail "the CLI names XDG_RUNTIME_DIR in its error" "$output"
pass "the CLI refuses to run without XDG_RUNTIME_DIR"

if output=$(XDG_RUNTIME_DIR="$MAG_TEST_TMP/missing" bash "$cli" status 2>&1); then
  fail "the CLI refuses a runtime directory that does not exist" "$output"
fi
pass "the CLI refuses a runtime directory that does not exist"

env -u XDG_RUNTIME_DIR bash "$cli" --help >/dev/null || fail "the CLI help works without XDG_RUNTIME_DIR"
pass "the CLI help works without XDG_RUNTIME_DIR"

# The uninstall removes every runtime file, and nothing outside the runtime
# directory when there is none.
# install.sh edits $XDG_CONFIG_HOME/hypr/hyprland.lua and the plugin link under
# $XDG_CONFIG_HOME; both must be the scratch copies, never the real config.
[[ $XDG_CONFIG_HOME == "$MAG_TEST_TMP"/* && $HOME == "$MAG_TEST_TMP"/* ]] || fail "the test runs against a scratch config directory"
mkdir -p "$XDG_CONFIG_HOME/hypr"
: >"$XDG_CONFIG_HOME/hypr/hyprland.lua"
for name in state frozen unlocked screen-locked inverted lock-retries; do
  : >"$XDG_RUNTIME_DIR/omarchy-magnifier-$name"
done
: >"$XDG_RUNTIME_DIR/omarchy-magnifier.frag"
env -u HYPRLAND_INSTANCE_SIGNATURE bash "$ROOT/install.sh" --uninstall >/dev/null || fail "install.sh --uninstall runs"
shopt -s nullglob
left=("$XDG_RUNTIME_DIR"/omarchy-magnifier*)
(( ${#left[@]} == 0 )) || fail "the uninstall removes every runtime file" "${left[*]}"
pass "the uninstall removes every runtime file"

env -u HYPRLAND_INSTANCE_SIGNATURE -u XDG_RUNTIME_DIR bash "$ROOT/install.sh" --uninstall >/dev/null \
  || fail "install.sh --uninstall runs without XDG_RUNTIME_DIR"
pass "install.sh --uninstall runs without XDG_RUNTIME_DIR"
