# Active Context - yabai

## 当前工作焦点（2026-11-29）

- **7.2.42：普通 Cmd+Tab 回归已修复，fast landing 回到脚本实现**。C 版 `--fast-focus-window` 只认 signal wid / AX 焦点窗口；`application_front_switched` 在 AX 解析失败时不发 `window_focused`；叠加 `fast_window_switch on` 关掉 auto-swoosh → 没有任何路径切 desktop。源码逻辑回 7.2.41，版本 bump 到 7.2.42。
- **当前实现**：`examples/app_fast_land.sh` 与 `~/.config/yabai/app_fast_land.sh`（同一文件，逐字节一致）；只注册 `application_front_switched`（pid）；目标解析 has-focus → first standard → first window。
- **判定顺序**：先淘汰非真实切换（`skip-reactivating` / `skip-not-front`）；最小化 → deminimize + 落位；可见 → `skip-visible`（系统已自行聚焦其显示器，不再 `display --focus`）；隐藏 → `window --focus`；**原生全屏 → `space --focus`**（该 Space 已是当前则 `skip-fullscreen-active`）。
- **早退已移除（2026-11-06 实验）**：曾用“已聚焦且可见”提前退出省一次查询；实测切换显示器后约 0.4s 内 daemon 仍把旧显示器窗口报为焦点（6 次采样 1 次不一致，稳定态 6/6 一致），会吞掉 display 跟随，故删除该分支，代价约 +13ms。
- **7.2.43 过渡方案（已被 7.2.44 取代）**：曾用「`src=wid` 且同一 pid、不同 wid、落位后 1 秒内」的 `skip-app-reassert` 过滤挡住来回落焦（IntelliJ 两 Space 约 4 次/秒）；7.2.44 起 `window_focused` 完全不动作，该过滤、状态文件与 `src=` 字段都已删除。
- **7.2.43 已发布**：ai-base `bf5e3bb`（功能）/ `c8a18c1`（版本）；dev `97fff35` / `811067d`；master `6f45d08` / `d843b5c`；三支已推送且与 origin 一致。
- **7.2.44：`window_focused` 不再参与任何动作（2026-11-08）**：切 Space 或显示器后它会收到“刚离开那一侧”的重上报，落位与 display 跟随都会成环（Chrome 跨屏约 2 次/秒），并让 `opt+shift+n` 有一定概率落回老桌面窗口。现在只有 `application_front_switched` 落位或跟随显示器；`window_focused` 仅记 `skip-window-event` 后退出。
- **争抢处理**：单飞锁 30×20ms=600ms 上限并写 owner pid；日志超 256KB 保留最后 200 行（每次调用检查，覆盖 skip 路径）；每次调用只读一次时钟。
- **测试**：`tests/script/fast_land_test.sh`（stub `yabai`）29/29，覆盖禁用、window 事件不动作、隐藏落位、最小化恢复、跨 display 跟随、pid 解析、原生全屏落位、锁占用、日志轮转；`make` 0 warning；`make -C tests all` 6/6。
- **开销实测**：重复事件 wid 40ms、pid 48ms（原 94/60ms）；落位 130–140ms。
- **待验证**：修复后真实 Cmd+Tab 切 chiaki（需用户按键复测）、真实同 App IDEA 点击。
- **7.2.45：原生全屏目标只能 `space --focus`（2026-11-27，已发布）**：chiaki 全屏窗口 `is-native-fullscreen=true` 位于独立 Space，`window --focus <id>` 报 `could not locate window`（脚本因此 `land-failed`，Cmd+Tab 切不过去）。目标为全屏时改 `yabai -m space --focus <space>`，该 Space 已是当前则记 `skip-fullscreen-active`。实机：space 3 + front=chiaki，重复触发均 skip。ai-base `0c177e6`（功能）/ `cac8d57`（文档）/ `a1197bf`（版本）/ `d7099ca`（man）；dev `6b552a5` / `f618ce2` / `9ef6969` / `5f72c7b`；master `81045dd` / `9dac429` / `171a7d7` / `3b3d42e`；三支已推送。
- **7.2.46：只对真实切换动作（2026-11-29，已发布）**：`application_front_switched` 会为瞬时激活与重激活发事件（实测一次 `activate` 5 个 pid，仅 1 个真 frontmost）；脚本先按 `YABAI_RECENT_PROCESS_ID` 跳过重激活，再用 `lsappinfo` 核对 frontmost（约 9ms）；**移除 `display --focus`**（实测 macOS 在 App 激活时已自行把焦点移到其显示器，旧逻辑会把另一显示器的菜单栏抢过来）。日志带 `pid=` / `display=`。曾加的 `skip-fullscreen-hold` 会挡住 Cmd+Tab，已回退。ai-base `295b152`（功能）/ `9385f37`（文档）/ `9ef146c`（版本）/ `8c16e75`（man）+ AI；dev `b1425ee` / `71c6b3c` / `606b2d0` / `8ffaadb`；master `54650ad` / `a239f7e` / `664ef7d` / `1f819d6`。
- **机器状态**：`~/.local/bin/yabai` 为 7.2.43，源码 7.2.46；7.2.44/7.2.45 无 C 改动、7.2.46 只动版本宏，修复全在脚本，无需 `make deploy`。
- 剩余延迟主要来自 signal 前 App 激活（144–316ms）；只有预激活接管 Cmd+Tab 才可能低于 200ms，属独立功能。

## 同 App 弹窗落焦回全屏（2026-12-03，7.2.47 已发布）

- 现象：全屏 App 关闭弹窗在别的 Space，点击弹窗却回到全屏；用户无法稳定复现，要求按证据推断修复。另两个偶发（chiaki 不落焦、`opt+shift+n` 落错窗口）可能同源，未验证。
- 证据：只读探针抓到 WeChat pid 741 的 `has-focus=true` 仍指向隐藏窗口 431，另一窗口 15763 可见；旧解析器先取 has-focus → 落错窗口。
- 修复：目标解析改为「可见 → 聚焦显示器 → has-focus → 标准窗口」；测试 42/42，旧解析器在新用例 4 项失败。探针 signal 与 `/tmp` 文件已清除。
- 状态：真机未稳定复现，待用户后续确认；不要把该结论写成“已修复”。
- **chiaki 100% 切不过去的独立证据（2026-12-03）**：chiaki pid 39954 只有一个窗口 28946，`role`/`subrole` 为空、`is-native-fullscreen=false`、`window --focus 28946` 报 `could not locate window`；`space --focus <space>` 成功且 `front=chiaki`。修复：`window --focus` 失败即回退 `space --focus`，日志 `land-ok-space`。实测脚本路径已进入 chiaki；真实 Cmd+Tab 待用户确认。
- **发布（2026-12-03）**：ai-base `9054a1c`（功能）/ `e7e8006`（文档）/ `fe605be`（版本）/ `7b37124`（AI）/ `611ed1d`（man 清理）；dev `9996613`/`6cbad42`/`79590c6`/`46313a6`；master `8a88547`/`99eb4a1`/`18dc185`/`25df84b`。三支已推送且 local == origin；dev/master 无 AI 文件，版本一致。

## PS5Stream 无法落焦（2026-12-04，7.2.48 已发布并实测确认）

- 现象：Cmd+Tab 到 PS5Stream 后停在原 Space（实测显示器 1 仍是 space 2，目标在 space 9），脚本日志没有该 pid 的任何行。
- 证据：pid 67558（`.build/out/Products/Debug/PS5Stream`）、wid 33092、space 9、`is-native-fullscreen=true`、`role`/`subrole` 为空，`yabai -m query --windows --window 33092` 报 `could not locate window`。`System Events` 置 frontmost 与合成 Cmd+Tab 都使 `front=PS5Stream`，但临时探针 signal（`application_front_switched`/`application_activated`/`application_launched`/`window_focused`）全部零事件；对照 cmux 的同批事件正常。探针与 `/tmp` 文件已清除，signal 已全部移除。
- 结论：daemon 在推送前丢了这次切换（源码 `event_loop.c:349` 在找不到 `struct application` 时直接 return），脚本根本没被调用；改脚本无法修复。已按方案 1 修改 `src/event_loop.c`：该分支现在也更新 `front_pid`/`last_front_pid`/`switch_event_time` 并推送 `application_front_switched`，lost-event 重放保留；版本 bump 7.2.48，man 日期 2026-12-04。构建 0 warning、C 测试 6/6、脚本测试 42/42；用户 `make deploy` 并手动重启后实测确认修复。ai-base `3d1587a`（功能）/ `0b5e568`（版本）/ `a9144c3`（AI）；dev `8714ced`/`0c214d4`；master `239787c`/`7daadf8`。

## PS5Stream 弹窗被全屏窗抢焦点（2026-12-04，7.2.49 待部署）
- 现象：PS5Stream 全屏时点退出确认弹窗，焦点被脚本拉回全屏 Space；脚本日志为 `pid=26134 wid=1299 space=2 fullscreen=1 action=land-ok`，而 System Events 同时看到 `AXWindow, AXDialog`，yabai 查询只有 wid 1299 的 `AXStandardWindow`/`is-native-fullscreen=true`。
- 修复：`examples/app_fast_land.sh` 在目标为全屏时检查该 pid 的 AX 子角色；含 `AXDialog` 则记 `skip-unmanaged-dialog` 并退出，不切换 Space。只读探针（6 类 signal）与临时 helper 已删除。
- 验证：脚本 stub 增加 `osascript` 与 AXDialog 用例，44/44；C tests 6/6；`make BUILD_PATH=/tmp/yabai-7.2.49-build` 0 warning；用强制 front stub 真机复现时日志 `skip-unmanaged-dialog`、Space 保持 6。安装脚本已更新到 `~/.config/yabai/app_fast_land.sh`；源码版本 7.2.49，未部署新二进制、未提交。

## 原生窗口拖动失效（2026-12-04，重启后恢复，根因未定位）
- 现象：无修饰键拖动非 Finder 窗口失效；Finder 可拖。用户 11:16 停过 yabai，但停止期间复测仍失败，不能把 daemon 停止当根因。
- 取证：7.2.48 未改鼠标处理；HID 修饰键全 0、无第三方 event tap；WindowServer tags/transform 正常，未见 yabai 代理窗口；Dock `workspaces-auto-swoosh` 与 drag-state 原地清理均无效。
- 处置：清掉探针与临时文件，把 `workspaces-auto-swoosh` 恢复原值 `0` 并通知 Dock；用户 12:01 重启且开启 yabai 后全部正常。
- 状态：重启恢复但无法保证后续不复现；不要写成已定位/已修复，复发时按系统会话状态取证，勿反复做表层 GUI 试探。

## macOS 27.2 支持（7.2.7–7.2.13，已验证）

- 27.2 Dock `2571.1.32.402`；旧扫描越过 `__TEXT` 进入保护页导致 Dock 崩溃循环，恢复为停 yabai → 移 osax → kickstart Dock → 重启。
- 安全护栏：扫描钳制到 `__TEXT` 尾部；未知 Dock 构建 fail-closed；27.x 构建白名单。
- 27.2 profile：create helper `0x20ce00`，Spaces 单例槽 `0x329be0`，空数组单例 `0x2ef0d8`；create/focus/destroy/move/排序均真机验证。
- 空间编号恢复全局编号；skhdrc 已回滚为直接 N。

## 焦点与 Space 切换（7.2.14–7.2.40）

- `window --focus` 已包含目标 space 不可见时的 `space_manager_focus_space` + `space_manager_wait_until_visible` + `window_manager_focus_window_with_raise`；不要再先调 `space --focus`，否则动画竞态。
- 7.2.18：`skip_window_focus_animation` 默认 off；auto-swoosh=false 与 skip-off 配套，避免两个切换互相点火。
- 7.2.23–7.2.40：反复修复 fast landing 回弹、目标窗口、显示器和输入门。最新修正是 C fast-focus 的任意 HID 输入门 + focused-first 选择；运行时尚未部署。
- 当前 8 次真实样本证明多窗口 IntelliJ 落到 `AXFocusedWindow=15149`，不再落错窗口；单次总延迟约 300–360ms。

## 空间身份修复（7.2.6，已验证）

- 27 create 曾把显示器 UUID 当空间身份，`com.apple.spaces` 持久化重复身份，开机丢桌面。
- 修复：create 使用 `CFUUIDCreate` 新身份并校验落点；清理域后需确认空壳再重启；修复后三屏 order `[1]/[6]/[7]`，壁纸恢复。

## Dock 动画调查

- Dock 参数层未证明可关闭 Cmd+Tab 的 WindowServer 过渡；`SLSTransactionSetManagedDisplayIsAnimating` 改 0 后动画仍在。
- 2026-10-29 18:48 直接 root LLDB attach WindowServer 导致 SIGSTOP/GUI 冻结；**禁止再次 attach**，只能非停止采样或带 watchdog 短时 attach。
- 结论：保留系统过渡；不要在 signal 后继续追动画。

## 历史锚点

- 全屏还原 workaround 已在 7.2.22 退役；macOS 已修复。
- macOS 27 空间创建完整历程：`docs/plans/2026-10-28-macos-27.2-support.md`、`domains/space-management/`。
- 7.2.0–7.2.22 详细时间线：`memory-bank/archive/activeContext-2026-10.md`（如缺，查 progress 历史摘要）。
- 7.2.23–7.2.40 细节：`progress.md` 当前阶段摘要。

## 已知限制（暂不处理）

| 问题 | 原因 |
|---|---|
| 跨 space 失焦窗口透明度不恢复 | 原版设计 |
| 10 次重试魔法数字 | Apple 未暴露相关 API |
| Dock 底部 53px 间隙 | 无稳定重现，暂缓 |
| 总切换延迟 <200ms | 需预激活接管 Cmd+Tab，属独立功能 |

## Memory Bank 状态

| 文件 | 目标 |
|---|---|
| activeContext.md | ≤150 行 |
| progress.md | ≤100 行 |
| systemPatterns/techContext | 保持 ≤80 行 |
| 领域文件 | 每领域五件套，≤200 行 |
