## 0. 元信息

- 2027-01-02 / pi · dev 基于 84b3be1。**1.7.0 / build 64 已发布并已安装到日用机**：更新程序回执 `2027-01-01T14-29-18Z.json` 的 payload `44170825…` 与执行 `e934ae1f…` 均匹配发布身份；M2 里程碑已按工程阶段完成关闭（2/3，#432/#429 已关闭），#431 保留开放作为 T-LOOP-19 真人试点的独立后续；[M3 可信度设计](docs/M3可信度.md) 与 T-CRED-01–05 已登记（ADR-505），5 项待从 #427 开始。
- **1.7.0 / build 64 已发布**：身份见 [发布记录](docs/releases/1.7.0.md)；Acceptance `53149425311`、Release `53151273624`、Pages `53151734853`，站点回读 `v1.7.0，构建 64`，DMG 18.7 MB。
- 日用机已升级到 1.7.0 / 64（更新程序回执匹配，config SHA 未变）；本轮不换包、不占用键鼠、不做真人试测。
- T-LOOP-19 真人学习试点独立待办，可在 1.7.0 基础上开展；当前无明确同意参与者。

## 1. 设备与数据

| 设备 | 已装包与执行 SHA | 数据 / 输入源 | 恢复点 |
|---|---|---|---|
| **air**（arm64 / macOS 27.2.1，2027-01-02） | 1.7.0 / 64，执行 `e934ae1f7bc2b9d8aa49f3ec5c0097b3124d70f5e3ac95fc34283964c85aaeda`（2027-01-01 22:29 更新程序升级，回执 `2027-01-01T14-29-18Z.json`：payload `44170825…` = 发布 ZIP、执行 `e934ae1f…` = 发布包内执行） | config `58083b8620c4` 未变，mixed / chinese / half / simplified，词库 1234 行 `1ada1b36ee37`，practice `17bc5148fa25`，输入源 `cn.jokerhub.inputmethod.Lampyris.default`；更新后数据继续正常写入 | `updates/upgrade-2027-01-01T14-29-12Z-262C5DC6/backup/`（上一版 1.6.6）；原包安装证据见历史记录 |
| 候选 `75b08e6` | Acceptance `53139004625`，ZIP `0dcd82bf5c7377887c7f1732d8fd17e703fa1c686ff0128b59ecefb6078f03d9`，执行 `1f0e5b6481351c206fa8c81c4d39f91e9842cb7eab943fd14d034b78f086f4f9` | 未安装 | `platforms/macos/build/accept-649c5da/` |
| 发布 `1.7.0` | Acceptance `53149425311`，ZIP `44170825fbff88bc9d264274cc6be0c054bdf91e603458c313945531e6e9de78`，执行 `e934ae1f7bc2b9d8aa49f3ec5c0097b3124d70f5e3ac95fc34283964c85aaeda`；Release `53151273624`，DMG `eba04310…c5c2461`（18,716,227 B） | 已安装到 air（2027-01-01 22:29 更新程序升级回执匹配） | Release 资产与签名 tag `v1.7.0` → `bd01834`；上一版备份 `updates/upgrade-2027-01-01T14-29-12Z-262C5DC6/backup/` |
| 候选 `c1dc892`（T-LOOP-18） | Acceptance `52932769580`，ZIP `cb73d6566e7d5d1935834669086dfca6df92d92463502125a7fe7246ebe9ac02`，执行 `63e22b1e977bf24fd546ce909f65f42140a40ae8d0b94964f48801c4fc72ddbf`，包在本机 `benchmark/out/acceptance-52932769580/` | 未安装（已恢复 1.6.6） | 本轮私有根证据 `platforms/macos/build/accept-m2-c1dc892/`（不入库） |
| 第三候选 `029e05b` | Acceptance `52754907130`，ZIP `1b884d487e89b2731af46f6cba1069ddb1781071f61a8e1e159b05587977db67`，执行 `55c93b3b89d9c956d39071236bd10dbfed220b2c40f6f00424045d5b85cb89de`，包在 `benchmark/out/acceptance-52754907130/extracted/Lampyris-1.6.6-universal/Lampyris.app`；每轮结束已恢复 1.6.6 | 未安装 | |
| **pro**（Intel / macOS 13.7.8，用户 `bot`，SSH 别名 `pro`） | **1.3.4 / build 47**，宿主执行 **`70ab3d673c1beda1983d5138823ce10f12efdd7fa2e33b8ebe6f062f505519da`**（2026-11-20 20:53 经更新程序升级，回执 `2026-11-20T12-53-18Z.json`：payload `3acfcc43…5807e4` = 1.3.4 发布 ZIP、执行 `70ab3d67…` = 发布包内执行）；上两版 1.3.2/45 执行 `46cc4d7b…01dd5`（回执 `2026-11-20T02-41-30Z.json`，此处把一直悬着的执行 SHA 补上）、1.3.1/44 执行 `68f892c5…` | config `b8c7a351…` 未变、词库 963 行未变（`show_wubi_learning=true` 是用户有意设置）；更新程序 `~/Applications/LampyrisUpdateCheck.app` = 1.3.4 | `updates/upgrade-2026-11-20T12-53-09Z-3EB514AA/backup/`（上一版 1.3.2）、更早见 `updates/` |

pro 仅保留上次记录，未连接复核。air 上次 M1 换包已还原，M2 规划未换包或切源。备份相对于用户的 Lampyris 数据目录。

## 2. 本轮完成

| M2 规划 | 本次结果 |
|---|---|
| [设计与验收](docs/M2学练用.md) | ADR-495 限定实施范围，历史断点已在 75b08e6 复验通过 |
| [任务卡](docs/tasks/README.md) | F 批 21–26，G 批 27–31 已归档并合入 main（F #447 `8fb2c7e`、G #448 `c1dc892`）；签名候选 `75b08e6` 自动项及 ADR-504 首次人工核听均通过，T-LOOP-18 已归档。T-LOOP-19 独立待办 |
| T-LOOP-18 新候选复验 | `main` `75b08e6` Acceptance `53139004625`（ZIP `0dcd82bf…78f03d9`，执行 `1f0e5b64…86f4f9`）：课程 L3/L6/L7、短课重试保存、指定字与三类原能力、重置重启、质量 33/33、双速与 400 键、隐私与恢复全部通过；ADR-504 首次人工语义核听通过，T-LOOP-18 已归档。详见 [M2 工程验收](benchmark/m2-acceptance.md)
| T-LOOP-18 历史复验 | `main` `c1dc892` Acceptance `52932769580`（ZIP `cb73d656…`，执行 `63e22b1e…`）：报告 345、L0/兜底/复习/清除/重启、指定字与三类原能力、课程抽测、保存失败重试、质量 33/33、双速（慢/快空格中位 2.375/2.060 ms）与 400 键（63.55 s、CPU 2.077 s、能量 0.286 J、footprint 峰值 31.99 MiB）、候选外联 0、恢复身份全部通过；VoiceOver 音频会话有日志但语义听测 BLOCKED。详见 [M2 工程验收](benchmark/m2-acceptance.md)

| M1 项目 | 当前证据 |
|---|---|
| 候选、提交与学习 | ADR-465–467，[隔离记录](benchmark/commit.md)，双速与持续输入旧包私有根对照 `benchmark/out/m1.lK6uMm`，执行 daa0e8fa792a，已恢复 |
| 领域补词、整词纠错 | ADR-468–470，[D27 回放](benchmark/README.md)，56 词直接 33→37，固定 11→12，纠错 182→172 键，逐字 12/12 |
| 签名包复测 | 4eac869 与 402a4c9 [隔离记录](benchmark/commit.md)：空格中位降至 1.89 / 1.97–2.295 ms，写入 112 KiB；402a4c9 CPU 1.983 秒、能量 0.248 J，60/60 编辑区通过，逐字轮次探针 78 中止未签收 |
| ADR-472 | PR #438 合入 main `029e05b`；中文空闲态确定的小写首字母先交付预编辑，组合导航测试与 make verify、macOS 79 文件 432 例通过。第三包字母中位 2.39/2.215 ms，配对旧包与复测确认 P95 未回归 |
| 第三包验收 | `m1.dXkCvE` 完整批次：六类编辑区正式 60/60、预热 12/12；整词 172 键、逐字 12/12 115 键；400 键 CPU 2.000 s、能量 0.351 J、写入 112 KiB、footprint 峰值 31.58 MiB；空格慢/快 2.145/1.84 ms。配对旧包 `m1.8EaXX1` 与复测 `m1.lBd3WB` 确认字母中位/P95 未回归，最终恢复 1.6.6、输入源与用户数据摘要一致 |
| M1 关闭 | PR #438 合入 main `029e05b`；PR #439 记录验收并合入 main `aaa1c20`；#420–#425 全部关闭，里程碑 M1 closed（6/6） |
| 门禁 | make verify、54 项 Benchmark、生成器 2 例、macOS 79 文件 432 例通过。低磁盘时共享缓存回收静态库，用 PATH 前置 ~/.cargo/bin，JOBS=4 串行衔接构建和测试 |

[长期竞品对比](benchmark/comparison.md) ADR-462：`benchmark/comparison.json` 单一源生成 Markdown 与 `site/benchmark.html`，首页/标准页导航与页脚已接入；生成器校验 schema/证据/生成物一致，Pages 工作流部署前运行 `--check`，站点回归新增对比页自包含与同步检查。

站点对比页与图标（ADR-463）：`site/benchmark.html` 改为关键数字卡片、横向条形图、真实应用通过矩阵与简化建议，详细表格留在 Markdown 报告；`comparison.json` 的 `site` 配置引用已有行并经生成器校验。favicon 由 `tools/make-favicon.swift` 以 22% 圆角生成 64×64 PNG/ICO 与 180×180 apple-touch-icon（RGBA 透明角），三页统一引用；站点回归断言透明通道、链接、图表结构与无大表。

[空格提交路径](benchmark/commit.md) panel.Oy0tWA 回调拆分与隔离探针：快速档空格首次回调 7.02 ms，其中候选窗刷新排队；词库可写较只读多约 1.65 ms，另有一次清预编辑 IPC 1.7–2.4 ms。未改产品。

[扩展跨应用](benchmark/cross.md) cross.eS8CmA：Xcode 源编辑器四款 10/10、Squirrel 因默认 Xcode ASCII 阻塞；Chrome 搜索框与表格单元格五款均 10/10，合计 140/140，输入源与微明配置已还原。

[持续输入与能量记账](benchmark/endurance.md) panel.lfoQOD：五款固定顺序各 400 键约 63 s；萤火虫 CPU 13.545 s、能量 2.297 J、磁盘写入 3.13 MiB，均为五款最高或并列最高；正文全部正确，已还原。

[CI 运行机](docs/决策记录.md) ADR-464（PR #435，main `ac1d1df`）：所有 macOS 工作流固定显式 `macos-26`，验收/发布保留 `runner` 手动覆盖；试跑 `macos-26-intel` 拿机 3–77 秒但离线回归 6–12 分钟并触发超时，未采用为日常门禁。

[系统选源跨应用复测](benchmark/cross.md) cross.QOBrdy 双轮完成，四款预热与正式任务 120/120，微明 6 次回显字母后按 Shift 补测 cross.DCBaHe 30/30，切换轨迹、语言检查与配置均还原。

[五款资源复测](benchmark/resources.md) panel.uk3iV9 两轮各 100 键 50 字，正文与回调对齐；微明初始字母、切换中文与末尾恢复均已回读。萤火虫 CPU 为清歌约 2.41 倍，空格提交中位 7.61 ms 最高。

[双速复测](benchmark/speed.md) panel.Oy0tWA 五款各 800 键 400 字；萤火虫空格提交中位 6.000→8.615 ms（+44%），方向与上批 +61% 一致，微明中文档纳入。

[客户端选源对照](benchmark/context.md) context.85gqiX 与 context.6GoH74 两批恢复。外部选源 ID 不足以判断新客户端已就绪。

[输入源切换](benchmark/switching.md) cross.KNrmot 18 窗已还原。cross.CyxqqK 数据完整，外层 shell 退出 126，仅作诊断。

[跨应用](benchmark/cross.md) cross.X7A18Z 双轮预热 12/30，已测 60/60。cross.xZHlDI 固定萤火虫 15/15，两批均恢复。

[双速实测](benchmark/speed.md) panel.jZq8Yv 已恢复，四款正式输入共 1600 键，微明两轮预热仍提交字母。

[热态资源](benchmark/resources.md) panel.mCghO3 已还原，微明预热仅返回字母，其余四款完成。

独立账户已安装四款签名应用、鼠须管五笔方案及评测工程，四个探针已编译。尚未投键或采样。

[隔离学习实验](benchmark/README.md) 8 组 40 次提交，重启后排名可重复。

[候选选择与翻页](benchmark/choices.md) 双轮完成，panel.lvM4gm 已恢复，35 对中 12 对输出变化。

[单窗恢复完整配对](benchmark/recovery.md) 已完成，独立批次 panel.4kmek1 共 140 窗，未混入中断数据。

[词组配对](benchmark/words.md) 同一会话 90 窗，正式 3465 键，输入源微明已恢复。原始证据在本机 benchmark/out/panel.pLAd97。

[同会话横评](benchmark/panel.md) 已完成，120 窗 1830 键，旧批次不合算。原始材料在本机 benchmark/out/panel.FeeA0m。

| 项目 | 结果 |
|---|---|
| [一期评测](benchmark/baseline.md) | 五轮及复测候选与自动上屏一致，6 项工具测试通过。三款竞品包已核验，位于本机下载目录 IME-Benchmark.8gSS4N，已安装至当前用户输入法目录，系统五笔与萤火虫完成两轮实机回放。30 分钟日常负载物理内存中位 118.8 MiB，首末四分段均值差 +4.61 MiB，仅限该进程。 |
| CI Actions | PR #452 合入 main `6436b64`：全部 workflow Action 升级至 Node.js 24 版本并固定 commit SHA，新增禁止 Node.js 20 pin 回归；CI/DCO/Pages/Acceptance 复跑通过，Annotations 中 Node.js 20 警告消失，仅余 GitHub 平台 macOS arm64 容量 notice；`actionlint` 通过 |
| [宣传片](video/README.md) | [media-v1](https://github.com/EasyIndie/EasyInputMethod/releases/tag/media-v1) 已发布，1.6.6 Brand 19 秒，Guide.mp4 八章原速实录 56.8 秒，含章节与配套 SRT，原 Live 含「谢谢你。」实录；音频及产物不入库 |
| CI 分流 | ADR-433，#405、#406 文件组合回归通过，未改产品和已装包 |
| [官网](https://input.jokerhub.cn/) | ADR-429–432，#406 合入 main `7365571`；[Pages 52187849868](https://github.com/EasyIndie/EasyInputMethod/actions/runs/52187849868) 成功，首页、标准页及 6 个资源回读一致 |
| [1.7.0 发布](docs/releases/1.7.0.md) | M2 学练用闭环（ADR-473–504）；Acceptance `53149425311`、Release `53151273624`、Pages `53151734853`；站点回读 `v1.7.0，构建 64`；未换包 |
| [1.6.6 发布](docs/releases/1.6.6.md) | ADR-410–428 收拢；Acceptance `52117107728`、Release `52118365737`、Pages `52299659359`；1.6.6 练习焦点真机 PASS |
| [练习焦点修复](docs/reviews/345-practice-focus.md) | ADR-428，#403 合入 main `9c03ba3`；真机打开/错答/重答/空格/关闭归还焦点 PASS，质量 33/33；System Events 假阴性改用 `frontcheck` |
| [UI 评审](docs/reviews/343-macos-ui.md) | ADR-427，报告含六组对照。air 本地额外亮暗对照 `platforms/macos/build/UI-343.html`，清理构建目录会删除 |
| [久用实测](docs/reviews/342-soak-stability.md) | ADR-423–426。1,804 秒、175 轮、2,133 键。私有词库重启内容一致，1,661 次采样未见外联。原始记录在 air 临时目录 `/tmp/lampyris-soak342.T9xw0o/test5` |
| [P1 / P2 修复](docs/reviews/341-probe-and-input-quality.md) | ADR-415–422，真实 FFI 降级、混输来源、通配、静态检查、验收与交接。独立 arm64 严格构建 `6c96c849fc43…f5e560` 通过，未安装 |
| [IT-22](docs/tasks/T-ITER-22-coverage.md) | 双档回放、脚本反例和亮暗 30 张对比度通过。N2 第 17、18 项旧包失败，签名候选 33/33 通过。原始记录在 air 的 `/tmp/lampyris-340.mpzKBs/{live7,candidate1}`，临时文件可能被系统回收 |

## 3. 未决

- [ ] T-LOOP-19 真人学习效果尚未验证；#432/#429 已按证据关闭，仅 #431 保持开放等待知情参与者（M2 里程碑已于 2027-01-02 关闭，#431 作为独立后续）。1.7.0 / build 64 已作为试点基线发布。
- [x] 1.7.0 真实下载安装：用户 2027-01-02 手动确认 DMG 三样、安装与卸载正常；日用机已由更新程序升级到 1.7.0 / 64（回执匹配发布 payload/执行 SHA，config 未变）。
- [ ] 冻结前 dev 为 `a091043`、main 为 `4611cca`，当时无开放 dev PR。设计、冻结与交接随 F 批合入，不单开规划 PR。

- [ ] 对比页与圆角 favicon 已上线（Pages 52562673571，`/benchmark.html` 图表结构、`/favicon.ico`、`/assets/favicon.png`、`/assets/apple-touch-icon.png` 均回读 200 且 PNG 为 RGBA）；后续报告更新需重新生成并经 `dev → main` 与 Pages 刷新。

- [ ] 模拟系统快捷键与真实菜单切换尚未逐项对照；跨应用微明仍先启用 Shift 切中文（ADR-457），不视为默认体验通过。

- [ ] 扩展场景 Xcode 选源使用打开前预选（Xcode 拦截 Control+Option+空格），Squirrel 本地默认 `com.apple.dt.Xcode ascii_mode: true` 未修改；整机瓦特级能耗仍缺 root 权限，ADR-461 仅进程能量记账。

- [ ] 独立标准账户 imebench 已部署，已登录后台，待核对输入源，在系统设置添加五款输入源并检查辅助功能权限。仅在该账户桌面运行 ~/IME-Benchmark，投键前提醒。


- [ ] 三款第三方输入源已启用并回放，独立账户受控对照待测。

- [ ] #416 恢复点 dev `1816328065f52050bd296b95393c1a88d507e324`。Actions 52313380579 两轮 macOS arm64 排队 15 分钟无机器，重试 job 161798874394。其余四项通过。未合入 main。

- [ ] 重录配置一致。首轮配置 SHA 从 201366735c06 变为 58083b8620c4，混输、半角、简体、中文标点、学习区开启均一致，完整差异未知，未覆盖。

- [ ] 原始配乐仅在 air 的 video/.cache，换机需另行复制。复用实录需保留 out 下 TextEdit 原片和同名 JSON。

- [ ] 1.6.6 独立质量 33 项重跑在第 15 项失焦 BLOCKED，未作为判定；同产品代码 `9c03ba3` 的 33/33 见报告 345。
- [ ] 1.6.6 真实下载安装待用户；全量性能/久用未在本轮重跑，历史 PASS 仅绑定原执行 SHA。M2 实机授权复测：候选 `a53ece9` 执行 `220f7bb6…` 已验证并恢复 1.6.6 `daa0e8fa…`；真实 config `58083b86…`、user-dictionary `40f18a09…`（1111 行）、practice `620d25a0…` 未变，weak/review 仍不存在；证据 `platforms/macos/build/accept-m2-a53ece9/`（不入库），详见 `benchmark/m2-acceptance.md`。
- [ ] 练习作答框把 `⌘W` 当字母 `W`（报告 345 观察，未在 #403 处理）。
- [ ] Q1 诊断和 D1 菜单提示仍需专项验证。久用采样范围见报告 342。
- [ ] ADR-410 的签名候选仍需实机复验，尤其扩展表单键、通配、分段 p95 和私有堆。1.6.5 普通账户真实下载尚未回填。
- [ ] 一级外 27 字、GB2312 二级按 [T-ROOT86](docs/tasks/T-ROOT86.md) 的证据条件阻塞。MAS 仍封档，已撤销镜像，域名按 1.6.4 记录已恢复。

## 4. 下一步

- [T-LOOP-18](docs/archive/tasks/T-LOOP-18.md) 已完成。后续按 ADR-504 触发复听。独立试点见 [T-LOOP-19](docs/tasks/T-LOOP-19.md)，须先取得参与者知情同意，可在已发布 1.7.0 / build 64 上开展并记录包/执行 SHA。
2. M3 已登记 [设计](docs/M3可信度.md) 与 T-CRED-01–05：下一步由用户切到 `imebench` 桌面并核对五款输入源/辅助功能权限，授权键鼠时段后执行 T-CRED-01（#427）。共享交接与提示词已准备在 `/Users/Shared/lampyris-m3/`（`HANDOFF.md`、`PROMPT.md`、`preflight.sh`、`snapshot-state.sh`、`restore-state.sh`、`run-controlled.sh` 与无 `.git` 的 `repo/` 快照 `dev@93318cd`）；用户切到 imebench 启动 pi agent 执行，结果写入共享 `inbox/` 与 `repo/benchmark/out/`，切回 joker 后由本会话收口。#431 独立等待参与者；日用机已升级 1.7.0 / 64。

- 两片已按用户确认保留原画面公开。下一批递增 video/release.json 中的 media，保留产品 Latest。备份原片与 JSON 后再清理 out。更新按 video/README.md 执行，缺配乐默认静音。

1. `git fetch origin && git status -sb && git log -1`，核对固定 dev。按 [交接提示词模板](docs/交接提示词模板.md) 核对包身份。
2. 1.7.0 已发布并完成站点回读；M2 F/G 批已合入 main（#447/#448/#449），T-LOOP-18 已归档，#432/#429 关闭，#431 仅余 T-LOOP-19 真人试点。
3. 后续改动先跑 `make verify`、`make macos-offline-tests`；最终包只从已合入 main 的明确提交构建，同批只推进一个 PR。

## 4.1 换设备

先运行 `./scripts/handoff-status.sh --for=device`，按实机核对 ZIP、执行 SHA、输入源与显式配置。当前候选的完整 ZIP 和执行 SHA 见 §1。旧机结果不跨包复用。

## 5. 边界

- 1.7.0 发布已获授权并完成；换包、占用键鼠或真人试测仍需单独授权，M1/T-LOOP-18 授权不延伸至其他动作。

- 核心零网络/零遥测；配置只经 `ime-config`；不手改 `config.toml`、不写 UserDefaults、不动 HIToolbox，不清用户数据。
- **未经授权不换包、不切输入源、不重启宿主、不创建 tag/Release**。装包/卸载/重启都要单独授权，且先读 `.agents/skills/iterate-macos-ime/SKILL.md` 记录 ZIP SHA + 执行 SHA。
- **卸载只允许**：隔离 drill 构建（私有根）、或用户明确授权后对生产位执行；删真实安装前先确认回滚备份存在。
- 改系统工具链（重装 CLT）需用户授权。
- 发键前必须 `guard-focus`（报告189 事故）；`--hid` 面向当前前台应用。
- `show_wubi_learning=true` 在 pro 上是用户有意设置，不要「还原」。
- 只用自建文档与自有会话；失败即停并保留证据。

## 9. 会话日志（最近）

- 2027-01-02 / pi · 在 `/Users/Shared/lampyris-m3/` 搭建 imebench 共享工作区（repo 快照 `dev@93318cd`、preflight/snapshot/restore/run-controlled 脚本、交接与提示词）；待用户切到 imebench 由 pi agent 执行 T-CRED-01。未换包、未占用键鼠。
- 2027-01-02 / pi · 用户手动确认 1.7.0 DMG 三样、安装与卸载正常，回填发布/交接/路线图；未换包、未占用键鼠。
- 2027-01-02 / pi · 核对日用机已升级 1.7.0 / 64（更新程序回执 `2027-01-01T14-29-18Z.json` 匹配发布 payload/执行 SHA，config 未变）；补齐 M3 可信度设计与 T-CRED-01–05（ADR-505）；下一步 T-CRED-01（#427）等待 `imebench` 桌面、五款输入源/辅助功能权限与键鼠授权。未换包、未占用键鼠。
- 2027-01-02 / pi · 收尾：同步 `main` 到 `8864edb`、清理残留 Orca 准备 worktree；关闭 M2 里程碑（工程阶段完成，1.7.0 / build 64），#431 保持开放独立跟踪 T-LOOP-19，更新 M3 为下一阶段并保持 5 项未开始。未换包、未占用键鼠。
- 2027-01-01 / pi · 全部 GitHub Actions 升级到 Node.js 24 版本并固定 commit SHA（checkout v7.0.1、upload-artifact v7.0.2、configure-pages v6.0.0、deploy-pages v5.0.1、upload-pages-artifact v5.0.1、rust-cache v2.9.3、rust-toolchain v1）；修复 video.yml shellcheck；PR #452 合入 main `6436b64`。CI/DCO/Pages/Acceptance 复跑成功，Node.js 20 warnings 已消失，仅剩 GitHub 平台容量 notice。
- 2027-01-01 / pi · 发布 **1.7.0 / build 64**（tag `v1.7.0` → `bd01834`，PR #450）：Acceptance `53149425311`、Release `53151273624`、Pages `53151734853`，站点回读 `v1.7.0，构建 64`；#432/#429 关闭，#431 仅余 T-LOOP-19；未换包。
- 2027-01-01 / pi · 准备 1.7.0 / build 64 发布：版本/构建递增、发布稿与交接/路线图/对比页同步；T-LOOP-19 保留独立待办，#432/#429 按证据收口。
- 2027-01-01 / Codex · 签名候选 `75b08e6` 自动项及 ADR-504 首次人工核听均通过，T-LOOP-18 已归档。2027-01-01 用户确认完整听到正常和保存异常两轮播报，覆盖独答前、错因、重试、换题、保存失败与恢复，未泄题、漏读、重复或截断。
- 2027-01-01 / Codex · PR #449 合入 main，dev 同步。新签名候选 `75b08e6` 自动项通过，待 ADR-504 首次语义核听。已恢复 1.6.6、萤火虫输入源和日用数据，旁白关闭。见[工程验收](benchmark/m2-acceptance.md)。
- 2027-01-01 / Codex：ADR-504 常规隔离验收 17/17，波形改为可选诊断。旁白已关闭，未换包。首次签名候选核听仍待验。
- 2027-01-01 / Codex：ADR-503 首题就绪 4/4，示范均 18 段，界面及同步通知 34/34，分段 6/17 待复核。旁白关闭，未换包。
- 2027-01-01 / Codex：ADR-502 已分类。隔离后固定播报 10/10、反例 5/5，旧超时未复现。真实练习窗界面、同步通知和有声 34/34，分段 9/17 待复核。已关闭旁白，未换包。
- 2027-01-01 / Codex：ADR-501 前台隔离已接线，外部切换触发阻塞。P1 最新 31 段匹配后超时，未见前台切换，旁白关闭，未换包。
- 2027-01-01 / Codex：ADR-500 已修复短课重试保存跳题，隔离窗口两次均单通知回原题；整体分段 9/17 未通过。旁白关闭，未换包。dev 待随旁白批次合入，未开 PR。
- 2027-01-01 / Codex：P2.2 同批原分段与首段细分均 8/17，未通过。重试保存两遍均双通知。旁白已关闭，未换包，见[工程验收](benchmark/m2-acceptance.md)。
- 2027-01-01 / Codex：ADR-498 同批整段 3/17、分段 12/17，5 项首段差异未通过。旁白已关闭，未换包，见[工程验收](benchmark/m2-acceptance.md)。
- 2027-01-01 / Codex：P2 实测见[工程验收](benchmark/m2-acceptance.md)，整段匹配失败不等于语义错误。
- 2027-01-01 / Codex：解锁后用 `6d3f7e6` 跑完旁白 P1，最低相关系数 0.99463，见[工程验收](benchmark/m2-acceptance.md)。未换包。
- 2027-01-01 / Codex：P1 首轮调试遇锁屏，离线边界测试 3 例通过。当时未进入正式计数。
- 2027-01-01 / Codex：在 macOS 27.2.1 用 Core Audio Tap 单独采集 VoiceOver，首次需 Orca 系统音频授权。探针在本机忽略目录 platforms/macos/build/vo-p0/，未换包。
- 2026-12-31 / DeepSeek：T-LOOP-18 从 main `c1dc892` 新签名候选（Acceptance 52932769580，ZIP `cb73d656…`，执行 `63e22b1e…`）实机复验自动项全部 PASS：报告 345、L0/兜底/复习/清除/重启、指定字与拆根/识别码/词组回队、课程 L3/L6/L7 抽测、保存失败重试、质量 33/33、双速/400 键、候选外联 0；已恢复 1.6.6/63、ABC 与日用数据。VoiceOver 音频会话和反馈 AX 有证据，语义人耳核听仍 BLOCKED，T-LOOP-18 保留在册；T-LOOP-19 独立待办。

- 2026-12-31 / DeepSeek：G 批 PR #448 合入 main `c1dc892`，dev 已快进同步；F/G 批 11/11 全部完成归档。离线窗口 146/146 组通过，基准 88、离线 79 文件/436 例、快照、对比页与 `make verify` 全绿。未换包、未占用键鼠、未做系统旁白与发版；下一步 T-LOOP-18 需从当前 main 新建签名候选并取得新的实机/旁白授权。

- 2026-12-31 / DeepSeek：完成 T-LOOP-31（ADR-495）：窗口回归从真实工具栏课程菜单遍历 L1–L7 146/146 组，实际控件作答、示范对应、结束目标与退出均通过，保留反例与三类路径；同步验收报告与对比源/生成物（旧 a53ece9 失败保持历史归属）；全套离线/快照/基准/校验通过，G 批 5/5 完成，待合入 main 后回 T-LOOP-18（需新签名候选与授权）。

- 2026-12-31 / DeepSeek：完成 T-LOOP-30（ADR-495）：复习可练性按题型/核验资料判断，拆根复用瓦片、识别码复用末笔结构、词组只接已核验词码并诊断，短句不入摘要；同字多能力保留、缺资源保留摘要并区分不可练；离屏覆盖 help/重试/跳过/时间阶段/清除/手选切换，卡归档，下一张 31。

- 2026-12-31 / DeepSeek：完成 T-LOOP-29（ADR-495）：L6 词码按贡献诊断，L6 同码真实候选控件支持翻页/取消/逐字/拼音/换序按文字确认且首错保留；L7 整句/片段沿用隔离试打按原文与标点核对、错后重改、不写 phrase；隔离词库/候选与 benchmark/practice_session 回归通过，卡归档，下一张 30。

- 2026-12-31 / DeepSeek：完成 T-LOOP-28（ADR-495）：拆根真实瓦片控件（延迟核对、撤销、跳过、满槽不自动进位、键盘方向/空格/删除/回车、重复根与口/囗 AX）；识别码复用末笔/结构控件与诊断，完整码合法简码不提前判，首错锁定；离屏窗口断言与内存测试通过，卡归档，下一张 29。

- 2026-12-31 / DeepSeek：完成 T-LOOP-27（ADR-495）：课程菜单按 D30 列出 146 个 L1–L7 教学组（排除定位），按组进入、当前组定位、当前组 prompt 示范、结束目标/下一组/单元末返回目录或写字，缺组/重复/缺步骤安全失败；D30 提示去除同键同格与换例答案泄漏并更新生成器/SHA；146/146 组进入并跳过完成回归通过，卡归档，下一张 28。

- 2026-12-31 / DeepSeek：完成 T-LOOP-26（ADR-495）：短课/复习共用可注入通知接收器，按题实例与事件版本播报示范/就绪/首错/重试/换题/保存失败/完成，重复布局不重播、失焦不播旧题；焦点跟随当前控件，独答清除答案与 AX 可读值，第二轮错答清空作答框；F 批 21–26 全部完成，下一批 G 27 或先合入 main。

- 2026-12-31 / DeepSeek：完成 T-LOOP-25（ADR-495）：练习窗顶部「学打明/自己选练习」与到期原位复习建议，自选接指定字/课程/专项/跟打；重新激活不重置；新增可选手位图与工具栏入口，未展开不建图；跟练切独答清答案/高亮/AX、无图独答且临时收图不改偏好；帮助主动打开计提示；普通题可跳过，结束给下一步与回去写字；离屏/键位/内存测试通过，卡归档，下一张 26。

- 2026-12-31 / DeepSeek：完成 T-LOOP-24（ADR-495）：指定字空态/非空队列可用，实际完整码与一/二/三级槽动态列出，取消保留原队列，指定不落盘；同字多能力与原调度保留，到期重开清提示，错误可重试且首答锁定；离屏覆盖你 WQ/WQI/WQIY、我 Q/TRNT、时间跨到期与最大五项，卡归档，下一张 25。

- 2026-12-31 / DeepSeek：完成 T-LOOP-23（ADR-495）：`InHostTextInput` 按次记录可证实来源并接通鼠标选词/翻页，练习窗累计来源、仅显式粘贴标粘贴、删除修改撤销不误判、来源不明只报文字一致；试打字段捕获粘贴，切题/重启/退出/关闭清空来源与组合；真实字段夹具覆盖逐字/整词/四码自动上屏、回车交输入会话、Esc/失焦取消与词库/候选隔离，卡归档，下一张 24。

- 2026-12-31 / DeepSeek：完成 T-LOOP-22（ADR-495）：复习/短课/专项摘要改为成功后确认的待写记录，按本组/目标/能力消费，固定原结果与结算时间；保存失败显示「进度未保存」、不静默进位、可重试或退出，确认重置清待写、取消保留；可注入时钟；离屏只读重试/重复渲染/同字不同能力/到期推进/关闭重启均通过，卡归档，下一张 23。

- 2026-12-31 / DeepSeek：完成 T-LOOP-21（ADR-495）：D29 顺序改为示范→照打→找月→独答→试打（摘要 `0036c12a6a…`），`FirstLessonSession` 按稳定 ID/题型区分教学角色，首错立即锁定且只记首个有效测验，试打独立结果；离屏回归覆盖唯一 `明 code2 wrong`、独答/提示/跳过/回看/重复 finish/错答关闭与 L1–L7 逐组；`make verify` 通过，卡归档，下一张 22。

- 2026-12-31 / Codex：用户确认 ADR-495 精简范围，拆分 21–31 并更新交接。未动产品或运行环境；下一步由 DeepSeek 从 21 开始，19 单独保留。

- 2026-12-31 / Codex：整体复审至 420d7d1，建议简化入口、合并按需帮助与反馈、暂缓独立定位和任务系统。仅文档，随下一批相关改动合入。

- 2026-12-31 / Codex：ADR-494 阶段反馈提案和三步便签演示，含具体鼓励、卡住换练法、补练保留首答、到期情境示例。未改产品，学习效果待独立试点。

- 2026-12-31 / Codex：ADR-493 自选路径与可选多项定位，见复审 §8。跳过不判错，分流不锁课。仅设计与离线演示，未改产品。

- 2026-12-31 / Codex：ADR-492 提案在 L0 前加可跳过的 F/J 定位、八指放置、回位和自由找键。离线稿不判断实际指法，不改产品与已装包。

- 2026-12-31 / Codex：ADR-491 键位图与入门口诀提案，离线稿覆盖五区找键和明的撤图练习。刷新键位审计报告，原表不变。B0 现版 v3 与 sources.toml 的 v2 旧登记不符，正式入课前另核对生成链。

- 2026-12-31 / Codex：以 4611cca 复审 M2，新增 ADR-490 提案与离线交互稿。发现复习过滤三类能力和跟练误计风险。未换包、未做真人试点，T-LOOP-18 仍未通过。

- 2026-12-31 / Codex：ADR-489。修复 TextEdit 窗口保护，签名候选 33/33，441 次合成会话通过。窗口与旁白实测发现四项失败，已同步证据，恢复原包及数据，真人试点独立保留。

- 2026-12-30 / DeepSeek：用户批准换包/键鼠授权后完成 M2 T-LOOP-18 实机复测：main `a53ece9` 签名/公证候选（执行 `220f7bb6…`，与 `f31606d` 产品 diff 为空）经 InstallCore swap 安装，私有根实测 ⌥K 专项错答重试/空格、⌘W 回文稿、短课 JE/JF/月/试打 `ming` 选明（拼音兜底标记）、复习明独立答对、重置三文件、重启空态；随后恢复 1.6.6 `daa0e8fa…`，真实数据 SHA 与开始一致；VoiceOver 人耳听测与 quality harness 仍待人工/复跑，T19 真人 BLOCKED。

- 2026-12-30 / DeepSeek：完成 M2 E 批工程部分：T-LOOP-18 离屏/合成验收通过并记录 `benchmark/m2-acceptance.md`（实机签名候选待授权 BLOCKED）；T-LOOP-19 无答案受试说明/计数表/停止清单与 `pilot_rehearsal.py` 合成演练就绪（真人试点 BLOCKED）；T-LOOP-20 更新 `benchmark/comparison.json`、生成对比页/站点、补充 ADR-488 与 HANDOFF，明确无真人结论；三个 issue 保持开放。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-17（ADR-487）：D30 扩展 L6/L7（学习 IPNU、计算机 YTSM、工作计划 AWYA、同码 khkh、D20 整句/片段，297 行/145 组，SHA 更新）；`PhrasePracticeSession` 按文字选目标与翻页/取消/逐字/拼音重试；`SentencePractice` 句长选句/换句/缺句回退词字/错位只带题面可练字；`SentenceTrainingSession` 长内容/标点/错词恢复/已上屏/结束清空；生产代码无盲测引用；同步 FAQ 与使用指南。D 批 3/3 卡完成，下一张 T-LOOP-18。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-16（ADR-486）：D30 课程编排 285 行/140 组，L1–L5 覆盖 25 键/25 一级简码/15 识别码格/25 键名字/成字字根/特例/四根；生成器可复现校验并排除 D28 留出，多根缺口明示；`LessonCourse` 按需复用首课会话，`LessonPlacement` 五项定位只给建议不落盘，缺资料保留专项。离屏回归通过；下一张 T-LOOP-17。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-15（ADR-485）：拆根题（full 有序根实例、同区干扰项、重复根实例、同形多键取逐字键、partial/缺失拒绝）、分层错因反馈（首差异/合法简码/根序/识别码/词码贡献）与 `SplitPracticeSession`（首答遮挡/撤销/重试/跳过/回看/VoiceOver 标签）。离屏回归通过；下一张 T-LOOP-16。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-14（ADR-484）：复习空态指定单个可练汉字并选择完整码/已有简码槽，非法拒绝清空、指定不落盘；`WeakCharPolicy` 统一键盘/鼠标提交，仅开关开启且混输唯一拼音来源入队，重复只增次数；练习不产生弱字。C 批 11–14 全部完成并归档，下一张 T-LOOP-15。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-13（ADR-483）：专项首答/短课结算接入 `practice-review.tsv`（重试/回看不重复），工具栏复习入口/空态/原因/下一次提示与首答结算，弱开关两态隔离，重置三文件/内存/旧会话并支持失败重试；离屏回归通过。下一张 T-LOOP-14。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-12（ADR-482）：`PracticeReviewPlanner` 纯函数实现指定字/到期摘要/旧错题/兜底来源排序、同字合并、最多 5 项与首答结算（1/3/7/14 天、提前/回拨/阶段 4）；离屏夹具通过。下一张 T-LOOP-13。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-11（ADR-481）：新增 `PracticeReviewStore` 六列摘要（`practice-review.tsv`，3,000 行/256 KiB，坏行跳过、未知版本只读、原子写、重置）并加固 `practice.tsv`/`weak-chars.tsv` 加载与边界；隐私/恢复/配置文档同步；离屏存储边界回归通过。下一张 T-LOOP-12。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-10（ADR-480）：首课试打复用练习隔离字段与 `PassageBank.judge`，支持逐字/整词/简码/全码/拼音/自动上屏，合成中不提前判，粘贴/拼音标帮助，显示首个不一致并重打，缺资源仅纯码、关窗取消；离屏测试通过。B 批 05–10 全部完成并归档，下一张 T-LOOP-11。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-09（ADR-479）：`PracticeWindow` 工具栏新增短课入口，进入 D29 首课不要求解锁；示范/试答/失败/揭答/下一步复用作答框与讲解，未作答 AX 不含答案，返回恢复原题与专项导航，不写专项进度；亮暗/长内容/关窗释放与 `test-practice-window-memory.py` 通过。下一张 T-LOOP-10。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-08（ADR-478）：登记 D29 `data/lessons/first-lesson-v1.tsv`（只引用明/日/月/天/明天，答案查 B0/键位/核心表），`FirstLessonSession` 支持示范/首次尝试/提示/揭答/重试/回看/跳过/试打/单次结算与注入时钟；`test-wubi-learning.py` 离屏通过。下一张 T-LOOP-09。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-07（ADR-477）：`PracticeAnswerView` 过滤 ⌘/⌃/⌥ 系统组合键，保留 ⌘↩、⌘⌫、Esc、方向、空格与普通字母；`PracticePanel` 将 ⌘W 交给窗口关闭并透传组合键；四态键事件与真实关窗离屏回归通过。下一张 T-LOOP-08。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-06（ADR-476）：`ImeSession` 支持练习用途构造；`InHostTextInput` 按字段用途分离会话/候选/缓冲/选中/页码，切字段取消旧合成；跟打窗用练习会话，关闭清空目标输入、组合与计数，缺资源禁用并提示；`test-wubi-learning.py` 离屏回归通过。下一张 T-LOOP-07。

- 2026-12-30 / DeepSeek：PR #440 合入 main `c4f8870`，M2 A 批 01–04 完成并同步 dev。完成 T-LOOP-05（ADR-475：`ime_session_new_for_practice` 固定用途，练习会话不加载/不写个人词库，跳过学习/个性化/组词，词库增删导入导出返回 `IME_ERR_DISABLED`；integration 阳性对照与禁用回归通过）；下一张 T-LOOP-06。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-04 同码换位解释与恢复（`learning_replay.swift`，七键序+0/1/2/4/8 轨迹，3 轮×2 新根与重启一致，全部排序通过规则模拟，简码保护反例成立，合成同码词库精确删除/导出/导入/新根恢复同序；证据写入 choices.md 与 FAQ §2.3）。A 批 01–04 全部完成并归档；下一步 B 批 T-LOOP-05。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-03 冻结迁移样本 v1（D28，`data/transfer-samples-v1.json`，SHA 3c271462…，生成器 81 例 benchmark 测试）与 `aaa1c20` 工程基线（`transfer_replay.swift`，两次独立回放 identical，72/72 可达/恢复/逐字；记录缺口于 transfer.md）；卡已归档，下一张 T-LOOP-04。未投系统按键、未动日用数据。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-02 教学规则核对（B0 简码槽/核心表逐条一致、7 个一级非前缀字、明/天/我示例、方 YYGN 勘误，LWS-86 R6 冲突记录在 docs/standards/README）；L4 3755 字通过；卡已归档，下一张 T-LOOP-03。

- 2026-12-30 / DeepSeek：完成 M2 T-LOOP-01 迁移评测协议 v1（`benchmark/transfer.py`、`transfer.md`、`test_transfer.py`，17 例合成测试），索引到 benchmark/README；卡已归档，下一张 T-LOOP-02。未动宿主与日用数据。

- 2026-12-30 / Codex：完成 M2 八单元设计、离线交互稿、20 张任务卡和 DeepSeek 交接。make verify、文档卫生与同步 9 例通过。未改产品，待从 T-LOOP-01 建迁移评测基线。

- 2026-12-30 / pi 收尾：PR #439 合入 main `aaa1c20`；关闭 #420/#424 并结项里程碑 M1（6/6）。已装 1.6.6（`daa0e8fa792a`）、config `58083b8620c4`、词库 1094 行 `3aaed19260a8`、输入源萤火虫与工作树 clean 均核对一致；下一次从 M2 待用户指示开始。

- 2026-12-30 / pi：M1 第三签名包 029e05b 完整验收通过（`m1.dXkCvE`：空格慢/快 2.145/1.84 ms，字母 2.39/2.215 ms，CPU 2.000 s，能量 0.351 J，写入 112 KiB，六类编辑区 60/60，整词 172 键、逐字 115 键）。配对旧包确认字母 P95 回归来自环境负载，复测 7.18 ms；已恢复 1.6.6、输入源，用户数据未变。

- 2026-12-30 / pi：PR #438 合入 main `029e05b`（ADR-472 首字母预编辑）；第三签名包 Acceptance `52754907130`（ARM 运行机成功，Intel 试跑离线回归超时）。`m1.Zi7FqQ` 空格 1.94/1.88 ms、CPU 1.917 s、能量 0.290 J、写入 112 KiB、footprint 峰值 31.45 MiB；`m1.LFbiyD` 双速通过。真实应用与恢复因前台焦点被其他应用抢占中止，均已恢复 1.6.6、输入源并备份当前用户数据；待桌面空闲补完终验。

- 2026-12-30 / pi：M1 签名包 4eac869（空格 1.89/1.95 ms，CPU 9.991 s）与 402a4c9（空格 2.295/1.97 ms，CPU 1.983 s，能量 0.248 J，写入 112 KiB，60/60 编辑区，逐字轮次探针 78 中止）复测并均恢复 1.6.6。ADR-472 增加确定首字母预编辑，离线回归与组合导航通过，待合入与第三包复测。

- 2026-12-30 / Codex：M1 首批 PR #436，17,176 题五笔首选挤占 0/3474，混输拼音前七 1357。离线全绿，等待合并与验收包。

- 2026-12-30 / pi：ADR-464 固定 macOS 工作流显式版本（`macos-26`）；PR #435 五项检查通过（macos 拿机 3 秒、tooling lane 4m28s），已合入 main `ac1d1df` 并同步 dev；main CI 重跑成功（4m02s），Acceptance 重跑成功（11m12s，含排队）。Intel 池试跑拿机 3–77 秒但离线回归 6–12 分钟且超时频发，未采用为日常门禁。

- 2026-12-30 / pi 收尾：工作树 clean，dev 与 origin 同步；下次直接从 M1 的 #420/#421/#422 开始，按 issue 逐项开批次与验证。
