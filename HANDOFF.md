## 0. 元信息

- 2026-12-28 / Codex（dev 基线 2f867de，CI 分流 ADR-433）。阶段：**1.6.6 已发布**，tag `v1.6.6` → `25e3e36`（PR #404）。
- **1.6.6 / build 63 已发布**：身份见 [发布记录](docs/releases/1.6.6.md)；Acceptance `52117107728`、Release `52118365737`、Pages `52120137743`，新版站点回读 v1.6.6，构建 63，DMG 18.2 MB。
- `make verify`、`make macos-offline-tests`（78 文件 / 413 例）通过；PR #404 四项 CI 通过。1.6.6 签名包已安装：练习焦点/重答/空格/关闭归还 PASS；质量 33/33 属同产品代码 `9c03ba3`。
- 真实下载安装待用户；全量性能/久用未在本轮重跑，历史 PASS 仅绑定原执行 SHA。

## 1. 设备与数据

| 设备 | 已装包与执行 SHA | 数据 / 输入源 | 恢复点 |
|---|---|---|---|
| **air**（arm64 / macOS 27.2.1，2026-12-27） | 1.6.6 / 63 候选 `25e3e36`，ZIP `79dd78546d25715d882953bba39af6ed015650fdcac18ba9e971c3a9affbc321`，执行 `daa0e8fa792ac465bfd0831e6edb7e8c207d9d2647aca5b21582ed24a40c1a3f`，24 个探针 | config `201366735c06`，mixed / chinese / half / simplified，显式 hotkey 11；词库 378 行 `ba3604218690`，`practice.tsv` 10 行 `c0a6c22e9d73`，萤火虫 | `updates/acceptance-757B219A-28B2-4439-862B-CBA35D563964/backup/Lampyris.app`（旧 9c03ba3，执行 `e30575bb…`） |
| **pro**（Intel / macOS 13.7.8，用户 `bot`，SSH 别名 `pro`） | **1.3.4 / build 47**，宿主执行 **`70ab3d673c1beda1983d5138823ce10f12efdd7fa2e33b8ebe6f062f505519da`**（2026-11-20 20:53 经更新程序升级，回执 `2026-11-20T12-53-18Z.json`：payload `3acfcc43…5807e4` = 1.3.4 发布 ZIP、执行 `70ab3d67…` = 发布包内执行）；上两版 1.3.2/45 执行 `46cc4d7b…01dd5`（回执 `2026-11-20T02-41-30Z.json`，此处把一直悬着的执行 SHA 补上）、1.3.1/44 执行 `68f892c5…` | config `b8c7a351…` 未变、词库 963 行未变（`show_wubi_learning=true` 是用户有意设置）；更新程序 `~/Applications/LampyrisUpdateCheck.app` = 1.3.4 | `updates/upgrade-2026-11-20T12-53-09Z-3EB514AA/backup/`（上一版 1.3.2）、更早见 `updates/` |

pro 仅保留上次记录，未连接复核。air 经授权用 InstallCore 原地换包，配置和词库未变，备份相对于用户的 Lampyris 数据目录。

## 2. 本轮完成

| 项目 | 结果 |
|---|---|
| CI 分流 | ADR-433，#405、#406 文件组合回归通过，未改产品和已装包 |
| [官网](https://input.jokerhub.cn/) | ADR-429–432，#406 合入 main `7365571`；[Pages 52187849868](https://github.com/EasyIndie/EasyInputMethod/actions/runs/52187849868) 成功，首页、标准页及 6 个资源回读一致 |
| [1.6.6 发布](docs/releases/1.6.6.md) | ADR-410–428 收拢；Acceptance `52117107728`、Release `52118365737`、Pages `52120137743`；1.6.6 练习焦点真机 PASS |
| [练习焦点修复](docs/reviews/345-practice-focus.md) | ADR-428，#403 合入 main `9c03ba3`；真机打开/错答/重答/空格/关闭归还焦点 PASS，质量 33/33；System Events 假阴性改用 `frontcheck` |
| [UI 评审](docs/reviews/343-macos-ui.md) | ADR-427，报告含六组对照。air 本地额外亮暗对照 `platforms/macos/build/UI-343.html`，清理构建目录会删除 |
| [久用实测](docs/reviews/342-soak-stability.md) | ADR-423–426。1,804 秒、175 轮、2,133 键。私有词库重启内容一致，1,661 次采样未见外联。原始记录在 air 临时目录 `/tmp/lampyris-soak342.T9xw0o/test5` |
| [P1 / P2 修复](docs/reviews/341-probe-and-input-quality.md) | ADR-415–422，真实 FFI 降级、混输来源、通配、静态检查、验收与交接。独立 arm64 严格构建 `6c96c849fc43…f5e560` 通过，未安装 |
| [IT-22](docs/tasks/T-ITER-22-coverage.md) | 双档回放、脚本反例和亮暗 30 张对比度通过。N2 第 17、18 项旧包失败，签名候选 33/33 通过。原始记录在 air 的 `/tmp/lampyris-340.mpzKBs/{live7,candidate1}`，临时文件可能被系统回收 |

## 3. 未决

- [ ] 1.6.6 独立质量 33 项重跑在第 15 项失焦 BLOCKED，未作为判定；同产品代码 `9c03ba3` 的 33/33 见报告 345。
- [ ] 1.6.6 真实下载安装待用户；全量性能/久用未在本轮重跑，历史 PASS 仅绑定原执行 SHA。
- [ ] 练习作答框把 `⌘W` 当字母 `W`（报告 345 观察，未在 #403 处理）。
- [ ] Q1 诊断和 D1 菜单提示仍需专项验证。久用采样范围见报告 342。
- [ ] ADR-410 的签名候选仍需实机复验，尤其扩展表单键、通配、分段 p95 和私有堆。1.6.5 普通账户真实下载尚未回填。
- [ ] 一级外 27 字、GB2312 二级按 [T-ROOT86](docs/tasks/T-ROOT86.md) 的证据条件阻塞。MAS 仍封档，已撤销镜像，域名按 1.6.4 记录已恢复。

## 4. 下一步

1. `git fetch origin && git status -sb && git log -1`，核对固定 dev。按 [交接提示词模板](docs/交接提示词模板.md) 核对包身份。
2. 1.6.6 已发布并同步文档；下一位可从 `docs/待办与积压.md` 或用户指派取下一项，固定 `dev` 开发、一个 `dev → main` PR 收尾。
3. 后续改动先跑 `make verify`、`make macos-offline-tests`；最终包只从已合入 main 的明确提交构建，同批只推进一个 PR。

## 4.1 换设备

先运行 `./scripts/handoff-status.sh --for=device`，按实机核对 ZIP、执行 SHA、输入源与显式配置。当前候选的完整 ZIP 和执行 SHA 见 §1。旧机结果不跨包复用。

## 5. 边界

- 核心零网络/零遥测；配置只经 `ime-config`；不手改 `config.toml`、不写 UserDefaults、不动 HIToolbox，不清用户数据。
- **未经授权不换包、不切输入源、不重启宿主、不创建 tag/Release**。装包/卸载/重启都要单独授权，且先读 `.agents/skills/iterate-macos-ime/SKILL.md` 记录 ZIP SHA + 执行 SHA。
- **卸载只允许**：隔离 drill 构建（私有根）、或用户明确授权后对生产位执行；删真实安装前先确认回滚备份存在。
- 改系统工具链（重装 CLT）需用户授权。
- 发键前必须 `guard-focus`（报告189 事故）；`--hid` 面向当前前台应用。
- `show_wubi_learning=true` 在 pro 上是用户有意设置，不要「还原」。
- 只用自建文档与自有会话；失败即停并保留证据。

## 9. 会话日志（最近）

- 2026-12-28 / Codex：ADR-433 将站点回归放到 Ubuntu，按 PR 和 main 差异选择运行机与 fuzz。CI 分流 7 项、站点 16 项通过。合并后核对 main 任务和自动出包范围。

- 2026-12-28 / Codex：#406 四项检查通过，合并至 `7365571`，dev 快进。Pages `52187849868` 部署后正式域名 8 项内容一致，DMG 链接 HTTP 200（18,231,560 字节）。仅交接文档由 dev 随下一批承接，后续正式发布时核对自动派发。

- 2026-12-28 / Codex：ADR-432 将学习区开关移至候选窗图注，练习区仅保留打开练习，补充按键作答说明和分区回归。已预览亮暗布局，dev 待合入，未部署。

- 2026-12-28 / Codex：ADR-431 补充学习区开关，三组快捷键改用 Mac 键帽，五个平台以图标标明状态。已核对默认键位并预览亮暗布局，dev 待合入，未部署。

- 2026-12-28 / Codex：ADR-430 统一两页导航与命令复制，展示平台计划；最新正式版盖章实测 DMG 18.2 MB。发布后自动派发 main 的 Pages，待合入后验证远端流程。

- 2026-12-28 / Codex：按 ADR-429 更新首页，使用报告 343 截图，已用 1.6.6 参数盖章预览并检查亮暗布局。待预览反馈，后续合入 main 再手动发布 Pages。

- 2026-12-28 / Codex：核对线上 1.6.6 产品页与模板，建议首屏展示真实候选窗、补充练习场景并收拢安装卸载细节。仅评审，未改站点，发布与验收状态不变。

- 2026-12-27 / pi：合并 #404（`25e3e36`）并发布 **1.6.6 / build 63**：Acceptance `52117107728`、Release `52118365737`、Pages `52120137743`，站点回读 `v1.6.6 · 构建 63`；1.6.6 签名包已装，练习焦点 PASS。真实下载安装待用户；见报告/发布稿 1.6.6。

- 2026-12-27 / pi：排查报告 344：练习实际已聚焦，System Events 误报造成 BLOCKED；修复关闭练习后宿主不归还焦点（HostFocus），`guard-focus` 改用 NSWorkspace `frontcheck`。main `9c03ba3` 签名包已装，真机焦点/重试/空格/关闭 PASS、质量 33/33，离线 78/413 与 #403 CI 全绿；见报告 345。

- 2026-12-27 / Codex：4354b2f 实机 33/33、热键和性能通过，外屏符号面板居中。练习焦点受阻。恢复完成，见报告 344。

- 2026-12-27 / Codex：经授权安装 4354b2f（run 52093062839）及配套更新程序，签名公证、进程文件和配置、词库、练习数据核对通过。锁屏未投键，证据 platforms/macos/build/accept402。

- 2026-12-27 / Codex：用户确认 #402 界面视觉验收通过，已合并 4354b2f。未换包、未发布。

- 2026-12-27 / Codex：报告 343 以同题同码渲染前后对照，窗口位置待实机验证。按用户要求保留草稿评审。

- 2026-12-27 / Codex：报告 342 完整久用通过，重启后词库相同。久用采样、隔离和 CLI EOF 修复已合入 #401，`1dc9ec5` 的包未安装。先前中断轮次未拼入，未换包。

- 2026-12-27 / Codex：#400 已合入，air 已装 `6e21643` 签名公证候选并保留备份。完整复验 33/33，报告 341 §5。

- 2026-12-27 / Codex：报告 341 §4 已装包 33 项跑完，方括号两项复现 #397 修复前问题。已恢复现场，未换包。
