#!/bin/bash
# install.sh and hyprland.lua: the installer changes only its own complete
# block, refuses a damaged one without touching the file, and replaces the
# config by rename, never by writing into it.

source "$(dirname "${BASH_SOURCE[0]}")/base.sh"

scratch_env
# No session: the installer stops after the files and never calls hyprctl.
unset HYPRLAND_INSTANCE_SIGNATURE

conf_dir="$XDG_CONFIG_HOME/hypr"
conf="$conf_dir/hyprland.lua"
mkdir -p "$conf_dir"
begin="-- >>> omarchy-magnifier >>>"
end="-- <<< omarchy-magnifier <<<"
out="$MAG_TEST_TMP/out"
# The installer keeps its temporary files beside the config, never in TMPDIR.
export TMPDIR="$MAG_TEST_TMP/tmp"
mkdir -p "$TMPDIR"

run_installer() {
  bash "$ROOT/install.sh" "$@" >"$out" 2>&1
}

no_temp_files() {
  [[ -z $(find "$conf_dir" -name '.hyprland.lua.magnifier.*' -print -quit) && -z $(ls -A "$TMPDIR") ]]
}

# Install then uninstall must give the file in $conf back byte for byte.
round_trip() {
  local description="$1"
  cp "$conf" "$MAG_TEST_TMP/original"
  run_installer || fail "$description: install" "$(cat "$out")"
  [[ $(grep -cFx -- "$begin" "$conf") == 1 && $(grep -cFx -- "$end" "$conf") == 1 ]] || fail "$description: install writes one complete block" "$(cat "$conf")"
  run_installer --uninstall || fail "$description: uninstall" "$(cat "$out")"
  cmp -s "$conf" "$MAG_TEST_TMP/original" || fail "$description: uninstall gives the original file back" "$(diff "$MAG_TEST_TMP/original" "$conf")"
  no_temp_files || fail "$description: no temporary file is left behind"
  pass "$description: install and uninstall give the original file back"
}

# The installer must refuse this config and leave every byte of it alone.
refuses() {
  local description="$1" before
  shift
  before=$(sha256sum <"$conf")
  if run_installer "$@"; then
    fail "$description: the installer stops with an error" "$(cat "$out")"
  fi
  [[ $(sha256sum <"$conf") == "$before" ]] || fail "$description: the config is untouched" "$(cat "$conf")"
  grep -q "damaged" "$out" || fail "$description: the message says the block is damaged" "$(cat "$out")"
  no_temp_files || fail "$description: no temporary file is left behind"
  pass "$description: refused, config untouched"
}

base_config() {
  printf '%s\n' 'require("default.hypr.omarchy")' '' 'hl.bind("SUPER + Q", "close")' 'local keep = "user setting"'
}

# --- install and uninstall give the file back byte for byte ------------------

base_config >"$conf"
cp "$conf" "$MAG_TEST_TMP/original"
chmod 640 "$conf"
inode_before=$(stat -c %i "$conf")

run_installer || fail "install on a plain config" "$(cat "$out")"
[[ $(grep -cFx -- "$begin" "$conf") == 1 && $(grep -cFx -- "$end" "$conf") == 1 ]] || fail "install writes one complete block" "$(cat "$conf")"
[[ $(tail -n 1 "$conf") == "$end" ]] || fail "the block is appended at the end" "$(cat "$conf")"
grep -Fq 'local keep = "user setting"' "$conf" || fail "install keeps the user's lines"
pass "install appends one complete block"

[[ $(stat -c %a "$conf") == 640 ]] || fail "install keeps the file mode" "$(stat -c %a "$conf")"
pass "install keeps the file mode"

[[ $(stat -c %i "$conf") != "$inode_before" ]] || fail "the config is replaced by rename, not written in place"
no_temp_files || fail "no temporary file is left behind after install"
pass "the config is replaced by rename and no temporary file is left"

cp "$conf" "$MAG_TEST_TMP/installed"
run_installer || fail "second install" "$(cat "$out")"
cmp -s "$conf" "$MAG_TEST_TMP/installed" || fail "a second install changes nothing" "$(cat "$conf")"
pass "a second install changes nothing"

run_installer --uninstall || fail "uninstall" "$(cat "$out")"
cmp -s "$conf" "$MAG_TEST_TMP/original" || fail "uninstall gives the original file back" "$(diff "$MAG_TEST_TMP/original" "$conf")"
pass "uninstall gives the original file back byte for byte"

# --- above the dependent require ---------------------------------------------

{
  base_config
  printf '%s\n' '-- desktops' 'require("hypr.desktops")' 'local after = 1'
} >"$conf"
cp "$conf" "$MAG_TEST_TMP/original"
run_installer || fail "install with a dependent require" "$(cat "$out")"
block_at=$(grep -nFx -- "$begin" "$conf" | cut -d: -f1)
require_at=$(grep -nF 'require("hypr.desktops")' "$conf" | cut -d: -f1)
comment_at=$(grep -nFx -- '-- desktops' "$conf" | cut -d: -f1)
(( block_at < comment_at && comment_at < require_at )) || fail "the block goes above the dependent require and its comment" "$(cat "$conf")"
pass "the block goes above the dependent require and its comment"
run_installer --uninstall || fail "uninstall with a dependent require" "$(cat "$out")"
cmp -s "$conf" "$MAG_TEST_TMP/original" || fail "uninstall gives the original file back (dependent require)" "$(diff "$MAG_TEST_TMP/original" "$conf")"
pass "uninstall gives the original file back (dependent require)"

: >"$conf"
round_trip "empty config"

printf '%s\n' 'require("hypr.desktops")' 'local after = 1' >"$conf"
round_trip "dependent require on line 1"

printf '%s\n' 'local a = 1' '' '' >"$conf"
round_trip "config ending in blank lines"

# The end of a long comment is not a comment line to insert above.
printf '%s\n' 'local a = 1' '--[[' 'old notes' '--]]' 'require("hypr.desktops")' >"$conf"
run_installer || fail "install below a long comment" "$(cat "$out")"
block_at=$(grep -nFx -- "$begin" "$conf" | cut -d: -f1)
close_at=$(grep -nFx -- '--]]' "$conf" | cut -d: -f1)
require_at=$(grep -nF 'require("hypr.desktops")' "$conf" | cut -d: -f1)
(( close_at < block_at && block_at < require_at )) || fail "the block is not put inside a long comment" "$(cat "$conf")"
pass "the block is not put inside a long comment"

# A require that is not a statement of its own is not inserted above; the
# block goes to the end and the order warning says so.
printf '%s\n' 'local mods = {' '  require("hypr.desktops"),' '}' >"$conf"
run_installer || fail "install with the require inside a table" "$(cat "$out")"
[[ $(tail -n 1 "$conf") == "$end" && $(sed -n 2p "$conf") == '  require("hypr.desktops"),' ]] || fail "the block is appended, not put inside the table" "$(cat "$conf")"
grep -q "warning: .*runs before the plugin block" "$out" || fail "the order warning is printed" "$(cat "$out")"
pass "a require inside another statement: block appended, with a warning"

# --- a last line without a line break ----------------------------------------
# The one case that is not byte for byte: the last line gets its line break.

printf 'require("default.hypr.omarchy")\nlocal last = 1' >"$conf"
run_installer || fail "install on a file without a final line break" "$(cat "$out")"
grep -Fxq 'local last = 1' "$conf" || fail "the last line stays whole" "$(cat "$conf")"
grep -Fxq -- "$begin" "$conf" || fail "the block starts on its own line" "$(cat "$conf")"
run_installer --uninstall || fail "uninstall on a file without a final line break" "$(cat "$out")"
[[ $(cat "$conf") == $'require("default.hypr.omarchy")\nlocal last = 1' ]] || fail "uninstall keeps both lines" "$(cat "$conf")"
pass "a last line without a line break survives install and uninstall"

# --- the block's settings are the user's: uninstall takes only the block -----

{
  printf '%s\n' 'local top = 1' ''
  printf '%s\n' "$begin" 'omarchy_magnifier = { step = 2 }' 'dofile("x")' "$end"
  printf '%s\n' 'local bottom = 2' 'hl.bind("SUPER + B", "bottom")'
} >"$conf"
run_installer --uninstall || fail "uninstall of a block in the middle" "$(cat "$out")"
[[ $(cat "$conf") == $'local top = 1\nlocal bottom = 2\nhl.bind("SUPER + B", "bottom")' ]] || fail "only the block and its blank line go" "$(cat "$conf")"
pass "uninstall removes only the block; the lines below it stay"

# --- damaged blocks: refused, nothing changed --------------------------------

# The case from the review: an opening marker with no closing marker. Before
# 1.2.2 the uninstall deleted everything from the marker to the end of the file.
{
  base_config
  printf '%s\n' "$begin" 'omarchy_magnifier = {}' 'dofile("x")'
  printf '%s\n' 'hl.bind("SUPER + U", "unrelated")' 'local unrelated = true'
} >"$conf"
refuses "uninstall, no closing marker" --uninstall
refuses "install, no closing marker"
grep -Fq 'local unrelated = true' "$conf" || fail "the settings below an unclosed block are still there"
pass "the settings below an unclosed block are still there"

# A damaged block stops the uninstall before it undoes anything else.
mkdir -p "$HOME/.local/bin"
ln -s "$ROOT/bin/omarchy-magnifier" "$HOME/.local/bin/omarchy-magnifier"
refuses "uninstall, damaged block, with the CLI linked" --uninstall
[[ -L $HOME/.local/bin/omarchy-magnifier ]] || fail "a refused uninstall leaves the CLI link"
pass "a refused uninstall undoes nothing else"
rm -f "$HOME/.local/bin/omarchy-magnifier"

{ base_config; printf '%s\n' 'dofile("x")' "$end"; } >"$conf"
refuses "uninstall, no opening marker" --uninstall
refuses "install, no opening marker"

{ base_config; printf '%s\n' "$end" 'dofile("x")' "$begin" 'local below = 1'; } >"$conf"
refuses "uninstall, markers in the wrong order" --uninstall

{ base_config; printf '%s\n' "$begin" 'a = 1' "$end" 'local between = 1' "$begin" 'b = 1' "$end"; } >"$conf"
refuses "uninstall, two blocks" --uninstall
refuses "install, two blocks"

{ base_config; printf '%s\n' "$begin" 'a = 1' "$begin" 'b = 1' "$end"; } >"$conf"
refuses "uninstall, two opening markers" --uninstall

{ base_config; printf '%s\n' "$begin" 'a = 1' "  $end" 'local below = 1'; } >"$conf"
refuses "uninstall, indented closing marker" --uninstall

{ base_config; printf '%s\r\n' "$begin" 'a = 1' "$end" 'local below = 1'; } >"$conf"
refuses "uninstall, markers with CRLF line ends" --uninstall

{ base_config; printf '%s\n' "$begin" 'a = 1' "$end -- edited" 'local below = 1'; } >"$conf"
refuses "uninstall, closing marker with text after it" --uninstall

# --- a config that is a symlink (dotfiles) -----------------------------------

mkdir -p "$MAG_TEST_TMP/dotfiles"
rm -f "$conf"
base_config >"$MAG_TEST_TMP/dotfiles/hyprland.lua"
cp "$MAG_TEST_TMP/dotfiles/hyprland.lua" "$MAG_TEST_TMP/original"
ln -s "$MAG_TEST_TMP/dotfiles/hyprland.lua" "$conf"
run_installer || fail "install through a symlink" "$(cat "$out")"
[[ -L $conf ]] || fail "the symlink is still a symlink"
grep -Fxq -- "$begin" "$MAG_TEST_TMP/dotfiles/hyprland.lua" || fail "the block is written to the file behind the symlink"
[[ -z $(find "$MAG_TEST_TMP/dotfiles" -name '.hyprland.lua.magnifier.*' -print -quit) ]] || fail "no temporary file is left beside the real file"
run_installer --uninstall || fail "uninstall through a symlink" "$(cat "$out")"
[[ -L $conf ]] || fail "the symlink is still a symlink after uninstall"
cmp -s "$MAG_TEST_TMP/dotfiles/hyprland.lua" "$MAG_TEST_TMP/original" || fail "uninstall through a symlink gives the original back"
pass "a symlinked config stays a symlink; the file behind it is changed"

# --- a read-only config is not replaced --------------------------------------

rm -f "$conf"
base_config >"$conf"
chmod 444 "$conf"
before=$(sha256sum <"$conf")
if [[ -w $conf ]]; then
  : # root writes anything
  skip "a read-only config is refused (running as root)"
else
  if run_installer; then
    fail "install stops on a read-only config" "$(cat "$out")"
  fi
  grep -q "not writable" "$out" || fail "the message says the config is not writable" "$(cat "$out")"
  [[ $(sha256sum <"$conf") == "$before" ]] || fail "a read-only config is untouched"
  no_temp_files || fail "no temporary file is left behind (read-only)"
  pass "a read-only config is refused and untouched"
fi
chmod 644 "$conf"

# --- a hard-linked config is not replaced ------------------------------------

rm -f "$conf"
base_config >"$conf"
ln "$conf" "$MAG_TEST_TMP/other-name.lua"
if run_installer; then
  fail "install stops on a hard-linked config" "$(cat "$out")"
fi
grep -q "hard link" "$out" || fail "the message names the hard link" "$(cat "$out")"
cmp -s "$conf" "$MAG_TEST_TMP/other-name.lua" && [[ $(stat -c %h "$conf") == 2 ]] || fail "both names still hold the same file"
no_temp_files || fail "no temporary file is left behind (hard link)"
pass "a hard-linked config is refused and untouched"
rm -f "$MAG_TEST_TMP/other-name.lua"

# --- a dangling CLI link does not stop the install half way ------------------

rm -f "$conf"
base_config >"$conf"
mkdir -p "$HOME/.local/bin"
ln -s "$MAG_TEST_TMP/gone" "$HOME/.local/bin/omarchy-magnifier"
run_installer || fail "install with a dangling CLI link" "$(cat "$out")"
grep -q "warning: .*is not ours" "$out" || fail "the dangling link is reported and left alone" "$(cat "$out")"
pass "a dangling CLI link is reported, the install finishes"
rm -f "$HOME/.local/bin/omarchy-magnifier"

# --- no config at all --------------------------------------------------------

rm -f "$conf"
run_installer --uninstall || fail "uninstall without a config" "$(cat "$out")"
[[ ! -e $conf ]] || fail "uninstall does not create a config"
pass "uninstall without a config does nothing to it"
