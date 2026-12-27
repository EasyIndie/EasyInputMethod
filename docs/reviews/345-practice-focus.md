# 345 练习窗口焦点修复与真机复验（2026-12-27）

**PASS**（练习焦点）。air / macOS 27.2.1，`main@9c03ba3`（PR #403），签名验收包 run 52103874641。ZIP `c40df573f43d87ee1f63fbe30d2d29da8d897a8957ff4cd8850a07887a45d38a`，运行文件 `e30575bbf9081ae259ee32d4cdc74b743aa168bcf8adcfa2dda8e4d2d1e6c501`。

- **根因一（验收假阴性）**：报告 344 的三轮 `⌥K` 阻断不是练习没拿到焦点。复核实测：窗口已 active/key，`NSWorkspace.frontmostApplication` 为萤火虫，AX `AXFocusedWindow` 为「萤火虫 · 练习」、`AXFocusedUIElement` 为「编码输入 / 空（1 位）」；HID 字母能进入作答框，错答、重答、空格进位均正常且不泄漏到 TextEdit。真正出错的是 `guard-focus.sh` 依赖的 System Events：它对 `LSBackgroundOnly` 输入法宿主仍把前台报成 TextEdit。现改为优先调用新增 `frontcheck`（直接读 `NSWorkspace.frontmostApplication`，匹配本地化名/进程名/bundle id/pid），探针未构建时退回旧检查。
- **根因二（真实焦点缺陷）**：关闭练习窗口后宿主仍停留 active 且没有 key window，用户回到 TextEdit 立即打字没有反应。新增 `HostFocus` 记录打开前的非宿主前台应用并监听后续激活；关窗时仅在宿主仍前台、没有其它可见可宿主窗口、且前一应用仍存活时归还焦点（macOS 14+ `yieldActivation` + `activate`，13 用兼容分支）。宿主自身激活仍沿用既有的 accessory + `orderFrontRegardless` 路径。
- **真机验收**（隔离私有根、自有 TextEdit 文档、证据 `platforms/macos/build/accept403-practice`）：
  - `installed` PASS，执行 SHA = `e30575bb…`；
  - `practice_open` PASS：前台=萤火虫，AX 焦点=练习/编码输入，初值「空（1 位）」；
  - `current_glyph` PASS：抽到「一」→ `g`；
  - `wrong_answer` PASS：输入 `a` 后反馈「✗ 再试一次 · 你答 A」，TextEdit 正文保持为空（无按键泄漏）；
  - `correct_answer` PASS：重答 `g` 后反馈「✓ 正确」，TextEdit 仍为空；
  - `space_advance` PASS：空格后进度「已练 1 / 147 · 正确率 50%」，下一题作答框清空；
  - `close_focus` PASS：关闭练习窗口后前台回到 TextEdit，立刻键入 `wq ` 得「你」；
  - `reopen` PASS：再次 `⌥K` 自动聚焦编码输入，进度保留；
  - `close_second` PASS：第二次关闭后焦点仍回到 TextEdit，`wq ` 得「你」。
- **回归**：隔离 TextEdit 输入质量 33/33 PASS（`platforms/macos/build/accept403-quality`）。`make verify`、`make macos-offline-tests`（78 文件 / 413 例）通过；PR #403 的 check / dco / fuzz / macos 四项 CI 全绿。
- **未覆盖/观察**：练习作答框当前把 `⌘W` 当字母 `W`（不会关闭窗口），不在本次焦点修复范围，留待后续单独处理。全量 performance 门禁未作为本报告判定重跑；上一版 4354b2f 的性能数据见报告 344。
- **安装与恢复**：由 4354b2f 经 InstallCore 升级（`swap verify` / `swap apply`），备份 `acceptance-B93B827B-BAB8-4F0A-8B76-BD1842A1D09A/backup/Lampyris.app`。验后私有根已撤销，输入源恢复 `cn.jokerhub.inputmethod.Lampyris.default`；真实 `config.toml`（`3057500a528b`，37 行）、`user-dictionary.tsv`（4,095 行，`f4140f772f12`）、`practice.tsv`（10 行，`c0a6c22e9d73`）SHA-256 与本轮开始一致。
- **原始证据**（air，不入库）：`platforms/macos/build/accept403`（预检、swap 日志）、`accept403-practice`（焦点验收 steps/result/AX/窗口）、`accept403-quality`（33 项）。
