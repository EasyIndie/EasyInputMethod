## 0. 元信息

- 2026-12-27 / Codex（GPT-6）。固定 dev 完成 [报告 341](docs/reviews/341-probe-and-input-quality.md) 修复，宿主代码 `9bb064e`，待同批 PR。上一批 `main@e64dab6` 的 CI 和验收包构建均已成功。
- **1.6.5 / build 62 已发布**，tag `v1.6.5` → `77b0b46`。身份见 [发布记录](docs/releases/1.6.5.md)。真实下载安装待用户，历史 PASS 仅绑定原执行 SHA。
- 本轮 `make verify` 通过（229 例，1 项计时探针默认忽略），`make macos-offline-tests` 78 文件 / 403 例通过。实机已授权，前 16 项通过，第 17 项正文不符并中断。

## 1. 设备与数据

| 设备 | 已装包与执行 SHA | 数据 / 输入源 | 恢复点 |
|---|---|---|---|
| **air**（arm64 / macOS 27.2.1，2026-12-27） | 1.6.5 / 62，ZIP `39818ace…f183e541`，执行 `0d74786b00a3…30c884`，PID 26696，23 个探针 | config `dab07be61aaa`，mixed / chinese / half / simplified，显式 hotkey 8；03:37 词库 4,083 行 `d9e231de5fd6`，ABC。实机运行前后核对见报告 341 | `uninstalled/bundle.OaQfhT`（1.6.4 / 61，沿用上次记录） |
| **pro**（Intel / macOS 13.7.8，用户 `bot`，SSH 别名 `pro`） | **1.3.4 / build 47**，宿主执行 **`70ab3d673c1beda1983d5138823ce10f12efdd7fa2e33b8ebe6f062f505519da`**（2026-11-20 20:53 经更新程序升级，回执 `2026-11-20T12-53-18Z.json`：payload `3acfcc43…5807e4` = 1.3.4 发布 ZIP、执行 `70ab3d67…` = 发布包内执行）；上两版 1.3.2/45 执行 `46cc4d7b…01dd5`（回执 `2026-11-20T02-41-30Z.json`，此处把一直悬着的执行 SHA 补上）、1.3.1/44 执行 `68f892c5…` | config `b8c7a351…` 未变、词库 963 行未变（`show_wubi_learning=true` 是用户有意设置）；更新程序 `~/Applications/LampyrisUpdateCheck.app` = 1.3.4 | `updates/upgrade-2026-11-20T12-53-09Z-3EB514AA/backup/`（上一版 1.3.2）、更早见 `updates/` |

pro 仅保留上次记录，未连接复核。air 未换包，已按授权为私有根重启宿主并恢复输入源。

## 2. 本轮完成

| 项目 | 结果 |
|---|---|
| [P1 / P2 修复](docs/reviews/341-probe-and-input-quality.md) | ADR-415–421，真实 FFI 降级、混输来源、通配、静态检查、验收与交接。独立 arm64 严格构建 `6c96c849fc43…f5e560` 通过，未安装 |
| [IT-22](docs/tasks/T-ITER-22-coverage.md) | 双档回放、脚本反例和亮暗 30 张对比度通过。1.6.5 实机第 17 项高亮取首字不符，脚本输出中断。已补回归。原始记录在 air 的 `/tmp/lampyris-340.mpzKBs/live4`，临时文件可能被系统回收 |

## 3. 未决

- [ ] 签名包同 SHA 单独核验 Q1 动态外联与诊断、N2 真实 IMK 键入和 D1 菜单提示。质量 33 项已授权，再次锁屏待解锁重跑，不沿用 1.6.5 的 30 项结果。
- [ ] ADR-410 的签名候选仍需实机复验，尤其扩展表单键、通配、稳态 p95 和内存。1.6.5 普通账户真实下载尚未回填。
- [ ] 一级外 27 字、GB2312 二级按 [T-ROOT86](docs/tasks/T-ROOT86.md) 的证据条件阻塞。MAS 仍封档，已撤销镜像，域名按 1.6.4 记录已恢复。

## 4. 下一步

1. `git fetch origin && git status -sb && git log -1`，核对固定 dev。按 [交接提示词模板](docs/交接提示词模板.md) 核对包身份。
2. 快跑 `cargo test -p ime-cli --test mixed_input` 与 `python3 platforms/macos/tests/test-quality-samples.py`。本轮授权涵盖 33 项及所需临时重启、切源、键入。解锁且桌面可独占后用全新 OUT 跑质量样本，核对恢复。旧包先于 #397，不能代替新候选，换包另需授权。
3. `make verify`、`make macos-offline-tests` 通过后再按影响面复验。最终包只从已合入 main 的明确提交构建，同批只推进一个 PR。

## 4.1 换设备

先运行 `./scripts/handoff-status.sh --for=device`，按实机核对 ZIP、执行 SHA、输入源与显式配置。没有新的候选包。旧机结果不跨包复用。

## 5. 边界

- 核心零网络/零遥测；配置只经 `ime-config`；不手改 `config.toml`、不写 UserDefaults、不动 HIToolbox，不清用户数据。
- **未经授权不换包、不切输入源、不重启宿主、不创建 tag/Release**。装包/卸载/重启都要单独授权，且先读 `.agents/skills/iterate-macos-ime/SKILL.md` 记录 ZIP SHA + 执行 SHA。
- **卸载只允许**：隔离 drill 构建（私有根）、或用户明确授权后对生产位执行；删真实安装前先确认回滚备份存在。
- 改系统工具链（重装 CLT）需用户授权。
- 发键前必须 `guard-focus`（报告189 事故）；`--hid` 面向当前前台应用。
- `show_wubi_learning=true` 在 pro 上是用户有意设置，不要「还原」。
- 只用自建文档与自有会话；失败即停并保留证据。

## 9. 会话日志（最近）

- 2026-12-27 / Codex：报告 341 §3 实机中断修复。已装包 16 项通过，第 17 项未通过，余 16 项未执行。

- 2026-12-26 / Codex：报告 341 P1 / P2 代码与回归完成。质量 33 项已授权，锁屏 BLOCKED，未触及用户数据。

- 2026-12-26 / Codex：报告 340 §1 已合入 #399（`e64dab6`），脚本反例与真实词表回放通过。33 项为模拟结果，真实签名包复验仍见 §3。

- 2026-12-26 / Codex：报告 340 §2 评测准确性修复已合入 #398（`15c760a`），五条分段漏报已纠正。核心与扩展表回放通过，无需为工具变更换包。
- 2026-12-26 / Codex：报告 340 Q1、D1、N2 三项 P0 已合入 #397（`1b38f23`）。离线 390 例通过。未发版，签名包核验见 §3。
- 2026-12-26 / Codex：报告 340 与 23 组核心用例。两档混输新增 3 项通过，离线 388 例通过。未换包，遗留见 §3。
- 2026-12-26 / Codex：修复 `aej` / `alq` 同分次序和 `a` 候选不足（ADR-410，`592c7ac`），两表前缀对照通过。
- 2026-12-15 / pi：1.6.5 / 62 发布，排序 14/14、quality 30/30；[发布记录](docs/releases/1.6.5.md)。
- 2026-12-13 / pi：PUA 实验未达到转正条件，见 [T-ROOT86](docs/tasks/T-ROOT86.md)。
