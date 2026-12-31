# T-LOOP-21 · 分开首课跟练、独答和试打

- 状态：待认领
- 批次：F · #432、#431
- 前置：01–17、#446 已合入
- 范围：[ADR-495](../决策记录.md)、[执行约定](../M2执行交接.md)、[失败证据](../../benchmark/m2-acceptance.md)。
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
