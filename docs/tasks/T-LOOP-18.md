# T-LOOP-18 · 整体验收与签名候选复测

- 状态：待认领
- 状态说明（2026-12-30）：离屏/合成工程验收 PASS；授权后的 main `a53ece9` 签名候选实机换包/键鼠复测 PASS（开窗、错答重试、⌘W、回文稿、L0 拼音兜底、复习、重置、重启、恢复身份；证据见 `benchmark/m2-acceptance.md`）。**人工 VoiceOver 听测待人工**，`quality-samples.sh` 本轮在 harness 窗口创建阶段 BLOCKED；保留待人工确认，不用历史结果顶替。
- 模型建议：DeepSeek flash，按下列步骤执行，跨层或实机结论须凭证据复核
- 批次：E · #432、#429
- 前置：01–17（编号均指 T-LOOP 系列）
- 目标：拿到可复查的隔离、兼容性与宿主实测证据。
- 参考：[M2 设计](../M2学练用.md) §3、5、7、[ADR-473/474](../决策记录.md)。先读 AGENTS、HANDOFF、ROADMAP 和本卡对应章节。

## 步骤

1. 先跑 §5 四组矩阵、重启、开关、排序、清除、资源降级、焦点、窗口释放、亮暗高对比和键盘回归。复核 M1 受影响的确认、字母、写入和连续输入。
2. 按固定 dev 流程合并，签名候选只从明确 main 构建。读 iterate-macos-ime 和 verify-privacy，核对包及数据摘要。
3. 需另获换包和占用键鼠授权。按报告 345 复测开关窗、⌘W、错答、重试、返回文稿；走 L0→兜底→复习→清除→重启，人工听 VoiceOver。恢复并核对身份。

## 验收

```sh
make benchmark-test && make macos-offline-tests && make macos-ui-snapshots
make verify
```

逐项 PASS/FAIL/BLOCKED 和证据。缺授权保留待验，不能拿旧包或离屏结果顶替。

- 铁律提醒：固定 dev，单卡单目的。设计、协议、行为变化先落 ADR，新数据先登记。只用隔离夹具，不动日用数据。
- 禁止：不得复用 M1 实机授权。验收脚本须有焦点防护与自清场 trap。
- 收尾：按任务索引更新 ROADMAP、HANDOFF 和证据。失败记录恢复点，不用下一卡掩盖本卡问题。
