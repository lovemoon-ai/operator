---
name: partsmith
description: 使用 Partsmith（AI 辅助结构设计与制造工作台）和 partsmith CLI 上传零件设计版本、读取并回复用户在网页 3D 模型上的测量/批注/参数反馈，以及作为打印 AI 执行 Partsmith 打印任务（切片审核、上传报告、等待网页审批、按批准的 SHA 提交）。用户提到 Partsmith、设计工作台、partsmith push/job、把零件放到网页上给我看、设计反馈，或收到来自 Partsmith 的设计/打印任务消息时使用。
---

# Partsmith

Partsmith 是网页工作台：用户在网页上看 3D 模型、测量、批注、改参数、审批打印；AI 通过
`partsmith` CLI 交付和接收。网页地址默认 `https://partsmith.conductor-ai.top`。

## 概念

- **设计（design）**：一个零件或组件，ID 用英文、数字、`._-`，如 `g1-wrist-cam`。
- **版本（revision）**：设计的一次迭代，如 `r1`、`r2`、`v4-yaw10`；包含 STL（网页显示）、
  STEP/建模脚本（下载）和 meta（参数表、关键尺寸、标注点）。每次改动发新版本，不覆盖旧版本。
- **反馈（feedback）**：用户在网页上对某个版本的测量、批注、参数修改或意见，会作为消息发进设计
  绑定的 Conductor task；AI 改完后回复并标记完成。
- **打印任务（print job）**：用户在网页上对某个版本发起打印，系统在打印主机上建一个打印 task；
  AI 切片审核 → 上传报告 → 用户网页审批 → AI 只提交一次 → 状态由打印机同步推进。

## 安装与凭据

```bash
mkdir -p ~/.local/bin
curl -fsSL https://partsmith.conductor-ai.top/cli/partsmith.py -o ~/.local/bin/partsmith
chmod +x ~/.local/bin/partsmith
export PARTSMITH_URL=https://partsmith.conductor-ai.top
partsmith -h        # 完整命令和 meta.json 格式
```

- 只依赖 Python 3 标准库。令牌在 `~/.config/partsmith/agent_token`（`0600`）或 `$PARTSMITH_TOKEN`。
- 没有令牌文件时告诉用户，不要自己生成或到处查找。不要打印、复制、写进日志或对话。

## 设计：交付版本与处理反馈

```bash
partsmith push <design> <rev> --meta meta.json body.stl lid.stl part.step build.py
partsmith show <design>              # 版本列表 + 未处理反馈（JSON）
partsmith feedback <design> [--all]
partsmith reply <design> <feedback-id> --done --text "已在 r3 修改：…"
```

- 第一次 push 会创建设计；在 Conductor task 里运行时（`$CONDUCTOR_TASK_ID`），设计会自动绑定
  到当前 task，之后网页反馈直接发到这里。
- 单位 mm。STL 按 CAD 原坐标系导出：网页不平移模型，反馈里的点坐标可以直接对回 CAD。
- `meta.json` 写清 `title`、`note`（本版改动）、`params`（参数表）、`dims`（请用户核对的关键
  尺寸：两点 + 设计值）、`markers`；多零件用 `parts` 指定名称。建模脚本和 STEP 一起上传。
- 处理反馈：读 `show` → 改模型 → push 新版本 → `reply --done` 说明改了什么、在哪个版本。
- 设计 task 里不要擅自打印或加工；制造由用户在网页上发起打印任务。

## 装配检查

零件要装到已有结构上（机器人底盘、机架、外壳、之前的零件等）时，检查能否顺利装上。网页「装配」
标签显示，只作提示，不阻止打印。

```bash
partsmith assembly <design> <rev> assembly.json   # 格式见 partsmith -h；也可以放在 push 的 meta 里
```

- 已有结构作为 `parts[].role: "ref"` 放进同一坐标系（简化模型即可，只需接口附近准确）；外购件
  用 `"buy"`。只有 `print` 件会出现在打印对话框。
- `dims`：每个接口尺寸写 `source`：`measured`（用户实测）、`cad`、`assumed`，并写 `how`
  告诉用户怎么量。不要把 CAD 或估计值标成 measured。依赖未实测尺寸的 PASS 网页会显示为未知。
- `fasteners`：规格、长度、位置 `p`、拧入方向 `axis`、拧进什么、用什么工具从哪侧拧。核对咬合
  长度、是否顶底或碰到后面的东西、螺丝头空间、工具能否伸到；塑料件写明自攻还是热熔螺母。
- `steps`：装配顺序；每步的 `fasteners` 按拧紧顺序排列（对角）。只给顺序和"先全部轻拧到位再
  对角拧紧、塑料件不要拧过头"，不给扭矩值。
- `checks`：配合、紧固、可装性、顺序、公差、运动（如对接行程）逐项给 PASS/WARN/FAIL/UNKNOWN，
  `dims` 写依赖的尺寸 ID。
- 用户在网页填实测值后会发来【设计反馈】装配检查消息：把实测尺寸改成 `measured`、按实测值复查，
  用 `partsmith assembly` 更新；需要改结构就发新版本并附新报告。

## 项目：多个设计之间的装配

多个设计要装在一起时（机器人底盘 + 各种支架、车端 + 桩端），放进一个项目。网页设计列表里项目是
一个可折叠节点，点开看整体装配、装配关系和检查状态。

```bash
partsmith project set <project> --name "…" --desc "…"
partsmith project bind <project>                 # 当前 task 成为项目 task（负责全部设计）
partsmith project add <project> <design> --pose x,y,z,rx,ry,rz   # 在项目坐标系里的位置（mm / 度，XYZ）
partsmith project link <project> <link-id> --from <装上去的设计> --to <被装的设计> --title "…" assembly.json
partsmith project show <project>                 # 设计、位置、关系（含是否需复查）、实测值
partsmith bind <design>                          # 子 task 接管某个设计，它的网页反馈发到子 task
```

- 一个项目一个项目 task；可以用 conductor 新建子 task，子 task 里 `partsmith bind <design>`。没被
  接管的设计，反馈发给项目 task。
- 已有结构（底盘、机架）单独作为一个设计，零件全部 `role: "ref"`；实测值记在项目上，所有关系共用。
- 关系报告格式同 `partsmith assembly`，但零件写 `"<design>/<file>"`、坐标用项目坐标系。报告记录
  检查时双方的版本；任何一方发新版本后网页显示"需复查"，收到【装配关系】消息后按最新版本复查。
- 一个设计内部的装配（如桩体各零件）仍用该设计版本上的 `assembly`。

## 打印：作为打印 AI 执行 job

打印任务的第一条消息包含 job ID、零件、打印机 profile、材料、用途和任务目录。必须同时遵守
bambu skill（`skills/bambu/SKILL.md` 和其中的 `references/print-sop.md`、Lesson Gate）。

```bash
partsmith job show <job>                       # 需求、状态、审批情况
partsmith job fetch <job> <dir>/source         # 下载零件 STL
partsmith job report <job> report.json previews/*.png
partsmith job status <job> preparing --note "切片中"
partsmith job status <job> submitted --sha <sha256>
partsmith job status <job> failed --note "原因"
```

`report.json`：

```json
{"sha256": "最终 gcode.3mf 的 SHA-256", "gcode": "文件名", "plate": 1,
 "estMinutes": 95, "filamentG": 21.4, "jobDir": "任务目录",
 "summary": "Markdown：朝向、布局、支撑、关键参数、风险",
 "checks": [{"name": "几何关卡", "status": "PASS|WARN|FAIL|UNKNOWN", "detail": "…"}],
 "warns": [{"id": "w1", "text": "需要用户接受的风险"}],
 "ams": [{"object": "零件", "tray": "实际 tray ID", "type": "PLA", "color": "#000000"}],
 "previews": ["layout.png"]}
```

规则：

- 有 FAIL/UNKNOWN 时不要上传待批准报告，先在对话里说明并解决。
- 审批只在网页上进行。只有收到包含相同 SHA-256 的【打印批准】消息才能提交；对话里的口头同意
  不算批准。服务器也会拒绝未批准或 SHA 不一致的 `submitted`。
- 提交前在任务目录创建 `submission.lock`（已存在则绝不提交），只提交一次。失败或状态不明时只读
  诊断后报 `failed`，不自动重试；重发需要用户在网页重新批准。
- 批准后文件有任何变化，批准失效：重新审核并重新 `job report`。收到【取消打印】立即停止。
- 不停止、暂停、恢复、回零、移动、加热、复位、发送 G-code，不动别人的任务。
- 打印机、bambu-cli 在打印主机上；不在那台机器上运行时，用 `conductor remote exec` 到打印主机执行。

## 打印机状态同步

打印主机上运行 systemd 用户服务 `partsmith-printer-sync`（`partsmith printers sync --loop`），
只读调用 bambu-cli 推送状态和 AMS，网页点「获取画面」时才拍一张 LAN 摄像头画面；不上传 IP、序列号、访问码。网页
「打印机」页显示这些状态，3 分钟没有更新显示为未知。排障：

```bash
systemctl --user status partsmith-printer-sync
journalctl --user -u partsmith-printer-sync -n 20 --no-pager
partsmith printers sync          # 手动推送一次并打印每台状态
```
