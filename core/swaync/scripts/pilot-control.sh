#!/usr/bin/env bash

# Session-local manual Presentation Mode state (XDG_RUNTIME_DIR; never repo/~/.config).
# Presence of the file == manual mode enabled; it disappears at session end.
PRESENTATION_STATE_FILE="${PRESENTATION_STATE_FILE:-${XDG_RUNTIME_DIR:-/tmp}/hypr-presentation-mode.${UID:-0}.state}"

case "$1" in
    wifi)
        if [[ "${SWAYNC_TOGGLE_STATE:-}" == "true" ]]; then
            nmcli radio wifi on
        elif [[ "${SWAYNC_TOGGLE_STATE:-}" == "false" ]]; then
            nmcli radio wifi off
        elif [[ "$(nmcli radio wifi)" == *"enabled"* ]]; then
            nmcli radio wifi off
        else
            nmcli radio wifi on
        fi
        ;;
    wifi-status)
        [[ "$(nmcli radio wifi 2>/dev/null)" == *"enabled"* ]] && echo true || echo false
        ;;
    bluetooth)
        if [[ "${SWAYNC_TOGGLE_STATE:-}" == "true" ]]; then
            rfkill unblock bluetooth 2>/dev/null || true
            sleep 0.2
            bluetoothctl power on >/dev/null 2>&1 || true
        elif [[ "${SWAYNC_TOGGLE_STATE:-}" == "false" ]]; then
            bluetoothctl power off >/dev/null 2>&1 || true
            rfkill block bluetooth 2>/dev/null || true
        elif [[ "$(rfkill list bluetooth)" == *"Soft blocked: yes"* ]] || ! (bluetoothctl show 2>/dev/null | grep -q "Powered: yes"); then
            rfkill unblock bluetooth 2>/dev/null || true
            sleep 0.2
            bluetoothctl power on >/dev/null 2>&1 || true
        else
            bluetoothctl power off >/dev/null 2>&1 || true
            rfkill block bluetooth 2>/dev/null || true
        fi
        ;;
    bt-status)
        if command -v bluetoothctl >/dev/null 2>&1; then
            bluetoothctl show 2>/dev/null | grep -q "Powered: yes" && echo true || echo false
        else
            bt_state=$(rfkill list bluetooth 2>/dev/null)
            [[ -n "$bt_state" && "$bt_state" != *"Soft blocked: yes"* ]] && echo true || echo false
        fi
        ;;
    sunset)
        # Respect the effective hyprsunset.conf (host override wins over the
        # shipped default). Fall back to a warm 4500K if nothing is configured.
        SUNSET_ARGS="-t 4500"
        HYPRSUNSET_CONF="$HOME/.config/hypr/hyprsunset.conf"
        if [ -f "$HYPRSUNSET_CONF" ]; then
            conf_temp=$(sed -n 's/^[[:space:]]*temperature[[:space:]]*=[[:space:]]*\([0-9]*\).*/\1/p' "$HYPRSUNSET_CONF" 2>/dev/null | tail -n1)
            conf_gamma=$(sed -n 's/^[[:space:]]*gamma[[:space:]]*=[[:space:]]*\([0-9.]*\).*/\1/p' "$HYPRSUNSET_CONF" 2>/dev/null | tail -n1)
            [ -n "$conf_temp" ] && SUNSET_ARGS="-t $conf_temp"
            if [ -n "$conf_gamma" ]; then
                # hyprsunset CLI gamma is a percentage; the conf may store a
                # 0-1 fraction (e.g. 0.8) or a percent (e.g. 80). Normalize to %.
                conf_gamma_pct=$(awk -v g="$conf_gamma" 'BEGIN { if (g + 0 <= 1.0) printf "%d", g * 100; else printf "%d", g }')
                [ -n "$conf_gamma_pct" ] && SUNSET_ARGS="$SUNSET_ARGS -g $conf_gamma_pct"
            fi
        fi
        export SUNSET_ARGS
        if [[ "${SWAYNC_TOGGLE_STATE:-}" == "true" ]]; then
            (
                nohup bash -c '
                    STATE_FILE="/tmp/hypr-sunset.active"
                    pkill -x hyprsunset 2>/dev/null
                    while pgrep -u "$UID" -x hyprsunset >/dev/null; do sleep 0.05; done
                    hyprctl dispatch "hl.dsp.exec_cmd(\"hyprsunset $SUNSET_ARGS\")" >/dev/null 2>&1
                    touch "$STATE_FILE"
                    sleep 0.25
                    notify-send -a "Night Light" -u low -i "weather-clear-night" -h string:x-canonical-private-synchronous:sys-sunset "Night Light" "Engaged 🌙" 2>/dev/null
                ' </dev/null >/dev/null 2>&1 &
            )
        elif [[ "${SWAYNC_TOGGLE_STATE:-}" == "false" ]]; then
            (
                nohup bash -c '
                    STATE_FILE="/tmp/hypr-sunset.active"
                    pkill -x hyprsunset 2>/dev/null
                    while pgrep -u "$UID" -x hyprsunset >/dev/null; do sleep 0.05; done
                    hyprctl dispatch "hl.dsp.exec_cmd(\"hyprsunset\")" >/dev/null 2>&1
                    rm -f "$STATE_FILE"
                    sleep 0.25
                    notify-send -a "Night Light" -u low -i "weather-clear" -h string:x-canonical-private-synchronous:sys-sunset "Night Light" "Disabled (Schedule Restored) ☀️" 2>/dev/null
                ' </dev/null >/dev/null 2>&1 &
            )
        else
            (
                nohup bash -c '
                    STATE_FILE="/tmp/hypr-sunset.active"
                    pid=$(pgrep -u "$UID" -x hyprsunset 2>/dev/null | head -n1)
                    if [[ -f "$STATE_FILE" ]] || { [[ -n "$pid" ]] && tr "\0" " " < "/proc/$pid/cmdline" | grep -q -- "-t"; }; then
                        pkill -x hyprsunset 2>/dev/null
                        while pgrep -u "$UID" -x hyprsunset >/dev/null; do sleep 0.05; done
                        hyprctl dispatch "hl.dsp.exec_cmd(\"hyprsunset\")" >/dev/null 2>&1
                        rm -f "$STATE_FILE"
                        sleep 0.25
                        notify-send -a "Night Light" -u low -i "weather-clear" -h string:x-canonical-private-synchronous:sys-sunset "Night Light" "Disabled (Schedule Restored) ☀️" 2>/dev/null
                    else
                        pkill -x hyprsunset 2>/dev/null
                        while pgrep -u "$UID" -x hyprsunset >/dev/null; do sleep 0.05; done
                        hyprctl dispatch "hl.dsp.exec_cmd(\"hyprsunset $SUNSET_ARGS\")" >/dev/null 2>&1
                        touch "$STATE_FILE"
                        sleep 0.25
                        notify-send -a "Night Light" -u low -i "weather-clear-night" -h string:x-canonical-private-synchronous:sys-sunset "Night Light" "Engaged 🌙" 2>/dev/null
                    fi
                ' </dev/null >/dev/null 2>&1 &
            )
        fi
        ;;
    sunset-status)
        STATE_FILE="/tmp/hypr-sunset.active"
        pid=$(pgrep -u "$UID" -x hyprsunset 2>/dev/null | head -n1)
        if [[ -f "$STATE_FILE" ]] || { [[ -n "$pid" ]] && tr "\0" " " < "/proc/$pid/cmdline" | grep -q -- "-t"; }; then
            echo true
        else
            echo false
        fi
        ;;
    gamemode)
        if [[ "${SWAYNC_TOGGLE_STATE:-}" == "true" ]]; then
            (nohup ~/.config/hypr/scripts/gamemode.sh --enable </dev/null >/dev/null 2>&1 &)
        elif [[ "${SWAYNC_TOGGLE_STATE:-}" == "false" ]]; then
            (nohup ~/.config/hypr/scripts/gamemode.sh --disable </dev/null >/dev/null 2>&1 &)
        else
            (nohup ~/.config/hypr/scripts/gamemode.sh --toggle </dev/null >/dev/null 2>&1 &)
        fi
        ;;
    gamemode-status)
        ~/.config/hypr/scripts/gamemode.sh --check
        ;;
    mute)
        # Decouple from SwayNC's thread: a synchronous notify-send during the
        # button callback can crash/restart SwayNC (same class as gamemode).
        (nohup ~/.config/swaync/scripts/volume.sh mute </dev/null >/dev/null 2>&1 &)
        ;;
    mute-status)
        ~/.config/swaync/scripts/volume.sh mute-status
        ;;
    presentation-mode)
        # Manual override only; the media watcher (sole inhibitor owner) reads
        # this session-local flag and combines it with MPRIS playback.
        if [[ "${SWAYNC_TOGGLE_STATE:-}" == "true" ]]; then
            mkdir -p "$(dirname "$PRESENTATION_STATE_FILE")" && : > "$PRESENTATION_STATE_FILE"
        elif [[ "${SWAYNC_TOGGLE_STATE:-}" == "false" ]]; then
            rm -f "$PRESENTATION_STATE_FILE"
        elif [ -f "$PRESENTATION_STATE_FILE" ]; then
            rm -f "$PRESENTATION_STATE_FILE"
        else
            mkdir -p "$(dirname "$PRESENTATION_STATE_FILE")" && : > "$PRESENTATION_STATE_FILE"
        fi
        # Decoupled + delayed feedback toast: a notify-send delivered while
        # SwayNC is still finishing the tile callback can crash/restart it
        # (same class as the old game-mode/night-light crashes). The short
        # sleep lets the callback/child-watch settle first.
        if [ -f "$PRESENTATION_STATE_FILE" ]; then
            (nohup bash -c 'sleep 0.25; exec notify-send -a "Presentation Mode" -u low -i "video-display" -h string:x-canonical-private-synchronous:sys-presentation "Presentation Mode" "Enabled — idle inhibited"' </dev/null >/dev/null 2>&1 &)
        else
            (nohup bash -c 'sleep 0.25; exec notify-send -a "Presentation Mode" -u low -i "video-display" -h string:x-canonical-private-synchronous:sys-presentation "Presentation Mode" "Disabled — idle restored"' </dev/null >/dev/null 2>&1 &)
        fi
        ;;
    presentation-mode-status)
        # Reports the MANUAL override only (not combined MPRIS state).
        [ -f "$PRESENTATION_STATE_FILE" ] && echo true || echo false
        ;;
    mic-mute)
        # mic.sh owns microphone changes (notification + hardware mute LED).
        # SWAYNC_TOGGLE_STATE=true => muted, false => unmuted, else toggle.
        if [[ "${SWAYNC_TOGGLE_STATE:-}" == "true" ]]; then
            (nohup ~/.config/hypr/scripts/mic.sh mute </dev/null >/dev/null 2>&1 &)
        elif [[ "${SWAYNC_TOGGLE_STATE:-}" == "false" ]]; then
            (nohup ~/.config/hypr/scripts/mic.sh unmute </dev/null >/dev/null 2>&1 &)
        else
            (nohup ~/.config/hypr/scripts/mic.sh toggle </dev/null >/dev/null 2>&1 &)
        fi
        ;;
    mic-mute-status)
        ~/.config/hypr/scripts/mic.sh status
        ;;
esac