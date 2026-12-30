# T-LOOP-02 · 核对教学规则和简码例外

- 状态：完成（2026-12-30，归档）
- 模型建议：DeepSeek flash，按下列步骤执行
- 批次：A · #432
- 前置：01（编号均指 T-LOOP 系列）
- 目标：让教材、练习答案和实际码表使用同一口径。
- 参考：[M2 设计](../../M2学练用.md) §1、2、5、[ADR-473/474](../../决策记录.md)。先读 AGENTS、HANDOFF、ROADMAP 和本卡对应章节。

## 步骤

1. 在 test-learning-consistency.py 加 B0 槽位与核心表逐条比对，报告一级非前缀字，核对 LWS-86 R6 与判定器。
2. 给 docs/五笔输入原理.md 加明确勘误，说明「我 Q」和「方 YYGN」特例，避免拿方演示通用笔顺；在 standards/README.md 标注 R6 冲突与待修订项。
3. 按 §2 的示例做只读校验，区分 full、partial、键名字和识别码。遇到数据冲突列出证据，禁猜根。

## 验收

```sh
make wubi86-standard && python3 platforms/macos/tests/test-learning-consistency.py
make verify
```

25/598/3362 槽，一级 7 个非前缀，L4 原结果不退。明 JE/JEG、天 GD/GDI、我 Q/TRNT 均有测试。

- 铁律提醒：固定 dev，单卡单目的。设计、协议、行为变化先落 ADR，新数据先登记。只用隔离夹具，不动日用数据。
- 禁止：不改历史规范包、码表、权重或判定器规则。
- 收尾：按任务索引更新 ROADMAP、HANDOFF 和证据。失败记录恢复点，不用下一卡掩盖本卡问题。
