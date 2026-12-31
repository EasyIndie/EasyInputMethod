# T-LOOP-22 · 让首次结果只保存一次，失败可重试

- 状态：待认领
- 批次：F · #432
- 前置：21
- 范围：[ADR-495](../决策记录.md)、[执行约定](../M2执行交接.md)、[失败证据](../../benchmark/m2-acceptance.md)。
- 入口：PracticeWindow.swift 的 syncLessonOutcomesToReview、settleReview、advanceReview、重置路径，Practice.swift 的 PracticeReviewPlanner 与 PracticeReviewStore。

## 步骤

1. 复现 stepID 去重仍覆盖同一目标能力、写入前已标结算和跳过保存失败仍进位。按本组、目标和能力消费 21 的有效结果。成功后才确认已保存。首错后退出仍须保留已写首错。
2. 落盘失败固定原结果和结算时间，显示「进度未保存」，允许重试原值或放弃退出。重试不能二次晋级。未写成功不显示已安排复习，不静默跳题。重置确认后清除待写，取消不动原状态。

## 验收

用临时根和注入时钟回读 21 的明 code2，重启后仍为阶段 0 wrong。另测同字不同能力、到期独答只升一级、提前不延后、回拨、重复渲染、只读失败重试及重置后无回写。专项累计、清除三文件和 v1 兼容保持。

```sh
python3 platforms/macos/tests/test-wubi-learning.py
make verify
```

**边界**。禁止恢复日用根、追改旧记录或写入答案文本。练习改变正常候选排序立即停止。仅用离屏测试和临时数据目录，不动日用环境。按执行约定记录证据、归档并单卡提交。
