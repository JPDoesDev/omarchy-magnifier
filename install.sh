#!/bin/bash

# Wire the Magnifier plugin into the live Omarchy session, or take it out again.
#
#   install.sh              add the settings block + loader line to ~/.config/hypr/hyprland.lua,
#                           link the CLI into ~/.local/bin, enable the popup plugin, reload
#   install.sh --uninstall  reverse all of that and remove the plugin's runtime files
#
# Safe to run again: every step checks before it changes anything. No sudo.
# `omarchy plugin add` only clones the repo; the Hyprland side has to be loaded
# from hyprland.lua, which is the one line this script owns.

set -euo pipefail

PLUGIN_ID="jpdoesdev.magnifier"
PLUGIN_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
HYPR_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/hypr"
HYPR_MAIN="$HYPR_DIR/hyprland.lua"
PLUGINS_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins"
BIN_DIR="$HOME/.local/bin"
CLI_LINK="$BIN_DIR/omarchy-magnifier"
# The plugin keeps its state files only in $XDG_RUNTIME_DIR (owner-only); there
# is no fallback to a shared directory such as /tmp.
RUNTIME="${XDG_RUNTIME_DIR:-}"
LOCK_FLAG="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/toggles/hypr/magnifier-mouse-lock.lua"
BEGIN_MARK="-- >>> omarchy-magnifier >>>"
END_MARK="-- <<< omarchy-magnifier <<<"
# A module that uses the plugin's Lua API (OmarchyMagnifier) has to be loaded
# after the block. hyprland.lua runs top to bottom, so the block goes above the
# first such line when there is one; today that is the desktops module.
DEPENDENT_LINE='require("hypr.desktops")'
# The block is only put above that require when it is a statement of its own at
# the start of a line (a comment may follow it).
DEPENDENT_PATTERN='^require\("hypr\.desktops"\)[[:space:]]*(--.*)?$'

# Written as a HOME-relative expression when the checkout is under HOME, so the
# config stays portable between machines that share dotfiles.
loader_path() {
  if [[ $PLUGIN_DIR == "$HOME"/* ]]; then
    printf 'os.getenv("HOME") .. "%s"' "${PLUGIN_DIR#"$HOME"}/hypr/init.lua"
  else
    printf '"%s"' "$PLUGIN_DIR/hypr/init.lua"
  fi
}

config_block() {
  cat <<BLOCK
$BEGIN_MARK
-- Magnifier plugin. Settings go in this table; every key is optional and the
-- README lists them all. Remove the whole block (or run install.sh --uninstall)
-- to switch the plugin off.
omarchy_magnifier = {
  -- preset_zoom = 3,   -- CTRL + ALT + Z jumps here (3 = 300%)
  -- step = 1,          -- change per CTRL + ALT + scroll notch
  -- side_buttons = false,
  -- invert = true,       -- CTRL + ALT + I inverts the colours
  -- osd_style = { background = "#000000", text = "#ffffff", border = "#ffff00" },
}
dofile($(loader_path))
$END_MARK
BLOCK
}

say() {
  echo "omarchy-magnifier: $*"
}

die() {
  echo "omarchy-magnifier: $*" >&2
  exit 1
}

in_session() {
  [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && hyprctl version >/dev/null 2>&1
}

shell_running() {
  omarchy-shell shell ping >/dev/null 2>&1
}

# --- hyprland.lua -----------------------------------------------------------
#
# hyprland.lua is the user's own file, so it is never edited in place. Every
# change follows the same steps:
#
#   1. open_config    take a private snapshot of the file (next to the config)
#   2. block_state    the managed block must be absent, or complete: one opening
#                     marker and one closing marker, each alone on its line, in
#                     that order. Anything else stops the script with the file
#                     untouched.
#   3. add_block / remove_block
#                     build the new text from the snapshot in a temporary file
#                     next to the config
#   4. commit_config  check the new text (verify_candidate), check the config
#                     has not changed since the snapshot, then rename the
#                     temporary file over it. A rename is atomic: the config is
#                     the old text or the new text, never a part of either.

CONFIG_FILE="" # the real file behind $HYPR_MAIN, which may be a symlink
SNAPSHOT=""    # copy of the config as it was when the script read it
CANDIDATE=""   # the new text, written next to the config

cleanup() {
  [[ -z $SNAPSHOT ]] || rm -f -- "$SNAPSHOT"
  [[ -z $CANDIDATE ]] || rm -f -- "$CANDIDATE"
}
trap cleanup EXIT

# Lines in a file, counting a last line that has no line break.
count_lines() {
  awk 'END { print NR }' "$1"
}

open_config() {
  CONFIG_FILE=$(readlink -f -- "$HYPR_MAIN") || die "cannot resolve $HYPR_MAIN"
  [[ -f $CONFIG_FILE ]] || die "$HYPR_MAIN is not a regular file"
  [[ -r $CONFIG_FILE ]] || die "cannot read $HYPR_MAIN"
  # Beside the config, like the candidate: no copy of the config goes to a
  # shared directory such as /tmp.
  SNAPSHOT=$(mktemp -- "$(dirname -- "$CONFIG_FILE")/.hyprland.lua.magnifier.XXXXXX") ||
    die "cannot create a temporary file next to $CONFIG_FILE; nothing was changed"
  cat -- "$CONFIG_FILE" >"$SNAPSHOT" || die "cannot read $HYPR_MAIN"
}

# State of the managed block in a file. Prints one line:
#   none                  no marker anywhere
#   complete <b> <e>      one block, opening marker on line b, closing on line e
#   damaged <reason>      anything else
block_state() {
  awk -v begin="$BEGIN_MARK" -v end="$END_MARK" '
    $0 == begin { nb++; b = NR; next }
    $0 == end { ne++; e = NR; next }
    index($0, begin) || index($0, end) { if (!stray) stray = NR }
    END {
      if (stray)
        print "damaged line " stray " has a block marker with other text on the same line"
      else if (!nb && !ne)
        print "none"
      else if (nb > 1 || ne > 1)
        print "damaged the opening marker is there " nb + 0 " times and the closing marker " ne + 0 " times"
      else if (!ne)
        print "damaged the opening marker on line " b " has no closing marker"
      else if (!nb)
        print "damaged the closing marker on line " e " has no opening marker"
      else if (b > e)
        print "damaged the closing marker (line " e ") is above the opening marker (line " b ")"
      else
        print "complete " b " " e
    }
  ' "$1"
}

die_damaged() {
  die "the Magnifier block in $HYPR_MAIN is damaged: $1. Nothing was changed. The block starts with the line '$BEGIN_MARK' and ends with the line '$END_MARK'; repair or delete it by hand, then run this again."
}

# Every line of a file that is outside the managed block and not blank.
outside_block() {
  awk -v begin="$BEGIN_MARK" -v end="$END_MARK" '
    $0 == begin { inside = 1; next }
    $0 == end { inside = 0; next }
    !inside && !/^$/ { print }
  ' "$1"
}

new_candidate() {
  [[ -w $CONFIG_FILE ]] || die "$HYPR_MAIN is not writable; nothing was changed"
  # A rename would leave the other names of a hard-linked file on the old text.
  [[ $(stat -c %h -- "$CONFIG_FILE") == 1 ]] ||
    die "$CONFIG_FILE has more than one hard link, so it cannot be replaced safely; nothing was changed. Edit the Magnifier block by hand (see the README)."
  CANDIDATE=$(mktemp -- "$(dirname -- "$CONFIG_FILE")/.hyprland.lua.magnifier.XXXXXX") ||
    die "cannot create a temporary file next to $CONFIG_FILE; nothing was changed"
}

# Refuse a candidate that is not exactly the wanted change: the block is in the
# wanted state ($1: none | complete), the line count moved by $2, and every
# non-blank line outside the block is still there, in the same order.
verify_candidate() {
  local want="$1" delta="$2" state before after
  state=$(block_state "$CANDIDATE")
  [[ ${state%% *} == "$want" ]] ||
    die "internal check failed (block is '$state', wanted '$want'); $HYPR_MAIN was not changed"
  (( $(count_lines "$CANDIDATE") == $(count_lines "$SNAPSHOT") + delta )) ||
    die "internal check failed (line count); $HYPR_MAIN was not changed"
  before=$(outside_block "$SNAPSHOT") || die "internal check failed; $HYPR_MAIN was not changed"
  after=$(outside_block "$CANDIDATE") || die "internal check failed; $HYPR_MAIN was not changed"
  [[ $before == "$after" ]] ||
    die "internal check failed (lines outside the block differ); $HYPR_MAIN was not changed"
}

commit_config() {
  chmod --reference="$CONFIG_FILE" -- "$CANDIDATE" ||
    die "could not copy the file mode of $HYPR_MAIN; it was not changed"
  chown --reference="$CONFIG_FILE" -- "$CANDIDATE" 2>/dev/null || true
  sync -- "$CANDIDATE" 2>/dev/null || true
  # Last step before the rename, so an edit made meanwhile is not overwritten.
  cmp -s -- "$SNAPSHOT" "$CONFIG_FILE" ||
    die "$HYPR_MAIN changed while this script was running; nothing was changed, run it again"
  mv -f -- "$CANDIDATE" "$CONFIG_FILE" || die "could not replace $HYPR_MAIN; it was not changed"
  CANDIDATE=""
}

# Line number of the first dependent require that is a statement of its own
# (the place to insert above), or nothing.
dependent_line_no() {
  grep -nE -- "$DEPENDENT_PATTERN" "$SNAPSHOT" 2>/dev/null | head -n 1 | cut -d: -f1
}

# Line number of the first line that mentions the dependent require at all, or
# nothing. Only used to warn about the order.
dependent_mention_no() {
  grep -nF -- "$DEPENDENT_LINE" "$SNAPSHOT" 2>/dev/null | head -n 1 | cut -d: -f1
}

# Append the block, or insert it above the dependent require (and the comment
# lines directly above that require) when one is already in the file.
add_block() {
  local at block_lines line
  block_lines=$(config_block | count_lines -)
  at=$(dependent_line_no || true)
  new_candidate
  if [[ -z $at ]]; then
    {
      cat -- "$SNAPSHOT"
      # A last line without a line break gets one, so the block starts on its own line.
      if [[ -s $SNAPSHOT && -n $(tail -c 1 -- "$SNAPSHOT") ]]; then echo; fi
      echo
      config_block
    } >"$CANDIDATE"
    verify_candidate complete "$((block_lines + 1))"
    commit_config
    say "added the settings block and loader to $HYPR_MAIN"
    # A require the script would not insert above (indented, or part of a
    # longer line) still runs before the block.
    check_block_order "$(($(count_lines "$SNAPSHOT") + 1))"
    return 0
  fi
  # Walk up over single-line comments only: the end of a long comment
  # (--]] or ]]) is not a place to insert into.
  while (( at > 1 )); do
    line=$(sed -n "$((at - 1))p" "$SNAPSHOT")
    [[ $line == --* && $line != '--['* && $line != *']]'* ]] || break
    at=$((at - 1))
  done
  {
    head -n "$((at - 1))" -- "$SNAPSHOT"
    config_block
    echo
    tail -n "+$at" -- "$SNAPSHOT"
  } >"$CANDIDATE"
  verify_candidate complete "$((block_lines + 1))"
  commit_config
  say "added the settings block and loader to $HYPR_MAIN above $DEPENDENT_LINE (that module needs the plugin loaded first)"
}

# Warn when an existing block (opening marker on line $1) sits below the
# dependent require.
check_block_order() {
  local block="$1" at
  at=$(dependent_mention_no || true)
  [[ -n $at ]] || return 0
  if (( block > at )); then
    say "warning: $DEPENDENT_LINE (line $at) runs before the plugin block (line $block); move the block above it, or that module reports the plugin as not loaded"
  fi
}

# Remove the complete block on lines $1..$2, and the one blank line the
# installer put beside it: the one directly above, or else the one directly below.
remove_block() {
  local b="$1" e="$2" from to total
  from=$b
  to=$e
  total=$(count_lines "$SNAPSHOT")
  if (( b > 1 )) && [[ -z $(sed -n "$((b - 1))p" "$SNAPSHOT") ]]; then
    from=$((b - 1))
  elif (( e < total )) && [[ -z $(sed -n "$((e + 1))p" "$SNAPSHOT") ]]; then
    to=$((e + 1))
  fi
  new_candidate
  {
    head -n "$((from - 1))" -- "$SNAPSHOT"
    tail -n "+$((to + 1))" -- "$SNAPSHOT"
  } >"$CANDIDATE"
  verify_candidate none "$((from - to - 1))"
  commit_config
}

install() {
  # The path is written into hyprland.lua inside a Lua string.
  if [[ $PLUGIN_DIR == *[\"\\]* || $PLUGIN_DIR == *$'\n'* ]]; then
    die "the plugin path contains a quote, a backslash or a line break; move the checkout to a plain path: $PLUGIN_DIR"
  fi
  [[ -f $PLUGIN_DIR/hypr/init.lua && -f $PLUGIN_DIR/manifest.json ]] || die "run this from the plugin checkout; hypr/init.lua not found next to $0"
  if [[ ! -f $HYPR_MAIN ]]; then
    die "$HYPR_MAIN not found. This plugin needs Omarchy 4 with the Lua Hyprland config."
  fi
  if ! grep -Fq 'require("default.hypr.omarchy")' "$HYPR_MAIN"; then
    say "warning: $HYPR_MAIN does not look like an Omarchy config; continuing anyway"
  fi

  local state kind first last
  open_config
  state=$(block_state "$SNAPSHOT")
  read -r kind first last <<<"$state"
  case $kind in
    none) add_block ;;
    complete)
      say "loader already present in $HYPR_MAIN"
      check_block_order "$first"
      ;;
    *) die_damaged "${state#damaged }" ;;
  esac

  # The shell only discovers plugins under ~/.config/omarchy/plugins. A checkout
  # elsewhere (development, or a dotfiles tree) is linked in by its id.
  if [[ $PLUGIN_DIR != "$PLUGINS_DIR"/* ]]; then
    mkdir -p "$PLUGINS_DIR"
    if [[ -L $PLUGINS_DIR/$PLUGIN_ID && $(readlink -f "$PLUGINS_DIR/$PLUGIN_ID") == "$PLUGIN_DIR" ]]; then
      say "plugin already linked at $PLUGINS_DIR/$PLUGIN_ID"
    elif [[ -e $PLUGINS_DIR/$PLUGIN_ID || -L $PLUGINS_DIR/$PLUGIN_ID ]]; then
      say "warning: $PLUGINS_DIR/$PLUGIN_ID exists and is not this checkout; the popup will load from there"
    else
      ln -s "$PLUGIN_DIR" "$PLUGINS_DIR/$PLUGIN_ID"
      say "linked this checkout at $PLUGINS_DIR/$PLUGIN_ID"
    fi
  fi

  mkdir -p "$BIN_DIR"
  if [[ -L $CLI_LINK && $(readlink -f "$CLI_LINK") == "$PLUGIN_DIR/bin/omarchy-magnifier" ]]; then
    say "CLI already linked at $CLI_LINK"
  elif [[ -e $CLI_LINK || -L $CLI_LINK ]]; then
    say "warning: $CLI_LINK exists and is not ours; leaving it alone"
  else
    ln -s "$PLUGIN_DIR/bin/omarchy-magnifier" "$CLI_LINK"
    say "linked the CLI at $CLI_LINK"
  fi
  chmod +x "$PLUGIN_DIR/bin/omarchy-magnifier"

  if ! in_session; then
    say "no Hyprland session: the plugin loads at your next login"
    return 0
  fi

  if shell_running; then
    omarchy-shell -q shell rescanPlugins >/dev/null 2>&1 || true
    if omarchy-shell shell listPlugins 2>/dev/null | jq -e --arg id "$PLUGIN_ID" 'any(.[]?; .id == $id and .enabled == true)' >/dev/null 2>&1; then
      say "popup plugin already enabled"
    else
      omarchy plugin enable "$PLUGIN_ID" >/dev/null 2>&1 && say "enabled the popup plugin" || say "warning: could not enable $PLUGIN_ID; run: omarchy plugin enable $PLUGIN_ID"
    fi
  else
    say "warning: omarchy-shell is not running; enable the popup later with: omarchy plugin enable $PLUGIN_ID"
  fi

  hyprctl reload >/dev/null 2>&1 || true
  sleep 1
  local errors
  errors=$(hyprctl configerrors 2>/dev/null | grep -v '^[[:space:]]*$' || true)
  if [[ -n $errors ]]; then
    die "Hyprland reported config errors after loading the plugin: $errors"
  fi
  if hyprctl binds 2>/dev/null | grep -q "Magnifier zoom in"; then
    say "Hyprland bindings are active"
  else
    say "warning: magnifier bindings not found in hyprctl binds; check $HYPR_MAIN"
  fi
  if shell_running; then
    local i
    for i in 1 2 3 4 5; do
      omarchy-shell magnifier ping >/dev/null 2>&1 && break
      sleep 1
    done
    if omarchy-shell magnifier ping >/dev/null 2>&1; then
      say "popup is responding"
    else
      say "warning: the popup is not answering yet; try: omarchy restart shell"
    fi
  fi
  say "done. Try CTRL + ALT + scroll, or: omarchy-magnifier zoom toggle"
}

uninstall() {
  # The config comes first: with a damaged block nothing at all is undone.
  local state kind first last
  if [[ -f $HYPR_MAIN ]]; then
    open_config
    state=$(block_state "$SNAPSHOT")
    read -r kind first last <<<"$state"
    case $kind in
      none) say "no loader block in $HYPR_MAIN" ;;
      complete)
        remove_block "$first" "$last"
        say "removed the settings block and loader from $HYPR_MAIN"
        ;;
      *) die_damaged "${state#damaged }" ;;
    esac
  else
    say "no $HYPR_MAIN; no loader block to remove"
  fi

  if [[ -L $CLI_LINK && $(readlink -f "$CLI_LINK") == "$PLUGIN_DIR/bin/omarchy-magnifier" ]]; then
    rm -f "$CLI_LINK"
    say "removed $CLI_LINK"
  fi
  if [[ -L $PLUGINS_DIR/$PLUGIN_ID && $(readlink -f "$PLUGINS_DIR/$PLUGIN_ID") == "$PLUGIN_DIR" ]]; then
    rm -f "$PLUGINS_DIR/$PLUGIN_ID"
    say "removed the plugin link at $PLUGINS_DIR/$PLUGIN_ID"
  fi

  rm -f "$LOCK_FLAG"
  if [[ $RUNTIME == /* ]]; then
    rm -f "$RUNTIME"/omarchy-magnifier-state "$RUNTIME"/omarchy-magnifier-frozen \
      "$RUNTIME"/omarchy-magnifier.frag "$RUNTIME"/omarchy-magnifier-unlocked \
      "$RUNTIME"/omarchy-magnifier-screen-locked "$RUNTIME"/omarchy-magnifier-inverted \
      "$RUNTIME"/omarchy-magnifier-lock-retries
  fi

  if in_session; then
    if shell_running; then
      omarchy plugin disable "$PLUGIN_ID" >/dev/null 2>&1 || true
    fi
    hyprctl keyword cursor:zoom_factor 1 >/dev/null 2>&1 || true
    hyprctl reload >/dev/null 2>&1 || true
  fi
  say "uninstalled. Remove the files with: omarchy plugin remove $PLUGIN_ID"
}

case ${1:-} in
  "" | --install) install ;;
  --uninstall | uninstall) uninstall ;;
  -h | --help)
    sed -n '3,11p' "$0"
    ;;
  *)
    die "unknown option: $1 (use --uninstall or --help)"
    ;;
esac
