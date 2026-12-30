# 迁移评测协议 v1

[复现步骤](README.md) · [M2 设计与验收](../docs/M2学练用.md) §6 · T-LOOP-01

本协议定义学练用迁移试测的**记录格式、固定分配次序、时限与汇总口径**。工具只做纯函数汇总，不读取应用目录、用户词库、屏幕、键盘记录或任何自由文本。T-LOOP-01 只有合成夹具；真实样本由 T-LOOP-03 冻结，知情试测由 T-LOOP-19 执行。

## 记录格式

每条记录只含无身份字段，主键为 `(pair, arm, time, bucket)`；同一 `pair` 的分层、训练组和先测组必须一致，`arm` 必须等于训练组。`pair` 是每轮重新分配的随机正整数，不关联姓名、账户或设备。

| 字段 | 取值 |
|---|---|
| `pair` | 本轮正整数 |
| `stratum` | `novice` / `experienced` |
| `arm` | `A` / `B`（训练组） |
| `train` | `A` / `B` |
| `first` | `A` / `B`（先测组） |
| `time` | `T0` / `T1` / `T2` / `T3` |
| `bucket` | `anchor` / `word` / `new` / `context` |
| `allocated` | 分配题次，非负整数 |
| `success` | 首试独立成功题次，`0 ≤ success ≤ allocated` |
| `timeouts` | 封顶超时题次，`0 ≤ success + timeouts ≤ allocated` |
| `duration_s` | 非负有限秒数，不超过 `allocated × 90`（单题最长 90 秒封顶） |
| `status` | `ok` / `exit` / `lost` / `invalid`；非 `ok` 不得计成功 |

同一主键重复、成功数越界、超时数越界、`pair` 分配不一致、未知分层/时点/题桶/状态一律拒绝，不进入汇总。

## 固定分配次序

每层按参与顺序循环分配四种次序，记录中 `(train, first)` 必须落在表内：

| 次序 | 训练组 | 先测组 |
|---|---|---|
| `train-A-first-A` | A | A |
| `train-B-first-B` | B | B |
| `train-A-first-B` | A | B |
| `train-B-first-A` | B | A |

## 时限、退出与失访

- 单题封顶：字 30 秒、词 45 秒、短语 90 秒；超时记未完成，耗时按封顶值记录（`timeouts` 增加，不计 `success`）。
- 每组 T0 训练/对照环节上限 480 秒；T1 休息 300 秒；T2 在 24–48 小时；T3 在第 7 日 ±1 日。
- `exit`（主动退出等）、`lost`（失访）、`invalid`（隐私异常、失焦、题目泄漏、资源或初态不符）记录保留原因，不计成功、不补零、不拼其他版本。
- 单个时点**没有记录**与**记录在场但 `allocated = 0`** 分开：前者记 `missing_T0` / `missing_T2` / `missing_T0_T2`，后者记 `empty_denominator_T0` / `empty_denominator_T2`。
- 任一臂缺少可配对参与者时 `net_change_pp` 为 `null`，并给出 `no_trained_arm` 或 `no_control_arm`。

## 主要指标与输出

主要指标只看 `context` 桶：每人计算 `T2 成功率 − T0 成功率`，按 `stratum` 分别汇总；训练组（A）平均变化减对照组（B）平均变化即净变化。内部用精确分数保留分子分母，只有最终汇总才乘 100 转为百分点并保留两位小数。

输出只包含：分层样本数、各臂可配对数、各臂变化的 `median` / `min` / `max`、净变化（百分点）、未配对原因、各臂 T0/T2 的原始成功数与分配数、排除原因计数。无数据时指标为 `null`，不填 0；不输出 `pair` 或原始记录。

## 合成验证

```sh
python3 benchmark/transfer.py --synthetic
make benchmark-test
```

默认夹具为 A 组 `1/2 → 2/2`（+50 个百分点）、B 组 `0/2 → 1/2`（+50 个百分点），净变化应为 0.0。计数器结果只写 `benchmark/out/`（本卡不落盘）；真实试测材料在 T-LOOP-03/19。
