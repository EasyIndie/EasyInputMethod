# T-LOOP-21 · 分开首课跟练、独答和试打

- 状态：完成（2026-12-31，归档）
- 批次：F · #432、#431
- 前置：01–17、#446 已合入
- 范围：[ADR-495](../../决策记录.md)、[执行约定](../../M2执行交接.md)、[失败证据](../../../benchmark/m2-acceptance.md)。
- 入口：Practice.swift 的 FirstLessonScript、FirstLessonSession，D29 与 wubi-learning.swift。仅为保证旧窗口路径正确做必要适配。

## 步骤

1. 先固定反例：practice_ming_1 题面给出 JE。practice_ming_2 才考回忆。旧夹具断言照打后直接进第二次 JE，且试打算 solo。改用教学角色验证，不能按「明」或答案字符串特判。
2. 沿用 D29 步骤 ID，顺序为 demo_ming → practice_ming_1 → key_month → practice_ming_2 → trial_ming → trial_mingtian。按稳定 ID 和题型识别角色。若调整 TSV，依 add-data-source 同步 D29 登记、摘要与测试，不改 B0 或 D30。
3. 分开流程进位和测验结果。示范、照打、穿插找键、试打不进独答分母。同组目标与能力相同的测验仅首次有效结果可结算。有效错答立即锁定 wrong，重试不变。有提示后首对 help，无提示首对 solo，未答明确跳过 skip，直接退出无记录。保留试打文字核对与单独结果。

## 验收

照打 JE、找 E 后，独答 JF 判错。重试 JE 和试打「明」「明天」均成功，唯一有效测验仍为「明」code2 wrong。另测独答正确、看提示、跳过、回看、重复 finish、错答后关闭。保留 L1–L7 逐组覆盖，试打按文字结果验，不以删断言过关。

```sh
python3 platforms/macos/tests/test-wubi-learning.py
python3 platforms/macos/tests/test-learning-consistency.py
make verify
```

**边界**。需要改六列格式、用户词库或 ABI 即停。此卡只冻结教学角色与首次结果，磁盘写入幂等由 22 验。仅用离屏测试和临时数据目录，不动日用环境。按执行约定记录证据、归档并单卡提交。

## 完成记录

- **变更**：D29 调整为 `demo_ming → practice_ming_1 → key_month → practice_ming_2 → trial_ming → trial_mingtian`，照打题面给出 JE、独答题面不给出，摘要更新（`0036c12a6a…`）。`FirstLessonSession` 新增稳定教学角色（示范、跟练、巩固、测验、试打），把流程进位与测验结果分开；只有 `quiz` 角色的首次有效结果结算（同目标同能力只记一次），首错立即锁定 `wrong`，重试、跳过、回看、试打和重复 `finish` 均不改写；试打保留独立 `TrialOutcome` 与文字核对。练习窗按角色显示“跟上了/找到了”，只把有效测验写入复习摘要，进度按流程完成数显示。
- **证据**：`python3 platforms/macos/tests/test-wubi-learning.py`、`python3 platforms/macos/tests/test-learning-consistency.py`、`make verify` 通过。离屏覆盖照打 JE→找 E→独答 JF→重试 JE→试打明/明天后仅有 `明 code2 wrong`；另测独答正确、看提示、跳过、回看、重复 finish、同目标能力去重、试打错文留题与成功、错答关闭后保留；L1–L7 各组全路径与试打文字结果保留。
- **限制**：试打输入来源累计与失败重试落盘归 22/23；真实签名包与系统旁白不在本卡。
