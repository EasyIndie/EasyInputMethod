# T-LOOP-08 · 建立明天首课和逐步撤提示逻辑

- 状态：待认领
- 模型建议：DeepSeek flash，按下列步骤执行
- 批次：B · #432、#431
- 前置：02、07（编号均指 T-LOOP 系列）
- 目标：一节完整短课能在离屏环境按步骤跑通。
- 参考：[M2 设计](../M2学练用.md) §2、3、[ADR-473/474](../决策记录.md)。先读 AGENTS、HANDOFF、ROADMAP 和本卡对应章节。

## 步骤

1. 按 add-data-source 完成课程编排登记，先写课程落地 ADR。首课只引用明、日、月、天、明天，答案查现有表，词不依赖前 800。
2. 在 Practice.swift 或独立纯 Swift 文件实现课程会话，事件包含示范、首次尝试、提示、揭答、重试、回看、跳过、试打和结束，允许注入题目与时钟。
3. 先输出一次结算事件给内存测试接收者。原专项 PracticeSession、解锁和正确率保持独立。

## 验收

```sh
python3 platforms/macos/tests/test-wubi-learning.py
make verify
```

走通 JE、JF 再 JE、揭答后完成、跳过、回看、第二次退出。不得重复结算或写专项进度。

- 铁律提醒：固定 dev，单卡单目的。设计、协议、行为变化先落 ADR，新数据先登记。只用隔离夹具，不动日用数据。新增 Swift 文件同步检查显式 swiftc 源清单。相关批次收口前串行跑 make macos-offline-tests。
- 禁止：不引入新全局设置、不全量物化题库。
- 收尾：按任务索引更新 ROADMAP、HANDOFF 和证据。失败记录恢复点，不用下一卡掩盖本卡问题。
