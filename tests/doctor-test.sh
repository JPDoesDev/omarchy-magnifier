#!/bin/bash
# `omarchy-magnifier doctor`: the support bundle is private (owner-only) and
# holds no more than a bug report needs. Notification text, the binds of the
# rest of the config and monitor serial numbers stay out of it.

source "$(dirname "${BASH_SOURCE[0]}")/base.sh"

scratch_env
require_command jq

# Stand-ins for the session commands the collector calls.
fake="$MAG_TEST_TMP/fakebin"
mkdir -p "$fake"
cat >"$fake/hyprctl" <<'FAKE'
#!/bin/bash
case "$*" in
  "version") echo "Hyprland 0.56.2 built from test" ;;
  "configerrors") echo "" ;;
  "-j monitors") echo '[{"id":0,"name":"DP-1","description":"Dell Inc. DELL U2720Q SECRET-SERIAL-1","serial":"SECRET-SERIAL-1","width":1920},{"id":1,"name":"eDP-1","description":"BOE 0x0BCA","serial":"","width":1920}]' ;;
  "binds")
    printf 'bind\n\tmodmask: 12\n\tkey: Z\n\tdescription: Magnifier zoom to preset\n\tdispatcher: __lua\n\n'
    printf 'bind\n\tmodmask: 64\n\tkey: P\n\tdescription: Private launcher\n\tdispatcher: exec\n\targ: secret-command --token abc\n\n'
    ;;
  "-j getoption cursor:zoom_factor") echo '{"float": 3.0}' ;;
esac
FAKE
cat >"$fake/journalctl" <<'FAKE'
#!/bin/bash
echo "2026-12-02T10:00:00 host omarchy-shell[1]: notification: private chat text"
echo "2026-12-02T10:00:01 host omarchy-shell[1]: ZoomOsd.qml:12: TypeError"
echo "2026-12-02T10:00:02 host omarchy-shell[1]: plugin jpdoesdev.magnifier loaded"
FAKE
printf '#!/bin/bash\necho "omarchy 4.0.0"\n' >"$fake/omarchy"
chmod +x "$fake"/*
PATH="$fake:$PATH"

history_dir="$XDG_STATE_HOME/omarchy/notifications"
mkdir -p "$history_dir/history" "$XDG_RUNTIME_DIR/hypr/test-instance"
echo '[{"summary":"Bank","body":"PRIVATE-NOTIFICATION-BODY"}]' >"$history_dir/history.json"
echo '{"summary":"Chat","body":"PRIVATE-NOTIFICATION-BODY"}' >"$history_dir/history/1.json"
echo "[lua] runtime error in magnifier.lua" >"$XDG_RUNTIME_DIR/hypr/test-instance/hyprland.log"
echo "zoom 3.0000" >"$XDG_RUNTIME_DIR/omarchy-magnifier-state"

cli="$ROOT/bin/omarchy-magnifier"
umask 022

# Default run: a new directory.
out="$MAG_TEST_TMP/bundle"
output=$(bash "$cli" doctor "$out" 2>&1) || fail "doctor runs" "$output"
pass "doctor runs"

[[ $(stat -c %a "$out") == 700 ]] || fail "the bundle directory is owner-only" "$(stat -c %a "$out")"
pass "the bundle directory is owner-only"

open=$(find "$out" -mindepth 1 -perm /077)
[[ -z $open ]] || fail "no file in the bundle is readable by group or others" "$open"
pass "no file in the bundle is readable by group or others"

for name in versions.txt configerrors.txt monitors.json binds.txt status.txt shell.log hyprland-test-instance.log omarchy-magnifier-state; do
  [[ -f $out/$name ]] || fail "the bundle holds $name" "$(ls -la "$out")"
done
pass "the bundle holds the files a bug report needs"

if grep -rq "PRIVATE-NOTIFICATION-BODY" "$out"; then
  fail "the notification history is left out by default"
fi
[[ ! -e $out/notifications ]] || fail "the notification history is left out by default"
pass "the notification history is left out by default"

grep -q "Magnifier zoom to preset" "$out/binds.txt" || fail "binds.txt holds the magnifier binds" "$(cat "$out/binds.txt")"
if grep -q "secret-command" "$out/binds.txt"; then
  fail "binds.txt leaves out the binds of the rest of the config" "$(cat "$out/binds.txt")"
fi
pass "binds.txt holds only the magnifier binds"

jq -e '.[0].name == "DP-1" and (.[0] | has("serial") | not)' "$out/monitors.json" >/dev/null \
  || fail "monitors.json has no serial numbers" "$(cat "$out/monitors.json")"
if grep -rq "SECRET-SERIAL-1" "$out"; then
  fail "the serial number is nowhere in the bundle (description repeats it)" "$(grep -r "SECRET-SERIAL-1" "$out")"
fi
jq -e '.[0].description == "Dell Inc. DELL U2720Q" and .[1].description == "BOE 0x0BCA"' "$out/monitors.json" >/dev/null \
  || fail "the description keeps make and model" "$(cat "$out/monitors.json")"
pass "monitors.json has no serial numbers, in the description either"

grep -q "ZoomOsd.qml" "$out/shell.log" && grep -q "jpdoesdev.magnifier" "$out/shell.log" \
  || fail "shell.log holds the magnifier lines of the journal" "$(cat "$out/shell.log")"
if grep -q "private chat text" "$out/shell.log"; then
  fail "shell.log leaves out other shell journal lines" "$(cat "$out/shell.log")"
fi
pass "shell.log holds only the magnifier lines of the journal"

[[ $output == *"magnifier binds: 1"* ]] || fail "the summary counts the magnifier binds" "$output"
[[ $output == *"runtime error in magnifier.lua"* ]] || fail "the summary shows runtime Lua errors from the log" "$output"
[[ $output == *"Read the files before you attach them"* ]] || fail "the summary says to read the files before sharing" "$output"
pass "the summary counts binds, shows log errors and says to read the files before sharing"

# A directory that already has content is refused.
if output=$(bash "$cli" doctor "$out" 2>&1); then
  fail "doctor refuses a directory that is not empty" "$output"
fi
pass "doctor refuses a directory that is not empty"

# An existing empty directory with open permissions is closed.
out2="$MAG_TEST_TMP/bundle2"
mkdir -m 755 "$out2"
bash "$cli" doctor "$out2" >/dev/null 2>&1 || fail "doctor takes an empty directory"
[[ $(stat -c %a "$out2") == 700 ]] || fail "an existing empty directory becomes owner-only" "$(stat -c %a "$out2")"
pass "an existing empty directory becomes owner-only"

# A directory that cannot be listed is not taken for an empty one.
out4="$MAG_TEST_TMP/bundle4"
mkdir "$out4"
echo "old" >"$out4/old.txt"
chmod 000 "$out4"
if output=$(bash "$cli" doctor "$out4" 2>&1); then
  chmod 700 "$out4"
  fail "doctor refuses a directory it cannot list" "$output"
fi
[[ $(stat -c %a "$out4") == 0 ]] || { chmod 700 "$out4"; fail "a refused directory keeps its permissions"; }
chmod 700 "$out4"
pass "doctor refuses a directory it cannot list and leaves its permissions alone"

# A symbolic link is not followed, to a directory or to nothing.
mkdir "$MAG_TEST_TMP/target"
ln -s "$MAG_TEST_TMP/target" "$MAG_TEST_TMP/link"
ln -s "$MAG_TEST_TMP/nowhere" "$MAG_TEST_TMP/dangling"
for link in link dangling link/; do
  if output=$(bash "$cli" doctor "$MAG_TEST_TMP/$link" 2>&1); then
    fail "doctor refuses a symbolic link as the directory ($link)" "$output"
  fi
done
[[ -z $(ls -A "$MAG_TEST_TMP/target") && ! -e $MAG_TEST_TMP/nowhere ]] || fail "nothing is written through a symbolic link"
pass "doctor refuses a symbolic link as the directory"

# The notification history only on request, and with a warning.
out3="$MAG_TEST_TMP/bundle3"
output=$(bash "$cli" doctor --with-notifications "$out3" 2>&1) || fail "doctor --with-notifications runs" "$output"
[[ -f $out3/notifications/history.json && -f $out3/notifications/1.json ]] \
  || fail "--with-notifications copies the notification history" "$(ls -laR "$out3")"
open=$(find "$out3" -mindepth 1 -perm /077)
[[ -z $open ]] || fail "the notification copies are owner-only" "$open"
[[ $output == *"text of your notifications"* ]] || fail "--with-notifications warns about the content" "$output"
pass "--with-notifications copies the history, owner-only, with a warning"

if output=$(bash "$cli" doctor --bogus 2>&1); then
  fail "doctor refuses an unknown option" "$output"
fi
pass "doctor refuses an unknown option"
