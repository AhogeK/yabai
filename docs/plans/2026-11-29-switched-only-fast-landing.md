# Plan: Switched-only fast landing

Date: 2026-11-29 · Status: completed (7.2.46)

## Objective

Stop fast landing from moving focus on activations the user did not ask for, without taking Cmd+Tab away from a native fullscreen app.

## Symptoms and root causes

- Clicking display 2's menu bar dropped the fullscreen Space on display 1 and moved its menu bar focus. `application_front_switched` reports several events per switch — one activation produced events for five pids on macOS 27.2, only one of them frontmost — and the script landed every one of them.
- The script also followed the owning display with `display --focus` for any visible window on another display; that single call is what pulled the other display's menu bar into focus.
- First attempt `skip-fullscreen-hold` (never switch a display away from the fullscreen Space it shows) fixed the reported symptom but blocked Cmd+Tab from a fullscreen app to another Space of the same display. Withdrawn after measuring six consecutive Cmd+Tabs against it.

## Change

- `skip-reactivating`: `YABAI_RECENT_PROCESS_ID` equals the event pid, so nothing switched.
- `skip-not-front`: the event's app is not the frontmost process (`lsappinfo`, ~9 ms).
- Every visible window is `skip-visible`; the `display --focus` branch is gone because the system already focused that display when the app became frontmost.
- A minimized window is restored and landed; a hidden window is `window --focus`; a native fullscreen window is `space --focus` (or `skip-fullscreen-active`).
- Log carries `pid=` and `display=` on every line that mattered for this class of report.

## Verification

- `./tests/script/fast_land_test.sh`: 35 passed, 0 failed (frontmost, re-activation, fullscreen landing, lock, rotation).
- `make BUILD_PATH=…`: 0 warnings; `make -C tests all`: 35/35.
- Eight synthetic Cmd+Tabs alternate space 1 and 2 with `land-ok` each time.
- Activating display 3's Chrome from display 1 moved focus to display 3 by itself; the script only logged `skip-visible`.
- Operator confirmed the menu-bar click no longer steals focus (2026-11-29).

## Files and commits

- `examples/app_fast_land.sh`, `tests/script/fast_land_test.sh`
- `README.md`, `doc/yabai.asciidoc`, `doc/yabai.1`
- `src/yabai.c`, `scripts/install.sh`, `CHANGELOG.md`
- `AGENTS.md` (R22), `memory-bank/activeContext.md`, `memory-bank/progress.md`, `memory-bank/systemPatterns.md`, `memory-bank/domains/space-management/scenarios.md`
- ai-base: `295b152` feature, `9385f37` docs, `9ef146c` version, `8c16e75` man, AI notes separate.
- dev: `b1425ee`, `71c6b3c`, `606b2d0`, `8ffaadb`. master: `54650ad`, `a239f7e`, `664ef7d`, `1f819d6`.

## Lessons

- Do not encode focus policy in a signal script: macOS performs display and Space activation as part of switching the front application.
- Judge an event by whether anything actually switched (frontmost pid plus recent pid), not by the fact that it arrived.
- A guard that blocks a state transition can look correct in a static test and still break the only path users have; measure the real key press before keeping it.
