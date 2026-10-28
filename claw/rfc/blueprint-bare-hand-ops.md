# 裸手数采去遥控器化：Blueprint 组件（已实现）

状态：**已实现，待 PICO 4 Ultra 真机验收**
来源：holodeploy 任务 `b51abc32-0dbd-4994-8d41-c050cf3f47c0`（分支 `ce6489`）；
接口草案 `06f25ec` 经 holodeploy 2026-10-28 逐条确认。
跟踪 Issue：`98c203d0-4dc7-4536-af70-3f13354f1a8a`。

规范性定义不在本文：

- 字段、类型、范围、事件：`specs/blueprint/v1.json`（`countdown`、`menu_action`、
  `hand_joystick`，以及菜单行的 `text`/`title`/`detail`/`order`/`ack_*`、primitive 级
  `peer_capability`）。
- 行为与生命周期：`claw/architecture/blueprint.md`（"Peer capability gating"、裸手操作章节）。
- `xr_state.ui_capture` 与挂起时停发：`claw/architecture/wire-protocol.md`。
- 组件参考与示例：`docs/blueprint/components/{countdown,menu_action,hand_joystick}.md`。

本文只保留对接结论，接口变化时以上述文件为准。

## 能力名（最终）

| 能力 | 含义 |
| --- | --- |
| `blueprint_hand_ops_v1` | 头显支持 `countdown`、`menu_action`、`hand_joystick`；不支持的连接由 xr-bridge 按 `peer_capability` 剥离这些组件及其独占 state key。 |
| `xr_state_ui_capture_v1` | 头显每帧 `XrStateFrame` 都带 `ui_capture`；字段缺失 = 未知（旧 APK），不是 false。 |

机器人端用 `SessionStats.peer_capabilities` 判定；`retain_supported` 只反映本地 SDK。

## 与 holodeploy 确认的结论

1. `ui_capture`：`{"left": {"active", "since_ns"}, "right": {...}}`，每帧必有；按侧定义，
   与输入方式无关（手掌菜单可见 / 手柄菜单打开 → 左；食指进入按钮接近区 / 射线指向或按住菜单
   → 右；`menu_select` 对话框打开 → 双侧）。`since_ns` 为本次占用开始时刻，空闲为 0；与
   `XrStateFrame.timestamp_ns`、`BlueprintEvent.timestamp_ns` 同为 `godot_ticks_ns`。
   设置打开、应用暂停或失焦时 `xr_state` 整体停发，没有显式挂起标记，机器人端按断帧超时处理。
2. `menu_action.intent`：事件值为按下时显示的 intent；字符串长度无单独上限（受消息大小限制），
   128 字节以上可用。头显在 intent 已变化时本地拒绝并提示“已变化，请重试”。
3. 倒计时：机器人端 20 Hz 发布 `remaining_ms` + 新 `sample`，`stale_after_ms` 默认 500。
4. 摇杆 `frame` 由机器人端给出（握拳时头部 yaw），坐标与 `XrStateFrame.hands` 相同。
5. 布局：1 个 danger 行 + 一屏 6 格，holodeploy 用 STOP + 4 格，`order` 0/10/20/21。
6. 回执：多行共用 `ui.ack.sequence`/`result`/`text`；`BlueprintEvent.sequence` 在一个头显
   运行时实例内单调递增（Blueprint 替换不归零），且回执值须在事件发出后发生变化才生效。
   建议机器人端发布新 Blueprint revision 时省略 ack key。

## 待真机验证

戳击误触率与按钮尺寸、300 ms 重排锁定、PICO 系统手势与失焦时延、倒计时可读性、
摇杆显示与手部对齐、`ui_capture` 起止时刻。阈值在实际使用后再调。
