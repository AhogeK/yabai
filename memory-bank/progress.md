# Progress - yabai

## Current Phase: 7.2.46 — 全屏 Space 被噪声落位顶掉（2026-11-29，已发布）
- **现象**：显示器 1 放原生全屏，点击显示器 2 顶部菜单栏后，显示器 1 的全屏 Space 被切走、落到别的桌面。日志形态：全屏 `space=2 land-ok` 后 1 秒出现 `wid=193 space=3 land-ok`。
- **根因**：`application_front_switched` 一次切换会连发多个事件。探针实测一次 `activate` 产生 5 个 pid 的事件（702 / 83458 / 85696 / 717 / 738），只有 1 个是真正的 frontmost；脚本对每个事件都落位，噪声事件把显示器从原生全屏 Space 拉走。
- **修复**：脚本先按 `YABAI_RECENT_PROCESS_ID` 跳过重激活（`skip-reactivating`），再用 `lsappinfo` 核对 frontmost（约 9ms，不符记 `skip-not-front`）；并移除 `display --focus`——实测 macOS 在 App 激活时已自行聚焦其显示器，旧逻辑会把另一显示器菜单栏抢过来；日志加 `pid=` / `display=`。
- **回退**：`skip-fullscreen-hold`（显示器正显示全屏 Space 时不切走）实测挡住 Cmd+Tab 切到同显示器其他 Space 的 App，已移除。
- **验证**：脚本测试 35/35；合成 Cmd+Tab 连按 8 次在 space 1/2 之间正常往返（每次 `land-ok`）；从显示器 1 激活显示器 3 的 Chrome，macOS 自行把焦点移到显示器 3（脚本仅 `skip-visible`）；用户实测确认菜单栏点击不再抢焦点（2026-11-29）。
- **发布**：ai-base `295b152`（功能）/ `9385f37`（文档）/ `9ef146c`（版本）/ `8c16e75`（man）+ AI 单独提交；dev `b1425ee` / `71c6b3c` / `606b2d0` / `8ffaadb`；master `54650ad` / `a239f7e` / `664ef7d` / `1f819d6`；三支已推送。计划：`docs/plans/2026-11-29-switched-only-fast-landing.md`。

## Current Phase: 7.2.45 — 原生全屏落位（2026-11-27，已发布）
- **现象**：Cmd+Tab 切不到 chiaki（全屏应用），停在原桌面；其他 App 正常。
- **根因**：chiaki 窗口 `is-native-fullscreen=true`，位于自己的 Space；`yabai -m window --focus 20178` 直接报 `could not locate window`，脚本记 `land-failed`。daemon 与权限无问题。
- **修复**：脚本读 `is-native-fullscreen`；为真时改 `yabai -m space --focus <space>`；该 Space 已是当前（重复事件）则记 `skip-fullscreen-active` 而非失败。
- **验证**：实机 `YABAI_PROCESS_ID=10775 ./app_fast_land.sh` → space 3 + front=chiaki，日志 `land-ok fullscreen=1`；重复触发 `skip-fullscreen-active`；环境已恢复 space 2 / 193。脚本测试 29/29。
- **已提交**：ai-base `0c177e6`（功能）/ `cac8d57`（文档）/ `a1197bf`（版本）/ `d7099ca`（man）+ AI 单独提交；dev `6b552a5` / `f618ce2` / `9ef6969` / `5f72c7b`；master `81045dd` / `9dac429` / `171a7d7` / `3b3d42e`；三支已推送。
- **计划**：`docs/plans/2026-11-27-native-fullscreen-landing.md`（已完成）；C 路径计划 `2026-11-01-code-review-fixes.md` 标记为 superseded（7.2.42 回退）。

## Current Phase: 7.2.44 — window_focused 退出动作路径（2026-11-08，已发布）
- **根因**：切 Space 或显示器后，`window_focused` 会收到旧侧重上报；落位与 display 跟随都会成环（Chrome 两窗口跨屏约 2 次/秒），并让 `opt+shift+n` 落回老桌面窗口。
- **修复**：脚本只对 `application_front_switched` 动作；`window_focused` 记 `skip-window-event` 后退出；删除落位状态与同 App 过滤。
- **验证**：`space --create` + `window --space` + `space --focus` 连做 3 轮均落在新窗口；脚本测试 23/23。
- **已发布**：ai-base `37d070c` / `d7cebc7` / `6e1ca22` / `971aad3` / `3e97ce6`；dev `0add85d` / `f81440f` / `2d90f48`；master `cd306a0` / `88e80fd` / `5bca28e`；三支已推送且与 origin 一致。

## Current Phase: 7.2.43 — 来回落焦修复（2026-11-06，已发布）
- **根因**：落位切 Space 后 App 重上报另一个窗口，`window_focused` 形成乒乓（IntelliJ 两个窗口两个 Space，约 4 次落位/秒）。
- **修复**：同一 pid、不同 wid、落位后 1 秒内的 `window_focused` 记 `skip-app-reassert` 并退出；`application_front_switched` 不过滤。
- **验证**：受控复现 17 行/2 秒 → 修复后同类事件 1 行即止，3 秒静置无新增；`tests/script/fast_land_test.sh` 27/27。
- **待验证**：真实 opt+shift+n 流程（含 destroy_empty_spaces 步骤）。
- **发布**：ai-base `bf5e3bb`（功能）/ `c8a18c1`（版本）；dev `97fff35` / `811067d`；master `6f45d08` / `d843b5c`；三支已推送。

- Phase 7.2.42（脚本 + 双 signal）与 Cmd+Tab 回归回退已归档：见 `archive/progress-2026-11.md`。

## Current Phase: 7.2.41 off recovery (2026-11-01)

- **Root cause**: `fast_window_switch off` blocked the event-loop in `dock_set_auto_swoosh -> safe_exec -> wait4`; the config command never returned and native switching could not be restored.
- **Fix**: Dock restart wait moved to a detached thread; off writes `workspaces-auto-swoosh=true` and returns immediately. Wait for Dock relaunch before expecting native Cmd+Tab.
- **Verification**: build 0 warning; `make -C tests all` 6/6; runtime `off` validation pending user restart.
- **Version**: 7.2.41; released/pushed; runtime off-state validation still pending.
- **Release commits**: ai-base `d8847a3`/`04526c0`/`af7c29c`/`82f79da`/`9b07b38` + AI `0af9f9f`; dev `d0c29b9`/`139fea7`/`0465ae6`/`6501d15`/`b24ea88`; master `a87917e`/`df7d97d`/`51b5c8f`/`2a35595`/`2f8cc15`; all pushed.
- **Runtime**: off-state validation still pending user `make deploy`/restart.
### Phase 69: single window-focus path (2026-11-01)
- `window --focus` already does space focus + visibility wait + exact window focus; removed redundant `space --focus` race. Manual hidden IntelliJ: 0.09–0.12s, wid 15149, space 8.
- Real Cmd+Tab 8 samples: cmux↔IntelliJ, `latency_ms` 301–357ms, `focus_ms` 39–93ms, no failures; AXFocusedWindow=15149, target correct.
- Remaining 240–282ms precedes the script; script cannot reach <200ms.
### Phase 68: latency options after lock (2026-10-31)
- Measured single landing 246–408ms; script 60–70ms; only pre-activation Cmd+Tab takeover could go below 200ms.
- Decision: not a script optimization; keep current signal/C approach.
### Phase 67: single-flight lock (2026-10-31)
- One Cmd+Tab emitted paired `space-only`/`window-focus`; two invocations passed input state.
- Added `/tmp/yabai_app_fast_land.lock`; post-lock samples single, with `skip-loop` for self events.
### Phase 58: unify native window focus (2026-10-31)
- Removed old `application_fast_land`, probe/gate globals, type-1202 timestamp, and `fast_window_switch`; reverted later by plan 1.
- Current state supersedes this removal: config + C fast-focus restored.
### Phase 57: native switch investigation (2026-10-31)
- `workspaces-auto-swoosh=false` prevented native Cmd+Tab space switching; auto-swoosh true + fast off was stable.
- 7.2.34 changed deploy default to true; 7.2.36 stopped writing it; current fix restores true.
### Phase 56: AX focus false negative (2026-10-31)
- Window `AXFocused` can be false while system `AXFocusedUIElement` maps to the window; system-level `_AXUIElementGetWindow` used.
### Phase 55: probe/refocus (2026-10-31)
- 300ms AX probe and conditional refocus; later removed with the fast-landing rewrite.
### Phase 54: SLSSpaceSetFrontPSN removal (2026-10-31)
- Removed pre-switch `SLSSpaceSetFrontPSN`; direct `space --focus` + wait + window raise is the valid order.
### Phase 53: target-only visibility (2026-10-31)
- Only the selected target window determines whether to switch; other same-app windows/dialogs must not suppress landing.
- Phase 47–52 已归档：见 `archive/progress-2026-11.md`。

## Historical summary

- Phase 46: Dock animation investigation; WindowServer transition unresolved; root LLDB attach banned after 18:48 incident.
- Phase 44–45: 7.2.18 space focus/IOHID; REA/Ghidra v3.
- Phase 40–43: fullscreen workaround retired; window focus fast landing 7.2.14.
- Phase 39–1: macOS 26/27 SA space creation, patterns, space identity fix 7.2.6; details in `archive/` and `domains/space-management/`.

## Key findings

- `window --focus` is the safe primitive: it switches hidden spaces, waits for visibility, and focuses the exact window.
- App activation before `application_front_switched` dominates perceived latency; post-signal code cannot remove it.
- Multi-window correctness requires `AXFocusedWindow`/`has-focus` precedence, never table order.
- Any-input gate must include gestures; event counters alone are insufficient.
- C fast-focus must be the only landing path if it is documented; otherwise remove it and the config.

## Memory Bank status

| File | Lines | Limit |
|---|---:|---:|
| activeContext.md | 69 | 150 |
| progress.md | 91 | 100 |
| systemPatterns.md | 65 | 80 |
| techContext.md | 79 | 80 |
| projectbrief.md | 22 | 50 |
