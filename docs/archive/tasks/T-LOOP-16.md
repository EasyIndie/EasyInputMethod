# T-LOOP-16 · 铺开找键、简码、拆字与识别码课程

- 状态：完成（2026-12-30，归档）
- 模型建议：DeepSeek flash，按下列步骤执行
- 批次：D · #432、#431
- 前置：15（编号均指 T-LOOP 系列）
- 目标：从首课扩展到可自选起点的 L1–L5。
- 参考：[M2 设计](../../M2学练用.md) §2、4、5、[ADR-473/474](../../决策记录.md)。先读 AGENTS、HANDOFF、ROADMAP 和本卡对应章节。

## 步骤

1. 用 add-data-source 同步编排及哈希。接入 §2 定位题和 L1–L5。逐课复用 08 会话，按 B0 文件顺序扩到一级字，按需加载。
2. 逐组枚举 25 键、25 个一级简码、5×3 末笔结构、键名字、成字字根、特例、四根和多根。每项至少有示范和不同的换例；无可验证例字报缺口。
3. 为课程生成器写覆盖测试和留出排除，缺资源保留专项。定位只给建议，不保存等级。

## 验收

```sh
make wubi86-standard && python3 platforms/macos/tests/test-wubi-learning.py && python3 platforms/macos/tests/test-learning-consistency.py
make verify
```

无错槽、无未核验拆解、无留出混入试测；全量遍历有覆盖数，组题有上限。

- 铁律提醒：固定 dev，单卡单目的。设计、协议、行为变化先落 ADR，新数据先登记。只用隔离夹具，不动日用数据。新增 Swift 文件同步检查显式 swiftc 源清单。相关批次收口前串行跑 make macos-offline-tests。
- 禁止：不把全码首字母推成一级简码，不给正式标准做静默修订。
- 收尾：按任务索引更新 ROADMAP、HANDOFF 和证据。失败记录恢复点，不用下一卡掩盖本卡问题。
