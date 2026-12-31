# T-LOOP-30 · 恢复拆根、识别码和词码的到期复习

- 状态：待认领
- 批次：G · #432、#429
- 前置：29
- 范围：[ADR-495](../决策记录.md)、[执行约定](../M2执行交接.md)、[失败证据](../../benchmark/m2-acceptance.md)。
- 入口：PracticeWindow.swift 的 reviewAvailable、currentReviewTarget、renderReview、submitReview，PracticeReviewPlanner 与 28、29 作答器。

## 步骤

1. 替换硬排除三种能力以及统一单字长度限制。按题型与现有核验资料判断可练性。多字只接已核验词码，不把短句写入摘要。复用课程控件、反馈与通知。
2. 同字多能力按原优先级本组取一种，不删除其余记录。缺资源保留摘要，区别无题和不可练。手选字与到期队列可互切，不改变弱字采集开关。

## 验收

私有根写入休 split、明 recognition、学习 phrase 和同字 code2，重开后从复习逐项操作、核对写回及剩余项。覆盖主动求助、重试、跳过、提前、回拨、重启及清除。绝不改考全码。

```sh
python3 platforms/macos/tests/test-wubi-learning.py
python3 platforms/macos/tests/test-learning-consistency.py
make verify
```

**边界**。不得仅删除过滤条件而无可作答控件，不迁移旧文件，不重置原阶段。仅用离屏测试和临时数据目录，不动日用环境。按执行约定记录证据、归档并单卡提交。
