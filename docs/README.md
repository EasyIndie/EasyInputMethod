# 萤火虫输入法 · 文档索引

> 当前状态只看 [`../HANDOFF.md`](../HANDOFF.md)｜下一步看 [`待办与积压.md`](待办与积压.md)｜历史任务清单看 [`../ROADMAP.md`](../ROADMAP.md)
> **文档状态**：本表为**当前有效**；`archive/`、`history/`、`design/`、`reviews/` 是历史证据，只读不改（需要时加"历史文档"标注）。
> **AI 代理**：先读 [`../AGENTS.md`](../AGENTS.md)（铁律、工作流、验证命令），再按本索引展开。

- [输入法竞品评测与复现](../benchmark/README.md) · [长期竞品对比基线](../benchmark/comparison.md)

## 权威（当前有效）

| 文档 | 内容 |
|---|---|
| [技术方案.md](技术方案.md) | 权威总方案：定位、架构、引擎、词库、拼音、平台、里程碑 |
| [M3可信度.md](M3可信度.md) | M3 隐私与可信度批次、初态/还原契约与证据分层（ADR-505） |
| [M2教学交互复审.md](M2教学交互复审.md) · [阶段反馈](design/m2-paths.html#note) · [自选学习路径](design/m2-paths.html) · [交互稿](design/m2-review.html) · [手位与键位入门](design/m2-keys.html) | M2 课程可达性、首答、复习和旁白的范围取舍（ADR-495） |
| [M2学练用.md](M2学练用.md) · [M2执行交接.md](M2执行交接.md) | M2 课程、复习、迁移评测与 DeepSeek 执行入口（ADR-495 冻结） |
| [五笔输入原理.md](五笔输入原理.md) | **从零学五笔**：笔画/字根/拆字/取码/识别码/简码/词组 + 本项目的码表·根序表·勘误表 |
| [决策记录.md](决策记录.md) | ADR 冻结决策与理由（**设计变更先改这里**） |
| [配置架构.md](配置架构.md) | 配置真值唯一、单一写入、实时生效、Schema 驱动 |
| [数据来源与许可.md](数据来源与许可.md) | 数据准入、来源清单、自建流水线、许可兼容 |
| [standards/README.md](standards/README.md) | **标准**：五笔拆字标准 v1、LWS-86（五笔86 拆字标准 1.0：规则/数据/一致性判定） |
| [隐私与安全.md](隐私与安全.md) | 零网络承诺、威胁模型、可验证性 |
| [故障恢复.md](故障恢复.md) | 配置/词库/数据的手工恢复步骤 |
| [常见问题.md](常见问题.md) | **使用者 FAQ**：打不出中文、候选窗、安装升级、快捷键、隐私自查（每条带证据） |
| [README.md](../README.md) · [CONTRIBUTING.md](../CONTRIBUTING.md) · [SECURITY.md](../SECURITY.md) | 项目介绍、贡献规范、漏洞披露 |
| [AGENTS.md](../AGENTS.md) · [CLAUDE.md](../CLAUDE.md) | AI 代理入口（铁律/工作流/验证）；CLAUDE.md 只是指向 AGENTS.md 的指针 |
| [HANDOFF.md](../HANDOFF.md) · [ROADMAP.md](../ROADMAP.md) | 当前状态与任务清单（**唯一状态来源**） |

## 验收与发布

| 文档 | 内容 |
|---|---|
| [宣传片制作](../video/README.md) | 发布素材、分镜与渲染验收 |
| [核心回归用例](tasks/T-ITER-22-coverage.md#11-按功能选择回归用例报告-340) · [全项目审查 340](reviews/340-product-audit.md) · [输入修复与验收 341](reviews/341-probe-and-input-quality.md) · [30 分钟久用 342](reviews/342-soak-stability.md) | 按改动选择输入、学习、宿主与分发回归，区分已覆盖与待补断言 |
| [MVP产品验收标准.md](MVP产品验收标准.md) | MVP 定义与门禁（IT-14/15/22/23） |
| [MVP单人验收清单.md](MVP单人验收清单.md) | **历史**（2026-10 MVP 单人走查记录）；当前验收口径见 [releases/](releases/) 与 `HANDOFF.md` |
| [macos-release-checklist.md](macos-release-checklist.md) | **历史**（0.1.0 首版清单）；当前发版走 [更新发布流程](更新发布流程.md) |
| [更新发布流程.md](更新发布流程.md) · [更新源与镜像.md](更新源与镜像.md) | 发版流程与站点规则 |
| [releases/](releases/) | 每个版本的发布说明与实测结论：**1.7.0**（已发布）、1.6.6（已发布）、1.6.5、1.6.4、1.6.3、1.6.2、1.6.1、1.6.0、1.5.0、1.4.3、1.4.2、1.4.1、1.4.0、1.3.4、1.3.3、1.3.2、1.3.1、1.3.0、1.2.1、1.2.0、1.1.0、1.0.2、1.0.1、1.0.0、0.1.15、0.1.13 |
| [待办与积压.md](待办与积压.md) | **剩余待办**（P0 补丁 / P1 教学与数据 / P2 有证据才做 / 明确不做） |
| [人工验收与多机复现.md](人工验收与多机复现.md) | 历史验收操作与双机复现步骤 |
| [验收协作清单.md](验收协作清单.md) | 换包验收时"谁做什么"、15 分钟窗口顺序 |

## 报告与任务

| 文档 | 内容 |
|---|---|
| [reviews/README.md](reviews/README.md) | 报告索引：编号口径、当前有效报告、按阶段回溯 |
| [reviews/TEMPLATE-report.md](reviews/TEMPLATE-report.md) | 报告模板（只写新增结论 + 证据路径 + 差异） |
| [tasks/README.md](tasks/README.md) | 任务卡机制；**本目录只放活跃卡**（当前：M2 学练用 + M3 可信度五张 + IT-22 走查三张 + 86 根序 `T-ROOT86.md`） |

## 协作与流程

| 文档 | 内容 |
|---|---|
| [开发工作流.md](开发工作流.md) | 分层 CI、迭代与 PR 收尾（ADR-246/248/250） |
| [交接提示词模板.md](交接提示词模板.md) | 四种交接场景（压缩/新会话/跨 agent/跨设备） |
| [密钥与凭据管理.md](密钥与凭据管理.md) | 签名与凭据边界 |
| [参考与致谢.md](参考与致谢.md) | 借鉴来源与复用边界 |

## 路线

| 文档 | 内容 |
|---|---|
| [MVP后里程碑.md](MVP后里程碑.md) | R1–R7 里程碑目标 |
| [MVP后执行计划.md](MVP后执行计划.md) | **批次划分与执行顺序**（v1.0.0 之后先做什么） |
| [结构库第二阶段需求.md](结构库第二阶段需求.md) | corpus 需求清单：缺什么数据、准入规格、验收门槛（ADR-309/310） |
| [待办与积压.md](待办与积压.md) | **下一版范围来源**：P0–P2 积压项、成本/依赖/授权、下一版套餐建议（2026-11-13 按 1.3.0 对账） |
| [迭代计划-1.2.0.md](archive/迭代计划-1.2.0.md) | **1.2.0 执行顺序**：B1–B6 六个批次、依赖链、完成标志与风险 |

## 设计稿

[design/README.md](design/README.md) — 当前生效稿与历史迭代，过程产物，不是产品契约。

## 历史归档（仅供追溯，不代表现状）

- [archive/README.md](archive/README.md) — 归档索引：已完成任务卡（`archive/tasks/`）、0.1.15 发布说明底稿、v0.2–v0.5 技术方案、早期调研
- [history/](history/) — 阶段性快照（冻结，不校验内部链接）
- [design/README.md](design/README.md) — 设计稿迭代（过程产物，不是产品契约）
- [research/README.md](research/README.md) — 议题级研究（结构库、教学生成），结论已并入方案/ADR
- [experiments/](experiments/) — 用量/性能实验（ADR-082 旁证）

## 待确认（见 `决策记录.md` 待定项）

- TBD-2 五笔98 / 新世纪 / 郑码数据源
- TBD-1（jieba）、TBD-3（TSV v1）、TBD-4（包名 Lampyris）已定

## 文档卫生规则（2026-11-06 起，机器强制）

1. **一张表定生死**：当前有效的文档必须能从本文件链到；链不到的要么补进来，要么归档。
2. **任务卡只放活跃的**：完成的卡 `git mv` 到 `docs/archive/tasks/`，文件名不变；`docs/tasks/` 里出现清单外的文件即违规。
3. **归档只管追溯**：`archive/`、`history/`、`reviews/`、`design/`、`experiments/`、`research/` 内的链接不校验（内容冻结），
   但 `archive/README.md` 必须列出新增归档项。
4. **版本与文档对账**：`Cargo.toml` 版本 ↔ `docs/releases/<版本>.md` ↔ `HANDOFF.md` ↔ `ROADMAP.md` 当前发布列车，四者必须一致。
5. 以上由 `platforms/macos/tests/test-docs-hygiene.py` 与 `test-docs-sync.py` 在离线回归里检查；
   跑 `make macos-offline-tests` 就能发现"文档又烂了"。
