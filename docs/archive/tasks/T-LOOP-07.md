# T-LOOP-07 · 修复练习关闭与组合键透传

- 状态：完成（2026-12-30，归档）
- 模型建议：DeepSeek flash，按下列步骤执行
- 批次：B · #432
- 前置：06（编号均指 T-LOOP 系列）
- 目标：确保关闭练习后回到原文稿。
- 参考：[M2 设计](../../M2学练用.md) §3、[ADR-473/474](../../决策记录.md)。先读 AGENTS、HANDOFF、ROADMAP 和本卡对应章节。

## 步骤

1. 先读报告 345，补 ⌘W 被当 W 的失败回归，写行为 ADR。
2. 只改 PracticeAnswerView.swift 与 PracticeWindow.swift 的修饰键和响应链。保留 ⌘↩、⌘⌫、Esc、箭头、空格和普通字母。
3. 补未作答、重试、回看和已答四态键事件测试。

## 验收

```sh
python3 platforms/macos/tests/test-wubi-learning.py
make verify
```

⌘W 交给窗口关闭、不录 W；切到别的应用不抢回焦点。离屏只验事件，真机归还交 18。

- 铁律提醒：固定 dev，单卡单目的。设计、协议、行为变化先落 ADR，新数据先登记。只用隔离夹具，不动日用数据。新增 Swift 文件同步检查显式 swiftc 源清单。相关批次收口前串行跑 make macos-offline-tests。
- 禁止：不加全局事件监听，不更改输入法热键。
- 收尾：按任务索引更新 ROADMAP、HANDOFF 和证据。失败记录恢复点，不用下一卡掩盖本卡问题。
