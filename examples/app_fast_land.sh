#!/usr/bin/env bash
#
# Opt-in fast landing for yabai.
#
# Registered for application_front_switched, which carries YABAI_PROCESS_ID.
#
# Only that signal acts. window_focused is logged and ignored: yabai raises it
# for focus changes nobody asked for (the app re-asserting a window after a
# Space switch, or the window on the display we just left), and acting on it
# lands back on the old window. Measured on macOS 27.2: two windows of one app
# ping-ponged across Spaces about 4 times per second, and two Chrome windows
# across displays about 2 times per second.
#
# Lands only when the target window is not visible: its Space is hidden, or it
# is minimized. A visible window on the active display is a no-op, so a focus
# event raised by our own landing cannot revert it.
#
# Acts only when the event's app is the frontmost process: the daemon reports
# every transient activation of a switch too, and landing one of those moves
# focus nobody asked for. A fullscreen Space keeps no special case here:
# Cmd+Tab away from it has to land on another Space of the same display.
#
# Log and lock paths can be overridden for the test harness; the defaults are
# what the installed signal uses.
#
set -euo pipefail

log="${YABAI_FAST_LAND_LOG:-/tmp/yabai_app_fast_land.log}"
lock="${YABAI_FAST_LAND_LOCK:-/tmp/yabai_app_fast_land.lock}"

# bash has no builtin clock: read it once and reuse it for every log line.
now_s="$(date +%s)"

mode="$(yabai -m config fast_window_switch 2>/dev/null || printf off)"
[[ "$mode" == "on" ]] || exit 0

wid="${YABAI_WINDOW_ID:-}"
pid="${YABAI_PROCESS_ID:-}"

# Which signal produced this invocation.
src="none"
[[ -n "$wid" ]] && src="wid"
[[ -n "$pid" ]] && src="pid"

#
# One landing emits more than one event (app-front, plus the window_focused it
# pushes, plus the AX observer's follow-up). Serialize invocations so the
# self-generated follow-up cannot switch back, while still letting a rapid
# second Cmd+Tab wait for the first landing instead of being dropped.
#
# The lock carries the owner pid: stale cleanup can replace the directory, and
# a slow holder must not then delete its successor's lock on exit.
#
if [[ -d "$lock" ]]; then
    lock_mtime="$(stat -f %m "$lock" 2>/dev/null || printf 0)"
    (( now_s - lock_mtime <= 2 )) || rm -rf "$lock" 2>/dev/null || true
fi

locked=0
# 30 x 20ms = 600ms, well above a landing (~160ms), so a slow animation cannot
# cost the user a keypress. Most invocations acquire on the first attempt.
for _ in {1..30}; do
    if mkdir "$lock" 2>/dev/null; then
        printf '%s\n' "$$" > "$lock/pid"
        locked=1
        break
    fi
    sleep 0.02
done
[[ "$locked" == 1 ]] || exit 0

release_lock() {
    if [[ -f "$lock/pid" && "$(<"$lock/pid")" == "$$" ]]; then
        rm -rf "$lock"
    fi
}
trap release_lock EXIT

# The log is appended by every branch, so it is bounded once per invocation
# rather than only on landing paths: a skip-only workload grows it too.
rotate_log() {
    [[ -f "$log" ]] || return 0
    (( $(stat -f%z "$log" 2>/dev/null || printf 0) > 262144 )) || return 0
    if tail -n 200 "$log" > "$log.$$" 2>/dev/null; then
        mv "$log.$$" "$log"
    else
        rm -f "$log.$$"
    fi
}
rotate_log

# A window event is a system artifact, not a request: log it and stop before
# touching any window. This is what keeps the Space and display loops from
# starting.
if [[ "$src" != "pid" ]]; then
    printf '%s src=wid wid=%s action=skip-window-event\n' "$now_s" "$wid" >> "$log"
    exit 0
fi

# log_line is shared by every branch, including the ones that stop before a
# window is resolved.
log_line() {  # wid space action [extra-field]
    local extra=${4:+$4 }
    printf '%s src=%s pid=%s wid=%s space=%s %saction=%s\n' "$now_s" "$src" "$pid" "$1" "$2" "$extra" "$3" >> "$log"
}

#
# The signal also carries YABAI_RECENT_PROCESS_ID: the pid that was frontmost
# before this event. Equal pids mean nothing switched — the app merely
# re-activated, which is what clicking another display's menu bar, the Dock,
# or the app itself does. Landing or following a display then moves focus
# nobody asked for: measured on macOS 27.2, that is how a click on display 2's
# menu bar pulled display 1's menu bar into focus.
#
recent="${YABAI_RECENT_PROCESS_ID:-}"
if [[ -n "$recent" && "$recent" == "$pid" ]]; then
    log_line "-" "-" skip-reactivating
    exit 0
fi

#
# `application_front_switched` is not one event per switch: the daemon reports
# every transient activation too. Measured on macOS 27.2, one activation of a
# single app produced events for five pids, only one of them frontmost. Acting
# on the noise lands an unrelated hidden window, which pulls the focused
# display out of a native fullscreen Space. So act only when the event's app
# is the frontmost process right now; both `lsappinfo` calls cost ~9ms.
#
front_pid="$(lsappinfo info "$(lsappinfo front)" 2>/dev/null | sed -n 's/.*pid = \([0-9][0-9]*\).*/\1/p' | head -1 || true)"
if [[ -n "$front_pid" && "$front_pid" != "$pid" ]]; then
    log_line "-" "-" skip-not-front "front=$front_pid"
    exit 0
fi

# Resolve the target from the application. `has-focus` alone is not enough:
# we observed it still pointing at a hidden window while another window of the
# same app was visible where the user had just clicked. Prefer a visible
# window, then the focused display, then `has-focus`, then a standard window.
focused_display="$(yabai -m query --displays 2>/dev/null | jq -r '[.[] | select(."has-focus" == true) | .index][0] // empty' || true)"
focused_display="${focused_display:-0}"

target="$(yabai -m query --windows 2>/dev/null | jq -c --argjson pid "$pid" --argjson focused "$focused_display" '
    [.[] | select(.pid == $pid)]
    | sort_by([
        (if ."is-visible" == true then 0 else 1 end),
        (if .display == $focused then 0 else 1 end),
        (if ."has-focus" == true then 0 else 1 end),
        (if .role == "AXWindow" and .subrole == "AXStandardWindow" then 0 else 1 end)
      ])
    | .[0] // empty
' || true)"

[[ -n "$target" ]] || exit 0

# One jq call for all fields: a process per field costs ~4.6ms each.
fields="$(jq -r '[.id, .space, .display, ."is-visible", ."is-minimized", ."is-native-fullscreen"] | @tsv' <<<"$target")" || exit 0
IFS=$'\t' read -r wid space display visible minimized fullscreen <<<"$fields"
# A native dialog can exist only in the AX tree, while yabai indexes just the
# application's fullscreen window. Landing on that window would steal focus
# from the dialog the user clicked. Check only the fullscreen case: an
# `AXDialog` there means the click belongs to the dialog, not the Space.
if [[ "$fullscreen" == "true" ]]; then
    ax_subroles="$(osascript -e 'tell application "System Events" to tell (first process whose unix id is '"$pid"') to get subrole of every window' 2>/dev/null || true)"
    if [[ "$ax_subroles" == *AXDialog* ]]; then
        log_line "$wid" "$space" skip-unmanaged-dialog
        exit 0
    fi
fi

land_window() {
    log_line "$wid" "$space" land "display=$display"
    # A native fullscreen window lives on its own Space and cannot be reached
    # with `window --focus` (it answers "could not locate window"); focusing
    # the Space is what brings the app forward.
    if [[ "$fullscreen" == "true" ]]; then
        # The app re-activates while its Space is already current, and
        # `space --focus` reports failure for the current Space; treat that as
        # already landed instead of logging a false failure.
        if [[ "$(yabai -m query --spaces --space 2>/dev/null | jq -r '.index // empty' || true)" == "$space" ]]; then
            log_line "$wid" "$space" skip-fullscreen-active "fullscreen=1"
            return
        fi
        if yabai -m space --focus "$space" >/dev/null 2>&1; then
            log_line "$wid" "$space" land-ok "fullscreen=1"
        else
            log_line "$wid" "$space" land-failed "fullscreen=1"
        fi
        return
    fi
    if yabai -m window --focus "$wid" >/dev/null 2>&1; then
        log_line "$wid" "$space" land-ok
    elif [[ -n "$space" ]] && yabai -m space --focus "$space" >/dev/null 2>&1; then
        # Chiaki's window reports is-native-fullscreen=false and an empty
        # role, yet window --focus answers "could not locate window" while
        # space --focus reaches it. Fall back on the Space whenever the
        # window primitive refuses the id, not only when the flag says so.
        log_line "$wid" "$space" land-ok-space
    else
        log_line "$wid" "$space" land-failed
    fi
}


# A minimized window is never visible: restore it, then land on it.
if [[ "$minimized" == "true" ]]; then
    log_line "$wid" "$space" deminimize
    yabai -m window --deminimize "$wid" >/dev/null 2>&1 || true
    land_window
    exit 0
fi

# Visible: the system already raised the window and focused its display when
# the app became frontmost, so there is nothing to do. Following the display
# here moved focus on activations the user did not ask for: measured on macOS
# 27.2, a click on one display's menu bar pulled the other display's menu bar
# into focus.
if [[ "$visible" == "true" ]]; then
    log_line "$wid" "$space" skip-visible "display=$display"
    exit 0
fi

# Hidden Space: `window --focus` switches the Space itself, waits for it to
# become visible, and raises the window; no separate space --focus call.
land_window
