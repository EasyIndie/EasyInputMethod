# M2 学练用工程验收与限制（T-LOOP-18）

[任务卡](../docs/tasks/T-LOOP-18.md) · [设计](../docs/M2学练用.md) · [迁移协议](transfer.md) · [试点材料](../docs/experiments/m2-pilot/README.md)

**工程验收未通过（历史签名候选）**。首课与复习已在旧签名候选实测；课程可达性、拆根、示范与旁白失败保留为历史归属。按 ADR-489，真人试点独立推进。

**F/G 批后状态（2026-12-31，T-LOOP-21–31 离线）**：21–31 已完成并通过离屏窗口回归；真实工具栏菜单遍历 L1–L7 146/146 组可达、示范对应、实际控件作答并退出。旧 a53ece9 候选上的四项失败不因离线通过而改写，仍需从合入 main 的新签名候选实机复验，系统旁白实际音频与 T-LOOP-19 真人迁移独立待办。

## 当前执行身份

- 签名候选来自 main `a53ece9`，与 `5a55b91` 的 platforms、crates、data 相同。
- 设备为 arm64 Mac，日用版本为 1.6.6。
- 用户授权实机换包与键鼠操作。使用私有根，恢复后核对执行文件、日用数据与输入源。

## 逐项结果

| 项目 | 结果 | 证据 / 限制 |
|---|---|---|
| 四组隔离矩阵（不练/练习错答求助重试/试打指定字/正常选词） | PASS（离屏/隔离） | `crates/ime-ffi/tests/practice_session.rs`、`test-learning-consistency.py`、`test-practice-window-memory.py`、`test-wubi-learning.py`；覆盖词库存在性/字节/重启候选不变、练习会话禁用学习与导入导出、关闭清空与私有根 |
| 重启、开关、排序、清除 | PASS（离屏） | `test_learning.py` / `test_transfer_baseline.py` 固定键序与 0/1/2/4/8 轨迹；`test-wubi-learning.py` 复习存储/阶段/3 文件清理与失败重试；`make benchmark-test` 88 例 |
| 资源降级、焦点、窗口释放 | PASS（离屏） | `test-wubi-learning.py` 缺资源/partial/未知/关闭清空/⌘W 响应链/窗口关闭释放；`test-practice-window-memory.py` |
| 亮暗、高对比与键盘回归 | PASS（离屏快照/键盘事件） | `make macos-ui-snapshots` 完成（离屏渲染，未显示窗口）；`test-wubi-learning.py` 四态修饰键与键盘操作 |
| 首课/课程/复习/词组短句工程路径 | PASS（离屏） | `test-wubi-learning.py` 覆盖 L0–L7、D30 生成器覆盖/留出排除、复习摘要与指定字、同码/短句/重试/清除；`test-learning-consistency.py` |
| 签名候选从明确 main 构建与摘要核对 | PASS（授权后执行） | 候选来自 main `a53ece9`（与 `f31606d` 产品路径 diff 为空）签名/公证验收包 run `52812585284`：ZIP SHA `71ec8af963ef…`，应用执行 SHA `220f7bb6a450…e84d3f`，Developer ID + 公证票据 + Gatekeeper accepted；签名验证/包摘要核对通过 |
| 实机换包、占用键鼠、L0→兜底→复习→清除→重启 | PASS（授权后执行） | 隔离私有根 `platforms/macos/build/accept-m2-a53ece9`：开窗、专项错答 A→重试 P→空格进位、⌘W 关闭回 TextEdit 输入 `wq`→你、短课 JE/JF 重试/月/试打 `ming` 选明「文字一致 · 用了拼音兜底」、复习显示原因并 JE 独立答对、重置删除 practice.tsv/weak-chars.tsv/practice-review.tsv、重启后复习空态；证据 `steps.tsv`、各 `.ax`、`00-pre.txt`、`99-post.txt` |
| VoiceOver 自动反馈 | FAIL（实际系统音频） | 两次 JF 错答均未听到屏幕上的月部件提示，JE 重试与进位未听到结果和新题。主观听感另验 |
| 双速与持续输入 | 回放完成 | 两档各两轮正文正确，400 键持续输入完成。下列为本机测量，不推断跨版本性能变化 |
| M1 质量样本 33 项回归 | PASS | 新建独立空白窗口防止复用原窗口，保留路径、ID、前台检查。quality-samples.sh 实测 33/33，失败和阻塞均为 0 |
| 候选恢复与身份核对 | PASS | 验收后由签名备份恢复 1.6.6，执行 SHA 回到 `daa0e8fa792a…`，输入源 `cn.jokerhub.inputmethod.Lampyris.default`；真实 config `58083b86…`、user-dictionary `40f18a09…`（1111 行）、practice `620d25a0…` 与开始一致，weak/review 仍不存在；`make verify-no-network` 通过 |

## 授权实机复测（2026-12-30，T-LOOP-18）

用户批准本轮换包与占用键鼠授权后执行；候选只来自明确 main 的签名/公证验收包，未复用 M1 实机结论。

- 候选：main `a53ece9` 的 `macOS Acceptance Package` run 52812585284，`Lampyris-1.6.6-universal-update-payload.zip` SHA-256 `71ec8af963ef4a93f7bebda1f3bae326c8d7b6076c3d8f78bc3e3f2013e96beb`；解包后 `Lampyris.app/Contents/MacOS/Lampyris` SHA-256 `220f7bb6a450dcd465210592828fa8a6bcc8763b21b99b28d9b56c2a34e84d3f`；`codesign --verify --strict --deep` 通过，`codesign -dv` 为 Developer ID Application: Zhizhou Wang (2N62934Y28) + hardened runtime，`spctl --assess --type execute` 为 accepted。main `a53ece9..f31606d` 在 crates/platforms/data/packaging/Cargo*/rust-toolchain/tools/release_version 路径 diff 为空。
- 私有根：`LAMPYRIS_SUPPORT_DIR=platforms/macos/build/accept-m2-a53ece9/support`（单一试验目录，不作为日用数据）；真实用户数据未动。
- 实机步骤（证据 `platforms/macos/build/accept-m2-a53ece9/` 不入库）：
  1. preflight：会话解锁，辅助功能/事件投递可用，无多实例 TextEdit；旧包执行 SHA `daa0e8fa792ac465bfd0831e6edb7e8c207d9d2647aca5b21582ed24a40c1a3f`。
  2. 换包：InstallCore `replaceBundle` verify/apply 成功，新宿主执行 SHA `220f7bb6…`，`lsof` 无 deleted 旧二进制；备份 `updates/acceptance-0AF87452-…/backup/Lampyris.app`。
  3. 专项：⌥K 打开练习，冖题错答 `A` → 反馈「✗ 再试一次 · 你答 A」且清空输入；重答 `P` → 「✓ 正确 · 你答 P」；空格进下一题；TextEdit 正文不变。
  4. 关闭与回文稿：⌘W 关闭练习窗口，前台回 TextEdit，立刻输入 `wq ` → 「你」；再次打开短课可继续。
  5. 短课与兜底：短课示范明（日 J、月 E、二级 JE、完整 JEG）→ JE 独立答对 → JF 错答提示「第一位对了。右边是月，找月所在的键。」→ JE 重试完成 → 月 E → 试打「明」用 `ming` 候选第二项「明」提交，界面显示「文字一致：明… · 用了拼音兜底」，摘要记录 `明 code2 help`。
  6. 复习：工具栏复习显示待复习「明」，原因「上次需要提示或已到复习时间」；输入 JE → 「独立答对」，摘要推进 `code2 stage1 solo`。
  7. 清除与重启：重置确认框列出三文件，确认后私有根 `practice.tsv`、`weak-chars.tsv`、`practice-review.tsv` 全部删除（config/user-dictionary 保留）；重启宿主后复习显示「暂时没有待复习的字」并露出「指定一个字」空态。
  8. 恢复：关闭测试文档、撤销私有根环境，使用签名备份换回 1.6.6 执行 SHA `daa0e8fa…`；输入源仍 `cn.jokerhub.inputmethod.Lampyris.default`；真实 config/user-dictionary/practice SHA 与 pre 完全一致，weak/review 仍不存在；`lsof -nP -a -p <host> -i` 无外联；`make verify-no-network` 通过。
- 12 月 30 日当轮限制（复测见下节）：**人工 VoiceOver 听测**需人耳执行（AX 标签/焦点已自动核对，不冒充听测）；`quality-samples.sh` 因 TextEdit 创建窗口 ID 重复（-2700）在 harness 阶段 BLOCKED，未把它算作候选 PASS；T-LOOP-19 真人 T0–T3 仍无参与者数据。

## AI 工程验收（2026-12-31，ADR-489）

### 实机复测

- 使用同一签名候选，私有根和测试文稿分离。本机证据在忽略目录 `benchmark/out/`。质量回归 `m1.lohNuk/quality` 的 preflight 绑定执行 SHA，包含双拼、弱字、切源和失焦恢复。
- `m1.PBLn2t/speed.json` 按慢、快两档，各 100 次。空格中位 2.205 / 2.395 ms，P95 3.02 / 3.20 ms。字母中位 2.45 / 2.56 ms，P95 3.51 / 4.12 ms。首键最大 26.67 ms。本轮没有同期旧包配对。
- 同目录 `soak.json` 记录 400 键、64.59 秒、123 次采样，CPU 1.954 秒，能量 0.232 J，写入 114688 字节，内存峰值 32.02 MiB。
- 旁白实测从「明」示范进入首题，JF 错答、JE 重试、继续到独立题、再次 JF。焦点在编码输入框，系统音频能听到「空，两位」「编码输入」和操作帮助，重复提示输入方法。未听到「第一位对了。右边是月，找月所在的键」、重试成功或独立题题干。独立题作答前的可访问文本和所采音频未发现 JE 泄漏。只评自动播报，不据此判定手动遍历不可读。复验时应能仅凭朗读知道当前题、错因和进位结果。未收录个人音频到仓库。

### 课程逻辑通过，窗口验收失败

运行 `python3 platforms/macos/tests/test-wubi-learning.py`。按提示解答、先错后对、直接答对三条路径分别走 L0 和 L1–L7 的 146 个教学组，共 441 次会话。每步核对题序、错误留题、结算数量和首答标记。模型直接接收标准答案，不能证明用户能通过键盘输入这些答案。五个定位组单独检查推荐规则。既有调度夹具覆盖遗忘后答错、提前复习、时间回拨、阶段上限及重启。

另查离屏窗口产物 `platforms/macos/build/mvp-full-ui-review/course-audit.tsv`。逐个单元进入、核对示范、继续、向实际作答控件发送换例答案，记录字段和反馈。脚本通过只说明取证成功，以下三项须单独验收。

| 检查 | 实测 | 修复后复验标准 |
|---|---|---|
| 菜单与连续学习 | FAIL。PracticeWindow 只列 L1–L5，按 firstGroup 进入，146 组中只能直接进入 5 组。定位、L6/L7 训练会话没有窗口入口 | 从窗口进入各组，完成后能继续，验证五题定位、同码选词、短句改错与返回 |
| 拆根 | FAIL。L3「休」要求「亻木」，PracticeAnswerView 只收英文字母，发送根序后字段仍空。其余首组戋 G、地 F、好 G、土 FFFF 均反馈独立答对 | 用实际可选字根完成「休」和重复根「林」，验证错序、撤销、重试、跳过及无障碍标签 |
| 示范 | FAIL。五组 demoMatches 均为 false。示范从首课脚本按 ID 查找，找不到课程组时回退到同一段通用说明 | 展示每组对应的示范文案，逐组对照课程资源，未作答时检查是否泄漏换例答案 |

以上失败均需要修复后复验。合成演练不测人的记忆、迁移或主观听感，独立的 T-LOOP-19 未启动。

## 已执行命令

```sh
make benchmark-test        # 88 tests OK
make macos-ui-snapshots    # 离屏渲染完成，未显示窗口、未改真实配置
make verify                # 通过
make macos-offline-tests   # 79 文件 / 436 例通过（本批收口执行）
python3 platforms/macos/tests/test-wubi-learning.py
python3 platforms/macos/tests/test-learning-consistency.py
```

## 恢复点与下一步

- 修复后复验需绑定合入 main 的新签名候选，不沿用本轮结论。
- 任何授权缺失、失焦/泄漏/资源不符或摘要不一致：停止并保留原因，记录 BLOCKED，不补写 PASS。
- M2 真人迁移试点材料见 [docs/experiments/m2-pilot/README.md](../docs/experiments/m2-pilot/README.md)，当前无明确同意参与者，T-LOOP-19 保持 BLOCKED；#431/#432/#429 不因本报告关闭。

## F/G 批后离屏复验（2026-12-31，T-LOOP-31）

- 运行 `python3 platforms/macos/tests/test-wubi-learning.py`：从真实窗口工具栏课程菜单读取 L1–L7 共 146 个唯一教学组（26/25/8/16/65/4/2），排除 5 个 placement 夹具；逐组发送实际菜单动作，核对当前组示范 prompt/目标，继续到换例，按题型用字母框、拆根瓦片、识别码按钮、同码候选文字或试打字段完成作答，再继续到结束并核对当前目标、回去写字/下一组/返回目录动作并退出。结果：可达 146/146、示范对应 146/146、实际作答 146/146、退出 146/146。保留本地反例（错误示范文案不通过、错误按键不完成）与帮助/错误/直接正确三类合成路径覆盖。
- 同批还覆盖首课 JF→JE→试打来源、指定字与自选路径、保存失败重试与固定时间、重启/清除、拆根/识别码/词码回队、键盘方向/空格/删除/回车、焦点、关闭内存释放与可注入通知顺序；`test-practice-window-memory.py` 通过，`make benchmark-test` 88 例通过，`make macos-offline-tests`（JOBS=2）79 文件/436 例通过（6 并发时并发 cargo 离线锁偶发失败，非产品断言失败），`make macos-ui-snapshots` 完成，`make benchmark-report` 与站点版本检查通过，`make verify` 通过。
- 历史失败对照（均归属旧 main `a53ece9` 签名候选，不能覆盖本轮离线结果之外）：菜单与连续学习 FAIL、拆根 FAIL、示范 FAIL、VoiceOver 自动反馈 FAIL。前三项现已有离线窗口断言与真实控件路径；VoiceOver 仅验证注入通知与 AX 文本顺序，实际系统音频未在本卡播放，留 T-LOOP-18 新授权复验。真实签名候选实机换包、键鼠、质量 33 项、双速/持续输入、隐私恢复与候选身份仍待 T-LOOP-18；T-LOOP-19 真人试点保持 BLOCKED。
