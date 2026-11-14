#!/bin/bash
# Puts this Omarchy setup onto a machine: the plugins, the theme colours, the
# bar layout and the alarm. Anything it would overwrite is kept beside it with
# a .bak.<time> suffix. Run it again any time; it is safe to repeat.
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
themes=$HOME/.config/omarchy/themes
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
EOF

say "Theme colours (918742)"
run mkdir -p "$themes/918742/backgrounds" "$HOME/.config/omarchy/backgrounds/918742"
for file in colors.toml icons.theme; do
  if [[ -e $themes/918742/$file ]] && ! cmp -s "$here/theme/918742/$file" "$themes/918742/$file"; then
    keep "$themes/918742/$file"
  fi
  run cp "$here/theme/918742/$file" "$themes/918742/$file"
done

say "Bar layout and shell settings"
if [[ -e $config ]] && ! cmp -s "$here/config/shell.json" "$config"; then keep "$config"; fi
run cp "$here/config/shell.json" "$config"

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

say "Restarting the shell"
run omarchy restart shell

cat <<'EOF'

Done. Three things are left to you:

  1. Wallpapers are not in this repo. Put yours in
     ~/.config/omarchy/backgrounds/918742/ and then run:  omarchy theme set 918742

  2. The alarm needs its one-time root setup (it asks for your password):
       alarm install

  3. The outline wallpaper transition needs a map per wallpaper. For each one,
     from ~/.config/omarchy/plugins/galawaydude.background:
       uv run --python 3.12 --with "rembg[cpu]" --with opencv-python-headless \
         --with numpy --with pillow make-outline.py ~/.config/omarchy/backgrounds/918742
     It downloads a 214 MB model the first time and uses 8 to 9 GB of memory
     per image, so run it when the machine is otherwise idle. Wallpapers
     without a map use the pixel-colony transition.
EOF
