# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.2.2] - 2026-12-06

### Security

- `install.sh` no longer writes into `~/.config/hypr/hyprland.lua`. It builds the new text in a temporary file next to the config and renames that file over it, so the config is always the old text or the new text, never a part of either, also when the script is interrupted or the disk is full. A config that is a symbolic link stays one: the file behind it is replaced. The file mode is kept.
- `install.sh` changes the config only when its block is complete: one opening marker line and one closing marker line, in that order. `install.sh --uninstall` on a block without its closing marker used to delete everything from the opening marker to the end of the file. A damaged block (a marker missing, there twice, in the wrong order, or sharing its line with other text) now stops both the install and the uninstall with a message that names the problem, before anything is changed.
- The new text is checked before the rename: the block is in the wanted state, the line count changed by exactly the block, and every line outside the block is still there in the same order. The script also stops if the config changed while it was running, and refuses a config it cannot write or one with more than one hard link (a rename would leave the other name on the old text).
- The working copies of the config are made next to it, with mode `600`, and are removed when the script ends. Nothing is written to `/tmp`.

### Fixed

- `install.sh` puts the block above `require("hypr.desktops")` only when that require is a statement of its own at the start of a line. It matched the text anywhere before, so a require inside a table got the block in the middle of that table, which broke the config; the block now goes to the end of the file, with the warning about the order. A require directly under a long comment (`--[[ ... --]]`) got the block inside the comment, where it never ran; it now goes between the comment and the require.
- A broken symbolic link at `~/.local/bin/omarchy-magnifier` or at the plugin link stopped `install.sh` half way, after the config was changed. It is now reported and left alone, like any other file that is not the plugin's.

### Changed

- `install.sh --uninstall` gives back the file as it was before the install, byte for byte, also when the block was put above `require("hypr.desktops")` (the blank line under the block stayed behind before). One exception: a last line that had no line break keeps the one the install gave it.

### Added

- `tests/install-test.sh` covers the install and the uninstall of the block, every kind of damaged block, and a config that is a symbolic link, read-only or hard-linked.

## [1.2.1] - 2026-12-02

### Security

- No fallback to `/tmp` for the state files. Without `XDG_RUNTIME_DIR` the plugin used fixed file names in `/tmp`, where another local user could plant or change the lock screen flag, the frozen views and the other state files. The state files are now only ever in `$XDG_RUNTIME_DIR`: without it the Hyprland side does not load (one notification says why), the command line tool stops with an error, and `install.sh --uninstall` removes no runtime files. A set variable is not enough either: the directory has to be yours with mode `700`. `/run/user/<uid>` is taken as is; any other path is checked once per config load (the Hyprland side) and on every call (the command line tool).
- `omarchy-magnifier doctor` no longer copies the notification history, which holds the text of every notification from every app. `doctor --with-notifications` copies it on request, with a warning.
- The `doctor` folder and its files are owner-only (`0700` / `0600`), and `doctor` takes only a new or empty directory of yours, not a symbolic link and not a directory it cannot list.
- The `doctor` folder holds less: only the magnifier's binds instead of every bind of the config, only the magnifier lines of the shell journal instead of every `omarchy-shell` line, and `monitors.json` without the serial numbers (the `serial` field, and the copy of it in `description`). It ends with a reminder to read the files before attaching them to a public issue.
- The frozen views file is checked when read, because its numbers go into the generated shader: an entry that is not complete, or with a zoom below 1, is dropped, and the others are limited to `max_zoom` and to `0..1`.
- A line of the saved monitor memory whose numbers do not parse is dropped when the state file is read.
- `install.sh` refuses a checkout path with a quote, a backslash or a line break, because the path is written into `hyprland.lua` inside a Lua string.
- The GitHub Actions workflow runs with a read-only token (`permissions: contents: read`).

### Fixed

- `install.sh --uninstall` also removes the colour inversion flag and the mouse lock retry counter from `$XDG_RUNTIME_DIR`; an inversion left on came back after a reinstall.

## [1.2.0] - 2026-11-20

### Added

- The lock screen comes up at 100% and the zoom comes back after the unlock (#6). The shell half of the plugin watches Hyprland for a session lock (Hyprland 0.56 has no lock event and Omarchy no lock hook) and calls the new `OmarchyMagnifier.screen_lock(true | false)`; frozen views leave the screen shader while locked, colour inversion stays. New settings `lock_screen_reset` (default `true`) and `restore_after_unlock` (default `true`). `omarchy-shell magnifier lock` prints the state of the watch.
- Zoom out, zoom off and invert work at the lock screen: their binds carry Hyprland's `locked` option (#6). The keys that zoom in stay off there.
- `wheel_every_notch` (default `true`): sets Hyprland's `binds:scroll_event_delay` to 0 while a wheel chord is bound. With the default 300 ms delay, wheel notches arriving within the delay skip the binds and reach the focused window with `Ctrl` still held, so a quick `Ctrl + Alt + scroll` also zoomed a browser page (#7). Side effect: Omarchy's `Super + scroll` binds now fire on every notch.
- `omarchy-magnifier doctor [DIR]`: saves `hyprctl configerrors`, the tail of Hyprland's log, the plugin's runtime files, the mouse lock rule file and the magnifier lines of the shell journal into one folder and prints a summary, before a reboot wipes the log (#4).
- `OmarchyMagnifier.batch(fn)`: runs `fn` with the screen shader rebuilt once at the end, for modules that chain `leave_monitor` and `enter_monitor`.

### Changed

- Mouse lock `sync()` no longer starts a process: Omarchy's reload guard is read from its state directory (`/run/omarchy/hyprland-reload-guard`) instead of through `io.popen`, and the toggles directory is created only when missing instead of with `mkdir -p` on every write. The syncs run inside 50 ms timer callbacks, where two forks could trip Hyprland's Lua watchdog (#2).
- A monitor jump rebuilds the screen shader once instead of twice (freeze of the monitor left, unfreeze of the target), halving the file writes and `hl.config` calls inside the 100 ms keybind budget (#2).
- `install.sh` inserts the settings block above an existing `require("hypr.desktops")` line instead of appending it after, and warns when an existing block sits below that line, since that module needs the plugin loaded first (#5).
- The command line tool says that a failed `hyprctl eval` stays in `hyprctl configerrors` until the next reload (#4).

### Fixed

- No more red "Screen shader: Screen shader uses uniform 'time', which requires debug:damage_tracking to be switched off" banner while a monitor is frozen. The generated shader referenced `time` to keep Hyprland redrawing, which Hyprland (0.50 through 0.56.2 at least) answers with that banner on every shader install and after every reload, and which never forced redraws in the first place (only damage does). The shader no longer references `time`; instead `debug:damage_tracking` is set to 0 while any view is frozen, which is what the banner asks for and what keeps the frozen view updating, and put back to the value it had when the last view goes. A value the user already set to 0 is left alone. Found on 2026-11-03.

### Documented

- Known limit and bug report 008: Hyprland 0.56.2 switches the zoomed pointer to software drawing once, with a global flag. When the monitor is destroyed and recreated while zoomed (display sleep that drops the DisplayPort link, a KVM switch, a mode change) the new monitor never gets that lock back, so the pointer is drawn small on the hardware plane and clicks land off its tip; zooming out and in does not recover. Workaround: `cursor:no_hardware_cursors = 1` in the Hyprland config.
- README troubleshooting: the yellow "Runtime error in lua" banner is never in `hyprctl configerrors`, where its text actually is, and the stale eval errors (#4). New known limit for `wheel_every_notch`.
- README known limit "GPU and battery while frozen" now names the `debug:damage_tracking` switch.

## [1.1.0] - 2026-10-11

### Added

- Keyboard-only zoom steps: `Ctrl + Alt + =` zooms in and `Ctrl + Alt + -` zooms out by one step, the same as the scroll wheel. New settings `keys.zoom_in_key` and `keys.zoom_out_key`; set either to `false` to leave it unbound.

### Documented

- Known limit: while the mouse is locked, Hyprland's directional monitor dispatchers (`l`/`r`/`u`/`d`) find no neighbour across the gap, so Omarchy's `Super + Shift + Alt + arrows` do nothing. Found with two monitors on 2026-10-11.

### Fixed

- `Super + pinch` now zooms continuously. The gesture was registered without `mode = "live"`, so Hyprland treated it as a toggle to `pinch_zoom_level` (1.0): a finished pinch did nothing at 100% and snapped any magnified screen back to 100%, and whether the fingers spread or squeezed made no difference. Found in the laptop live test on 2026-10-11.

## [1.0.0] - 2026-10-10

### Added

- Colour inversion of every screen on Ctrl+Alt+I (`omarchy-magnifier invert`), generated into the same screen shader as frozen zoom so the two never fight over Hyprland's single shader slot. Off after a reboot.

- Zoom in and out with `Ctrl + Alt + scroll`, in steps of `step`, clamped to `min_zoom..max_zoom`.
- Preset and off keys: `Ctrl + Alt + Z` zooms to `preset_zoom` (300% by default), `Ctrl + Alt + X` zooms to `off_zoom`.
- Continuous zoom with `Super + pinch` on the touchpad, clamped to the same limits.
- Optional `Super + mouse side buttons` for preset and off, behind `side_buttons = true` with configurable button codes.
- Zoom percentage popup beside the pointer, scaled so it stays readable at any zoom level, themed from the active Omarchy theme with optional fixed colours through `osd_style`.
- Zoom level kept across Hyprland config reloads, including changes made by Omarchy's own `Super + Ctrl + Z` and `Super + Ctrl + Alt + Z`.
- Monitor jump with `Super + Ctrl + scroll`: each monitor remembers its own pointer position and zoom level.
- Frozen zoom: the monitor you jump away from keeps its magnified view through a per-output screen shader, skipped when another screen shader is active.
- Mouse lock with `Super + Ctrl + M`: the pointer stays on one monitor until a jump, implemented as a gapped monitor layout with no daemon.
- Settings as one Lua table (`omarchy_magnifier`) in `~/.config/hypr/hyprland.lua`, every key optional, any key chord settable to `false`.
- `omarchy-magnifier` command line tool: `zoom in|out|toggle|preset|off|set <n>|status`, `jump next|prev`, `lock on|off|toggle|status`, `unfreeze`.
- `install.sh` that adds the settings block and the `dofile` line to `hyprland.lua`, links the command line tool into `~/.local/bin` and reloads Hyprland; `install.sh --uninstall` reverses it.

[Unreleased]: https://github.com/JPDoesDev/omarchy-magnifier/compare/v1.2.2...HEAD
[1.2.2]: https://github.com/JPDoesDev/omarchy-magnifier/compare/v1.2.1...v1.2.2
[1.2.1]: https://github.com/JPDoesDev/omarchy-magnifier/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/JPDoesDev/omarchy-magnifier/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/JPDoesDev/omarchy-magnifier/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/JPDoesDev/omarchy-magnifier/releases/tag/v1.0.0
