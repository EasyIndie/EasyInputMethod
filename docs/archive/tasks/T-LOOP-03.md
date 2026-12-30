# T-LOOP-03 · 冻结样本和工程基线

- 状态：完成（2026-12-30，归档）
- 模型建议：DeepSeek flash，按下列步骤执行
- 批次：A · #431
- 前置：01、02（编号均指 T-LOOP 系列）
- 目标：产出固定样本与可重复的旧引擎成绩。
- 参考：[M2 设计](../../M2学练用.md) §5、6、[ADR-473/474](../../决策记录.md)。先读 AGENTS、HANDOFF、ROADMAP 和本卡对应章节。

## 步骤

1. 先读 add-data-source。按 §6 从登记数据生成 A/B 清单，新增数据两处登记，记录排除集、来源定位与 SHA。生成器放 benchmark/，协议 schema 固定。
2. 在临时只读源码副本 git archive aaa1c20 解包后用 make benchmark-build 构建基线，或证明当前引擎、构建依赖、数据与该提交零差异后复用。用私有根逐题查可达和自动提交，按真实确认及恢复步骤计键。
3. 加 benchmark/transfer_baseline.py 和测试，连续两次独立跑。汇总到 benchmark/transfer.md，记录样本哈希、缺口、环境、通过数。

## 验收

```sh
make benchmark-build && make benchmark-test && python3 benchmark/transfer_baseline.py
make verify
```

分组和留出无泄漏，除时间外两次结果相同。无效题/不足额明列，不能用演示题补齐。

- 铁律提醒：固定 dev，单卡单目的。设计、协议、行为变化先落 ADR，新数据先登记。只用隔离夹具，不动日用数据。
- 禁止：不把工程成功率称为人的学习收益。
- 收尾：按任务索引更新 ROADMAP、HANDOFF 和证据。失败记录恢复点，不用下一卡掩盖本卡问题。
