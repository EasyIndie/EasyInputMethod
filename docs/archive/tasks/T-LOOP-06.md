# T-LOOP-06 · 隔离跟打和宿主其它字段

- 状态：完成（2026-12-30，归档）
- 模型建议：DeepSeek flash，按下列步骤执行，跨层或实机结论须凭证据复核
- 批次：B · #432、#429
- 前置：05（编号均指 T-LOOP 系列）
- 目标：让练习用专属组合会话，保留其它宿主字段原行为。
- 参考：[M2 设计](../../M2学练用.md) §3、5、[ADR-473/474](../../决策记录.md)。先读 AGENTS、HANDOFF、ROADMAP 和本卡对应章节。

## 步骤

1. 在 ImeSession.swift 封装 05 接口。InHostTextInput.swift 为 attach 增加字段用途，普通与练习的 session、选中状态、缓冲分离。切字段先取消原合成。
2. PassageWindow.swift 指定练习用途，关闭清目标输入、合成和计数。缺资源禁用试打并提示。
3. 用临时根模拟练习→普通字段→练习切换，测试 composer、页码和学习结果。

## 验收

```sh
python3 platforms/macos/tests/test-wubi-learning.py
make verify
```

练习选词后词库不变，普通字段仍可用，失焦无残留，二次开窗无旧内容。

- 铁律提醒：固定 dev，单卡单目的。设计、协议、行为变化先落 ADR，新数据先登记。只用隔离夹具，不动日用数据。新增 Swift 文件同步检查显式 swiftc 源清单。相关批次收口前串行跑 make macos-offline-tests。
- 禁止：不得用普通会话或内置样本静默回退，不改其它字段默认用途。
- 收尾：按任务索引更新 ROADMAP、HANDOFF 和证据。失败记录恢复点，不用下一卡掩盖本卡问题。
