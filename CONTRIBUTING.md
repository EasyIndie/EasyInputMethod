# 贡献指南（CONTRIBUTING）

> 本项目欢迎人类与 AI 代理共同贡献。**AI 代理请先读根目录 [`AGENTS.md`](./AGENTS.md)。**

## 1. 前置

- 工具链：见 `rust-toolchain.toml`（`rustup` 会自动切换）。
- 命令：`make help` 查看全部；提交前必须 `make verify` 全绿。
- 开发依赖：`make bootstrap` 安装 `cargo-deny` 等。
- 内环快检：`make fast`（fmt-check + clippy + test）；一次性 `make hooks` 安装 `pre-push` 自动跑 `make verify`（临时跳过：`git push --no-verify`）。
- 工作流与 CI 分层（单人/团队）详见 [`docs/开发工作流.md`](./docs/开发工作流.md)。
- 注意：`.claude/skills` 是指向 `.agents/skills` 的软链，**在 Windows 检出会失效**（当前 macOS 开发不受影响）。

## 2. 许可与署名

- 项目许可：**GPL-3.0-or-later**（见 `LICENSE`）。
- 提交即表示同意以该许可发布你的贡献。
- 使用 **DCO**（Developer Certificate of Origin）：每个提交加 `Signed-off-by`：

  ```sh
  git commit -s -m "feat(table): add wubi short-code support"
  ```

  即表示你确认有权提交该代码且同意其许可。**CI 会用 `.github/workflows/dco.yml` 校验每个普通提交的 `Signed-off-by`**（合并提交豁免）；未签名会显示红叉（当前不阻断，团队化后设为必需）。

- **名称与 Logo 保留权利**：fork 版本请改名，不要使用"萤火虫"名称与 Logo。

## 3. 提交规范

采用 [Conventional Commits](https://www.conventionalcommits.org/)：

```
<type>(<scope>): <subject>

<body>

Signed-off-by: Your Name <you@example.com>
```

- `type`：`feat` / `fix` / `docs` / `refactor` / `test` / `chore` / `perf` / `build` / `ci`
- `scope`：crate 名或模块（如 `table`、`config`、`ffi`、`docs`）
- 主题用**英文**，祈使句、小写、无句号。
- **一次提交只做一件事**。

## 4. 分支与 PR

- 固定`dev`为唯一活动迭代分支，不按任务创建feature/fix/docs分支；`main`受保护，必要合入统一走`dev → main`，合并后同步并继续复用dev（ADR-248）。
- 长期复用dev使用**merge commit**，不用squash/rebase合并；合并后dev快进origin/main并普通推送，不删除dev或强推同步（ADR-250）。任务与反馈闭环见[开发工作流§1.2](docs/开发工作流.md#12-当前选择固定dev的小批次集成adr-250)。
- PR 必须填写 `.github/PULL_REQUEST_TEMPLATE.md`，包含：改了什么、为什么、如何验证、是否触及铁律。
- CI 必须全绿才能合并；检查必须对应当前head，创建者负责跟进到合并或明确关闭。
- 一项完整改动的实现、测试、文档与证据在同一PR收拢，不为每次试验/交接另开PR；默认一次推进一个待合并PR，暂缓项记录恢复点后关闭。具体执行以[开发工作流§1.1](docs/开发工作流.md#11-迭代与pr收尾adr-246)为准。
- 涉及架构/协议/许可 → 先提交 ADR（`docs/决策记录.md`）。

## 5. 代码规范

| 项 | 要求 |
|---|---|
| 格式 | `cargo fmt`（默认配置） |
| Lint | `cargo clippy --all-targets -- -D warnings` |
| 内存安全 | 核心 crate `#![forbid(unsafe_code)]`；`unsafe` 仅限 `ime-ffi` |
| 错误处理 | 库代码禁止 `unwrap()`/`expect()`（测试与 `ime-cli` 除外） |
| 测试 | 新逻辑需有单测；解析器改动需补 fuzz 目标 |
| 依赖 | 新增依赖须过 `cargo deny check` 并说明理由 |
| 注释 | 代码注释用英文；面向用户的文案用中文 |
| 验收脚本 | 会开窗口/拉起应用的探针必须 `trap` 清理并调用 `cleanup-windows.sh`（只回收自己的窗口）；
  `test-probe-cleanup.py` 强制检查（报告231）。**验收只依赖系统自带应用**（TextEdit/Safari/Terminal），
  Chrome/Xcode/VS Code/微信等一律 optional（装了才测、没装 SKIP），禁止写死版本化 `.app` 路径；
  `test-acceptance-portability.py` 强制检查（报告234） |

## 6. 文档规范

- 设计/决策文档在 `docs/`，用**中文**。
- 行为变更必须同步更新文档；**文档与代码不一致视为 bug**。
- 新增数据必须先登记 `docs/数据来源与许可.md` 和 `data/sources.toml`。

## 7. 安全与隐私

- 提交前确认未引入网络/遥测代码（`make verify-no-network`）。
- 安全问题请走 `SECURITY.md`（后续补充），不要公开 issue 披露细节。

## 8. 审核偏好

- **范围明确、可独立验证**；提交保持单一目的，同一改动的代码/测试/文档一起收尾，不为追求“小”把PR拆碎或堆积。
- **删代码优于加代码**（见 `AGENTS.md` §11）。
- 拒绝“顺手重构”与范围外改动。

## 9. CI Actions 与依赖升级

**第三方 Actions 必须固定到审定过的 commit SHA**（附可读版本注释），禁止 `@vN` / `@master` 等浮动引用——否则上游被篡改会影响我们的构建链：

```yaml
- uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
```

**工具安装**（`cargo-deny` 等）统一走仓库脚本，不直接用 `install-action`：该 action 从 GitHub Release
资产下载，2026-11-09 连续两次 504 让 `main` 的 macOS 任务假红。`scripts/install-cargo-deny.sh`
自己下载并重试，失败退回 crates.io 源码编译，两条路都固定同一版本（`CARGO_DENY_VERSION`）：

```yaml
- name: Install cargo-deny (retry + crates.io 回退)
  run: ./scripts/install-cargo-deny.sh
```

**升级步骤**（单独一个 `ci: bump ...` 提交，说明里附来源）：

1. 在**官方仓库**查该 tag/branch 当前指向的 commit：
   ```sh
   gh api repos/<owner>/<repo>/commits/<tag-or-branch> --jq .sha
   ```
2. 核验来源（官方 org / release notes），替换 SHA，更新 `# 版本注释`；
3. 每个 workflow 顶层声明**最小权限**（默认 `contents: read`）；
4. 确认 action 使用 Node.js 24 runtime（`action.yml` 的 `runs.using`），`platforms/macos/tests/test-ci-runner-policy.py` 会拒绝浮动引用与旧 Node.js 20 pin；
5. 升级后至少等一次 CI 全绿再合并。

**依赖审计是提交门槛**：`make verify` 在缺少 `cargo-deny` 时会**直接失败**（用 `make bootstrap` 安装）；仅 `ALLOW_MISSING_DENY=1 make verify` 可作本地探查，且该结果**不可提交**。新增依赖须过 `cargo deny check` 并在 PR 说明理由（见 §5）。
