# T-LOOP-09 · 接入短课入口与首课交互

- 状态：完成（2026-12-30，归档）
- 模型建议：DeepSeek flash，按下列步骤执行
- 批次：B · #432
- 前置：08（编号均指 T-LOOP 系列）
- 目标：让零记录用户不经过解锁也能完成明字简码教学。
- 参考：[M2 设计](../../M2学练用.md) §2、3、[ADR-473/474](../../决策记录.md)。先读 AGENTS、HANDOFF、ROADMAP 和本卡对应章节。

## 步骤

1. 在 PracticeWindow.swift 工具栏加入短课，内容区复用已有 answer、explanation 和键位图，接入 08。按内容稿实现示范、试答、失败、揭答和下一步。
2. 首屏保留专项输入焦点，短课返回恢复原题。未作答时 AX 树也不含答案，播报题型和反馈。
3. 离屏补冷启动、旧进度、锁定状态、亮暗、长内容与关闭释放测试。

## 验收

```sh
python3 platforms/macos/tests/test-wubi-learning.py && python3 platforms/macos/tests/test-practice-window-memory.py
make verify
```

初学者可选首课，原快捷键和专项进度不变。键位图未开不建，关窗释放。

- 铁律提醒：固定 dev，单卡单目的。设计、协议、行为变化先落 ADR，新数据先登记。只用隔离夹具，不动日用数据。新增 Swift 文件同步检查显式 swiftc 源清单。相关批次收口前串行跑 make macos-offline-tests。
- 禁止：不加启动弹窗、不强迫切换输入模式。
- 收尾：按任务索引更新 ROADMAP、HANDOFF 和证据。失败记录恢复点，不用下一卡掩盖本卡问题。
