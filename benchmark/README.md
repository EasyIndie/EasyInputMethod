# macOS 输入法评测 · 第一期

[首轮数据](baseline.md) · [长期竞品对比基线](comparison.md) · [迁移评测协议](transfer.md) · [M2 工程验收](m2-acceptance.md) · [产品及版本锁定](products.json) · [设计记录 ADR-443](../docs/决策记录.md)

## 长期对比报告与站点

[长期竞品对比基线](comparison.md) 是面向产品长期迭代的唯一汇总快照：源数据在 `comparison.json`，`tools/render-benchmark.py` 同时生成 `benchmark/comparison.md` 和 GitHub Pages 对比页 `site/benchmark.html`。更新流程：

1. 先完成并复核对应批次的专项报告，只接受完整且已还原的批次；
2. 将同批数字、批次号、限制和迭代建议更新到 `benchmark/comparison.json`，不跨批拼数；
3. 运行 `make benchmark-report`（等价于 `python3 tools/render-benchmark.py` 和 `--check`），提交生成物；
4. 站点页与 Markdown 必须由同一份 JSON 生成；`packaging/macos/tests/test-site-version.py` 校验 schema、证据文件、页面自包含和生成物一致性，Pages 部署前运行 `--check`。不要手改生成物，也不要提交 `benchmark/out` 原始回放或私有输入数据。

对比页给普通用户看：只呈现关键数字、横向条形图、真实应用通过矩阵和简化建议，详细表格与口径留在本 Markdown 报告；页面图表从 JSON 的 `site` 配置引用已有对比行生成并校验引用，避免重复抄数。对比页不计算加权总分；更新后同时检查 `docs/README.md`、`ROADMAP.md` 与 `HANDOFF.md` 的链接与状态。

## 复现

从仓库根目录执行，使用项目 Rust 工具链、Xcode 命令行工具、Python 3.9+ 和系统 curl。首次构建需预备 Cargo 锁定依赖。评测工具独立于产品，CI 仅执行 Python 用例。

```sh
make benchmark-test
make benchmark
make benchmark-packages
python3 benchmark/compare.py benchmark/out/run-旧编号 benchmark/out/run-新编号
```

第二条构建 release 引擎并在临时配置下运行五个独立进程，不投递系统按键。第三条重复引擎评测，并显式联网查 GitHub Release 元数据和清歌官网 HEAD，不下载安装包。仅需一轮自检可在构建后运行 `python3 benchmark/suite.py --repeat 1`。版本升级时复核文件名、架构与来源后再改 products.json。版本锁只约束下载数据，本机安装和工作区引擎各自记录身份。

每次运行在忽略的 out/ 下生成独立目录。report.md 用于阅读，summary.json 保存环境、输入哈希、逐轮计时和汇总。tasks.tsv 按组、模式、编码、目标、学习标记排列。round-N.tsv 首行为初始化纳秒，其余各行依次为排名（0 表示未命中）、自动上屏标志、各键纳秒。mixed-changes.tsv 可按目标字反查位次。任一轮结果不一致即停止。比较器拒绝不同协议、题集或行数，列出首轮位次和自动上屏差异。仅在架构、机型、系统构建及 Rust 一致时给出计时差，仍需人工核对负载和电源条件。协议变动递增 schema。仅提交工具与审核过的汇总。

## 指标与边界

|指标|采集和判读|
|---|---|
|下载量、安装量|官方文件十进制 MB，本机应用包逻辑 MiB。系统共享组件不拆分，附加方案、用户数据和缓存另计。|
|冷启动、首键 P95、后续 P95/P99|独立进程初始化含会话创建，按键只计 ime_session_key。每个组合首键单列，每轮取分位再取各轮中位。文件缓存未清空。宿主冷启动仍待测。|
|物理内存、30 分钟增长、空闲 CPU|单 PID 的 phys_footprint、末四分之一均值减首四分之一均值，以及 ps 的 %CPU 序列。需另行保证空闲，身份变化即停止。|
|单字覆盖、词首选、拼音兜底、五笔干扰|GB2312 一级 3755 字等权，按 B0 编码及各字最高权重读音（同权取文件首条）配对。取拼音词表最高权重的 1000 个去重多字词，另测仓库 78 条五笔词。记录首选和前七的损失及新增、全页可达、前七倒数排名均值（未进为零）。内部词表有选择偏差。|
|每字按键数 KSPC|前七命中估计按编码长度加一次选词，自动上屏免选，除以命中文字数。另列 ime-eval 的 280 条既有样本命中成本。与覆盖率一起读。|
|每万键异常、离线完成、学习提示|实机单列超过 100 ms 的回调折算值和正文不符任务数，缺回调中止，不能据此推断崩溃率。离线须在断网状态重跑。学习标记覆盖只验证数据存在，提示展示和正确性另验。|

## 可选实机采集

```sh
make -C tools/macos-probe bin/footprint
python3 benchmark/sample.py PID --seconds 1800 --interval 10
bash benchmark/live.sh --foreground lampyris 1.6.6 输入源ID mixed 5
```

替换 PID 和输入源 ID。资源采样独立运行。前台回放会占用键鼠并可能改变学习数据，只在获授权的独立测试账户中运行，先确认辅助功能权限、输入源和模式。记录应用版本、码表方案、词库初态、网络和电源状态。禁止同时运行其他探针。不同产品先用 wubi 模式对照 25 个一级简码，再对支持混输的产品运行 mixed 的两条附加任务。每次独立开窗，以按键到首次文本变化的回调计时，不含显示器刷新。版本和模式由操作者确认。首次小样本仅作冒烟测试，正式报告需扩大轮次并分开披露不支持的操作。不能将未安装、BLOCKED 或正文不符算成通过。

## 安装前核对

在仓库外保存安装包并核对摘要及公证。清歌需先只读挂载 DMG 取得内部 PKG。对每个 PKG 分别执行 `pkgutil --expand-full 安装包路径 临时目录/产品名`，再用 `python3 benchmark/payload.py 临时目录` 扫描解包结果。不会执行安装脚本。应用大小按普通文件逻辑长度相加，跳过符号链接。鼠须管以 CFBundleVersion 回退识别。安装前核对是否会自动注册或启用输入源，鼠须管另需确认五笔方案与码表版本。

## 同一启动会话的五款对照

[扩展报告](panel.md) 记录测量口径和本轮结果。旧的 live 目录只适合逐轮复核，缺少启动标识时禁止跨目录合算。

1. 在 Mac 上预装并启用五款输入法，按 batch.py 核对源 ID。萤火虫使用混输、系统简体五笔、清歌初始设置、微明全拼初始配置、鼠须管当前方案五笔 86。手动核对各应用模式。脚本不会清空词库。受控复现请使用独立账户和相同初始数据。
2. 设备保持接电、关闭低电量模式、固定显示器和刷新率，暂停编译、更新和高负载应用，记录网络状态。先测背景资源，再测输入。前台回放会发送真实按键、更新学习记录，需要辅助功能权限和独占键鼠时段。微明配置将临时设置为五笔 86，退出时核对并恢复；强制终止或断电需手动复核。
3. 在项目根目录运行 `bash benchmark/batch.sh --foreground`。仅在没有其他探针运行时开始。新批次目录为 benchmark/out/panel.随机串。每款预热后再评分，第二轮逆序。阻断时保留目录，重新跑整批，禁止拼接。按键以客户端收到事件为起点，下一键之前的首个对应回调为终点，无法证明屏幕刷新时间或归属跨键异步回调。
4. 运行 `python3 benchmark/panel_report.py benchmark/out/panel.随机串`。只接受单个完整目录，检查恢复状态、题目、应用、热状态、键数与回调。按轮及合并统计；正文逐字比对，仍有预编辑也判未完成。首键是新窗口首键，宿主已经运行。小样本 P95 用最近秩，记录样本数和差异明细，不据此估计故障率。
5. `python3 benchmark/audit.py` 仅查看当前账户应用包逻辑大小、仓库五笔表及本机 Rime 五笔 86 的静态收录。可追加多个旧 live 或 host 证据目录分别复核，输出到本地 JSON。未读取个人输入历史。不要上传原始回放和个人配置。

## 词组配对 · 同一启动会话

[词组评测](words.md)采用完整留出题，禁止将历史一级简码回放目录或未完成的尝试拼入本批。

- 离线执行 `python3 benchmark/lexicon.py`。只读本机已安装 Rime 五笔 86 和项目核心表。统计按文本去重的整词收录与分段估算。没有 Rime 方案时此项不可用。
- 运行 `make benchmark-build` 后执行 `python3 benchmark/holdout.py`，创建独立临时配置，核对萤火虫五笔、混输和拼音结果。
- 实机沿用上节准备条件。确认有连续约 18 分钟授权使用键鼠且已解锁，微明初始为全拼，鼠须管选择五笔 86。运行 `bash benchmark/batch.sh --foreground --words`。脚本会向专用窗口投递合成文本，可能产生本地学习记录。微明临时配置与输入源在结束时恢复并回读。不要与其他前台任务同时运行。
- 完整结束后执行 `python3 benchmark/words.py benchmark/out/panel.随机串`。检查提交位置、最终正文、任务时序、热状态和按键数。每个窗口按键边界只适用于本套无退格、无光标移动的顺序输入。词跨界时保留空槽和关联输出，不重新对齐或补猜文字。

## 单窗失败恢复与逐字对照

[恢复评测说明与进度](recovery.md)。先核对上文设备、输入源和授权前提。确保用户已解锁且能连续让出键鼠约 20 分钟，提前提醒。运行 `bash benchmark/batch.sh --foreground --recovery`，结束后运行 `python3 benchmark/recovery_report.py benchmark/out/panel.随机串`。本轮只在专用客户端启用短暂的逐步反馈。中间文本、事件及目录全部保留在忽略的 out/，不要推送。任一步失去焦点、设备环境变化、按键数不符或回读不完整均应停止。只分析状态完整且已还原的单个目录，禁止用其他目录补齐。

## 同码候选与翻页

[固定键序实测](choices.md)。沿用单窗测试的设备、输入源和授权前提，预留约 10 分钟，投键前提醒。运行 `bash benchmark/batch.sh --foreground --choices`。仅在完整回放、输入源与微明配置还原后，执行 `python3 benchmark/choices.py benchmark/out/panel.随机串`。保留原始空格和未结束合成标记。不同批次不得拼接。

## 同码换位与恢复（T-LOOP-04，2026-12-30）

从仓库根目录运行 `make benchmark-build && python3 benchmark/learning.py`。脚本通过隔离专用适配器 `benchmark/learning_replay.swift` 在 `ime-learning-` 临时私有根运行，不打开 GUI、不读写日用词库；完整结果写入 `benchmark/out/learning.json`，终端打印摘要。固定 mixed、页长 7、核心表、3 轮且每轮两个新根，逐项比较候选顺序、选中对象、实际词库分数、学习规则、关联词与另一编码快照；任何与 `compare_candidates` / `promote_learned` / `learn_preferred` 规则不符的换位直接抛 FAIL。

当前结果（引擎 `d1805f48…c5ed3c`、核心表 `c9888f28…41317`）：固定七键序与定目标 0/1/2/4/8 次轨迹在两个新根、3 轮和重启后全部一致；`khkh3` 选踌躇后其 3→2 与中路互换，`khkh=␠` 选蹊跷后 8→7 与踉跄互换，均可用规则解释；简码保护反例 `j` 下“时”学满 8 分仍停在第 2 位（首位“是”是一级简码）。合成同码用户词验证了精确删除、导出再导入、重启和新根恢复同序。详见[同码候选与翻页](choices.md#同码换位解释与恢复t-loop-042026-12-30)。

## M2 学练用工程验收与试点限制（T-LOOP-18–20）

[M2 工程验收与限制](m2-acceptance.md) 记录离屏/合成证据：`make verify`、`make benchmark-test`、`make macos-offline-tests` 与 `make macos-ui-snapshots` 通过；签名候选实机换包/占用键鼠与人工 VoiceOver 未获本轮授权，保持 BLOCKED。迁移试点材料（无答案受试说明、观察员计数表、停止清单）见 [docs/experiments/m2-pilot/README.md](../docs/experiments/m2-pilot/README.md)，合成演练运行 `python3 benchmark/pilot_rehearsal.py`；没有明确同意的参与者，不发布真人学习收益结论。

## 热态宿主资源和按键回调

[资源与响应实测](resources.md)。先满足上文实机环境和授权条件，五个宿主都应已运行。提前提醒并预留约 4 分钟，运行 `bash benchmark/batch.sh --foreground --resources`。结束后运行 `python3 benchmark/resources.py benchmark/out/panel.随机串`。只采集当前 UID 的进程。预热正文不符或仍在合成时跳过该轮负载，两轮未全部通过的产品不比较输入成本。保留异常窗口，不跨批补齐。

## 连续输入双速对照

[压力测试与 P99](speed.md)。沿用资源评测前提，确认五款宿主均在当前账户运行，提醒用户预留约 5 分钟。执行 `bash benchmark/batch.sh --foreground --speed` 后用 `python3 benchmark/speed.py benchmark/out/panel.随机串` 复核。每轮每款预热后按两档速度回放，可能写入学习记录。预热失败则跳过该轮并排除该产品，键数不符则整批中止。

## 真实应用跨场景兼容性

[双轮实测](cross.md)。沿用上文前台实机门槛，另需安装 Google Chrome，启用 ABC，五款宿主已运行。预留约 8–10 分钟并提前提醒。运行 `bash benchmark/cross.sh --foreground`，等待配置还原后执行 `python3 benchmark/cross_report.py benchmark/out/cross.随机串`。使用独立文本编辑进程及临时 Chrome 配置目录，测试中不要操作这些窗口。应用可能保留最近文稿记录，输入法可能更新学习记录。临时目录在退出后清理，若浏览器辅助进程延迟写入，检查本批 out 目录下的残留。报告仅比较正文，不合并中断批次。

固定输入源对照需事先选中萤火虫，运行 `bash benchmark/cross.sh --foreground --fixed`。单轮按相同顺序打开三种编辑区，不切换输入源或写入微明配置。单独运行同一报告脚本，不拼入五款双轮。

扩展场景（ADR-460）另行运行 `bash benchmark/cross.sh --foreground --extended`：Xcode 临时 Swift 文稿的源编辑器（`code`）、Chrome 本地页面单行搜索框（`search`）和表格单元格输入框（`table`）。需已安装 Xcode 与 Chrome，预留约 6–8 分钟；只打开临时文稿，退出时关闭本轮启动的 Xcode/Chrome 进程和临时目录。Xcode 文稿通过可访问性正文回读，去除首尾换行后比较；清场与其余场景相同。没有 Numbers/Excel 时不冒充真实电子表格应用，报告明确标注为网页表格控件。该批与三种基础编辑区分开，不拼接。

## 输入源切换诊断

[同窗及新窗口对照](switching.md)。沿用跨应用前提，先选中萤火虫，确认系统“选择上一个输入源”为 Control + 空格。每批单独提前提醒，依次预留约 4 分钟、3 分钟。脚本投递快捷键，未经真人操作验证。仅在完整还原后分析，目录分别传入。

- 同窗执行 `bash benchmark/cross.sh --foreground --switch`，随后运行 `python3 benchmark/switch_report.py benchmark/out/cross.随机串`。
- 新窗口执行 `bash benchmark/cross.sh --foreground --entry`，随后运行 `python3 benchmark/entry.py benchmark/out/cross.随机串`。

## 前台客户端与外部选源诊断

[回调对照报告](context.md)。先确认当前账户、接电、负载、辅助功能权限和已启用 ABC、萤火虫、鼠须管。选中萤火虫并确认 Control + 空格为选择上一输入源。每批提前提醒用户，独占键鼠约两分钟，真实选词可更新个人词库。运行 `bash benchmark/context.sh --foreground` 及 `bash benchmark/context.sh --foreground --control`，对各自目录执行 `python3 benchmark/context_report.py benchmark/out/context.随机串`。系统可能打印 IMK 唤醒提示，须结合回调分析。仅使用临时客户端，不安装调试输入法。

## 选源与就绪校验更新（ADR-455–457）

跨应用默认双轮要求 macOS 已启用 Control + Option + 空格选择下一个输入源。只在已认领且焦点为空的编辑区内模拟完整快捷键，记录真实源 ID 路径。若已选中目标，沿用当前输入源。只有正文“一地在”匹配后才执行后续任务。历史外部选源记录保留为诊断数据，勿跨协议汇总。

专用客户端在前台进程内部选源。运行资源及双速对照时，微明若按 6 键原样提交 `g f d ` 且已配置单击 Shift 切换语言，则单独按 Shift 尝试切换并重新预热。结束前在原五笔方案下回测相同键序，必要时切回并再次回读。语言检查单独保存，不计入负载。配置、原输入源或原输出未还原均不出具完整报告。应提前告知用户会尝试切换中英文状态。

微明语言补测（ADR-457）使用 `bash benchmark/cross.sh --foreground --glimmer`，独立预留约 3 分钟。主流程与微明补测均先在每个窗口验证微明语言，精确匹配原始字母（允许富文本末尾不换行空格）并配置 Shift 时，临时切换再预热，窗口结束前切回并比对。报告入口沿用 cross_report.py。单独批次不填入其他批次的空位。

## 持续输入、占用与进程能量记账（ADR-461）

[持续输入报告](endurance.md)。先核对当前账户解锁、接电、五款宿主存在且辅助功能权限可用；提前提醒用户预留约 6 分钟。运行 `bash benchmark/batch.sh --foreground --endurance`，结束后执行 `python3 benchmark/endurance_report.py benchmark/out/panel.随机串`。每款 400 键、固定顺序单轮，微明语言切换与配置恢复沿用资源批次；`benchmark/rusage.swift` 由入口脚本编译到 `benchmark/out/rusage`，采样不挂起宿主。`ri_energy_nj` 是进程能量记账，不是整机瓦数；没有顺序反转，也不能与旧批拼接。

## 空格提交路径定位

[分段报告](commit.md)。先用 `python3 benchmark/commit.py benchmark/out/panel.随机串` 拆分双速回放里的首次回调与提交回调。隔离探针只在临时配置目录运行：按文件头命令编译 `benchmark/out/commit_engine`，再执行 `benchmark/out/commit_engine 临时目录/config.toml data/generated 35 100`；只读对照先把临时目录设为只读，结束后恢复并删除。该诊断不安装输入法、不切换输入源，输出不含输入内容。

## M1 独立词与纠错回放（ADR-468–470）

```sh
make benchmark-build
swiftc -O -warnings-as-errors -I crates/ime-ffi/include benchmark/m1.swift target/release/libime_ffi.a -o benchmark/out/m1-replay
git show 577858d:data/generated/wubi86-core.tsv > benchmark/out/previous.tsv
python3 benchmark/m1.py benchmark/out/previous.tsv
```

同一引擎分别载入旧、新五笔表，使用临时空配置，配置后失焦释放个人词库，逐题重置。D27 从项目历史文档摘取、人工归类，排除 D15 全部与 D16，口语词作为聊天代理，未抽样私人对话。全码来自 B0，缺字取单字表。固定指四码加空格（自动提交后透传的空格也算错），直接指只在仍合成时确认。恢复按 [既有诊断](recovery.md) 先试整词，必要时取消、清空再逐字。终态必须正文完全相同且无合成。此处每词独立，不能与 72 词连续窗口混算。

| D27 场景 | 题数 | 固定旧→新 | 直接旧→新 |
|---|---:|---:|---:|
| 口语 | 5 | 0→0 | 4→4 |
| 工作 | 16 | 4→4 | 13→15 |
| 开发 | 26 | 7→8 | 16→18 |
| 长词 | 9 | 0→0 | 0→0 |
| 合计 | 56 | 11→12 | 33→37 |

新增直接完成为归档、核对、加载、异步。“验证”“映射”“安全策略”仍未直接完成。两表逐字均 52/56，失败分布在开发 3 项与长词 1 项。独立 12 词纠错诊断中直接完成 2→3，整词优先完成全部所需 182→172 键，逐字 12/12 不变。此处回放是引擎模拟，尚不能证明真实客户端兼容或真实聊天收益。首次实测后本集转为回归集。
