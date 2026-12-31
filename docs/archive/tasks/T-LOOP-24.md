# T-LOOP-24 · 无门槛指定一个字并完成原能力复习

- 状态：完成（2026-12-31，归档）
- 批次：F · #432
- 前置：23
- 范围：[ADR-495](../../决策记录.md)、[执行约定](../../M2执行交接.md)、[失败证据](../../../benchmark/m2-acceptance.md)。
- 入口：PracticeWindow.swift 的 enterReview、acceptSpecifiedCharacter、renderReview，PracticeReviewPlanner。

## 步骤

1. 从空队列和非空队列均可主动指定一个字，使用现有隔离字段。只提供实际存在的完整码、一级、二级、三级槽。指定不写成绩，取消返回原队列，不丢其余到期能力。
2. 选定能力后先独答，按需看示范或核验答案。按当题首答结算，保持最多五个目标与原调度。到期重开先收起提示。错误后可以重试，不能用权重改为全码。

## 验收

关闭薄弱字采集且专项未解锁，指定「你」分别练 WQ、WQI、WQIY。「我」Q 不按 TRNT 前缀猜。注入时间跨到期并重开，验证原能力、同字多能力、非法输入、无资料、取消和不落盘。用明 code2 串起 21–23 与复习。

```sh
python3 platforms/macos/tests/test-wubi-learning.py
python3 platforms/macos/tests/test-learning-consistency.py
make verify
```

**边界**。仅用已核验的随包槽，不猜缺码，不写专项通关，不改采集开关。仅用离屏测试和临时数据目录，不动日用环境。按执行约定记录证据、归档并单卡提交。
