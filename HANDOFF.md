## 0. 元信息

- 2026-12-26 / Codex（GPT-6）。固定 `dev` 已快进到 `main@41e21c7`（#396）。ADR-410 已合入，未发版。审查与回归用例随下批 dev → main 承接，采集时无开放 PR。
- **1.6.5 / build 62 已发布**，tag `v1.6.5` → `77b0b46`。身份见 [发布记录](docs/releases/1.6.5.md)。真实下载安装待用户，历史 PASS 仅绑定原执行 SHA。
- 本轮 [报告 340](docs/reviews/340-product-audit.md)。verify、离线 76/388、更新与安装测试、离屏对比度、独立 arm64 严格构建通过。未做装机验证。

## 1. 设备与数据

| 设备 | 已装包与执行 SHA | 数据 / 输入源 | 恢复点 |
|---|---|---|---|
| **air**（arm64 / macOS 27.2.1，2026-12-26） | 1.6.5 / 62，ZIP `39818ace…f183e541`，执行 `0d74786b00a3…30c884`，PID 28303，23 个探针 | config `dab07be61aaa`，mixed / chinese / half / simplified，显式 hotkey 8；词库 4,073 行 `99ff854e7f51`。开始选中 Lampyris.default，15:05 采集为 ABC，未执行切源 | `uninstalled/bundle.OaQfhT`（1.6.4 / 61，沿用上次记录） |
| **pro**（Intel / macOS 13.7.8，用户 `bot`，SSH 别名 `pro`） | **1.3.4 / build 47**，宿主执行 **`70ab3d673c1beda1983d5138823ce10f12efdd7fa2e33b8ebe6f062f505519da`**（2026-11-20 20:53 经更新程序升级，回执 `2026-11-20T12-53-18Z.json`：payload `3acfcc43…5807e4` = 1.3.4 发布 ZIP、执行 `70ab3d67…` = 发布包内执行）；上两版 1.3.2/45 执行 `46cc4d7b…01dd5`（回执 `2026-11-20T02-41-30Z.json`，此处把一直悬着的执行 SHA 补上）、1.3.1/44 执行 `68f892c5…` | config `b8c7a351…` 未变、词库 963 行未变（`show_wubi_learning=true` 是用户有意设置）；更新程序 `~/Applications/LampyrisUpdateCheck.app` = 1.3.4 | `updates/upgrade-2026-11-20T12-53-09Z-3EB514AA/backup/`（上一版 1.3.2）、更早见 `updates/` |

pro 仅保留上次记录，未连接复核。air 的本轮严格构建仅供静态验证，不是待装包。

## 2. 本轮完成

| 项目 | 结果 |
|---|---|
| [报告 340](docs/reviews/340-product-audit.md) | 审查基线 `41e21c7`，CI 成功。两档词库回放、评测对照、写锁反例、性能与资产盘点。没有修改产品行为或清理用户数据 |
| [核心回归用例](docs/tasks/T-ITER-22-coverage.md#11-按功能选择回归用例报告-340) | 23 组，新增 `mixed_input` 三项自动化。更正 FAQ 与故障恢复中的锁名。旧交接可用 `git show 41e21c7:HANDOFF.md` 查阅 |

## 3. 未决

- [ ] 发布前优先完成 Q1 隐私复核（按 SECURITY.md 私下处理）；静态检查不替代动态外联和内容验证。
- [ ] 报告 340 的 N2 高亮取字、D1 学习写入失败与评测偏差待分别修复，不能用本轮绿灯结案。
- [ ] ADR-410 的签名候选仍需实机复验，尤其扩展表单键、通配、稳态 p95 和内存。1.6.5 普通账户真实下载尚未回填。
- [ ] 一级外 27 字、GB2312 二级按 [T-ROOT86](docs/tasks/T-ROOT86.md) 的证据条件阻塞。MAS 仍封档，已撤销镜像，域名按 1.6.4 记录已恢复。

## 4. 下一步

1. `git fetch origin && git status -sb && git log -1`，核对固定 dev。脚本 `--prompt` 内写死 main 的过时部分不要照抄，以 [交接提示词模板](docs/交接提示词模板.md) 为准。
2. 在隔离环境先复现选定问题，固定失败断言。行为或约定变更先写 ADR。会话快跑 `cargo test -p ime-cli --test mixed_input`，宿主分发另验。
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

- 2026-12-26 / Codex：报告 340 与 23 组核心用例。两档混输新增 3 项通过，离线 388 例通过。未换包，遗留见 §3。
- 2026-12-26 / Codex：修复 `aej` / `alq` 同分次序和 `a` 候选不足（ADR-410，`592c7ac`），两表前缀对照通过。
- 2026-12-15 / pi：1.6.5 / 62 发布，排序 14/14、quality 30/30；[发布记录](docs/releases/1.6.5.md)。
- 2026-12-13 / pi：PUA 实验未达到转正条件，见 [T-ROOT86](docs/tasks/T-ROOT86.md)。
- 2026-12-13 / pi：1.6.4 / 61 发布，分发仅 GitHub，站点恢复；[发布记录](docs/releases/1.6.4.md)。
- 2026-12-12 / pi：1.6.3 真实下载安装通过；[发布记录](docs/releases/1.6.3.md)。
