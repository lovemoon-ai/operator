# RFC: 裸手数采去遥控器化 —— Blueprint 组件 spec 草案

状态：**草案，待 holodeploy 对接确认后实现**（实现前不改 `specs/blueprint/v1.json`）
记录日期：2026-10-28
来源：holodeploy 任务 `b51abc32-0dbd-4994-8d41-c050cf3f47c0`（分支 `ce6489`）
基线：Operator `main` @ `c072e06`（VERSION 1.1.0-rc.1）

本文是对接用的接口草案。定稿后，规范性定义以 `specs/blueprint/v1.json`、生成的
组件参考 `docs/blueprint/` 和 `claw/architecture/blueprint.md` 为准，本文删除或缩成
指针（仓库不保留历史 RFC）。

## 0. 总体决定

| 需求 | 决定 |
| --- | --- |
| 1 倒计时 | 新 primitive **`countdown`**：头锁定、最上层合成层；机器人端绑定 `remaining_ms` + 刷新 token，头显按**接收时刻外推**，无事件。 |
| 2 文字绑定 / 瞬时按钮 | 新 primitive **`menu_action`**（瞬时动作行，`system_menu` 宿主，手掌菜单与手柄菜单共用）；现有 `menu_item` / `palm_menu` / `controller_menu` 增加可选 `text` / `title` / `detail` 绑定。 |
| 3 布局容量 | 所有 `system_menu` 声明增加 `order`；`menu_action` 的 `style: danger` 固定置顶整行；机器人区一屏 1 个危险行 + 6 个普通格（2 列 × 3 行），超出才分页；系统项收到底部窄条。 |
| 4 虚拟摇杆 | 新 primitive **`hand_joystick`**：与 `xr_state.hands` 同一坐标；机器人端绑定原点、偏移、归一化量和 token；无事件。 |
| 5 确认反馈 | **统一机制**：所有 `system_menu` 行增加可选 `ack_sequence` / `ack_result` / `ack_text` 绑定，按 `BlueprintEvent.sequence` 回执，可多行共用一组 key。 |
| 兼容 | 新 Hello capability **`blueprint_hand_ops_v1`**；bridge 按连接剥离新 primitive，机器人端看 `peer_capabilities` 决定是否走裸手路径。 |

为什么瞬时按钮做成新 primitive 而不是 `palm_menu` 的新模式：`palm_menu` / `controller_menu`
/ `menu_item` 早已不是独立面板，只是"向系统菜单贡献一行"的三种声明形式，其契约核心是
"`value` 必填 + 事件值 = 取反后的 `value`"。瞬时语义没有 `value`，事件值也不是布尔，塞进
同一 primitive 会让 `value` 变成条件必填、事件类型变成条件类型，三端生成器和校验都要特判。
新 primitive 宿主仍是 `system_menu`，因此**自动同时出现在手掌菜单（右食指戳）和手柄菜单
（Menu 键 + 右手射线）里**，与手柄交互天然对等，不需要单独的 controller 版本。

## 1. 兼容与降级（先读）

- 头显新 APK 在 `Hello.capabilities` 通告 `blueprint_hand_ops_v1`。
- 按 `blueprint_controller_haptic_v1` 的先例，xr-bridge 对**不支持**该能力的连接剥离
  `countdown` / `menu_action` / `hand_joystick` 及其独占 state key；共享 key 保留。
  实现时把现在硬编码的 haptic 剥离改成 spec 驱动：primitive 增加
  `"peer_capability": "blueprint_hand_ops_v1"` 字段，bridge 通用处理，后续新组件不再改 bridge。
- 现有 primitive 新增的可选 property / binding（`text`、`order`、`ack_*` 等）对旧 APK
  由 `BlueprintContract.parse_blueprint` 丢弃：旧 APK 上按钮显示静态文字、没有回执，
  其余照常。这是 v1 内的增量，不需要 v2。
- **机器人端判定必须用 `SessionStats.peer_capabilities`（Rust/Python，C++ 为 stats JSON），
  不能用本地 `Blueprint::retain_supported` 或 spec hash。** `retain_supported` 只反映
  机器人端 vendored SDK 认识什么，不反映已连接 APK 支持什么。
  - 有 `blueprint_hand_ops_v1`：启用裸手菜单路径。
  - 没有：不声明裸手 STOP / 录制按钮（会被剥离），保持遥控器路径；可选地用旧
    `palm_menu` 做最小的开关项。**不得**在旧 APK 上依赖一个可能不存在的 STOP 按钮。
- 物理急停和遥控器始终是独立通道，本方案不改变它们的优先级。

## 2. 需求 1（P0）`countdown`

### 2.1 声明

| 字段 | 值 |
| --- | --- |
| host / implementation | `node3d` / `countdown` |
| singleton | `true`（同一时刻只有一个倒计时；两个并发倒计时没有合理呈现） |
| anchors | `head`（transform 忽略；位置由头显决定） |
| user_visibility_override | `false`（设置页不可隐藏，否则操作员会在不知情时被录进数据） |
| events | 无 |

Properties：

| 名称 | 类型 | 默认 | 范围 | 说明 |
| --- | --- | --- | --- | --- |
| `stale_after_ms` | number | 500 | 100–5000 | 超过该时长未见新 `sample` 即立即隐藏 |
| `outcome_ms` | number | 1200 | 0–3000 | 结束提示显示时长；0 = 不显示结束提示 |
| `text` | string | `""` | | 说明文字默认值 |
| `cancel_hint` | string | `""` | | 取消提示默认值，空则不显示 |

Bindings：

| 名称 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `active` | boolean | 是 | 是否在倒计时 |
| `remaining_ms` | number (0–60000) | 是 | **机器人端发布这一帧时**的剩余毫秒 |
| `total_ms` | number (0–60000) | 否 | 总时长，用于进度环；缺省时只画数字 |
| `sample` | integer，`semantics: refresh_token` | 是 | 每次发布 `remaining_ms` 都必须换新值 |
| `text` | string | 否 | 说明文字，如"开始录制""进入遥操" |
| `cancel_hint` | string | 否 | 如"再按一次取消" |
| `outcome` | string，enum `""` / `started` / `cancelled` | 否 | 结束状态 |
| `outcome_text` | string | 否 | 如"已开始""已取消：追踪丢失" |

### 2.2 时钟语义：剩余时长 + 接收时刻外推

头显与机器人之间没有共享时钟（`BlueprintEvent.timestamp_ns` 和 `xr_state` 在头显
`godot_ticks_ns` 域，机器人端 host clock 是独立单调域），因此**不传截止时间**：

1. 机器人端持有权威截止时刻 `deadline`（自己的单调钟）。倒计时期间以 ≥10 Hz 发布
   `remaining_ms = max(0, deadline - now)`，每次 `sample` 递增。
2. 头显在 `sample` 变化时记录本地接收时刻 `t_rx`，显示值
   `shown = remaining_ms - (now - t_rx)`，下限 0。
3. 新样本与当前显示值差 < 150 ms 时在 200 ms 内平滑追上，避免数字抖动；差更大时直接跳变。
   数字显示 `ceil(shown / 1000)`。
4. 网络单向延迟只会让头显显示**晚于**机器人端（通常 10–50 ms）：机器人端开始录制时头显可能
   还显示极短的"1"，不会出现"显示已到 0 但还没开始"的反向误差。
5. 显示到 0 后保持，直到机器人端发 `active=false`。头显**从不**因到 0 触发任何动作，也不发事件。

### 2.3 消失与降级（必须立即生效）

以下任一条件成立的那一帧隐藏，不做淡出：

- `active == false` 且没有待显示的结束提示；
- 距最后一次 `sample` 变化超过 `stale_after_ms`；
- `visible` 为 false、运行时 suspended（设置打开、应用暂停/失焦）、断连、Blueprint 替换/清除；
- `remaining_ms` / `sample` 缺失或非法。

第一份 `active=true` 的样本立即显示（不像 haptic 那样首帧静默）。

### 2.4 结束提示

当状态从"正在显示倒计时"变为 `active=false`、`outcome` 非空、且该帧 `sample` 是新的时，
显示 `outcome_text`（缺省为本地化的"已开始/已取消"）`outcome_ms` 毫秒，`started` 绿色、
`cancelled` 琥珀色。结束提示期间新的 `active=true` 立即替换它；2.3 的断连等条件立即清除。
没见过对应倒计时的 `outcome`（例如刚连上就收到）不显示。

### 2.5 呈现

- 头锁定、视野正中、距眼 1.2 m 的独立合成层，sort order 高于系统菜单（新常量
  `COUNTDOWN := 22`），不参与射线/触摸命中，不捕获遥操输入。
- 无背景板：大号数字（视角约 6°）+ 细进度环（有 `total_ms` 时），下方一行说明文字、更小一行
  取消提示；带描边，透视和视频上都可读。每整秒数字做一次 120 ms 缩放弹跳。
- 这是对"机器人消息不进头锁定 HUD"原则的**有界例外**：只在倒计时期间存在、自动消失，
  其余机器人消息仍在菜单 detail 中。

### 2.6 机器人端用法

```python
countdown = BlueprintComponent.countdown(
    "rec.countdown",
    active_binding="cd.active", remaining_ms_binding="cd.remaining_ms",
    sample_binding="cd.sample", total_ms_binding="cd.total_ms",
    text_binding="cd.text", cancel_hint_binding="cd.hint",
    outcome_binding="cd.outcome", outcome_text_binding="cd.outcome_text",
)
# 倒计时期间 ≥10 Hz：
session.blueprint.update({"cd.active": True, "cd.remaining_ms": rem, "cd.total_ms": 3000,
                          "cd.sample": n, "cd.text": "开始录制", "cd.hint": "再按一次取消"})
# 结束：
session.blueprint.update({"cd.active": False, "cd.outcome": "started",
                          "cd.outcome_text": "已开始", "cd.sample": n + 1})
```

## 3. 需求 2（P0）`menu_action` 与按钮文字绑定

### 3.1 `menu_action`

| 字段 | 值 |
| --- | --- |
| host / implementation | `system_menu` / `menu_action` |
| singleton | `false` |
| anchors | `world`（与 `menu_item` 一致；位置完全由系统菜单决定） |
| user_visibility_override | `false`（STOP、录制控制不应被用户在设置里隐藏） |
| events | `action`：`action_property = "action"`，`value_type = "string"` |

Properties：

| 名称 | 类型 | 默认 | 说明 |
| --- | --- | --- | --- |
| `action` | string，必填 | | 事件 action 名 |
| `text` | string | `""` | 主文字默认值 |
| `detail` | string | `""` | 副标题默认值（小字第二行） |
| `unavailable_text` | string | `""` | 不可用时替换主文字；空则保留主文字并置灰 |
| `style` | string enum `normal` / `primary` / `danger` | `normal` | 静态样式，决定布局位置（见 4） |
| `order` | integer −100..100 | 0 | 排序（见 4） |
| `item_key` | string | `""` | 与现有语义相同 |

Bindings（均可选）：

| 名称 | 类型 | 说明 |
| --- | --- | --- |
| `text` | string | 主文字，如"站立 → 遥操""结束 03:12" |
| `detail` | string | 副标题 |
| `available` | boolean | 默认 true；false 时置灰不可按 |
| `visible` | boolean | 公共 binding |
| `highlight` | boolean | 强调态（呼吸描边），如"录制中" |
| `intent` | string | 见 3.2，作为事件值回传 |
| `ack_sequence` / `ack_result` / `ack_text` | | 见第 6 节 |

### 3.2 事件语义

按下（触摸：指尖首次进入按压深度；射线：在同一按钮上按下并释放）即发一次
`BlueprintEvent{component_id, action, value: <intent>, sequence, timestamp_ns}`：

- `value` 是**按下那一刻头显正在显示的** `intent` 绑定值（未绑定为 `""`）。机器人端用它做
  竞态检查：例如显示"站立 → 遥操"时 `intent="enter_teleop"`，若机器人端状态已变，收到过期
  intent 应拒绝，而不是执行相反动作。这对应现有开关行"显示值与期望值一致才发事件"的保护；
  瞬时按钮没有 `value`，所以由机器人端显式给出意图。
- 头显不维护任何开关值；同一次接触不会重复触发，指尖离开释放距离后才能再次触发
  （沿用现有 8 mm 按压 / 26 mm 释放滞回）。
- `timestamp_ns` 是头显 `godot_ticks_ns`，**与 `XrStateFrame` 时间戳同一时间域**，机器人端
  可以据此在已录数据中精确定位按下时刻（例如裁掉"结束录制"点击动作那一段）。
- 按钮不可用、不可见、刚重排（见 4.3）、运行时 suspended 或连接代际已变时不发事件，只在本地
  给出拒绝反馈。

### 3.3 样式与按下反馈

- `normal` 深灰底；`primary` 蓝；`danger` 红底白字、整行加高、粗描边。
- 接近（arm）：外发光随距离增强；按下：按钮下沉 + 白色闪光 180 ms + 点击音；手柄模式另加
  一次短振动。`danger` 闪光更强并用独立音效。
- 发出事件后若该行绑定了回执（第 6 节），进入"已发送"态（细进度描边），直到回执或超时。

### 3.4 现有开关行的文字绑定

`menu_item`、`palm_menu`、`controller_menu` 增加可选 binding（只增不改）：

| binding | 说明 |
| --- | --- |
| `text` | 绑定后**覆盖** `locked_text` / `unlocked_text` 的状态文字（不可用时仍用 `unavailable_text`） |
| `title` | 覆盖静态 `title` |
| `detail` | 每行副标题（`controller_menu` 已有的 `detail` 保持原含义：菜单底部详情） |

另加可选 property `order` 和第 6 节的 `ack_*`。开关语义、事件值（取反后的布尔）、
`dispatch_menu` 的期望值校验不变。`menu_select` 同样获得 `order` 和 `ack_*`。

## 4. 需求 3（P1）手掌菜单布局与容量

### 4.1 排序和分组

面板自上而下：

1. **危险行**：`menu_action` 且 `style=danger` 的可见行，整行宽，固定在机器人区最上方，
   位置不随其他行增减变化（STOP 的肌肉记忆位置）。超过 1 个时其余按普通行处理。
2. **机器人区**：其余可见机器人行按 `(order, 声明顺序)` 升序，2 列网格，一屏最多 6 格
   （3 行）。超过 6 格时最后一行变为翻页控件（每页 4 格），因此建议机器人端控制在 6 项以内。
3. **系统区**：设置 / 连接 / 重新居中 / 视频开关缩成底部一条小按钮，与机器人区之间用分隔线
   和 ≥20 mm 间隔区分，带"系统"小标题。机器人 Blueprint 不能向这一区添加或改变内容。

手柄模式使用同一布局（射线点击），两种输入看到同一张菜单。

holodeploy 预计的项目：STOP（danger）、模式切换、开始/结束录制、成功、失败 ——
1 个危险行 + 最多 4 格，不需要翻页。建议 `order`：模式切换 0、录制 10、成功 20、失败 21。

### 4.2 尺寸（裸手模式，面板宽 0.20 m）

| 元素 | 尺寸 | 间距 |
| --- | --- | --- |
| 危险行 | 184 × 44 mm | 下方 12 mm |
| 普通格 | 86 × 40 mm | 列间 12 mm、行间 12 mm |
| 系统按钮 | 约 40 × 28 mm | 8 mm |
| 面板外边距 | 8 mm | |

依据：现有面板普通行 162 × 35 mm、行距只有 5 mm，而 PICO 4 Ultra 指尖追踪抖动约 5–10 mm，
5 mm 间隔不足以避免相邻误触。新尺寸让每个目标短边 ≥ 40 mm、间隔 ≥ 12 mm，在按压滞回之外
再留一倍抖动余量。真机数采后再调。

### 4.3 重排保护

"成功/失败"只在等待标注时出现，行的增减会让手指下方换成另一个按钮。规则：

- 任意行的可见性、顺序或数量变化时取消当前接触；**位置发生变化的格子** 300 ms 内不接受按下，
  且指尖必须先离开到释放距离之外才能再次按下。
- 危险行位置固定，不受此锁定（STOP 永远立即可按）。
- 只改文字 / available / highlight 不触发重排锁定。

### 4.4 与 PICO 系统手势的冲突评估

- PICO 系统手势需要拇指与食指**捏合**；我们的菜单要求左手**五指张开**（openness ≥ 0.72 进入、
  < 0.55 退出）且掌心朝向头显。两个姿态互斥：用户一捏合，菜单先隐藏，不会"捏合同时戳到按钮"。
- 戳击用右手食指伸直、掌心背向自己，不构成 PICO 的掌心朝向 + 捏合姿态。
- 剩余风险：遥操中左手抓取（捏合）时恰好掌心朝向脸，会唤起 PICO 系统菜单——这与本菜单无关，
  现有裸手遥操已存在。系统菜单弹出会让应用失焦/暂停；APK 已在暂停/恢复时关闭菜单并 suspend
  运行时（倒计时隐藏、事件停发）。**机器人端应把头显失焦 / xr_state 中断当作停止遥操处理。**
  具体系统手势形态和失焦通知时延需在 PICO 4 Ultra 真机确认。
- **遥操中呼出菜单的真正问题是手臂跟随**：掌心菜单打开时 `xr_state.hands` 并不冻结，机器人
  左臂会跟着"抬掌看菜单"运动，右臂会跟着"戳"运动。见 4.5。

### 4.5 建议（需 holodeploy 确认）：`xr_state` 增加 UI 占用标记

在 `XrStateFrame` 增加可选字段（新 xr_state 能力 `xr_state_ui_capture_v1`）：

```json
"ui_capture": {"left_hand": true, "right_hand": true, "since_ns": 123456789}
```

- 左手：手掌菜单可见期间为 true；右手：指尖处于任一菜单按钮的接近区内为 true。
- `since_ns` 为本次占用开始时刻（`godot_ticks_ns`）。机器人端可据此冻结对应手臂跟随，并把录制
  结尾裁到菜单出现之前，而不只是裁到按下时刻。
- 头显只上报事实，冻结与裁剪策略由机器人端决定。

这是 wire 协议改动（不属于 Blueprint）。如果 holodeploy 选择在机器人端用手关节自行判定，
可以不做；请在对接时明确。

## 5. 需求 4（P1，G1）`hand_joystick`

### 5.1 声明

| 字段 | 值 |
| --- | --- |
| host / implementation | `node3d` / `hand_joystick` |
| singleton | `false`（左右手各一个实例） |
| anchors | `world`，component transform 必须为恒等（与 `hand_model` 相同约定） |
| user_visibility_override | `true` |
| events | 无 |

Properties：

| 名称 | 类型 | 默认 | 范围 | 说明 |
| --- | --- | --- | --- | --- |
| `side` | string enum `left`/`right`，必填 | | | 配色/标签位置 |
| `mode` | string enum `planar` / `lateral` | `planar` | | `planar`：二维圆盘（左手行走）；`lateral`：一维横条（右手转向） |
| `dead_zone_m` | number | 0.02 | 0–0.1 | 死区半径（米） |
| `saturation_m` | number | 0.10 | 0.02–0.3 | 饱和半径（米） |
| `stale_after_ms` | number | 300 | 50–2000 | |
| `color` | color | `#4fc3f7` | | |

Bindings：

| 名称 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `active` | boolean | 是 | 握拳中 |
| `origin` | number_array 长度 3 | 是 | 握拳时的原点 |
| `frame` | number_array 长度 4 | 是 | 摇杆坐标系朝向 `[qx,qy,qz,qw]`，局部 −Z 前、+X 右、+Y 上（通常取握拳时头部 yaw） |
| `displacement` | number_array 长度 3 | 否 | 当前手相对原点的原始位移（米，同一坐标） |
| `axes` | number_array 长度 2 | 是 | 归一化量 `[右, 前]`，−1..1，已过死区和饱和 |
| `dead_zone_m` / `saturation_m` | number | 否 | 覆盖同名 property |
| `text` | string | 否 | 如"0.42 m/s""左转 30°/s" |
| `sample` | integer refresh_token | 是 | 每次发布换新 |

### 5.2 坐标系

`origin`、`displacement`、`frame` 与机器人端收到的 **`XrStateFrame.hands` 关节位置同一坐标
（米，Y-up，头显 play space）**，机器人端不做任何轴变换。头显用与 `hand_model` 相同的
`S = T_XROrigin * T_reference_frame * Scale(world_scale)` 放进场景。XROrigin / 参考空间 /
重新居中变化时组件隐藏，直到看到变化之后的新 `sample`。

### 5.3 呈现

- `planar`：在 `frame` 的水平面、`origin` 处画死区圆（暗）和饱和圆（亮细环）；`displacement`
  处画小球表示手的实际位置；从中心画箭头，方向与长度 = `axes × saturation_m`，颜色随幅值由冷
  变暖；|axes| 到 1 时饱和环高亮。
- `lateral`：沿 `frame` +X 画 ±`saturation_m` 的横条，中间死区段暗色，滑块位置 = `axes[0]`。
- `text` 显示在原点上方 6 cm、面向头部。
- 低不透明度、无深度写入，不遮挡手；不参与任何交互。

### 5.4 消失

`active=false`、`sample` 超过 `stale_after_ms` 未变、数据非法、空间失效、suspended、断连任一
成立即在该帧隐藏。握拳判定、原点、死区、饱和全部在机器人端，头显不根据手关节做任何推断。

## 6. 需求 5（P2）统一回执反馈

所有 `system_menu` 宿主的 primitive（`menu_action`、`menu_item`、`palm_menu`、
`controller_menu`、`menu_select`）增加三个可选 binding：

| binding | 类型 | 说明 |
| --- | --- | --- |
| `ack_sequence` | integer (≥0) | 机器人端处理的那条 `BlueprintEvent.sequence` |
| `ack_result` | string enum `accepted` / `rejected` / `deferred` | `deferred` = 已被倒计时等流程接管 |
| `ack_text` | string | 原因/提示文字，空则用本地化默认 |

规则：

- 头显记住每行最近发出的事件 sequence。只有 `ack_sequence` 等于**该行**最近发出的 sequence
  时该行才显示反馈，其他行忽略。因此多行可以共用一组 key（推荐 `ui.ack.sequence` /
  `ui.ack.result` / `ui.ack.text`），机器人端每处理一个事件写一次。
- 反馈：`accepted` 绿色勾 + 文字 1.2 s；`rejected` 红色短抖 + 文字 2 s（手柄模式附错误振动）；
  `deferred` 琥珀色 + 文字，保持到下一次回执或 3 s。
- 绑定了 `ack_sequence` 的行，发出事件 2 s 内没有匹配回执时显示灰色"无响应"。未绑定的行只有
  按下反馈，没有等待态。
- 断连、Blueprint 替换、suspended 时清空所有待回执；旧连接的回执不会点亮新连接的按钮
  （运行时按连接重建，sequence 随之失效）。
- `input_binding` 保留自己的 `acknowledged_request` 协议（它的 ack 驱动安全相关的
  reset-required 状态，语义不同），不并入。

## 7. 组合示例（holodeploy 参考）

| 场景 | 机器人端做法 |
| --- | --- |
| 开始录制 | 按 `rec.toggle`（`intent="start"`）→ 回 `deferred`"倒计时中" → `countdown` 3 s → 到点开始录制 → `outcome=started`，按钮文字变"结束 00:00"并每秒更新 |
| 取消倒计时 | 倒计时中 `intent` 绑定为 `"cancel"`、文字"取消"，再按一次 → `outcome=cancelled` |
| 结束录制 | 按 `rec.toggle`（`intent="stop"`）→ 立即结束，用 `timestamp_ns`（或 4.5 的 `since_ns`）裁尾 → 显示"成功""失败" |
| 标注 | "成功/失败"是 `menu_action`，`visible` 只在等待标注时为 true；按下后 `accepted` 并隐藏 |
| 模式切换 | `mode.toggle`，文字"站立 → 遥操"，`intent="enter_teleop"`；进入遥操走 2 s `countdown` |
| STOP | `style=danger`，按下即软急停，回 `accepted` |
| 行走 | 站立/摇杆模式下两个 `hand_joystick`（左 `planar`，右 `lateral`） |

## 8. 待 holodeploy 确认

1. 4.5 的 `xr_state.ui_capture` 是否需要（遥操中是否要冻结手臂 / 精确裁剪）。
2. `menu_action` 用 `intent` 做竞态检查是否满足需求。
3. 倒计时期间 ≥10 Hz 发布 `remaining_ms` + `sample` 是否可接受（默认 500 ms 判过期）。
4. `hand_joystick.frame` 由机器人端给出（推荐握拳时头部 yaw）是否可行。
5. 一屏 1 个危险行 + 6 格是否够用。

## 9. 实现与交付计划（确认后）

1. `specs/blueprint/v1.json` 增加三个 primitive、现有菜单 primitive 的可选字段、
   `peer_capability` 字段；更新生成器与 Python/Rust/GDScript 三端绑定。
2. bridge 的 haptic 剥离改成 spec 驱动的 peer capability 剥离。
3. XR：`countdown_view`、`hand_joystick_view`、`system_menu_view` 新布局、回执状态、重排锁定；
   `session.gd` 通告 `blueprint_hand_ops_v1`。
4. Python builder + docstring、`scripts/blueprint_docs/examples/*.py`、illustrations，重新生成
   `docs/blueprint/` 与 Rust/C++ 文档示例测试；更新 `claw/architecture/blueprint.md`。
5. 校验：spec/docs `--check`、`python/tests`、`cargo test -p operator-xr`、liboperator CTest、
   `cicd/validate_xr_features.py`、PICO/Quest 严格导出日志；真机清单（PICO 4 Ultra 优先）：
   戳击误触率、重排锁定、系统手势、倒计时可读性、摇杆显示对齐。
6. 交付 SDK commit（holodeploy vendor 并更新 `blueprint_spec` sha256）和对应 APK 版本。
