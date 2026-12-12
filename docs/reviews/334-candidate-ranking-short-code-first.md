# 334 候选排序修复（简码命中 > 权重 > 精确）与 1.5.0 候选真机复验（main `9299e48`，执行 `fc9cbe60…`）

- 日期：2026-12-11 ｜ 来源：用户反馈 `tsh` 出不了「箱」（首位是生僻字「㣔」）
- 结论：**排序模型缺陷**，不是数据错、也不是探针问题。码表排序键把「码恰好等于输入」的布尔位排在权重之前，
  于是任何短全码的生僻字都能顶掉高频候选；近两年一直存在（**1–3 键输入里 2,772 个前缀**受影响），
  直到用户打到 `tsh` 才被发现。修复后 1.5.0/52 签名候选真机 **10/10 首选命中**。

## 1. 结论

| 项 | 结果 | 证据 |
|---|---|---|
| 全表影响面 | **2,772 个前缀**（1–3 键）「精确候选权重低于最佳补全」 | `data/generated/wubi86-core.tsv` 全量扫描（ADR-393 §背景） |
| 典型受害者 | `tsh`→㣔(1) 压「箱」(1196)、`ddd`→㕆(1) 压「大」(144099)、`hhg`→䀠(1) 压「上」(258101)、`yid`→应(25537) 压「就」(273122) | 同左 |
| 修复后引擎行为 | 4 个修复项 + 6 个不回归项全部首选 | `make eval-candidates`；`ime-cli` 真码表抽查 |
| 评测集 | `jianma3` 首选 **57.5%→80.0%**、`ALL` **83.9%→87.1%**、位次 0.15→0.11、按键 4.29→4.26；其余类别零劣化 | `tools/eval/last-run.json` |
| 真实 C ABI | `run-ffi-smoke.sh` 全绿（此前在 main 上**本来就是红的**，两条断言过期，本轮一并修好） | `/tmp` 冒烟输出；`platforms/macos/tests/ffi_smoke.swift` |
| **1.5.0 候选真机** | **10/10 首选命中**（`tsh`→箱、`ddd`→大、`hhg`→上、`yid`→就、`g`→一、`q`→我、`jgh`→是、`bn`→也、`ip`→学、`rqy`→的） | §3 机器判定：打码 + 空格（= 提交首选）后读回文档文本 |
| 延迟 / 内存 | 按键 p95 0.42 ms（旧 0.48，同噪声内）；无新增常驻内存、建表时间不变 | `ime-cli --example input_quality` / `startup_cost` |

**一句话**：「精确码优先」这条老规则只在**官方简码**上有意义；对「生僻字的三码全码」它只会把常用字挤到后面。
把优先级改成「简码命中 → 权重 → 精确」，既修好 2,772 个前缀，又保住 ADR-304/345 的简码首选承诺。

## 2. 与上一份报告的差异

- 新增：候选排序是**可静态审计**的——用核心表全量枚举「每个 1–3 键前缀的首选」，就能把这类缺陷变成数字，
  不必等用户报。
- 修正：ADR-304 里「依赖核心既有的『精确匹配优先于补全』排序，核心排序零改动」的前提在 **2026-12-11 被 ADR-393 取代**
  （简码仍硬优先，但「精确」本身不再压权重）。
- 不变：拼音侧的「精确拼写 > 补全 > 分段」仍是硬约束（ADR-104），本轮未动。

## 3. 过程（可复现）

```sh
# ① 引擎层：真码表抽查（混输）
IME_PINYIN_CHARS_PATH=data/generated/pinyin-chars.tsv \
IME_PINYIN_WORDS_PATH=data/generated/pinyin-core.tsv \
cargo run -q -p ime-cli -- --table data/generated/wubi86-core.tsv     # 再输入 :lookup tsh

# ② 评测集
make eval-candidates

# ③ 真实 C ABI（静态链接 + 真数据）
./platforms/macos/tests/run-ffi-smoke.sh

# ④ 真机：打码 + 空格 = 提交首选，读回文档文本（脚本见 /tmp/lampyris-150-order-check.sh）
./lampyris-150-order-check.sh
```

| 步骤 | 结果 | 备注 |
|---|---|---|
| ① 引擎抽查 | `tsh`→箱、`ddd`→大、`hhg`→上、`yid`→就 均为首选 | 修复前分别是 㣔/㕆/䀠/应 |
| ② 评测 | 见 §1 | 样本集未改（README 明令「改样本集等于换考卷」） |
| ③ FFI 冒烟 | 全绿 | 先修了两条过期断言，见 §5 |
| ④ 真机 10 码 | **10/10** | 每码：清空文档 → 打字 → 空格 → 读回 |

## 4. 环境与身份

| 项 | 值 |
|---|---|
| 设备 / 系统 / SDK | air（arm64）/ macOS 27.2.1 / Xcode 27 |
| 候选包 | Acceptance run `48902876591`（main `9299e48`）；ZIP `4e5ac35f…`（12,011,174 B）、源码包 `ddac92f7…` |
| 已装包 | 1.5.0 / build 52，宿主执行 `fc9cbe606f392401fd8cdd441e63af4d37507aefe22b94ef8f307063b570b13c`；`Notarized Developer ID`、`stapler validate` OK、universal |
| 包内数据 | `wubi86-core.tsv` / `pinyin-chars.tsv` / `pinyin-core.tsv` / `variant-s2t.tsv` 与仓库**逐字节一致**（本轮零数据改动） |
| 配置 / 词库 | config `52af2b90…`（`--keep-data` 保留未动）；词库 3,585 行 |
| 输入源 | 验收期间 `current cn.jokerhub.inputmethod.Lampyris.default`；验完切回 ABC |
| 回滚点 | `~/Library/Application Support/Lampyris/uninstalled/bundle.5Osm4s`（= 1.4.3/51 包与更新程序） |

## 5. 发现的问题与处置

| 现象 | 归因 | 处置 | 复验 |
|---|---|---|---|
| `tsh` 首选是生僻字「㣔」（字体下与「行」同形，用户以为出的是「行」） | 产品（排序模型） | ADR-393：排序键改为简码命中 → 权重 → 精确 | 引擎 + 真机 10/10 |
| `run-ffi-smoke.sh` 在 main 上一直红 | 测试脚本（两条断言过期：换模式未取消组合；学习断言要求越过首位，违背 ADR-304 首选位保护） | 修脚本：先 `ime_session_reset`；学习用三候选验证「第三位 → 第二位且不越首位」 | 冒烟全绿 |
| `tools/eval/gen-samples.py` 的 `jianma3` 有 17/40 条取自撞码被表排除的简码（永远不可能首选） | 测试数据（换考卷需立项） | 本轮只记录，不改样本集 | 未复验 |

## 6. 待做

1. 1.5.0 tag → Release（DMG/appcast/站点），用户走一次真实下载安装（替换本次 ad-hoc 装的候选）。
2. `jianma3` 样本集换考卷（把「官方三级简码表」作为期望来源，而不是「高频四码字的前三码」）。
3. 简码优先压更热补全（`gcf`→至、`www`→众）保留为 ADR-304/345 的既有承诺；若要改，需另立 ADR。
