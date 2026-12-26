## 0. 元信息

- 2026-12-26 / Codex（GPT-6）。[PR #397](https://github.com/EasyIndie/EasyInputMethod/pull/397) 四项检查全绿，已合入 `main@1b38f23`，固定 `dev` 已快进。18:19 无开放 PR，main 推送 CI 排队中。本条交接仅在 dev，随下一批承接。
- **1.6.5 / build 62 已发布**，tag `v1.6.5` → `77b0b46`。身份见 [发布记录](docs/releases/1.6.5.md)。真实下载安装待用户，历史 PASS 仅绑定原执行 SHA。
- 本轮 verify 通过、离线 76 文件 / 390 例通过，PR head `0b7e0d4` 通用严格构建、预览冒烟、静态扫描 18 个产物通过。未换包、未切源、未做装机复验。

## 1. 设备与数据

| 设备 | 已装包与执行 SHA | 数据 / 输入源 | 恢复点 |
|---|---|---|---|
| **air**（arm64 / macOS 27.2.1，2026-12-26） | 1.6.5 / 62，ZIP `39818ace…f183e541`，执行 `0d74786b00a3…30c884`，PID 28303，23 个探针 | config `dab07be61aaa`，mixed / chinese / half / simplified，显式 hotkey 8；词库 18:19 词库 4,074 行 `a6f9a3214ddc`，ABC。17:48 为 4,073 行 `503c883df8ab`，Lampyris.default。未操作真实词库或输入源 | `uninstalled/bundle.OaQfhT`（1.6.4 / 61，沿用上次记录） |
| **pro**（Intel / macOS 13.7.8，用户 `bot`，SSH 别名 `pro`） | **1.3.4 / build 47**，宿主执行 **`70ab3d673c1beda1983d5138823ce10f12efdd7fa2e33b8ebe6f062f505519da`**（2026-11-20 20:53 经更新程序升级，回执 `2026-11-20T12-53-18Z.json`：payload `3acfcc43…5807e4` = 1.3.4 发布 ZIP、执行 `70ab3d67…` = 发布包内执行）；上两版 1.3.2/45 执行 `46cc4d7b…01dd5`（回执 `2026-11-20T02-41-30Z.json`，此处把一直悬着的执行 SHA 补上）、1.3.1/44 执行 `68f892c5…` | config `b8c7a351…` 未变、词库 963 行未变（`show_wubi_learning=true` 是用户有意设置）；更新程序 `~/Applications/LampyrisUpdateCheck.app` = 1.3.4 | `updates/upgrade-2026-11-20T12-53-09Z-3EB514AA/backup/`（上一版 1.3.2）、更早见 `updates/` |

pro 仅保留上次记录，未连接复核。air 的本轮 ad-hoc 构建只供隔离验证，未交付安装。

## 2. 本轮完成

| 项目 | 结果 |
|---|---|
| [报告 340](docs/reviews/340-product-audit.md) / [回归用例](docs/tasks/T-ITER-22-coverage.md#11-按功能选择回归用例报告-340) | `5a34b14` 基线，以下为开发版结果 |
| Q1 布局诊断 | `3afbdeb`，ADR-411。普通版与专用版输出断言、完整控制器产物检查通过 |
| D1 词库状态 | `518bc19`，ADR-412。锁与满库反例修复前失败，修复后通过。含导出、失焦与读写恢复 |
| N2 高亮选词 | `89ff6a9`，混输核心表经 Swift / FFI 取字与空格通过。实机质量脚本增加 3 条精确断言 |

## 3. 未决

- [ ] 签名包同 SHA 单独核验 Q1 动态外联与诊断、N2 真实 IMK 键入和 D1 菜单提示。实机质量 33 项尚未执行，不沿用 1.6.5 的 30 项结果。
- [ ] 报告 340 §2 的候选评测偏差另批修复，保留现有 JSON 作对照。
- [ ] ADR-410 的签名候选仍需实机复验，尤其扩展表单键、通配、稳态 p95 和内存。1.6.5 普通账户真实下载尚未回填。
- [ ] 一级外 27 字、GB2312 二级按 [T-ROOT86](docs/tasks/T-ROOT86.md) 的证据条件阻塞。MAS 仍封档，已撤销镜像，域名按 1.6.4 记录已恢复。

## 4. 下一步

1. `git fetch origin && git status -sb && git log -1`，核对固定 dev。脚本 `--prompt` 内写死 main 的过时部分不要照抄，以 [交接提示词模板](docs/交接提示词模板.md) 为准。
2. 先按报告 340 §2 固定分段、跨页、提前上屏的失败用例，修正评测前写 ADR。回归快跑 `cargo test -p ime-ffi --lib` 和 `python3.13 platforms/macos/tests/test-candidate-presentation.py`。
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

- 2026-12-26 / Codex：报告 340 Q1、D1、N2 三项 P0 已合入 #397（`1b38f23`）。离线 390 例通过。未发版，签名包核验见 §3。
- 2026-12-26 / Codex：报告 340 与 23 组核心用例。两档混输新增 3 项通过，离线 388 例通过。未换包，遗留见 §3。
- 2026-12-26 / Codex：修复 `aej` / `alq` 同分次序和 `a` 候选不足（ADR-410，`592c7ac`），两表前缀对照通过。
- 2026-12-15 / pi：1.6.5 / 62 发布，排序 14/14、quality 30/30；[发布记录](docs/releases/1.6.5.md)。
- 2026-12-13 / pi：PUA 实验未达到转正条件，见 [T-ROOT86](docs/tasks/T-ROOT86.md)。
- 2026-12-13 / pi：1.6.4 / 61 发布，分发仅 GitHub，站点恢复；[发布记录](docs/releases/1.6.4.md)。
- 2026-12-12 / pi：1.6.3 真实下载安装通过；[发布记录](docs/releases/1.6.3.md)。
