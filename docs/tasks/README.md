# 任务卡（Task Cards）

> 把 ROADMAP 的阶段拆成**独立可交付、可被低成本模型（deepseek-v4-flash）执行**的最小任务卡。
> **规则见根目录 `AGENTS.md`**（铁律/工作流/验证）；本目录只负责"更细的粒度"。
>
> **本目录只放"还在做/还要做"的卡**（2026-11-06 起）：完成的卡一律 `git mv` 到
> [`docs/archive/tasks/`](../archive/tasks/)，并保留原文件名，历史链接照旧可查。
> 当前为 M2 学练用、M3 可信度、IT-22 走查和 T-ROOT86。仅下表和在册任务可派发，历史 M2 卡属于早期配置与引擎工程。

## M2 学练用 · 顺序执行

[设计与验收](../M2学练用.md) · [交接提示词](../M2执行交接.md)。**ADR-495 冻结顺序为 21–26 → F 合入 → 27–31 → G 合入 → 18 复验。** 19 为独立后续，01–17、20 的归档不重做。状态以卡首和 HANDOFF 为准。每次只做一张，按批次合并。完成后用 git mv 将卡移至 docs/archive/tasks/，改卡内相对链接、索引和白名单，保留原编号。阻塞项原地保留，记录复现、可独立继续的部分和恢复条件。

| 批次 | 编号 | 交付 | 前置编号 | 对应 issue |
|---|---|---|---|---|
| A | [T-LOOP-01](../archive/tasks/T-LOOP-01.md) | 冻结迁移评测协议（完成） | 无 | #431 |
| A | [T-LOOP-02](../archive/tasks/T-LOOP-02.md) | 核对教学规则和简码例外（完成） | 01 | #432 |
| A | [T-LOOP-03](../archive/tasks/T-LOOP-03.md) | 冻结样本和工程基线（完成） | 01、02 | #431 |
| A | [T-LOOP-04](../archive/tasks/T-LOOP-04.md) | 解释同码换位与恢复（完成） | 03 | #429 |
| B | [T-LOOP-05](../archive/tasks/T-LOOP-05.md) | 建立练习专用引擎会话（完成） | 04 | #432、#429 |
| B | [T-LOOP-06](../archive/tasks/T-LOOP-06.md) | 隔离跟打和宿主其它字段（完成） | 05 | #432、#429 |
| B | [T-LOOP-07](../archive/tasks/T-LOOP-07.md) | 修复练习关闭与组合键透传（完成） | 06 | #432 |
| B | [T-LOOP-08](../archive/tasks/T-LOOP-08.md) | 建立明天首课和逐步撤提示逻辑（完成） | 02、07 | #432、#431 |
| B | [T-LOOP-09](../archive/tasks/T-LOOP-09.md) | 接入短课入口与首课交互（完成） | 08 | #432 |
| B | [T-LOOP-10](../archive/tasks/T-LOOP-10.md) | 在首课中试打并返回写作（完成） | 06、09 | #431、#432 |
| C | [T-LOOP-11](../archive/tasks/T-LOOP-11.md) | 持久化复习摘要与清除契约（完成） | 10 | #432 |
| C | [T-LOOP-12](../archive/tasks/T-LOOP-12.md) | 实现到期调度与首答结算（完成） | 11 | #432 |
| C | [T-LOOP-13](../archive/tasks/T-LOOP-13.md) | 接入复习入口、错题与重置（完成） | 12 | #432 |
| C | [T-LOOP-14](../archive/tasks/T-LOOP-14.md) | 指定一个字和兜底回练（完成） | 13 | #432 |
| D | [T-LOOP-15](../archive/tasks/T-LOOP-15.md) | 实现排根题与错因反馈（完成） | 14 | #432 |
| D | [T-LOOP-16](../archive/tasks/T-LOOP-16.md) | 铺开找键、简码、拆字与识别码课程（完成） | 15 | #432、#431 |
| D | [T-LOOP-17](../archive/tasks/T-LOOP-17.md) | 完成组词、同码、纠错和短句迁移（完成） | 04、16 | #431、#432、#429 |
| F | [T-LOOP-21](../archive/tasks/T-LOOP-21.md) | 分开首课跟练、独答和试打（完成） | 01–17、#446 已合入 | #432、#431 |
| F | [T-LOOP-22](../archive/tasks/T-LOOP-22.md) | 让首次结果只保存一次，失败可重试（完成） | 21 | #432 |
| F | [T-LOOP-23](../archive/tasks/T-LOOP-23.md) | 核准整次试打的输入来源（完成） | 22 | #432、#431 |
| F | [T-LOOP-24](../archive/tasks/T-LOOP-24.md) | 无门槛指定一个字并完成原能力复习（完成） | 23 | #432 |
| F | [T-LOOP-25](../archive/tasks/T-LOOP-25.md) | 简化入口并按需显示手位与键位帮助（完成） | 24 | #432 |
| F | [T-LOOP-26](../archive/tasks/T-LOOP-26.md) | 让题面、错因和进位能被听见（完成） | 25 | #432 |
| G | [T-LOOP-27](../archive/tasks/T-LOOP-27.md) | 按组进入课程，修复示范与下一组（完成） | 26、F 批合入 main | #432、#431 |
| G | [T-LOOP-28](../archive/tasks/T-LOOP-28.md) | 用真实控件完成拆根和识别码（完成） | 27 | #432 |
| G | [T-LOOP-29](../archive/tasks/T-LOOP-29.md) | 接通词组、同码与短句试打（完成） | 28 | #429、#431、#432 |
| G | [T-LOOP-30](../archive/tasks/T-LOOP-30.md) | 恢复拆根、识别码和词码的到期复习（完成） | 29 | #432、#429 |
| G | [T-LOOP-31](../archive/tasks/T-LOOP-31.md) | 把全部窗口路径变成可失败的验收断言（完成） | 30 | #432、#431、#429 |
| E 复验 | [T-LOOP-18](../archive/tasks/T-LOOP-18.md) | 整体验收与新签名候选复测（75b08e6 已完成首次核听，后续按 ADR-504 触发复听） | 31、G 批合入 main | #432、#429 |
| 后续独立试点 | [T-LOOP-19](T-LOOP-19.md) | 执行知情试点与延迟复测 | 03、18（准备材料仅需 01） | #431 |
| E | [T-LOOP-20](../archive/tasks/T-LOOP-20.md) | 同步对比页和逐项收尾（工程部分完成；真人待验） | 18、19（若 19 阻塞，仅同步工程部分） | #431、#432、#429 |

## M3 可信度 · 顺序执行

[M3 可信度设计](../M3可信度.md) · [ADR-505](../决策记录.md)。**#427 → #428 / #426 → #430 → #433**；先建立独立账户受控基线，再扩展时间尺度与应用矩阵，随后做隐私行为对照，最后公开验证入口。每批独立成批并记录还原，禁止与旧日常账户批次拼数。

| 批次 | 编号 | 交付 | 前置编号 | 对应 issue |
|---|---|---|---|---|
| A | [T-CRED-01](T-CRED-01.md) | 独立标准账户同初态五款受控基线 | ADR-505；imebench 环境 | #427 |
| B | [T-CRED-02](T-CRED-02.md) | 冷启动、小时级持续输入与整机能耗边界 | 01 | #428 |
| C | [T-CRED-03](T-CRED-03.md) | 扩展真实应用兼容性矩阵 | ADR-505 | #426 |
| D | [T-CRED-04](T-CRED-04.md) | 隐私与默认网络行为的横向验证 | 01 | #430 |
| E | [T-CRED-05](T-CRED-05.md) | 零网络与可复现构建的公开验证入口 | 04 | #433 |

## 其它在册任务卡

| 卡 | 状态 | 说明 |
|---|---|---|
| `T-ITER-22.md` / `T-ITER-22-coverage.md` / `T-ITER-22-1.1.0-affected.md` | 待认领 | IT-22 人工走查 |
| `T-ROOT86.md` | 待认领（残余） | 86 canonical 根序：授权路线 A / 自建路线 B，目标 GB2312 一级 ≥98% |

## 一、任务卡格式（每张卡固定结构）

```markdown
# T-XXX-xx：标题
- 状态：待认领 / 进行中 / 完成
- 模型建议：flash / pro（及理由）
- 前置：依赖的任务卡 ID（无则写"无"）
- 目标：一句话
- 步骤：明确的、可照做的步骤（flash 需要非常具体，不含设计决策）
- 验收：可执行的命令/断言
- 铁律提醒：本任务相关的 AGENTS.md 铁律
- 禁止：明确不要做的事
- 参考：docs/ 相关章节
```

## 二、flash vs pro 分工原则

| 模型 | 适合 | 不适合 |
|---|---|---|
| **flash** | 步骤明确、无歧义的机械工作：骨架/脚手架、数据登记、规则简单的生成器、对照脚本、单测 | 领域知识判断（五笔取码/识别码）、设计决策、微妙 bug、跨模块集成 |
| **pro** | 五笔编码规则、重码排序调优、集成联调、审核、架构决策 | — |

**铁律：flash 卡里不得出现"酌情/合理/优化"等需要判断的词，必须给出可照抄的规格。** 若做不到，就标 pro。

## 三、派发方式（headless flash 当子代理用）

```bash
# 默认：一张卡 = 一个新 worker
./scripts/dispatch-task.sh docs/archive/tasks/T-M1-01.md --model deepseek-v4-flash

# 仅当后一卡必须接着前一卡的上下文时，才复用同一会话
./scripts/dispatch-task.sh docs/archive/tasks/T-M1-02.md --model <flash> --reuse seq-a
```

脚本会：读任务卡 → 用指定模型 headless 执行 → 要求跑 `make verify` + 更新 HANDOFF/ROADMAP → 只回简短摘要；**并把本次 token/成本记入 `docs/experiments/runs/usage.jsonl`**。

- 汇总用量：`./scripts/usage-report.sh`
- 受控对比（花 token）：`./scripts/bench-session-vs-workers.sh --micro`
- 结论与判定规则：`docs/experiments/`
- **磁盘预检**：默认要求 ≥ 3 GiB 余量，不足即拒绝（`--min-free-gb N` 可调）。
- **编译并行度**：`--jobs N` 设 `CARGO_BUILD_JOBS`，防多 worker 抢核。
  ⚠️ 本机仅 **2 物理核**：磁盘够但 CPU 是瓶颈 → **默认顺序派发**，不要盲目并行。

> 模型名以 `/model` 或 `pi --model` 实际可用为准；`deepseek-v4-flash` 是占位示例。
>
> ⚠️ **实测结论**（`docs/experiments/session-vs-workers.md`，N=5 中位数）：
> **弱依赖/独立任务 → 每卡新 worker**（reuse 无益或更贵，实测 +15%）；
> **强依赖序列 → 同一会话 `--reuse`**（实测快 **4.4×**）。
> 判断法：问“不给上卡对话、只给仓库文件，我能做到吗？”——能→新 worker；不能→reuse。

## 四、卡片清单

### 当前迭代（T-ITER-01进行中；其余待认领）

统一排序与其余待拆任务见 [迭代计划](../../HANDOFF.md)。

| 卡片 | 主题 | 前置 |
|---|---|---|
| [T-ITER-01](../archive/tasks/T-ITER-01.md) | 多应用验收资源所有权 | 无 |
| [T-ITER-02](../archive/tasks/T-ITER-02.md) | 面板验收文件与词库隔离 | 无 |
| [T-ITER-04](../archive/tasks/T-ITER-04.md) | 快捷键统一解析与校验 | 无 |
| [T-ITER-05](../archive/tasks/T-ITER-05.md) | 全半角配置与覆盖一致 | 无 |
| [T-ITER-06](../archive/tasks/T-ITER-06.md) | 组合中配置重算 | 无 |
| [T-ITER-07](../archive/tasks/T-ITER-07.md) | 保存失败反馈 | IT-04 |

[T-ITER-03](../archive/tasks/T-ITER-03.md)结果分类与覆盖门禁、[T-ITER-12](../archive/tasks/T-ITER-12.md)宿主性能基线、[T-ITER-13](../archive/tasks/T-ITER-13.md)发布附件与构建元信息、[T-ITER-20](../archive/tasks/T-ITER-20.md)五笔键位提示均已拆卡并进行中；其余卡按统一队列到点细化。以下原里程碑卡片用于追溯，状态以各卡为准。


### P1-M1（自建码表 + 词频）—— 历史任务；主体已交付

| ID | 标题 | 模型 | 依赖 |
|---|---|---|---|
| [T-M1-01](../archive/tasks/T-M1-01.md) | 字根表建模与编码器 crate 骨架 | flash | 无 |
| [T-M1-02](../archive/tasks/T-M1-02.md) | 键名字 + 成字字根编码规则 | flash | T-M1-01 |
| [T-M1-03](../archive/tasks/T-M1-03.md) | 合体字取码 + 末笔字型识别码 | **pro** | T-M1-02 |
| [T-M1-04](../archive/tasks/T-M1-04.md) | 拆字数据加载与交叉校验 | flash | 无 |
| [T-M1-04b](../archive/tasks/T-M1-04b.md) | 接入第二个 oracle 码表（rime-wubi） | flash | T-M1-04 |
| [T-M1-05a](../archive/tasks/T-M1-05a.md) | 引入独立的结构/末笔数据源 | **pro** | T-M1-03, T-M1-04 |
| [T-M1-05b](../archive/tasks/T-M1-05b.md) | 自建独立结构/末笔数据集（IDS+部件表） | **pro** | T-M1-05a |
| [T-M1-05](../archive/tasks/T-M1-05.md) | 单字码表生成 + 多 oracle 回归 | **pro** | T-M1-03, T-M1-04, T-M1-04b |
| [T-M1-06](../archive/tasks/T-M1-06.md) | 词组码自动生成 | flash | T-M1-05 |
| [T-M1-06b](../archive/tasks/T-M1-06b.md) | 词表与词频升级（jieba，含 T-M1-07） | flash | T-M1-05, T-M1-06 |
| [T-M1-07](../archive/tasks/T-M1-07.md) | 词频权重接入（已并入 06b） | flash | — |
| [T-M1-08](../archive/tasks/T-M1-08.md) | 数据来源与许可登记 | flash | T-M1-04/06b |
| [T-M1-09](../archive/tasks/T-M1-09.md) | 正式码表接入 ime-table / ime-cli | **pro** | T-M1-05, T-M1-06b |
| [T-M1-10](../archive/tasks/T-M1-10.md) | `convert` 去全表线性扫描（二分 + 前缀区间） | **pro** | ADR-060 |

### 原P2已提前交付项（现属MVP功能集；见各卡完成记录）

| ID | 标题 | 模型 | 依赖 |
|---|---|---|---|
| [T-P2-01](../archive/tasks/T-P2-01.md) | 简繁转换（含 `Ctrl+Shift+F` 默认键） | **pro** | ADR-014/016/068 |
| [T-P2-02](../archive/tasks/T-P2-02.md) | 偏好设置面板（Schema 驱动非模态） | **pro** | ADR-070 |
| [T-P2-03](../archive/tasks/T-P2-03.md) | 用户反馈入口（本地诊断 + 用户主动打开） | **pro** | ADR-071 |
| [T-P2-04](../archive/tasks/T-P2-04-memory.md) | 引擎常驻内存优化（**MEM-1**，macOS 27/arm64 ≤30MB） | **pro** | ADR-060、MVP-05 §2.4 |

### 后续（粗粒度，到点时再拆）

见 [backlog.md](../archive/tasks/backlog.md)。

### P1-M2（配置 + 拼音 + 混输）

| ID | 标题 | 模型 | 依赖 |
|---|---|---|---|
| [T-M2-01](../archive/tasks/T-M2-01.md) | `ime-config` 配置子系统 | **pro** | 无 |
| [T-M2-02](../archive/tasks/T-M2-02.md) | 内置轻量拼音引擎 `ime-pinyin` | **pro** | T-M2-01 |
| [T-M2-03](../archive/tasks/T-M2-03.md) | 拼音反查 + `ime-config` 接入 CLI | **pro** | T-M2-01, T-M2-02 |
| [T-M2-04](../archive/tasks/T-M2-04.md) | `inputx-pinyin` spike | flash | — |

### P1-M3（macOS 宿主）

| ID | 标题 | 模型 | 依赖 |
|---|---|---|---|
| [T-M3-01](../archive/tasks/T-M3-01.md) | `ime-ffi` C ABI（会话 + 配置） | **pro** | P1-M1/M2 |
| [T-M3-02](../archive/tasks/T-M3-02.md) | Swift + InputMethodKit 宿主（需人工验证） | **pro** | T-M3-01 |
| [T-M3-03](../archive/tasks/T-M3-03.md) | 安装/卸载脚本 + Gatekeeper 说明 | flash | T-M3-02 |
| [T-M3-04](../archive/tasks/T-M3-04.md) | CI 加 macOS runner（覆盖 Swift 前端） | flash | T-M3-02 |

- [T-ITER-23：单人五工作日手动试用](../archive/tasks/T-ITER-23.md)：用户计划2026-10-13开始，最终RC及实际结果待验。

## 核心完整性评估待办

- [IT-29](../archive/tasks/T-ITER-29.md)：混输自动提交跨引擎歧义。
- [IT-26](../archive/tasks/T-ITER-26.md)：拼音兜底首屏可达。
- [IT-27](../archive/tasks/T-ITER-27.md)：隔音符与常用读音质量。
- [IT-28](../archive/tasks/T-ITER-28.md)：编辑键/安全输入边界取证，非已确认漏洞。

IT-29与IT-26工程完成，IT-27隔音符工程完成、读音质量待推进；全部最终包原生门禁待验。见[报告012](../reviews/012-core-refinement.md)。

[IT-27读音工程结果](../reviews/014-pinyin-reading-quality.md)，最终包原生待验。

[IT-28工程结果及原生矩阵](../reviews/015-editing-boundary-audit.md)；编辑键工程完成，安全字段/布局等原生待验。

2026-10-14用户批准ADR-165：基础UI纳入MVP，候选→设置/菜单→既有工具/反馈→外观/AX→重新锁最终包；功能基线66ab513保留，完整教学后移。实施见docs/design/mvp-ui.md及T-MVP-UI；历史“全UI延期”段落被本决策覆盖，新UI尚未原生验收。

## 当前教学数据专项

[T-MVP-LEARNING-COVERAGE](../archive/tasks/T-MVP-LEARNING-COVERAGE.md)：覆盖审计已完成，按高频100→500→1000/3500分批核验教学；与UI工程完成分开验收。

- [`T-ITER-22.md`](T-ITER-22.md)：最终候选产品走查（IT-22 执行清单，含取证命令与判定口径）。
