# 五笔候选排序评测

> 目的：把"打单字不跟手"这类主观描述变成**可复跑的数字**，让 ADR-304（简码入表 + 位次上移）
> 的收益和副作用都能对账。改排序前先保留结果，按 §4 核对逐条变化。

## 1. 一键跑

```sh
make eval-candidates                       # 结果打到终端，并写 tools/eval/last-run.json
make eval-candidates EVAL_JSON=/tmp/x.json # 指定输出
```

默认样本 `tools/eval/samples.tsv`、码表 `data/generated/wubi86-core.tsv`。
纯本地、不联网、不读用户配置、不写 `~/Library`。

## 1.1 二级简码「选谁」的来源对照

```sh
python3 tools/eval/compare-level2-sources.py     # 全码权重 vs 通用字频，各生成一版临时表对比
```

结论与决策见 `docs/reviews/237-level2-shortcode-source-decision.md`：两种来源在 624 个码位里只差 5 个生僻字，
因此采用现有全码权重（少一个依赖、与码表同源、可复现）。

## 1.2 三级简码收益评估

```sh
python3 tools/eval/simulate-level3.py     # 模拟「高频前 4400 个四码字可 3 码上屏」并对比
```

结论见 `docs/reviews/239-level3-shortcode-evaluation.md`：按键 4.25→4.03、+53 KB、582 处撞码，**建议暂缓**。

## 2. 样本集

`tools/eval/gen-samples.py` 生成，**勿手改** `samples.tsv`（要改进就改生成器，样本集一改等于换考卷）。

| 类别 | 条数 | 键盘输入 | 意图来源 |
|---|---|---|---|
| `jianma1` | 25 | 1 字母（五笔86 一级简码） | 公开标准键位表 |
| `jianma2` | 40 | 2 字母（**官方二级简码表** D17-bis 等距取样） | 官方简码表 |
| `prefix2` | 30 | 2 字母（该字全码前两位） | 高频单字（原 jianma2 考卷，报告238 改名） |
| `prefix3` | 40 | 3 字母（该字全码前三位） | 高频四码单字（原 jianma3 考卷，ADR-394 改名：衡量「3 码能否预测高频字」，**不再**衡量三级简码首选） |
| `single` | 50 | 4 字母全码 | `pinyin-chars.tsv` 单字词频（jieba，D10） |
| `word2` | 25 | 4 字母词码 | `input-quality.tsv` **holdout**（ADR-227） |
| `word2v` | 30 | 同上 | 同上 **validation**（数量补足，单独统计） |
| `word34` | 23 | 4 字母词码 | 同上，holdout → validation → train 取够 |
| `sentence` | 17 | 分段 `usrh\|ceid\|irlg` | 同上，按码表贪心切词 |

**关键设计：意图来源与排序权重不同源。** 单字用 jieba 词频（D10），码表排序用 WindInput 权重（D3）；
若两者同源，"首选率 100%"就只是自证。

## 3. 指标口径（ADR-413，第 2 版）

评测使用纯五笔会话、空学习记录和内置默认配置。每段只允许小写字母，`|` 前后不能留空段。每个编码段对应一次上屏。先查会话提供的各页候选，按目标文本从后往前确定可行的切分。多种切分都能完成时，优先选当前段最长匹配。再按原顺序通过按键接口回放，核对每段的实际提交和整条输出。

| 指标 | 定义 |
|---|---|
| `hit%` | 全部编码恰好提交目标全文的样本数 / 全部样本数 |
| `first%` | 命中且每段位次均为 0 的样本数 / 全部样本数 |
| `avgPos` | 整条命中的所有段的平均位次。第一页首项为 0，后续页连续编号。唯一自动提交计 0 |
| `keys/hit` | 命中样本的总按键数 / 命中条数。每段字母数加实际翻页键数，再加一次空格或页内数字键。自动上屏免选词键 |
| `pages` | 命中样本实际回放的翻页次数。查找目标时浏览候选不计费 |
| `early` | 本段编码尚未输入完就已提交的样本数，计入未命中。不会把其余按键当作下一段 |

命中数为零时均值输出 0。先看命中率，再比较成本。默认页长由 `ime-config` 的 `candidate.count` 提供，当前为 7。第 8 项在默认设置下按一次翻页再按空格，9 项/页时按数字 8 即可。评测遍历会话实际提供的页，不假设可见 500 项。当前纯五笔候选最多 256 项。

JSON 保留 `overall` 和 `categories` 的计数与均值，新增 `metricsVersion`、`earlyCommits` 和按样本顺序排列的 `cases`，删除 `maxCandidates`。`columns` 说明每行的类别、编码、目标、结果、各段位次、总键数和翻页数。结果为 `missing` 或 `earlyCommit` 时，后三项为 `null`。JSON 包含样本文本，请使用公开或合成样本。

## 4. 回归与对比

```sh
cargo test -p ime-cli --bin ime-eval --test candidate_eval
make eval-candidates EVAL_JSON=/tmp/after.json
diff -u tools/eval/baselines/metrics-v2.json /tmp/after.json
# 改页长做独立实验
cargo run -q -p ime-cli --bin ime-eval -- --samples tools/eval/samples.tsv --page-size 9
```

`make test`、`make verify` 和 CI 都会经真实 CLI 对照 [第 2 版基线](baselines/metrics-v2.json)。即使总指标不变，逐条位次或键数变化也会打印差异并使测试失败。先确认页长、样本和口径相同，再查变化行。仅在排序改动有明确依据、逐条审查并解释差异后，才在同一改动中更新基线。不要以刷新基线消除失败。

2026-12-26 以 `1b38f23` 的核心表和原 280 条样本重算。修正前后整条命中 275 → 280，全段首选 251 → 256，分段句命中 12 → 17。新口径共 1,176 键，平均 4.20 键，0 次翻页。扩展表的 `iujg` 第 8 项「没问题」提供实际跨页回归，7 项/页共 6 键，9 项/页共 5 键。多次翻页和提前提交另用合成码表验证。差异来自评测修正，不能计作排序收益。历史版本 JSON 留档，跨口径比较须以同一个评测器重跑两张码表。

## 5. 历史口径（1.0.2 / build 37；240 条新样本的基线见 `baselines/1.1.0-build38.json`）

```
category     samples   hit%  first%    avgPos keys/sample
jianma1           25   56.0    32.0      1.14       2.24
jianma2           30  100.0    93.3      0.07       3.07
single            50  100.0   100.0      0.00       4.46
word2             25  100.0   100.0      0.00       4.16
word2v            30  100.0    93.3      0.07       4.40
word34            23  100.0    87.0      0.17       4.35
sentence          17   70.6    70.6      0.00      11.00
ALL              200   92.0    85.5      0.11       4.47
```

读法：单字/词组在同码内排序已经不错（`first%` 87–100%），**真正的缺口是一级简码**
（只有 32% 首选、44% 连命都命不中）——这正是 ADR-304 要补的那一段，也和报告 224 的诊断一致。
旧评测会将上段提交误判为本段自动上屏，不能用旧版 `sentence` 的 70.6% 推断词库缺词或拼音质量。
