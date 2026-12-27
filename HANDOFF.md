## 0. 元信息

- 2026-12-27 / Codex（GPT-6）。[报告 341](docs/reviews/341-probe-and-input-quality.md) 修复已合入 #400，`main@6e21643` 的 CI 与签名验收包构建均通过。[报告 342](docs/reviews/342-soak-stability.md) 久用修复已合入 #401（`main@1dc9ec5`），主分支 CI 和签名验收包构建通过。固定 dev 仅补充交接，随下批承接。
- **1.6.5 / build 62 已发布**，tag `v1.6.5` → `77b0b46`。身份见 [发布记录](docs/releases/1.6.5.md)。真实下载安装待用户，历史 PASS 仅绑定原执行 SHA。
- 本轮 `make verify` 通过（230 例，1 项计时探针默认忽略），`make macos-offline-tests` 78 文件 / 412 例通过。实机旧包 31/33，已装同版号新候选 33/33，30 分钟久用通过。未发新版。

## 1. 设备与数据

| 设备 | 已装包与执行 SHA | 数据 / 输入源 | 恢复点 |
|---|---|---|---|
| **air**（arm64 / macOS 27.2.1，2026-12-27） | 1.6.5 / 62 候选 `6e21643`，ZIP `01e3d9dd…dc9667aa`，执行 `c0509a15fec4…502509`，PID 53499，23 个探针 | config `dab07be61aaa`，mixed / chinese / half / simplified，显式 hotkey 8；09:05 词库 4,083 行 `53aba2a85e2c`，萤火虫。长测前后数据一致 | `updates/acceptance-72E42B4B-8DB5-491E-A79E-D023A775B632/backup/Lampyris.app`（旧 1.6.5 / 62，执行 `0d74786b00a3…`） |
| **pro**（Intel / macOS 13.7.8，用户 `bot`，SSH 别名 `pro`） | **1.3.4 / build 47**，宿主执行 **`70ab3d673c1beda1983d5138823ce10f12efdd7fa2e33b8ebe6f062f505519da`**（2026-11-20 20:53 经更新程序升级，回执 `2026-11-20T12-53-18Z.json`：payload `3acfcc43…5807e4` = 1.3.4 发布 ZIP、执行 `70ab3d67…` = 发布包内执行）；上两版 1.3.2/45 执行 `46cc4d7b…01dd5`（回执 `2026-11-20T02-41-30Z.json`，此处把一直悬着的执行 SHA 补上）、1.3.1/44 执行 `68f892c5…` | config `b8c7a351…` 未变、词库 963 行未变（`show_wubi_learning=true` 是用户有意设置）；更新程序 `~/Applications/LampyrisUpdateCheck.app` = 1.3.4 | `updates/upgrade-2026-11-20T12-53-09Z-3EB514AA/backup/`（上一版 1.3.2）、更早见 `updates/` |

pro 仅保留上次记录，未连接复核。air 经授权用 InstallCore 原地换包，配置和词库未变，备份相对于用户的 Lampyris 数据目录。

## 2. 本轮完成

| 项目 | 结果 |
|---|---|
| [久用实测](docs/reviews/342-soak-stability.md) | ADR-423–426。1,804 秒、175 轮、2,133 键。私有词库重启内容一致，1,661 次采样未见外联。原始记录在 air 临时目录 `/tmp/lampyris-soak342.T9xw0o/test5` |
| [P1 / P2 修复](docs/reviews/341-probe-and-input-quality.md) | ADR-415–422，真实 FFI 降级、混输来源、通配、静态检查、验收与交接。独立 arm64 严格构建 `6c96c849fc43…f5e560` 通过，未安装 |
| [IT-22](docs/tasks/T-ITER-22-coverage.md) | 双档回放、脚本反例和亮暗 30 张对比度通过。N2 第 17、18 项旧包失败，签名候选 33/33 通过。原始记录在 air 的 `/tmp/lampyris-340.mpzKBs/{live7,candidate1}`，临时文件可能被系统回收 |

## 3. 未决

- [ ] Q1 诊断和 D1 菜单提示仍需专项验证。久用采样范围见报告 342。
- [ ] ADR-410 的签名候选仍需实机复验，尤其扩展表单键、通配、分段 p95 和私有堆。1.6.5 普通账户真实下载尚未回填。
- [ ] 一级外 27 字、GB2312 二级按 [T-ROOT86](docs/tasks/T-ROOT86.md) 的证据条件阻塞。MAS 仍封档，已撤销镜像，域名按 1.6.4 记录已恢复。

## 4. 下一步

1. `git fetch origin && git status -sb && git log -1`，核对固定 dev。按 [交接提示词模板](docs/交接提示词模板.md) 核对包身份。
2. 快跑 `cargo test -p ime-cli --test mixed_input` 与 `python3 platforms/macos/tests/test-quality-samples.py`。已装候选 33 项和 30 分钟久用完成。工具回归再跑 `python3 platforms/macos/tests/test-soak-harness.py`。无需为交接换包。
3. `make verify`、`make macos-offline-tests` 通过后再按影响面复验。最终包只从已合入 main 的明确提交构建，同批只推进一个 PR。

## 4.1 换设备

先运行 `./scripts/handoff-status.sh --for=device`，按实机核对 ZIP、执行 SHA、输入源与显式配置。当前候选的完整 ZIP 和执行 SHA 见报告 341 §5。旧机结果不跨包复用。

## 5. 边界

- 核心零网络/零遥测；配置只经 `ime-config`；不手改 `config.toml`、不写 UserDefaults、不动 HIToolbox，不清用户数据。
- **未经授权不换包、不切输入源、不重启宿主、不创建 tag/Release**。装包/卸载/重启都要单独授权，且先读 `.agents/skills/iterate-macos-ime/SKILL.md` 记录 ZIP SHA + 执行 SHA。
- **卸载只允许**：隔离 drill 构建（私有根）、或用户明确授权后对生产位执行；删真实安装前先确认回滚备份存在。
- 改系统工具链（重装 CLT）需用户授权。
- 发键前必须 `guard-focus`（报告189 事故）；`--hid` 面向当前前台应用。
- `show_wubi_learning=true` 在 pro 上是用户有意设置，不要「还原」。
- 只用自建文档与自有会话；失败即停并保留证据。

## 9. 会话日志（最近）

- 2026-12-27 / Codex：报告 342 完整久用通过，重启后词库相同。久用采样、隔离和 CLI EOF 修复已合入 #401，`1dc9ec5` 的包未安装。先前中断轮次未拼入，未换包。

- 2026-12-27 / Codex：#400 已合入，air 已装 `6e21643` 签名公证候选并保留备份。完整复验 33/33，报告 341 §5。

- 2026-12-27 / Codex：报告 341 §4 已装包 33 项跑完，方括号两项复现 #397 修复前问题。已恢复现场，未换包。

- 2026-12-26 / Codex：报告 341 P1 / P2 代码与回归完成。质量 33 项已授权，锁屏 BLOCKED，未触及用户数据。

- 2026-12-26 / Codex：报告 340 §1 已合入 #399（`e64dab6`），脚本反例与真实词表回放通过。33 项为模拟结果，真实签名包复验仍见 §3。

- 2026-12-26 / Codex：报告 340 §2 评测准确性修复已合入 #398（`15c760a`），五条分段漏报已纠正。核心与扩展表回放通过，无需为工具变更换包。
- 2026-12-26 / Codex：报告 340 Q1、D1、N2 三项 P0 已合入 #397（`1b38f23`）。离线 390 例通过。未发版，签名包核验见 §3。
- 2026-12-26 / Codex：报告 340 与 23 组核心用例。两档混输新增 3 项通过，离线 388 例通过。未换包，遗留见 §3。
