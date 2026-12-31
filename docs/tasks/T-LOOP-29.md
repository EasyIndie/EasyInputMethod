# T-LOOP-29 · 接通词组、同码与短句试打

- 状态：待认领
- 批次：G · #429、#431、#432
- 前置：28
- 范围：[ADR-495](../决策记录.md)、[执行约定](../M2执行交接.md)、[失败证据](../../benchmark/m2-acceptance.md)。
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
