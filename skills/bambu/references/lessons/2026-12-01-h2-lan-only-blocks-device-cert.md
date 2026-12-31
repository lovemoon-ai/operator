# H2 打开“仅局域网模式”时设备证书安装超时

- 日期：2026-12-01
- 状态：ACTIVE

## Trigger conditions

- H2 系列打印机通过 LAN（IP + Access Code）提交打印。
- 打印机屏幕上开启了“仅局域网模式”（LAN Only），或打印机与 Studio 登录账号的云端绑定失效。
- `local-connect` 预检中 `connected`/`printer_ready` 正常，但等待设备证书时超时。

## Symptom

`bambu-cloud-helper local-connect` 返回：`LAN MQTT connected, but timed out waiting for device certificate installation`。MQTT、FTP、摄像头 `doctor` 均正常，状态与 AMS 也能读取，但 `device_cert_ready` 无法变为 true。

## Causes

- Direct cause：插件请求 `install_device_cert(dev, true/false)` 后，打印机一直未回 `device_cert_installed`。
- Root cause：设备证书安装依赖打印机与当前 Studio 账号的云端信任关系；打开“仅局域网模式”后打印机断开云端，安装请求得不到响应。
- Contributing factors：只读命令（status、ams、doctor）全部正常，容易误判为“LAN 已就绪”。

## Evidence

- 开启“仅局域网模式”时连续两次 `local-connect` 均在证书阶段超时，`media` 正常。
- 用户在打印机上关闭“仅局域网模式”后，同一 Access Code 下 `local-connect` 三项立即为 true，随后 LAN 提交成功进入 `RUNNING`。

## Required controls

- 每次 H2 LAN 提交前都执行 `local-connect`，三项（`connected`、`device_cert_ready`、`printer_ready`）必须都为 true。
- 证书阶段超时按 `FAIL` 处理，禁止提交；不要用 status/ams/doctor 正常替代证书就绪。
- 向用户说明需要在打印机上关闭“仅局域网模式”，并确认打印机仍绑定在本机 Studio 登录的账号上；日常打印仍可走 LAN。
- 不要为绕过证书检查而修改或跳过 helper 的证书等待逻辑。

## Blocking conditions

- `device_cert_ready` 不为 true。
- 打印机处于“仅局域网模式”且用户未同意关闭。

## Verification evidence

- 保存失败与恢复后的 `local-connect` JSON 输出。
- 恢复后提交并观察到 `RUNNING`。

## Recovery/remediation

- 关闭“仅局域网模式”或恢复账号绑定后重跑 `local-connect`；三项为 true 后再走完整提交前检查。
- helper 偶发崩溃（段错误）时只读重试 `local-connect`，不得把崩溃视为通过。
