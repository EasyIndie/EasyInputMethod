# T-LOOP-29 · 接通词组、同码与短句试打

- 状态：完成（2026-12-31，归档）
- 批次：G · #429、#431、#432
- 前置：28
- 范围：[ADR-495](../../决策记录.md)、[执行约定](../../M2执行交接.md)、[失败证据](../../../benchmark/m2-acceptance.md)。
- 入口：Practice.swift 的 PhrasePracticeSession、SentencePractice、SentenceTrainingSession，PracticeWindow.swift 与已隔离的试打字段。

## 步骤

1. 在 27 的 L6 四组和 L7 两组内复用现有会话。词码测验按实际贡献核对，同码按候选文字选，允许翻页、取消、改逐字及拼音兜底。候选顺序变化不影响正确项。
2. 句子用原文核对，保留标点和首差异，错后能改。缺句按既有规则退到核验词或裸字，不造题。组末可直接回文稿，失焦不抢回，不自动回填外部文稿。只有词码测验写 phrase，试打不能冒充独立编码。

## 验收

走真实入口验证学习 IPNU、计算机 YTSM、工作计划 AWYA、khkh 的中路与踌躇换序，整句明天记得早起。和标点错位、长句、无匹配、自动上屏、取消、关闭清空。比较隔离前后排序及词库摘要。

```sh
python3 platforms/macos/tests/test-wubi-learning.py
make benchmark-test
cargo test -p ime-ffi --test practice_session
make verify
```

**边界**。不得引用 D28 留出题、真实用户词库或外部文稿。出现排序污染或正文泄漏即停。仅用离屏测试和临时数据目录，不动日用环境。按执行约定记录证据、归档并单卡提交。

## 完成记录

- **变更**：L6 词码题按 `PracticeDiagnosis.phraseFeedback` 给贡献定位线索并写 `phrase`；L6 同码组新增 `PhraseChoiceView` 候选文字控件，复用 `PhrasePracticeSession` 支持翻页、取消、改逐字、拼音兜底、重试与确认，换序后仍按目标文字判定，选错/兜底/重试保留首错；同码选择不计为字母作答。L7 整句/片段继续复用隔离试打字段，按原文与标点核对、显示首差异、可改后重打；试打结果独立不写 `phrase`，组末可回去写字，缺句回退核验词/裸字保持既有规则。
- **证据**：`python3 platforms/macos/tests/test-wubi-learning.py`、`make benchmark-test`、`cargo test -p ime-ffi --test practice_session`、`make verify` 通过。真实入口覆盖学习 IPNU/计算机 YTSM/工作计划 AWYA 示范与天安门/人民政府词码、同码 khkh 翻页/换序/取消/逐字/拼音/选错重试、明天记得早起与 L7 整句标点错位重试/片段一致/不写 phrase、长句与缺句回退、隔离词库与正常候选顺序前后一致。
- **限制**：拆根/识别码/词码进入到期复习队列由 30 接入；真实签名包、系统旁白与真人效果不在本卡。
