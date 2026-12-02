# Testing

## Automated tests

```bash
tests/run
```

Runs every `tests/*-test.sh` file and summarises. The Lua tests run the plugin's modules against `tests/hl-stub.lua`, a stand-in for Hyprland's Lua API that records every bind, gesture, monitor rule and timer, so settings handling, clamping, persistence, the jump, the lock and the shader generator are all exercised without a running compositor. `runtime-dir-test.sh` checks that nothing falls back to `/tmp` without `XDG_RUNTIME_DIR`, and `doctor-test.sh` runs the collector against stand-in session commands and checks what the folder holds and who can read it. `osd-model-test.sh` tests the popup's layout math in `ZoomOsdModel.js` with Node and is skipped when Node is not installed.

Set `LUA` and `LUAC` to pick an interpreter, for example `LUA=lua5.4 LUAC=luac5.4 tests/run`. The GitHub Actions workflow in `.github/workflows/test.yml` runs the same command on every push and pull request, plus `omarchy plugin validate`-equivalent checks on `manifest.json`.

Before opening a pull request also run:

```bash
omarchy plugin validate .
```

## Manual test plan

Some behaviour can only be checked on a live desktop: the popup's look, the pinch gesture, and everything that needs two monitors. The rows below are the plan used before each release. Expected values assume this settings block, which gives bigger steps and a high-contrast popup:

```lua
omarchy_magnifier = {
  preset_zoom = 6,
  step = 2,
  side_buttons = true,
  osd_style = { background = "#000000", text = "#ffffff", border = "#ffff00" },
}
```

Sections 1 to 3, 7, 8 and 10 need one monitor (10.6 needs two). Section 4 needs a touchpad. Sections 5 and 6 need two monitors.

### 1. Zoom keys and buttons (single monitor is enough)

| # | Do this | Expect |
|---|---|---|
| 1.1 | Ctrl + Alt + scroll up, three notches | 300%, 500%, 700%; popup shows each value beside the pointer |
| 1.2 | Ctrl + Alt + scroll down, back down | steps of 200% down to 100%, popup each time |
| 1.3 | Keep scrolling up past 900% | stops at 1000%, never higher |
| 1.4 | Keep scrolling down past 100% | stays at 100%, never below |
| 1.5 | Ctrl + Alt + Z | jumps straight to 600% |
| 1.6 | Ctrl + Alt + X | back to 100% |
| 1.7 | Super + front side button (mouse:276) | 600% |
| 1.8 | Super + back side button (mouse:275) | 100% |
| 1.9 | Super + Ctrl + Z (Omarchy's own key) | zoom +100% as before, and the new level is kept across a reload |
| 1.10 | Super + Ctrl + Alt + Z (Omarchy reset) | 100% |
| 1.11 | Super + K | all Magnifier entries are listed with descriptions (twelve with the settings above) |
| 1.12 | `omarchy-magnifier zoom set 3`, `in`, `out`, `toggle`, `off`, `status` | each does what it says; status prints the factor |
| 1.13 | Ctrl + Alt + = three times, then Ctrl + Alt + - | 300%, 500%, 700%, then 500%; same clamps as the wheel |
| 1.14 | In a browser at page zoom 100%, three fast notches of Ctrl + Alt + scroll up | magnifier steps three times; the page zoom stays 100% (`hyprctl getoption binds:scroll_event_delay` reports 0) |

### 2. Popup (OSD)

| # | Do this | Expect |
|---|---|---|
| 2.1 | Any zoom change | black card, white bold percentage, yellow border, to the right of the pointer, gone after 1.2 s |
| 2.2 | Zoom at 700% or more | card stays readable and small, not blown up to a quarter of the screen |
| 2.3 | Pointer near the right edge, then zoom | card flips to the left of the pointer |
| 2.4 | Pointer near the top or bottom edge, then zoom | card stays fully on screen |
| 2.5 | Click where the card is while it shows | click reaches the window underneath |
| 2.6 | Remove the osd_style colours from the block, `hyprctl reload`, zoom | card uses the theme colours (on another theme they differ from black/white/yellow) |
| 2.7 | `omarchy-shell magnifier ping` | `ok` |

### 3. Zoom survives reloads

| # | Do this | Expect |
|---|---|---|
| 3.1 | Zoom to 300%, run `hyprctl reload` | still 300%, no popup |
| 3.2 | Zoom to 300%, change theme with Super + Ctrl + Shift + Space | still 300% after the theme applies |
| 3.3 | Zoom to 300%, run `omarchy restart shell` | still 300%; popup works again afterwards |
| 3.4 | Reboot | starts at 100% (runtime state is cleared on purpose) |

### 4. Pinch (touchpad only, laptop)

| # | Do this | Expect |
|---|---|---|
| 4.1 | Hold Super, pinch out on the touchpad | zoom increases smoothly |
| 4.2 | Pinch far in | settles at 100%, not below; within half a second the saved state matches |
| 4.3 | Pinch far out | settles at 1000% |

### 5. Monitor jump (needs two monitors)

| # | Do this | Expect |
|---|---|---|
| 5.1 | Zoom to 500% on monitor A, Super + Ctrl + scroll down | pointer and keyboard focus land on B, at its centre on the first visit, zoom 100%, popup shows 100% |
| 5.2 | Look at monitor A while on B | A still shows the same 500% view (frozen zoom), video keeps playing in it |
| 5.3 | Zoom to 300% on B, move the pointer, jump back | A at 500% at the spot you left; B keeps a frozen 300% view |
| 5.4 | Jump again | B at 300% with the pointer where you left it |
| 5.5 | Scroll up instead of down | previous monitor; with two monitors both directions wrap |
| 5.6 | `omarchy-magnifier status` while one is frozen | lists the frozen output id and zoom |
| 5.7 | `omarchy-magnifier unfreeze` | frozen monitor returns to 100% |
| 5.8 | Jump with `omarchy-magnifier jump next` / `prev` | same as the keys |

### 6. Mouse lock (needs two monitors)

| # | Do this | Expect |
|---|---|---|
| 6.1 | Log in with two monitors | pointer cannot cross from one to the other; `omarchy-magnifier lock status` says locked |
| 6.2 | `hyprctl monitors -j` | second monitor sits far to the right (x around 20000 plus the first width) |
| 6.3 | Super + Ctrl + M | notification "Mouse unlocked", pointer crosses freely, monitors back side by side |
| 6.4 | Super + Ctrl + M again | notification "Mouse locked", layout gapped again |
| 6.5 | Unlock, drag a window to the other monitor, lock | window stays on the other monitor |
| 6.6 | Unplug and replug a monitor (or dock) | re-locks on its own, frozen views dropped, no reload storm (check `journalctl` or just that the screen settles within ten seconds) |
| 6.7 | Change SCALE in the Display panel while locked | layout un-gaps; Super + Ctrl + M twice re-locks |
| 6.8 | Super + Ctrl + M with one monitor | notification "Mouse lock needs two or more monitors", nothing else changes |
| 6.9 | `omarchy update` while locked | the update does not reload Hyprland mid-transaction because of the plugin (reload guard honoured) |
| 6.10 | `omarchy-hyprland-reload-guard pause`, then `omarchy-magnifier lock off`, `lock on`, then `resume` | no reload while paused (`hyprctl monitors` keeps its layout); the resume reloads and the gap comes back |

### 7. Settings

| # | Do this | Expect |
|---|---|---|
| 7.1 | Set `step = 1`, `hyprctl reload`, scroll | 100% steps |
| 7.2 | Set `keys = { off = false }`, reload | Ctrl + Alt + X does nothing; one Magnifier bind fewer in Super + K (eleven with the settings above) |
| 7.3 | Set `side_buttons = false`, reload | two binds fewer; side buttons do nothing |
| 7.4 | Set `mouse_lock = false` on a locked two-monitor setup, reload | layout un-gaps, pointer free |
| 7.5 | Put garbage in the table (`step = "fast"`, `osd_style = 5`) | plugin still loads with defaults; no config error |
| 7.6 | Remove the whole block, reload | all Magnifier binds gone, Omarchy's own zoom keys still work |

### 8. Colour inversion

| # | Do this | Expect |
|---|---|---|
| 8.1 | Ctrl + Alt + I | every screen inverted at once; OSD says "Colours inverted" |
| 8.2 | Ctrl + Alt + I again | back to normal; OSD says "Colours normal" |
| 8.3 | Invert, then `hyprctl reload` | still inverted |
| 8.4 | Invert, zoom to 300%, scroll around | inverted and magnified together, no flicker or patchwork |
| 8.5 | Two monitors: invert, magnify A, jump to B | A stays frozen and inverted, B inverted |
| 8.6 | `omarchy-magnifier invert status` and `status` | report inverted / normal |
| 8.7 | Reboot | starts normal |
| 8.8 | Set `invert = false`, reload while inverted | colours return to normal and Ctrl + Alt + I does nothing |

### 9. Install, uninstall, coexistence

| # | Do this | Expect |
|---|---|---|
| 9.1 | `install.sh` twice | second run reports everything already present, no duplicate block |
| 9.2 | `install.sh --uninstall` then `install.sh` | `hyprland.lua` identical to before, plugin back |
| 9.3 | `omarchy plugin validate ~/.config/omarchy/plugins/jpdoesdev.magnifier` | exit 0 |
| 9.4 | Install another plugin that sets a screen shader (for example a per-window inversion plugin) while a monitor is frozen | one notification that another shader is active; the plugin's invert and frozen zoom step aside |
| 9.5 | `tests/run` in the checkout | every test file passes |
| 9.6 | `install.sh --uninstall`, then `install.sh` on a `hyprland.lua` that has `require("hypr.desktops")` | the block lands above that line (and above its comment); no "Magnifier plugin is not loaded" notification after the reload |
| 9.7 | `omarchy-magnifier doctor` | prints config errors (or none), runtime Lua errors from the log (or none), the bind count and the status; the folder it names is mode `700` with files of mode `600` and holds `configerrors.txt`, `hyprland-*.log`, `binds.txt` (magnifier binds only), `monitors.json` (no `serial`) and the state files; no notification history unless `--with-notifications` is given |

### 10. Lock screen

| # | Do this | Expect |
|---|---|---|
| 10.1 | Zoom to the preset, then Super + Ctrl + L | the lock screen is at 100% within a moment of appearing |
| 10.2 | Unlock | the zoom from before the lock is back, at the same spot, with no popup |
| 10.3 | At the lock screen: Ctrl + Alt + Z, Ctrl + Alt + = | nothing happens (zoom-in keys are off while locked) |
| 10.4 | `lock_screen_reset = false`, reload, zoom in, lock, then Ctrl + Alt + X at the lock screen | the lock screen comes up magnified; the key zooms it out |
| 10.5 | Zoom in and leave the machine until the idle lock fires | the lock screen is at 100% when you come back; unlock restores the zoom |
| 10.6 | Two monitors: magnify A, jump to B, lock | neither monitor shows a magnified lock screen; after the unlock A is frozen again |
| 10.7 | Invert, lock | the lock screen is inverted and at 100% |
| 10.8 | `restore_after_unlock = false`, reload, zoom in, lock, unlock | stays at 100%; `omarchy-magnifier status` shows no frozen monitor |
| 10.9 | While locked: `omarchy-shell magnifier lock` over ssh; again after the unlock | `"locked":true,"delivered":"true"`, then `"locked":false,"delivered":"false"` |
