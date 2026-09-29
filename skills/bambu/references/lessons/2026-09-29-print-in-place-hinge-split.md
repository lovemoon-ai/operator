# Print-in-place 铰链被拆成独立对象导致无法装配

- Date: 2026-09-29
- Status: Active
- Incident artifact: HoloMotion `wrist_monocular_mount.step`（主件 + 半环夹片）

## Trigger Conditions

- 一个输入含多个实体/shell，且它们在铰链、销轴、卡扣、链节等处**互相套合**。
- 一个零件的销/轴穿过另一零件的孔，且销两端都与本体一体（无独立销钉、无开口卡槽）。
- 实体间存在设计的极小间隙或接触筋（sacrificial/breakaway rib）。

## Symptom

按 `multi-shell-assembly-fused` 把两实体拆成独立对象分开打印后，主件的一体销被两端铰链耳
封闭，夹片的孔无法套入，打印件无法装配。

## Direct / Root Cause

- 只按“最小间隙 0.013 mm < 线宽”判断需拆分，未判断两实体是否**互锁**（captive）。
- 没有按铰链轴做截面：主件上下耳 + 一体销 Ø3.7，夹片中耳孔 Ø4.0，销根部还有 8 条支撑夹片
  中耳的 breakaway 筋，明确是 print-in-place 设计。
- 需求关卡没有问“这些零件打印后怎样装配”。

## Required Controls

1. 多实体输入拆分前，对每对近接触实体做沿各主方向的平移脱离检查，并沿疑似铰链轴做截面图。
2. 任一实体无法无碰撞脱离（互锁）时，按 print-in-place 处理：保持装配相对位姿，放入**同一
   对象的不同 part**（分对象会各自生成支撑并穿入对方，Bambu 报 G-code 路径冲突）。
3. 可绕铰链轴旋转打开的，旋转打开一定角度，避免闭合侧贴合面在首层熔合；关闭 brim。
4. 运动副间隙：未验证时径向/轴向间隙按 ≥ 外墙线宽处理，可只改从动件（扩孔、削端面），
   保留设计的 breakaway 筋接触。
5. G-code 审核须支持 `G2/G3` 圆弧（按弦处理会伪造穿越间隙的路径），逐层统计销外缘与孔内缘
   挤出路径的物理间隙，并确认间隙带内无挤出、无支撑。

## Blocking Conditions

- 互锁实体被拆成独立对象分开排布。
- 互锁实体为不同对象（支撑互穿/路径冲突）。
- 逐层路径间隙未测或按直线弦近似测量。

## Verification Evidence

截面图、脱离检查结果、修改后几何最小间隙、逐层 toolpath 间隙、间隙带挤出/支撑计数、
最终 3MF object/part 数。

## Recovery / Remediation

已分开打印的互锁件不可无损装配；按上述控制重新以装配态打印。
