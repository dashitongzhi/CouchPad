# CouchPad Agent 配置指南

> **平台优先级**：本项目核心聚焦 **macOS 电脑端 + iOS 手机端** 深度体验；Windows 与 Android 列入未来计划（Roadmap），日常开发与验证无需投入 Windows / Android 构建调试。

本项目电脑端所有快捷按钮均由 [`desktop/config.yaml`](desktop/config.yaml) 声明式驱动（菜单栏应用 `CouchPad.app` 通过符号链接共享同一配置），且守护进程内置 `notify` 文件监听，**修改保存后 250ms 内自动热重载并实时同步到手机端**，无需重启或重编 App。

## 给 Agent 修改快捷键的步骤

1. 编辑 `desktop/config.yaml`（保留 `auth.token` 不要清空）；
2. 在 `groups` 下增删改 `items`（每个 `id` 需全局唯一）；
3. 运行校验确认无语法错误：
   ```bash
   cd desktop && ./target/release/couchpad-daemon --validate
   ```

## 支持的动作类型（`action.type`）

- `open_url`：`{ type: open_url, url: "https://..." }`
- `hotkey`：`{ type: hotkey, keys: ["mod", "shift", "["] }`（`mod` 在 macOS 自动映射 `cmd`，Windows 映射 `ctrl`）
- `shell`：`{ type: shell, macos: "...", windows: "..." }`（仅在电脑本地按 `id` 执行，原文绝不下发手机端）
- `media`：`{ type: media, command: "..." }`
  - 支持：`voice_input`（自动识别当前输入法：豆包/ABC→`Fn`、微信→`Ctrl`、Chatterfly→`左Option`、Apple拼音→`F5`）、`play_pause`、`next_track`、`prev_track`、`volume_up`、`volume_down`、`mute`、`brightness_up`、`brightness_down`、`input_source`（切换输入法 `⌃Space`）、`lock_screen`、`mission_control`、`app_expose`、`show_desktop`
- `sequence`：`{ type: sequence, steps: [ ... ] }`（按顺序组合多个动作）

## 可用图标名（`icon`）

`mic`, `waveform`, `grid`, `maximize`, `monitor`, `command`, `octagon-x`, `file-search`, `panel-left`, `square-terminal`, `bug`, `github`, `globe`, `book-open`, `layers`, `arrow-left`, `arrow-right`, `arrow-up`, `arrow-down`, `x`, `copy`, `check-square`, `scissors`, `save`, `plus`, `clipboard`, `terminal`, `play`, `pause`, `skip-forward`, `skip-back`, `volume-2`, `volume-1`, `volume-x`, `sun`, `moon`, `lock`, `code`, `folder`, `camera`, `undo`, `redo`, `eye-off`, `power`, `keyboard`, `search`, `refresh`, `settings`, `zap`
