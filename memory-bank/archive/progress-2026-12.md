> 冷数据归档（R12）。仅供回溯，不再更新。
> 来源：memory-bank/progress.md（2026-11-01 阶段，2026-12-03 归档）

## Current Phase: 7.2.41 off recovery (2026-11-01)

- **Root cause**: `fast_window_switch off` blocked the event-loop in `dock_set_auto_swoosh -> safe_exec -> wait4`; the config command never returned and native switching could not be restored.
- **Fix**: Dock restart wait moved to a detached thread; off writes `workspaces-auto-swoosh=true` and returns immediately. Wait for Dock relaunch before expecting native Cmd+Tab.
- **Verification**: build 0 warning; `make -C tests all` 6/6; runtime `off` validation pending user restart.
- **Version**: 7.2.41; released/pushed; runtime off-state validation still pending.
- **Release commits**: ai-base `d8847a3`/`04526c0`/`af7c29c`/`82f79da`/`9b07b38` + AI `0af9f9f`; dev `d0c29b9`/`139fea7`/`0465ae6`/`6501d15`/`b24ea88`; master `a87917e`/`df7d97d`/`51b5c8f`/`2a35595`/`2f8cc15`; all pushed.
- **Runtime**: off-state validation still pending user `make deploy`/restart.

## Phase: 7.2.46 — 全屏 Space 被噪声落位顶掉（2026-11-29，已发布）
- **现象**：显示器 1 放原生全屏，点击显示器 2 顶部菜单栏后，显示器 1 的全屏 Space 被切走、落到别的桌面。日志形态：全屏 `space=2 land-ok` 后 1 秒出现 `wid=193 space=3 land-ok`。
- **根因**：`application_front_switched` 一次切换会连发多个事件。探针实测一次 `activate` 产生 5 个 pid 的事件（702 / 83458 / 85696 / 717 / 738），只有 1 个是真正的 frontmost；脚本对每个事件都落位，噪声事件把显示器从原生全屏 Space 拉走。
- **修复**：脚本先按 `YABAI_RECENT_PROCESS_ID` 跳过重激活（`skip-reactivating`），再用 `lsappinfo` 核对 frontmost（约 9ms，不符记 `skip-not-front`）；并移除 `display --focus`——实测 macOS 在 App 激活时已自行聚焦其显示器，旧逻辑会把另一显示器菜单栏抢过来；日志加 `pid=` / `display=`。
- **回退**：`skip-fullscreen-hold`（显示器正显示全屏 Space 时不切走）实测挡住 Cmd+Tab 切到同显示器其他 Space 的 App，已移除。
- **验证**：脚本测试 35/35；合成 Cmd+Tab 连按 8 次在 space 1/2 之间正常往返；从显示器 1 激活显示器 3 的 Chrome，macOS 自行把焦点移到显示器 3；用户实测确认菜单栏点击不再抢焦点（2026-11-29）。
- **发布**：ai-base `295b152`（功能）/ `9385f37`（文档）/ `9ef146c`（版本）/ `8c16e75`（man）+ AI 单独提交；dev `b1425ee` / `71c6b3c` / `606b2d0` / `8ffaadb`；master `54650ad` / `a239f7e` / `664ef7d` / `1f819d6`；三支已推送。计划：`docs/plans/2026-11-29-switched-only-fast-landing.md`。

## Phase: 原生窗口拖动失效（2026-12-04，重启后恢复，根因未定位）
- 现象：非 Finder 窗口无修饰键拖动失效；Finder 正常。yabai 曾停止，但停止期间复测仍失败，不能据此归因。
- 取证：HID flags=0、WindowServer tag/transform 正常、无 yabai 代理窗口；Dock pref 与 `CGSPackagesRemoveWindowDragTransform` / `CGSPackagesRemoveWindowFromDraggingSpace` 原地清理（均返回 0）无效。
- 处置：临时探针/文件已清理，`workspaces-auto-swoosh` 恢复 0 并通知 Dock；用户重启且开启 yabai 后全部正常，不保证不复现。
