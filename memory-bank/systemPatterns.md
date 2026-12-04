# System Patterns - yabai

## Core Architecture Patterns

### Event Loop (Event-driven)

```
Carbon Event Tap → Event Handler → Window Manager Update → IPC Response
SkyLight Observer → Callback → State Update → Client Notification
```

- 信号语义：`application_front_switched` 一次切换连发多个事件（实测一次 `activate` 5 个 pid，仅 1 个真 frontmost），重激活也会发；消费方必须核对 frontmost 与 `YABAI_RECENT_PROCESS_ID`。不要在脚本层补显示器/Space 焦点（`display --focus` 会抢别的显示器菜单栏，`skip-fullscreen-hold` 会挡住 Cmd+Tab）——macOS 已在 App 激活时完成这些切换

- 事件推送不依赖 AX application 对象已注册：前台切换即使找不到 application（`event_loop.c` 的 no-application 分支），也要更新 `front_pid`/`last_front_pid` 并推送 `application_front_switched`，否则调试构建 / 无 AXWindow role 的 App 完全无事件，脚本层无法补救（PS5Stream，7.2.48）

### Window Tree (BSP - Binary Space Partition)

```
                    [Root]
                   /      \
              [Left]      [Right]
             /     \      /      \
         [Win1]  [Win2] [Win3]  [Win4]
```

- Insert: split parent, rebalance；Remove: merge siblings；Types: BSP / Stack / Float

### IPC Protocol (Unix Domain Socket)

- Path: `/tmp/yabai_<user>.socket`（daemon）；`/tmp/yabai-sa_<user>.socket`（scripting-addition）
- 格式: `<opcode> [args...]`；响应 JSON/纯文本

## Memory Management

- Arena allocators for window tree nodes；无 RAII，需显式记录 alloc/free 契约

## Scripting Addition Injection

```
payload.m → payload dylib (arm64e) ─┐
loader.m  → loader binary          ─┴→ xxd -i 内嵌到 yabai 二进制
→ 安装到 /Library/ScriptingAdditions/yabai.osax（SIP 部分关闭）
→ Dock 启动时加载 loader，loader dlopen payload 到 Dock 进程内
```

## 领域层指针（细节见 `memory-bank/domains/`，R19）

- **空间创建三代实现 / 空间不变量** → `domains/space-management/principles.md`
- **pattern 编写、单例定位、版本适配流程** → `domains/dock-reverse-engineering/{principles,scenarios,practices}.md`
- **SA 协议、属性位、版本门** → `domains/scripting-addition/{principles,practices,references}.md`
- 本文件只保留**横切**结构（事件循环 / 窗口树 / IPC / 注入流程），其余不在此重复

## Manual UI Path (28 layers, macOS 26)

```
RunLoop Source1 (HIServices) → mshPerform → ... → #05 (0x22abb8) array append
```

（完整调用链与地址见 `docs/reverse-engineering-manual-path-complete-analysis-macos26.md`）

## 临时内存池 ts_* 的返回值不可 free（2026-10-10 事故）

`src/misc/ts.h` 的 `ts_alloc_list` / `ts_alloc_aligned` / `ts_alloc_unaligned` 返回的是 `g_temp_storage` 大块临时内存里的偏移指针，只由 `ts_reset()` 整体回收。**对它们调用 `free()` 会触发 libmalloc abort**（`POINTER_BEING_FREED_WAS_NOT_ALLOCATED`）→ 进程被 launchd 反复拉起（表现为"一直重启 + 系统卡"）。

- 典型来源：`space_window_list()` / `space_window_list_for_connection()` 的返回值（既有调用者都不 free，正是此原因）
- 排查特征：崩溃栈顶出现 `___BUG_IN_CLIENT_OF_LIBMALLOC_POINTER_BEING_FREED_WAS_NOT_ALLOCATED`，上一帧是自家函数
- 护栏：新增代码若接手这类指针，**不要 free**；合并前跑一次"变量赋值来源 vs free 调用"的静态比对
