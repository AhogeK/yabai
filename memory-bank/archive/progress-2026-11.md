> 冷数据归档（R12）。仅供回溯，不再更新。
> 来源：memory-bank/progress.md（2026-10-31 阶段，2026-11-06 归档）

### Phase 66: space-only experiment (2026-10-31)
- Removed `window --focus` temporarily; latency 203–273ms but multi-window target was wrong; reverted.
### Phase 65: restore pre-C script path (2026-10-31)
- Restored signal script; `fast_window_switch on`, auto-swoosh 0; `date +%s%N`, no `sleep 0.02`; ~70ms overhead.
### Phase 64: two-desktop loop rollback (2026-10-31)
- 7.2.40 event-counter gate failed to distinguish self-triggered events; runtime switched off and native restored. This drove the new any-input gate.
### Phase 63: input gate (2026-10-31)
- Replaced HID-idle logic with key/mouse counters; still missed gestures and consumed credit before validation.
### Phase 62: visible window on another display (2026-10-31)
- C path focused owning display before window; fixed Cmd+Tab no-op when app already visible on another display.
### Phase 61: C fast-focus single command (2026-10-31)
- Signal action becomes one `yabai -m window --fast-focus <pid>`; C owns config, gate, target, space, window focus.
- Removed jq/ioreg/perl; runtime deploy pending.
### Phase 60: config + signal architecture (2026-10-31)
- `fast_window_switch` config + signal action; `on` writes auto-swoosh=false and restarts Dock; `off` restores true; Dock restart backgrounded to avoid event-loop wait.
### Phase 52: standard-window visibility (2026-10-31)
- AXDialog/floating windows were counted as visible; restrict to standard windows.
### Phase 51: no-input skip (2026-10-31)
- Moved gate to entry; no new keyboard/mouse/gesture after previous landing → skip without clearing state, preventing suppress/allow alternation.
### Phase 50: gesture intent (2026-10-31)
- Gesture-driven space switches lack key/mouse down; added gesture timestamp to intent.
### Phase 49: HID idle (2026-10-31)
- Hardware idle used to distinguish user input from synthesized events; later replaced by event counters, now any-input timestamp.
### Phase 48: bounce guard false positive (2026-10-31)
- 7.2.23 suppressed real switches after >1.5s; switched to user-input timestamp.
### Phase 47: runaway loop (2026-10-31)
- 2311 fast switches in one storm; added reverse-switch guard; later replaced by input-gated single-flight logic.

## Phase 7.2.42 — 脚本 + 双 signal（2026-11-06，已发布）
- **内容**：fast landing 从 C 退回脚本 `examples/app_fast_land.sh`；双 signal + 单飞锁；重复事件 94→40ms，锁 600ms + owner pid，日志全路径轮转。
- **验证**：`tests/script/fast_land_test.sh` 21/21；`make` 0 warning；`make -C tests all` 6/6；手动分支矩阵全过。
- **审查后修正**：删除“已聚焦且可见即退出”分支（实测切换显示器后存在约 0.4s 的焦点归属滞后，会吞掉 display 跟随）。
- **待验证**：真实 Cmd+Tab 按键。详见 `activeContext.md`。
- **发布**：ai-base `0d8cce3`（功能）/ `b4da019`（文档）/ `81af1ca`（版本）/ `ea8b2b5`（AI）；dev `117f66d` / `6a29a57` / `9c960da` / `7cca140`；master `c4c1cbe` / `ec6482b` / `f08520e` / `26d5019`。
- **顺带修复**：`7.2.21` 的 CHANGELOG 条目原本只在 ai-base（`9088d9c`），已用 `7cca140` / `26d5019` 补齐，三支 CHANGELOG 一致。

## Phase: Cmd+Tab 回归回退（2026-11-01）
- **根因**：C `--fast-focus-window` 只认 signal wid / AX 焦点窗口；`application_front_switched` 在 AX 解析失败时不发 `window_focused`；auto-swoosh 已关 → 无路径切 desktop。
- **处置**：源码逻辑回 7.2.41，改由脚本承担；推翻 Phase 68/69 的“C 为唯一落位实现”。
