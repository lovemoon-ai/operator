# H2 LAN 提交返回成功但打印机保持 IDLE

- 日期：2026-12-03
- 状态：ACTIVE

## Trigger conditions

- H2 系列 LAN 提交，`print start` 返回 0，helper 输出 `upload/waiting/finished`。
- 打印机此前重启过或状态为 `IDLE` 且 `file` 为空。

## Symptom

提交后数分钟内状态持续 `IDLE`、`layer_total=0`、`file` 为空、`error_code=0`；打印机屏幕无弹窗、历史中无该任务。

## Causes

- Direct cause：打印机未接受或未启动该任务，但 LAN 链路没有把拒绝原因回传给 CLI。
- Root cause：未确定。CLI 只记录命令已发送，没有记录打印机对 `project_file` 的回执；环境中也没有独立的 MQTT 订阅工具可抓取回执。
- Contributing factors：首次 `local-connect` 曾偶发崩溃，随后重试通过；不能排除会话状态相关的偶发问题。

## Evidence

- 同一 SHA、同一 AMS 映射、全部提交前检查通过，第一次提交后 5 分钟持续 `IDLE`。
- 确认 `IDLE`、`file` 为空、无弹窗/隐藏任务后，经用户授权第二次提交，约 1 分钟后进入 `RUNNING`，层数与切片一致。

## Required controls

- 提交后轮询至 `RUNNING` 且 `layer_total` 与切片一致；只看到 `RUNNING` 但层数不符不算启动。
- 超过 3–5 分钟仍为 `IDLE` 时标记 `SUBMITTED_BUT_NOT_STARTED`，停止并报告，禁止自动重发。
- 重发前必须：用户确认屏幕无弹窗、历史/队列无该任务；状态为 `IDLE` 且 `file` 为空；重新执行完整提交前检查；使用新的提交锁目录。
- 提交命令使用锁文件，保证连接中断重试时不会重复提交。

## Blocking conditions

- 上一次提交状态未知或打印机不在空闲状态。
- 用户未确认无隐藏任务。

## Verification evidence

- 两次提交各自的 stdout、stderr、退出码、时间和提交后状态轮询日志。

## Recovery/remediation

- 后续增强 CLI：在本地提交后订阅并记录打印机对打印命令的回执与 HMS 信息，以便定位拒绝原因。
