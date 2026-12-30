# T-LOOP-04 · 解释同码换位与恢复

- 状态：完成（2026-12-30，归档）
- 模型建议：DeepSeek flash，按下列步骤执行
- 批次：A · #429
- 前置：03（编号均指 T-LOOP 系列）
- 目标：得到不受日用历史干扰的排序基线。
- 参考：[M2 设计](../../M2学练用.md) §5、[ADR-473/474](../../决策记录.md)。先读 AGENTS、HANDOFF、ROADMAP 和本卡对应章节。

## 步骤

1. 扩展 benchmark/learning.py 和 test_learning.py，独立根跑 §5 的 7 键序和定目标矩阵。需要新增回放选项时用隔离专用适配器，保留 main.swift 对训练目录的拒绝条件。
2. 把每轮选中对象、实际分数、规则、关联词和另一编码一起记录。合成精确删词、导出再导入，检查重启前后。
3. 更新 benchmark/choices.md、常见问题里的看字选择和撤回路径。练习组在 18 补验。

## 验收

```sh
make benchmark-build && make benchmark-test && python3 benchmark/learning.py
make verify
```

两个新根相同，0/1/2/4/8 选择和重启有据，简码保护有反例，未解释换位必须 FAIL。

- 铁律提醒：固定 dev，单卡单目的。设计、协议、行为变化先落 ADR，新数据先登记。只用隔离夹具，不动日用数据。
- 禁止：不改排序算法、不删真实词条、不关闭 issue。
- 收尾：按任务索引更新 ROADMAP、HANDOFF 和证据。失败记录恢复点，不用下一卡掩盖本卡问题。
