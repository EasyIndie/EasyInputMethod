# T-LOOP-13 · 接入复习入口、错题与重置

- 状态：完成（2026-12-30，归档）
- 模型建议：DeepSeek flash，按下列步骤执行
- 批次：C · #432
- 前置：12（编号均指 T-LOOP 系列）
- 目标：从专项或短课答错，关窗重开后能练到该题。
- 参考：[M2 设计](../../M2学练用.md) §3、4、[ADR-473/474](../../决策记录.md)。先读 AGENTS、HANDOFF、ROADMAP 和本卡对应章节。

## 步骤

1. 将 08 的事件及原专项首次判分接入 11–12。保持原累计计数，回看和重答不重复写复习摘要。
2. 加入「复习」和原因、空态、下一次提示。重置清三文件和所有相关内存，取消不清，失败列明未删项。
3. 核对开关默认关、关闭后既有列表不用于专项或复习。若改 schema 说明先读 add-config-option，保持默认值，更新配置和隐私说明。

## 验收

```sh
python3 platforms/macos/tests/test-wubi-learning.py && python3 platforms/macos/tests/test-practice-window-memory.py
make verify
```

开关两态、重启、切私有根、清除失败重试、旧会话无回写、专项未回锁均有测试。

- 铁律提醒：固定 dev，单卡单目的。设计、协议、行为变化先落 ADR，新数据先登记。只用隔离夹具，不动日用数据。新增 Swift 文件同步检查显式 swiftc 源清单。相关批次收口前串行跑 make macos-offline-tests。
- 禁止：不更改用户词库，不导出练习文件。
- 收尾：按任务索引更新 ROADMAP、HANDOFF 和证据。失败记录恢复点，不用下一卡掩盖本卡问题。
