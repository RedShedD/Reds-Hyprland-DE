#!/bin/bash
# Small status snippets for hyprlock labels.
# Usage: hyprlock-status.sh status|media
# Every call must exit quickly: hyprlock blocks while a label command runs.

ICON_BAT=$'\U000F0079'          # 󰁹
ICON_BAT_CHARGING=$'\U000F0084' # 󰂄
ICON_WIFI_OFF=$'\U000F092E'     # 󰤮
WIFI_ICONS=($'\U000F092F' $'\U000F091F' $'\U000F0922' $'\U000F0925' $'\U000F0928') # 󰤯 󰤟 󰤢 󰤥 󰤨
ICON_PLAYING=$'\U000F040A'      # 󰐊
ICON_PAUSED=$'\U000F03E4'       # 󰏤

ACCENT='#00B3FE'
MUTED='#888888'

escape() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

battery() {
    bat=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -n1)
    [ -z "$bat" ] && return
    cap=$(cat "$bat/capacity")
    status=$(cat "$bat/status")
    if [ "$status" = "Discharging" ]; then
        color=$MUTED
        [ "$cap" -le 30 ] && color='#ffff00'
        [ "$cap" -le 15 ] && color='#ff0000'
        echo "<span foreground='$color'>$ICON_BAT</span> $cap%"
    else
        echo "<span foreground='$ACCENT'>$ICON_BAT_CHARGING</span> $cap%"
    fi
}

network() {
    # /proc/net/wireless instead of nmcli: no dbus round trip, so the first label update
    # doesn't compete with hyprlock's startup. Link quality is reported out of 70.
    read -r _ _ link _ < <(awk 'NR > 2 && $1 ~ /:$/ {print; exit}' /proc/net/wireless)
    signal=$(( ${link%.} * 100 / 70 ))
    if [ -z "$link" ] || [ "$signal" -le 0 ]; then
        echo "<span foreground='$MUTED'>$ICON_WIFI_OFF</span>"
        return
    fi
    [ "$signal" -gt 100 ] && signal=100
    idx=$(( signal / 21 )); [ "$idx" -gt 4 ] && idx=4
    echo "<span foreground='$MUTED'>${WIFI_ICONS[$idx]}</span> $signal%"
}

media() {
    status=$(playerctl status 2>/dev/null) || return
    [ "$status" = "Stopped" ] && return
    text=$(playerctl metadata --format '{{artist}} - {{title}}' 2>/dev/null | sed 's/^ - //' | cut -c1-50 | escape)
    [ -z "$text" ] && return
    icon=$ICON_PAUSED; [ "$status" = "Playing" ] && icon=$ICON_PLAYING
    echo "<span foreground='$ACCENT'>$icon</span>  $text"
}

case "$1" in
    status) echo "$(network)   $(battery)" ;;
    media)  media ;;
    *)      echo "usage: $0 status|media" >&2; exit 1 ;;
esac
