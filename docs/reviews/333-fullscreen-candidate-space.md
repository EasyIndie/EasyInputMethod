# 333 全屏 App 里候选窗不显示（Space 归属）根因与修复（代码提交 `70d425e`，执行 `84ef9986…`）

- 日期：2026-12-02 ｜ 来源：用户真机反馈（飞书 / Herdr 全屏 + 底部输入框，候选框不出现，字能打进去）
- 结论：**产品缺陷**（不是探针、不是输入引擎）。候选窗面板被 `.stationary` 钉在原来的桌面 Space，
  进不了前台应用的原生全屏 Space；`.fullScreenAuxiliary` + `.moveToActiveSpace` 修复，用户真机 PASS。

## 1. 结论

| 项 | 结果 | 证据 |
|---|---|---|
| 飞书全屏 + 底部输入框 | **PASS**（修复后） | 用户 2026-12-02 口述复验；`dev-backup` 前的 1.4.2/50 上 FAIL |
| Herdr 全屏 | **PASS**（修复后，此前偶发 FAIL） | 同上 |
| 全屏 ↔ 非全屏来回切换 | **PASS** | 同上（此前需“退出再进全屏”才恢复） |
| 窗口态回归（TextEdit / Chrome） | **PASS** | 探针实测候选窗贴光标，`q` 见 §3 |
| 根因证据 | `isVisible=true onActiveSpace=false` | `$TMPDIR/lampyris-hud-diag.log`（新增 `candidate show` 行，见 §5） |

**一句话**：候选窗“不显示”有两种完全不同的形态——**没 orderFront** 与 **orderFront 了但不在当前 Space**。
本轮把后者变成可观测（一行日志），并证明它是 `.stationary` 造成的；修复是把面板改成“每次显示都跟到当前 Space”。

## 2. 与上一份报告的差异

- 新增：报告 327 的“可见性不变量”只覆盖“面板该不该在”；本轮补上“面板在哪个 Space”。
  `isVisible=true` 不等于用户能看见——`NSWindow.isOnActiveSpace == false` 时截图上什么都没有。
- 修正：此前把全屏问题归为“光标锚点算错”（报告 219/216 的口径）。本轮证明锚点是好的
  （`caret={{896,134},{1,22}}` 与光标一致），错的是面板落到了别的 Space。
- 不变：`StateHUDCaretResolver` 的两趟解析、光标回退顺序、报告 327 的收窗不变量都不动。

## 3. 过程（可复现）

| 步骤 | 结果 | 备注 |
|---|---|---|
| 探针在全屏 Space 里读候选窗 | TextEdit 原生全屏可读到 `AXSystemDialog@…` | 先排除“AX 探针在全屏下失灵” |
| 同机对照：Herdr 全屏 | 候选窗 ❌、状态 HUD ✅ | 两者配置当时**只差** `.fullScreenAuxiliary` |
| 飞书全屏 | 候选窗 ❌；退出全屏 → 再进全屏后 ✅ | 典型“面板被留在旧 Space、重建 Space 后被重新归属” |
| 加 `.fullScreenAuxiliary` | Herdr 恢复正常，**飞书仍 FAIL** | 日志：飞书 `onActiveSpace=false`，Herdr `true` |
| 改 `.moveToActiveSpace`（去 `.stationary`） | 飞书 / Herdr 全屏均 PASS | 用户真机验收 |

关键日志（修复前的第二版构建，飞书全屏）：

```
[hud] candidate show screen=0 caret={{423, 44}, {1, 16}} area={{0, 0}, {1440, 870}} frame={{423, 68}, {504, 182}} isVisible=true onActiveSpace=false level=101 front=com.electron.lark
[hud] candidate show screen=0 caret={{896, 134}, {1, 22}} area={{0, 0}, {1440, 870}} frame={{896, 164}, {487, 182}} isVisible=true onActiveSpace=true level=101 front=dev.herdr.app
```

## 4. 环境与身份

| 项 | 值 |
|---|---|
| 设备 / 系统 / SDK | air：Apple M1 / macOS 26.2（27.2.1，build 26B131）/ Xcode 27 |
| 显示器 | 内建 1440×900@2x（主屏）+ LG HDR 4K 1920×1080（外接，位于上方，AppKit `(-259,900)`) |
| 验收包 | **dev 包**（ad-hoc 签名，`platforms/macos/build/Lampyris.app`），执行 `0e54bc5ed2995d71…`（源码 `0aaafe3` + 本轮改动）——用户真机 PASS 跑在这个包上 |
| 提交构建（dev 包） | 提交 `8381523` 构建 → 执行 `c31d98a248d1be3c…`；用户真机 **PASS** |
| 签名候选包（最终验收） | `main` = `6a29b0a`（PR #366）→ Acceptance run `46897986360`（`runner=macos-15`）→ ZIP `a248fe11…`、执行 `e83b1d3b…`；公证 + 装订 + `spctl` = `Notarized Developer ID`。用户 2026-12-03 在其上复验 **PASS** |
| 回滚点 | `~/Library/Application Support/Lampyris/dev-backup/Lampyris-1.4.2-release.app`（执行 `fba74cb6…` = 1.4.2/50 发布包） |
| 配置 / 词库 | 未改动（`config.toml` 52af2b90…、词库行数不变）；诊断文件开关 `~/Library/Application Support/Lampyris/hud-diag` 本来就开着 |
| 输入源（验收后） | `cn.jokerhub.inputmethod.Lampyris.default` 已选中 |

## 5. 发现的问题与处置

| 现象 | 归因 | 处置 | 复验 |
|---|---|---|---|
| 全屏 App 里候选窗不出现，字能打进去 | 产品：面板 `.stationary`，留在桌面 Space | `CandidateWindow` collectionBehavior 改为 `[.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]` | 用户真机 PASS |
| 全屏里 HUD 有时也不出现 | 产品：同一份 collectionBehavior | `StateHUD` 同步改为同一组合 | 真机（Herdr 全屏 Shift 有胶囊）PASS |
| 「不显示」现场无法判断是没显示还是放错 Space | 探针：`AXWindows` 只看得到 `isVisible`，看不到 Space 归属 | `ImeDiag` 收口诊断开关（`Config.swift`），候选窗 `show/hide/不变量收窗` 都写 `onActiveSpace`/`frame`/`front` | 本轮靠它定位 |
| 真机崩溃/卡顿 | 无 | — | — |
| 验收期间状态栏图标点击全部无反应（含 WiFi/月亮） | **环境**：菜单栏点击判定在 WindowServer；`ControlCenter`/`Dock`/`TextInputMenuAgent` 全部重启、菜单栏偏好重建均无效，三点都 idle、无 error 日志。诱因很可能是取证时用 `axmenu open` 打开输入法菜单后没正常关闭，菜单栏进入跟踪态 | 重启设备后立即恢复；重启前已用 `killall ControlCenter/Dock/TextInputMenuAgent` + 菜单栏偏好重建穷尽非破坏手段 | 重启后点击正常；与 1.4.3 改动无关（本次只改两个面板的 Space 归属与诊断日志） |

## 6. 待做

1. **随下一版发布候选包复验**：本轮只验了 ad-hoc dev 包；正式候选（公证包）上按 §1 四项再跑一遍。
2. 发布后把 `~/Library/Input Methods` 从 dev 包换回正式包（HANDOFF §1 已记 dev 包身份）。
3. 若后续出现同类问题，先看 `candidate show … onActiveSpace=` 而不是截图猜位置。
