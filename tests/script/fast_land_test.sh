#!/usr/bin/env bash
#
# Integration test for examples/app_fast_land.sh.
#
# The real script runs against a stub `yabai` on PATH, so every branch is
# exercised without touching the window server: config gate, the ignored
# window_focused path, landing, display follow, minimized restore, lock
# contention and log rotation. Log and lock paths are redirected so the live
# files are never touched.
#
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/examples/app_fast_land.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/yabai-fast-land-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

stub="$tmp/bin"
mkdir -p "$stub" "$tmp/fixtures"

cat > "$stub/yabai" <<'STUB'
#!/usr/bin/env bash
case "$*" in
    "-m config fast_window_switch") printf '%s\n' "${STUB_MODE:-on}" ;;
    "-m query --windows --window "*) cat "$STUB_WINDOW" ;;
    "-m query --windows") cat "$STUB_WINDOWS" ;;
    "-m query --displays") cat "$STUB_DISPLAYS" ;;
    "-m query --spaces --space") printf '{"index":%s}\n' "${STUB_ACTIVE_SPACE:-1}" ;;
    "-m query --spaces --display "*) cat "$STUB_SPACES_DISPLAY" ;;
    "-m space --focus "*) [[ "${STUB_FAIL_SPACE:-0}" == 1 ]] && exit 1; printf '%s\n' "$*" >> "$STUB_ACTIONS" ;;
    "-m window --focus "*) [[ "${STUB_FAIL_WINDOW:-0}" == 1 ]] && exit 1; printf '%s\n' "$*" >> "$STUB_ACTIONS" ;;
    "-m window --deminimize "*) printf '%s\n' "$*" >> "$STUB_ACTIONS" ;;
    "-m display --focus "*) printf '%s\n' "$*" >> "$STUB_ACTIONS" ;;
    *) exit 0 ;;
esac
STUB
chmod +x "$stub/yabai"

# The script asks the window server which process is frontmost; the stub
# defaults to the event pid so every case behaves like a real switch unless a
# case overrides STUB_FRONT_PID.
cat > "$stub/lsappinfo" <<'STUB'
#!/usr/bin/env bash
case "$1" in
    front) printf 'ASN:0x0-0x1:\n' ;;
    info)  printf '    pid = %s token=[sess]\n' "${STUB_FRONT_PID:-${YABAI_PROCESS_ID:-0}}" ;;
esac
STUB
chmod +x "$stub/lsappinfo"

# The script checks for an AX dialog that yabai did not index. Tests opt in
# through STUB_AX_SUBROLES; the default is an empty AX window list.
cat > "$stub/osascript" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "${STUB_AX_SUBROLES:-}"
STUB
chmod +x "$stub/osascript"
export PATH="$stub:$PATH"

export STUB_ACTIONS="$tmp/actions"
export STUB_WINDOW="$tmp/fixtures/window.json"
export STUB_WINDOWS="$tmp/fixtures/windows.json"
export STUB_DISPLAYS="$tmp/fixtures/displays.json"
export STUB_SPACES_DISPLAY="$tmp/fixtures/spaces-display.json"

pass=0
fail=0

check() {   # description, expected, actual
    if [[ "$2" == "$3" ]]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL %s\n  expected: %q\n  actual:   %q\n' "$1" "$2" "$3"
    fi
}

window() {  # id space display visible minimized focused [pid] [native-fullscreen]
    local p=${7:-77} full=${8:-false}
    printf '{"id":%s,"pid":%s,"space":%s,"display":%s,"role":"AXWindow","subrole":"AXStandardWindow","is-visible":%s,"is-minimized":%s,"has-focus":%s,"is-native-fullscreen":%s}\n' \
        "$1" "$p" "$2" "$3" "$4" "$5" "$6" "$full"
}

displays() {  # index of the active display
    local one=false two=false
    [[ "$1" == 1 ]] && one=true
    [[ "$1" == 2 ]] && two=true
    printf '[{"index":1,"has-focus":%s},{"index":2,"has-focus":%s}]\n' "$one" "$two"
}

reset() {
    : > "$STUB_ACTIONS"
    : > "$tmp/log"
    export STUB_MODE=on STUB_ACTIVE_SPACE=1
    unset STUB_FAIL_SPACE STUB_FAIL_WINDOW STUB_FRONT_PID STUB_AX_SUBROLES YABAI_RECENT_PROCESS_ID
    displays 1 > "$STUB_DISPLAYS"
    printf '[{"index":1,"is-visible":true,"is-native-fullscreen":false}]\n' > "$STUB_SPACES_DISPLAY"
    unset YABAI_WINDOW_ID YABAI_PROCESS_ID
}

logged() {  # action names in order
    grep -o 'action=[a-z-]*' "$tmp/log" 2>/dev/null | cut -d= -f2 | tr '\n' ' ' | sed 's/ $//'
}

invoke() {
    YABAI_FAST_LAND_LOG="$tmp/log" YABAI_FAST_LAND_LOCK="$tmp/lock" "$SCRIPT"
}

# 1. Disabled: the config gate stops everything.
reset; export STUB_MODE=off
printf '[%s]\n' "$(window 42 3 1 false false false)" > "$STUB_WINDOWS"
YABAI_PROCESS_ID=77 invoke
check 'disabled: no cli action' '' "$(cat "$STUB_ACTIONS")"
check 'disabled: no log line' '' "$(logged)"

# 2. window_focused for a visible window: logged, never acted on.
reset
YABAI_WINDOW_ID=42 invoke
check 'wid visible: log' 'skip-window-event' "$(logged)"
check 'wid visible: no cli action' '' "$(cat "$STUB_ACTIONS")"

# 3. window_focused for a hidden window: still not acted on. This is the
#    artifact that used to pull focus back to the old Space.
reset
window 42 3 1 false false false > "$STUB_WINDOW"
YABAI_WINDOW_ID=42 invoke
check 'wid hidden: log' 'skip-window-event' "$(logged)"
check 'wid hidden: no cli action' '' "$(cat "$STUB_ACTIONS")"

# 4. window_focused for a minimized window: not acted on either.
reset
window 42 3 1 false true false > "$STUB_WINDOW"
YABAI_WINDOW_ID=42 invoke
check 'wid minimized: log' 'skip-window-event' "$(logged)"
check 'wid minimized: no cli action' '' "$(cat "$STUB_ACTIONS")"

# 5. window_focused for a window on another display: no display follow.
reset
window 42 3 2 true false false > "$STUB_WINDOW"
YABAI_WINDOW_ID=42 invoke
check 'wid other display: log' 'skip-window-event' "$(logged)"
check 'wid other display: no cli action' '' "$(cat "$STUB_ACTIONS")"

# 6. App-front for a hidden window: land.
reset
printf '[%s]\n' "$(window 42 3 1 false false false)" > "$STUB_WINDOWS"
YABAI_PROCESS_ID=77 invoke
check 'pid hidden: log' 'land land-ok' "$(logged)"
check 'pid hidden: cli action' '-m window --focus 42' "$(cat "$STUB_ACTIONS")"

# 7. App-front for a minimized window: restore, then land.
reset
printf '[%s]\n' "$(window 42 3 1 false true false)" > "$STUB_WINDOWS"
YABAI_PROCESS_ID=77 invoke
check 'pid minimized: log' 'deminimize land land-ok' "$(logged)"
check 'pid minimized: cli actions' '-m window --deminimize 42
-m window --focus 42' "$(cat "$STUB_ACTIONS")"

# 8. App-front for a visible window on another display: no action. The system
#    focused that display when the app became frontmost.
reset
printf '[%s]\n' "$(window 42 3 2 true false false)" > "$STUB_WINDOWS"
YABAI_PROCESS_ID=77 invoke
check 'pid other display: log' 'skip-visible' "$(logged)"
check 'pid other display: no cli action' '' "$(cat "$STUB_ACTIONS")"

# 9. App-front for a visible window on the active display: no-op.
reset
printf '[%s]\n' "$(window 42 1 1 true false false)" > "$STUB_WINDOWS"
YABAI_PROCESS_ID=77 invoke
check 'pid visible: log' 'skip-visible' "$(logged)"
check 'pid visible: no cli action' '' "$(cat "$STUB_ACTIONS")"

# 10. App-front resolves a visible focused window before a hidden one.
reset
printf '[%s,%s]\n' "$(window 41 3 1 false false false)" "$(window 42 1 1 true false true)" > "$STUB_WINDOWS"
YABAI_PROCESS_ID=77 invoke
check 'pid focused window: log' 'skip-visible' "$(logged)"
check 'pid focused window: no cli action' '' "$(cat "$STUB_ACTIONS")"

# 11. A live foreign lock makes the duplicate give up instead of acting.
reset
printf '[%s]\n' "$(window 42 3 1 false false false)" > "$STUB_WINDOWS"
mkdir -p "$tmp/lock"
printf '999999\n' > "$tmp/lock/pid"
YABAI_PROCESS_ID=77 invoke
check 'lock held: no cli action' '' "$(cat "$STUB_ACTIONS")"
check 'lock held: foreign lock preserved' '999999' "$(cat "$tmp/lock/pid" 2>/dev/null || printf missing)"
rm -rf "$tmp/lock"

# 12. The log is bounded even when only window events arrive.
reset
for _ in $(seq 8000); do printf '1700000000 wid=1 space=1 action=padding\n'; done > "$tmp/log"
YABAI_WINDOW_ID=42 invoke
lines=$(wc -l < "$tmp/log" | tr -d ' ')
check 'rotation: bounded line count' 'yes' "$([[ "$lines" -le 210 ]] && echo yes || echo "no:${lines}")"

# 13. A native fullscreen window cannot be focused by id: its Space is focused.
reset
printf '[%s]\n' "$(window 42 3 1 false false false 77 true)" > "$STUB_WINDOWS"
YABAI_PROCESS_ID=77 invoke
check 'pid fullscreen hidden: log' 'land land-ok' "$(logged)"
check 'pid fullscreen hidden: cli action' '-m space --focus 3' "$(cat "$STUB_ACTIONS")"

# 14. The fullscreen Space is already current: no false failure.
reset
printf '[%s]\n' "$(window 42 3 1 false false false 77 true)" > "$STUB_WINDOWS"
export STUB_ACTIVE_SPACE=3
YABAI_PROCESS_ID=77 invoke
check 'pid fullscreen active: log' 'land skip-fullscreen-active' "$(logged)"
check 'pid fullscreen active: no cli action' '' "$(cat "$STUB_ACTIONS")"

# 15. A refused Space focus is a real failure.
reset
printf '[%s]\n' "$(window 42 3 1 false false false 77 true)" > "$STUB_WINDOWS"
export STUB_FAIL_SPACE=1
YABAI_PROCESS_ID=77 invoke
check 'pid fullscreen refused: log' 'land land-failed' "$(logged)"
check 'pid fullscreen refused: no recorded focus' '' "$(cat "$STUB_ACTIONS")"

# 16. A transient activation during a switch is not a request: when the event's
#     app is not frontmost, nothing is landed. This is the burst that pulled a
#     fullscreen display down when the menu bar of another display was clicked.
reset
printf '[%s]\n' "$(window 42 3 1 false false false 77 false)" > "$STUB_WINDOWS"
export STUB_FRONT_PID=88
YABAI_PROCESS_ID=77 invoke
check 'pid not frontmost: log' 'skip-not-front' "$(logged)"
check 'pid not frontmost: no cli action' '' "$(cat "$STUB_ACTIONS")"

# 17. A hidden window is landed even while its display shows a fullscreen
#     Space: Cmd+Tab away from a fullscreen app must still switch that display.
reset
printf '[%s]\n' "$(window 42 3 1 false false false 77 false)" > "$STUB_WINDOWS"
printf '[{"index":2,"display":1,"is-visible":true,"is-native-fullscreen":true},{"index":3,"display":1,"is-visible":false,"is-native-fullscreen":false}]\n' > "$STUB_SPACES_DISPLAY"
YABAI_PROCESS_ID=77 invoke
check 'landing over a fullscreen display: log' 'land land-ok' "$(logged)"
check 'landing over a fullscreen display: cli action' '-m window --focus 42' "$(cat "$STUB_ACTIONS")"

# 18. An event whose recent pid equals its own is a re-activation, not a
#     switch: clicking a menu bar or the Dock must not land anything.
reset
printf '[%s]\n' "$(window 42 3 1 false false false 77 false)" > "$STUB_WINDOWS"
export YABAI_RECENT_PROCESS_ID=77
YABAI_PROCESS_ID=77 invoke
check 'reactivation: log' 'skip-reactivating' "$(logged)"
check 'reactivation: no cli action' '' "$(cat "$STUB_ACTIONS")"

# 19. A stale has-focus on a hidden fullscreen window must not override the
#     visible window the user just clicked (close-confirmation dialog case).
reset
printf '[%s,%s]\n' "$(window 42 2 1 false false true 77 true)" "$(window 43 9 1 true false false 77 false)" > "$STUB_WINDOWS"
YABAI_PROCESS_ID=77 invoke
check 'visible dialog over hidden fullscreen: wid' 'wid=43' "$(grep -o 'wid=[0-9]*' "$tmp/log" | head -1)"
check 'visible dialog over hidden fullscreen: log' 'skip-visible' "$(logged)"
check 'visible dialog over hidden fullscreen: no cli action' '' "$(cat "$STUB_ACTIONS")"

# 20. Among visible windows of one app, the one on the focused display wins,
#     even if has-focus still points at a window on another display.
reset
printf '[%s,%s]\n' "$(window 42 2 2 true false true 77 false)" "$(window 43 9 1 true false false 77 false)" > "$STUB_WINDOWS"
YABAI_PROCESS_ID=77 invoke
check 'focused display over stale has-focus: wid' 'wid=43' "$(grep -o 'wid=[0-9]*' "$tmp/log" | head -1)"
check 'focused display over stale has-focus: no cli action' '' "$(cat "$STUB_ACTIONS")"

# 21. A native dialog can be present only in the AX tree while yabai indexes
#     the app's fullscreen window. Clicking that dialog must not pull focus
#     back to the fullscreen Space.
reset
printf '[%s]\n' "$(window 42 2 1 false false false 77 true)" > "$STUB_WINDOWS"
export STUB_AX_SUBROLES=AXDialog
YABAI_PROCESS_ID=77 invoke
check 'unmanaged dialog: log' 'skip-unmanaged-dialog' "$(logged)"
check 'unmanaged dialog: no cli action' '' "$(cat "$STUB_ACTIONS")"

# 22. When window --focus refuses a hidden window, focus its Space. Chiaki
#     reports is-native-fullscreen=false yet rejects window --focus.
reset
printf '[%s]\n' "$(window 42 3 1 false false false 77 false)" > "$STUB_WINDOWS"
export STUB_FAIL_WINDOW=1
YABAI_PROCESS_ID=77 invoke
check 'unfocusable window: log' 'land land-ok-space' "$(logged)"
check 'unfocusable window: cli action' '-m space --focus 3' "$(cat "$STUB_ACTIONS")"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[[ "$fail" -eq 0 ]]
