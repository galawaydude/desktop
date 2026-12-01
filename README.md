# desktop

My desktop, so a new machine can look and behave like this one: a floating island in the middle of a clear bar, a control centre under it, and wallpaper changes drawn by a shader.

It is a set of shell plugins plus a little config. They run on [Omarchy](https://omarchy.org) 4.5.0 or later (Hyprland 0.56) and change nothing in the system's own files.

## What is in it

| Piece | Where | What it does |
|---|---|---|
| Island | `plugins/galawaydude.island` | Paints one pill behind the centre of the bar and keeps it centred, so the group opens from its middle. Shows a cover and bars that follow the sound while something plays. |
| Control centre | `plugins/galawaydude.indicators` | Click the clock: a card with the player, every indicator as a tile, and a calendar with the year's progress. Hovering the island still slides the indicators out. |
| Clock | `plugins/galawaydude.clock` | Omarchy's clock, with left click opening the control centre. |
| Wallpaper transitions | `plugins/galawaydude.background` | Omarchy's background plugin with the reveal replaced by two shader transitions: pixel colonies eating through the old wallpaper, and an outline drawn around the wallpaper's character. |
| Alarm | `plugins/galawaydude.alarm`, `alarm/` | A daily alarm that wakes the laptop from suspend, with a prompt to set it. |
| Symbols | `plugins/galawaydude.symbols` | Super+Ctrl+M: search and type Greek letters and math symbols. |
| Clipboard | `plugins/galawaydude.clipboard` | Omarchy's clipboard history, reworked; replaces `omarchy.clipboard`. |
| wallpaper-add | `bin/wallpaper-add` | Adds wallpapers to the current theme and makes their outline maps (`-s` to switch to it, `--all` for every wallpaper without one). Names in `plugins/galawaydude.background/no-outline.txt` keep the pixel-colony transition. |
| Hyprland | `hypr/bindings.lua`, `hypr/input.lua` | Super+D overview, Super+T float that fits under the clear bar, Super+H voxtype, Super+Ctrl+M symbols, ZapFast on Super+Shift+Alt+G, omacalc size, 3-finger swipe up/down for the overview. |
| Herdr | `herdr/` | The `grouped` layout with space groups, a per-tab notepad (Ctrl+Shift+M), keys, and a theme hook so Herdr follows the Omarchy theme. |
| Packages | `packages.txt` | Extra packages on top of Omarchy; `install.sh` offers to install the missing ones. |
| Layout | `config/shell.json` | Which widget sits where on the bar, and the clear bar background. |

Five more plugins are used but live in their own repos, and `install.sh` clones them: [omarchy-overview](https://github.com/galawaydude/omarchy-overview), [omarchy-sysmon](https://github.com/galawaydude/omarchy-sysmon), [omarchy-timer](https://github.com/galawaydude/omarchy-timer), [omarchy-key-promoter](https://github.com/ForrestKnight/omarchy-key-promoter) and [omarchy-lock-explorer](https://github.com/SirJul1337/omarchy-lock-explorer).

Themes, wallpapers, their ready-made outline maps and the exact bar config live in a private repo, `desktop-assets`. `install.sh` clones it when `gh` is signed in; without it you get the public `config/shell.json` and no themes.

## Install

```sh
git clone https://github.com/galawaydude/desktop
cd desktop
./install.sh        # ./install.sh -n only says what it would do
```

Anything it replaces is kept: plugins go to `~/.config/omarchy/plugin-backups/`, and `shell.json` stays beside the new one with a `.bak.<time>` suffix. When it finishes it lists the two things it leaves to you: the alarm's one-time root setup, and making outline maps.

The plugin ids start with `galawaydude.`, and `config/shell.json` refers to them by that name, so they keep that name whatever the user on the new machine is called.

## Not in the repo

- **Wallpapers, themes and outline maps.** In the private `desktop-assets` repo (see above). Run `wallpaper-add --all` for any wallpaper still without a map.
- **Machine-specific settings.** Monitor scale (`hypr/monitors.lua`), the Intel video driver line in `hypr/hyprland.lua`, the CPU power cap and SSH/Tailscale setup are per machine and left out.
- **Alarm sounds.** The fallback ring is generated at install; a custom one goes at `~/.config/alarm/sound`.

## Things worth knowing

- **The bars use `cava`.** With it installed (`omarchy pkg add cava`) they follow the audio, and it only runs while something is playing. Without it they fall back to a plain animation.
- **Media has to be heard to count.** A player only shows in the island and the control centre once its app has had an audio stream open for a second, which keeps a browser's silent hover previews out.

- **Edits need a shell restart.** After changing a plugin file, run `omarchy restart shell`; the running shell keeps the old code otherwise.
- **The island reads the bar's structure.** It finds the centre of Omarchy's bar by its shape. If a future Omarchy rearranges the bar, the pill stops being drawn until the plugin is adjusted; the widgets themselves keep working.
- **Copied plugins do not follow Omarchy.** The clock, background and indicators are copies of Omarchy's own, so Omarchy's later fixes to those do not reach them.
- **Island settings** go on its entry in `shell.json`: `centred` (default true), `sidePills` (pills behind the left and right ends too), `inset`, `padding`. On the indicators entry, `hoverReveal: false` turns the hover slide off.

## Credits and licence

The wallpaper transitions are from [pocket-dots](https://github.com/diegoMalagrida/pocket-dots) by Diego Malagrida: `shaders/wallfx.frag` is his file unmodified, and `make-maps.py` and `make-outline.py` are adapted from his `wallfx` script. The island's look is after his notch; none of that code is his.

The clock, background and indicators plugins are derived from Omarchy's own (MIT).

Because the transition code is GPL-3.0, this repository is distributed under GPL-3.0; see `LICENSE`.
