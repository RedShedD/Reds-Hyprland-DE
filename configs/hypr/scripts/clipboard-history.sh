#!/bin/bash
# Clipboard history picker (Super+V). Newest entry first; the picked entry is
# put back on the clipboard, paste it with Ctrl+V. Images are shown with a
# small preview.
# History is recorded by `wl-paste --watch cliphist store` (autostart in
# hyprland.lua). Position and size of the wofi window come from the keybind's
# exec rules in hyprland.lua.
#
# wofi only sees display lines and reports the picked line number
# (dmenu-print_line_num, 0-based), which maps back to cliphist's line, so each
# cliphist entry must become exactly one display line, in order. The common
# `--pre-display-cmd "echo '%s' | cut -f 2"` is avoided on purpose: it shows
# entries containing a ' as empty lines. print_line_num also turns off wofi's
# dmenu cache, which would otherwise reorder entries by how often they were
# picked instead of newest first.

PREVIEW_SIZE=64   # px, longest side of an image preview
PREVIEW_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/cliphist-previews"
AUTO_PASTE=true   # paste the picked entry into the window that was focused
# Window classes that paste with Ctrl+Shift+V instead of Ctrl+V.
TERMINALS="kitty Alacritty foot footclient org.wezfurlong.wezterm com.mitchellh.ghostty xterm XTerm"

# Super+V toggles: if the clipboard list is already open, just close it. Otherwise
# close any other wofi (the app launcher) so the two never stack.
# (wofi exits 0 with no output when killed, which the instance that opened it
# treats as "nothing picked".)
pkill -f '^wofi --dmenu --prompt Clipboard' && exit 0

# The window that had focus when Super+V was pressed gets the paste. Read before
# wofi opens; not the app launcher, which is closed right below.
read -r target_addr target_class < <(hyprctl repl \
    'local w = hl.get_active_window(); return w and (w.address .. " " .. w.class) or ""')
[ "$target_class" = wofi ] && target_addr=""

pkill -x wofi

if ! command -v cliphist >/dev/null; then
    hyprctl notify 3 5000 0 "Clipboard history needs cliphist: sudo pacman -S cliphist"
    exit 1
fi

list=$(cliphist list)
[ -z "$list" ] && exit 0

mkdir -p "$PREVIEW_DIR"
zwsp=$'​'

# One display line per cliphist line. Image entries ("[[ binary data 186 KiB png
# 1310x1170 ]]") become wofi image escapes "img:<file>:text:<label>"; the image is
# decoded once into PREVIEW_DIR and reused while it stays in the history.
display=$(
    while IFS=$'\t' read -r id preview; do
        if [[ $preview =~ ^\[\[\ binary\ data\ (.+)\ (png|jpeg|jpg|gif|bmp|webp)\ ([0-9]+x[0-9]+)\ \]\]$ ]]; then
            file="$PREVIEW_DIR/$id.${BASH_REMATCH[2]}"
            [ -s "$file" ] || cliphist decode "$id" > "$file"
            printf 'img:%s:text:%s %s (%s)\n' "$file" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}" "${BASH_REMATCH[1]}"
        else
            # With images enabled wofi treats a leading "img:" or "text:" as an
            # escape; a zero-width space in front keeps such text as it is.
            case $preview in img:* | text:*) preview="$zwsp$preview" ;; esac
            printf '%s\n' "$preview"
        fi
    done <<< "$list"
)

# Drop previews of images that are no longer in the history.
ids=" $(cut -f 1 <<< "$list" | tr '\n' ' ')"
for file in "$PREVIEW_DIR"/*; do
    [ -e "$file" ] || continue
    id=$(basename "$file"); id=${id%.*}
    [[ $ids == *" $id "* ]] || rm -f "$file"
done

line=$(printf '%s\n' "$display" |
    wofi --dmenu --prompt "Clipboard" --define dmenu-print_line_num=true \
         --define allow_images=true --define image_size=$PREVIEW_SIZE \
         --define single_click=true \
         --width 600 --height 300) || exit 0
[ -z "$line" ] && exit 0

sed -n "$((line + 1))p" <<< "$list" | cliphist decode | wl-copy

# Paste: focus the remembered window again, then send it the paste shortcut.
# The focus is needed, not just a key sent to the window: Wayland hands the
# clipboard contents only to the focused window, so an unfocused one would
# receive Ctrl+V but have nothing to paste.
if [ "$AUTO_PASTE" = true ] && [[ $target_addr =~ ^0x[0-9a-f]+$ ]]; then
    mods=CTRL
    [[ " $TERMINALS " == *" $target_class "* ]] && mods="CTRL SHIFT"
    hyprctl eval "hl.dispatch(hl.dsp.focus({ window = 'address:$target_addr' }))
        hl.dispatch(hl.dsp.send_shortcut({ mods = '$mods', key = 'v', window = 'address:$target_addr' }))" >/dev/null
fi
