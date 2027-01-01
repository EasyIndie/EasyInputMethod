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

## 冻结样本 v1（T-LOOP-03）

- 冻结文件：`data/transfer-samples-v1.json`（登记 D28，SHA-256 `3c27146228e19a455db78480db37c8a8b1a6adc01800bd08cde706378eee82e8`）。
- 生成器：`benchmark/transfer_samples.py`。`python3 benchmark/transfer_samples.py --check` 验证冻结文件与生成器逐字节一致；`--write` 仅在协议升版时重新生成。
- 来源：`data/generated/B0-runtime.tsv`、`data/generated/wubi86-core.tsv`、D20 `PassageBank.swift`；只读已登记数据，不读用户目录。来源 SHA 与排除计数写在样本 JSON 的 `sources` / `exclusions`。
- 结构：A/B 各 8 个 full 合体锚点（左右 4、上下 2、杂合 2，按 B0 行序分段与码长、简码等级逐对匹配）、4 个双字词、4 个测次各 4 个同规则新字（左右 2、上下 1、杂合 1）和 2 个新语境；共 72 题（不含每测次平行卷的额外说明）。
- 排除集：§2 示范 24 字与示范短语；与锚点、词、语境或其它目标重叠的字；`B0-runtime` 未携带结构的 4 码合体字；跨组/跨测次复用的留出题。无效与缺口写在 `exclusions.reasons` / `exclusions.gaps`，不用演示题补齐。
- 已知缺口：B0-runtime 只在识别码中携带结构，v1 锚点/新字限定为带识别码的 full 合体字（码长 3）；4 码结构待协议升版补数据。4 码词/句的按确认与恢复计键由 T-LOOP-17 补验。

## 工程基线（T-LOOP-03）

基线锁定 `aaa1c20`，当前构建输入的 `git diff` 对该提交为空（crates、Cargo.lock、数据生成物、`benchmark/main.swift` 等），直接复用当前 release 引擎；私有临时根，不加载个人词库，不投系统按键，不改安装包。

```sh
make benchmark-build
python3 benchmark/transfer_samples.py --check
python3 benchmark/transfer_baseline.py   # 连续两次独立回放，结果写入 benchmark/out/
```

2026-12-30，arm64 / macOS 27.2.1 / Python 3.15.3，mixed、页长 7，引擎 SHA-256 `d1805f48…c5ed3c`，核心表 `c9888f28…41317`，B0 `77993423…26402`。两次独立回放逐项一致（`identical: true`），不记录时间字段参与比较。

| 组/题桶 | 题数 | 可达 | 自动提交 | 直接确认 | 恢复完成 | 逐字完成 | 恢复键数中位 |
|---|---:|---:|---:|---:|---:|---:|---:|
| A/锚点 | 8 | 8 | 1 | 8 | 8 | 8 | 4 |
| A/词 | 4 | 4 | 1 | 4 | 4 | 4 | 5 |
| A/新字 | 16 | 16 | 8 | 16 | 16 | 16 | 4 |
| A/语境 | 8 | 8 | 3 | 4 | 8 | 8 | 17 |
| B/锚点 | 8 | 8 | 2 | 8 | 8 | 8 | 4 |
| B/词 | 4 | 4 | 4 | 4 | 4 | 4 | 4 |
| B/新字 | 16 | 16 | 4 | 16 | 16 | 16 | 4 |
| B/语境 | 8 | 8 | 0 | 0 | 8 | 8 | 32 |
| 合计 | 72 | 72 | 23 | 60 | 72 | 72 | — |

「自动提交」为整条目标码直接上屏数（语境无整句码，显示其核心词直接码或 0）；「直接确认」使用真实空格/数字/翻页键确认，语境中 D20 整句逐字输入故无整句直接确认。**这些是工程可达性与按键成本结果，不是人的学习收益，不能用来说明教学效果。**

## 合成验证

```sh
python3 benchmark/transfer.py --synthetic
make benchmark-test
```

默认夹具为 A 组 `1/2 → 2/2`（+50 个百分点）、B 组 `0/2 → 1/2`（+50 个百分点），净变化应为 0.0。计数器结果只写 `benchmark/out/`（本卡不落盘）；真实试测材料在 T-LOOP-03/19。

## 试点材料与执行状态（T-LOOP-19）

- 材料：[无答案受试说明](../docs/experiments/m2-pilot/受试说明.md)、[观察员计数表](../docs/experiments/m2-pilot/观察员计数表.md)、[停止清单](../docs/experiments/m2-pilot/停止清单.md)。
- 合成演练：`python3 benchmark/pilot_rehearsal.py`（覆盖分层、配对净变化、缺失 T2、主动退出且不回显 `pair`），并纳入 `make benchmark-test`。
- 真实试点状态：**等待参与者** —— T-LOOP-18 已在签名候选 `75b08e6` 通过，1.7.0 / build 64 作为试点基线；尚无明确同意的参与者，T2/T3 时间窗口未到；无真人数据时不填 0、不把合成/离屏结果写成学习收益。
