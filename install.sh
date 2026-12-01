#!/bin/bash
# Puts this desktop onto a machine: the shell plugins, the bar layout, the
# Hyprland overrides, Herdr's mods, the alarm, and (from the private
# desktop-assets repo, when gh can reach it) themes, wallpapers and outline maps.
# Anything it would overwrite is kept beside it with a .bak.<time> suffix.
# Run it again any time; it is safe to repeat.
#
#   ./install.sh        install everything
#   ./install.sh -n     only say what it would do

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
stamp=$(date +%s)
dry=0
[[ ${1:-} == "-n" ]] && dry=1

say() { printf '%s\n' "$*"; }
run() {
  if ((dry)); then say "  would run: $*"; else "$@"; fi
}

command -v omarchy >/dev/null || { say "This needs Omarchy (the omarchy command was not found)."; exit 1; }

plugins=$HOME/.config/omarchy/plugins
config=$HOME/.config/omarchy/shell.json

# Keep whatever is already at a path before something replaces it.
keep() {
  [[ -e $1 || -L $1 ]] || return 0
  say "  keeping the existing $(basename "$1") as $(basename "$1").bak.$stamp"
  run mv "$1" "$1.bak.$stamp"
}

say "Plugins from this repo"
run mkdir -p "$plugins"
for dir in "$here"/plugins/*/; do
  name=$(basename "$dir")
  say "  $name"
  # Outline maps are made per wallpaper on each machine; keep any that exist.
  saved=""
  if [[ $name == galawaydude.background && -d $plugins/$name/outline ]] && ((!dry)); then
    saved=$(mktemp -d)
    cp -r "$plugins/$name/outline/." "$saved/"
  fi
  # Out of the plugins folder: left there, the shell would load the old copy
  # as a second plugin with the same id.
  if [[ -e $plugins/$name ]]; then
    say "    keeping the existing one in ~/.config/omarchy/plugin-backups/$name.$stamp"
    run mkdir -p "$HOME/.config/omarchy/plugin-backups"
    run mv "$plugins/$name" "$HOME/.config/omarchy/plugin-backups/$name.$stamp"
  fi
  run cp -r "$dir" "$plugins/$name"
  if [[ -n $saved ]]; then
    cp -r "$saved/." "$plugins/$name/outline/"
    rm -rf "$saved"
  fi
done

say "Plugins that live in their own repos"
while read -r name url; do
  if [[ -d $plugins/$name ]]; then
    say "  $name is already there"
  else
    say "  $name from $url"
    run git clone --quiet "$url" "$plugins/$name"
  fi
done <<'EOF'
fkcodes.key-promoter https://github.com/ForrestKnight/omarchy-key-promoter.git
galawaydude.overview https://github.com/galawaydude/omarchy-overview.git
galawaydude.sysmon https://github.com/galawaydude/omarchy-sysmon.git
galawaydude.timer https://github.com/galawaydude/omarchy-timer.git
io.github.sirjul1337.lock-explorer https://github.com/SirJul1337/omarchy-lock-explorer.git
EOF

say "Extra packages (packages.txt)"
pkgs=$(grep -v '^\s*#' "$here/packages.txt" | grep -v '^\s*$' || true)
missing=()
for p in $pkgs; do pacman -Qq "$p" &>/dev/null || missing+=("$p"); done
if ((${#missing[@]} == 0)); then
  say "  all there"
elif ((dry)); then
  say "  would offer to install: ${missing[*]}"
else
  say "  missing: ${missing[*]}"
  read -r -p "  Install them now? [y/N] " answer </dev/tty || answer=n
  if [[ $answer == [yY]* ]]; then
    for p in "${missing[@]}"; do
      omarchy pkg add "$p" || yay -S --needed --noconfirm "$p" || say "  could not install $p, skipping"
    done
  fi
fi

say "Themes, wallpapers and outline maps (private desktop-assets repo)"
assets=$HOME/Projects/desktop-assets
if [[ ! -d $assets/.git ]] && command -v gh >/dev/null && gh auth status &>/dev/null; then
  run mkdir -p "$HOME/Projects"
  run gh repo clone galawaydude/desktop-assets "$assets" -- --quiet || true
fi
if [[ -d $assets/themes ]]; then
  run mkdir -p "$HOME/.config/omarchy/themes" "$HOME/.config/omarchy/backgrounds" \
    "$plugins/galawaydude.background/outline" "$HOME/.cache/omarchy-wallfx/masks"
  run cp -r "$assets/themes/." "$HOME/.config/omarchy/themes/"
  run cp -r "$assets/backgrounds/." "$HOME/.config/omarchy/backgrounds/"
  run cp -r "$assets/outline/." "$plugins/galawaydude.background/outline/"
  run cp -r "$assets/wallfx-notes/." "$HOME/.cache/omarchy-wallfx/masks/"
  shell_src=$assets/config/shell.json
else
  say "  not available (sign in with: gh auth login, then run this again)"
  shell_src=$here/config/shell.json
fi

say "Bar layout and shell settings"
if [[ -e $config ]] && ! cmp -s "$shell_src" "$config"; then keep "$config"; fi
run cp "$shell_src" "$config"

say "wallpaper-add"
run mkdir -p "$HOME/.local/bin"
run install -m 755 "$here/bin/wallpaper-add" "$HOME/.local/bin/wallpaper-add"

say "Hyprland overrides (bindings, touchpad gesture)"
for f in bindings.lua input.lua; do
  dest=$HOME/.config/hypr/$f
  if [[ -e $dest ]] && cmp -s "$here/hypr/$f" "$dest"; then continue; fi
  keep "$dest"
  run cp "$here/hypr/$f" "$dest"
done

say "Herdr (grouped spaces, notepad, keys, theme that follows Omarchy)"
herdr=$HOME/.config/herdr-app
run mkdir -p "$herdr/mods" "$herdr/layouts" "$herdr/themes" "$HOME/.config/omarchy/hooks/theme-set.d"
for dir in "$here"/herdr/mods/*/; do
  run mkdir -p "$herdr/mods/$(basename "$dir")"
  run cp -r "$dir." "$herdr/mods/$(basename "$dir")/"
done
run cp "$here/herdr/layouts/grouped.json" "$herdr/layouts/grouped.json"
if [[ -e $herdr/keys.json ]] && ! cmp -s "$here/herdr/keys.json" "$herdr/keys.json"; then keep "$herdr/keys.json"; fi
run cp "$here/herdr/keys.json" "$herdr/keys.json"
run install -m 755 "$here/herdr/hooks/20-herdr-theme" "$HOME/.config/omarchy/hooks/theme-set.d/20-herdr-theme"
if ((!dry)); then
  python3 - "$herdr" <<'PY2'
import json, os, sys
d = sys.argv[1]
for name, key, value in (("shared.json", "layout", "grouped"), ("settings.json", "theme", "omarchy")):
    path = os.path.join(d, name)
    try: data = json.load(open(path))
    except Exception: data = {}
    data[key] = value
    json.dump(data, open(path, "w"), indent=2)
PY2
  "$HOME/.config/omarchy/hooks/theme-set.d/20-herdr-theme" || true
fi

say "Alarm"
run mkdir -p "$HOME/.local/bin" "$HOME/.local/share/alarm/root" "$HOME/.config/alarm"
for script in alarm alarm-ring alarm-wake; do
  run install -m 755 "$here/alarm/bin/$script" "$HOME/.local/bin/$script"
done
run install -m 644 "$here/alarm/root/alarm-apply" "$HOME/.local/share/alarm/root/alarm-apply"
if [[ ! -e $HOME/.config/alarm/time ]]; then
  say "  starting with the alarm off at 05:00"
  ((dry)) || printf '#05:00\n' >"$HOME/.config/alarm/time"
fi
# The fallback ring is a plain beep pattern, made here rather than shipped.
if [[ ! -e $HOME/.local/share/alarm/beeps.ogg ]]; then
  if command -v ffmpeg >/dev/null; then
    say "  making the fallback ring"
    run ffmpeg -loglevel error -y -f lavfi \
      -i "sine=frequency=880:duration=12,volume='if(lt(mod(t,1),0.5),1,0)':eval=frame" \
      -c:a libopus "$HOME/.local/share/alarm/beeps.ogg"
  else
    say "  ffmpeg is missing, so there is no fallback ring: put a sound at ~/.config/alarm/sound"
  fi
fi

command -v cava >/dev/null || say "Note: cava is not installed, so the island's bars will not follow the audio (omarchy pkg add cava)."

say "Restarting the shell"
run omarchy restart shell

cat <<'EOF'

Done. Left to you:

  1. The alarm needs its one-time root setup (it asks for your password):
       alarm install

  2. Outline maps came from desktop-assets. For any wallpaper without one
     (new wallpapers, or if the assets repo wasn't available):
       wallpaper-add --all
     About half a minute and 8 to 9 GB of memory per image; run it idle.
     New wallpapers from now on:  wallpaper-add -s IMAGE

  3. Pick your theme (Omarchy menu > Style > Theme) so the wallpapers show up.

  4. Restart Herdr if it was open, so it picks up the grouped layout.
EOF
