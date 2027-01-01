# M2 学练用工程验收与限制（T-LOOP-18）

[任务卡](../docs/archive/tasks/T-LOOP-18.md) · [设计](../docs/M2学练用.md) · [迁移协议](transfer.md) · [试点材料](../docs/experiments/m2-pilot/README.md)

**签名候选 `75b08e6` 自动项及 ADR-504 首次人工核听均通过，T-LOOP-18 已归档；产品代码随 1.7.0 / build 64 发布（2027-01-01，tag `v1.7.0` → `bd01834`），真人试点 T-LOOP-19 独立等待参与者**

## 2027-01-01 · PR #449 签名候选

- 源码为 main `75b08e6a1bcff8ce66a51c9aeb9e0add001cd7a9`，[Acceptance 53139004625](https://github.com/EasyIndie/EasyInputMethod/actions/runs/53139004625)。源码归档 SHA-256 `de8da68a6c00dc77b2e1365e78e1c6edcae64e23031996943714a27a32adab23`。
- ZIP SHA-256 `0dcd82bf5c7377887c7f1732d8fd17e703fa1c686ff0128b59ecefb6078f03d9`，执行 SHA-256 `1f0e5b6481351c206fa8c81c4d39f91e9842cb7eab943fd14d034b78f086f4f9`。SOURCE-COMMIT、四份生成码表、Developer ID 团队 2N62934Y28、签名、公证票据、Gatekeeper 均通过。
- 本机 arm64 Mac，独立授权并在操作前提醒。原始日志在忽略目录 `platforms/macos/build/accept-649c5da/`。PR 和 main CI 通过，合入前本地离线回归 79 文件 / 436 例、基准 88 例、界面快照与旁白工具测试 17 例通过。

| 项目 | 结论 | 实机观察 |
|---|---|---|
| 报告 345 | PASS | 初轮随机题未命中预设重试键。按实际题「四」错答后按 L，2 次作答 1 次正确，⌘W 回原文稿继续输入「你」。 |
| 短课、复习 | PASS | 「明」JF 首错，JE 重试，拼音试打明确提示兜底，首答仍为 wrong。重启后复习 JE 独答转 solo。指定「你」完整码独答成功。 |
| 原能力与课程 | PASS | 初轮探针误将识别码控件当按钮，按 AXCheckBox 重跑。休、学习、明三项均按原能力转 solo。切组后休、林排根，取消中路改选踌躇，整句补句号后返回文稿，试打前后复习摘要一致。 |
| 重置 | PASS | 取消保留三文件，确认后清除，重启仍为空，返回原文稿。 |
| 输入质量及持续输入 | PASS | `live.qwkbw0` 质量 33/33，双速各两次正确，空格中位 2.415 / 2.010 ms。400 键 64.06 s，CPU 2.164 s，能量 0.325 J，内存峰值 31.89 MiB。 |
| 实际旁白起声与回静默 | PASS | 正常 9/9（`live.fWccnU`），异常 8/8 并追加重答与换题 2/2（`live.hTjn9F`）。保存失败提示后重试仍在第 3/6 项，记录为明 code2 wrong，JE 重试后主动继续进入第 4/6 项。 |
| 隔离与恢复 | PASS | 静态未见已查网络符号，候选宿主六轮启动抽查均无网络连接。六轮 pre/post 一致，恢复 1.6.6/63、原萤火虫输入源、日用配置、词库和练习文件，私有根环境已清除，旁白关闭，练习窗口为零。 |
| 首次语义核听 | PASS | 2027-01-01 用户确认完整听到正常和保存异常两轮播报，覆盖独答前、错因、重试、换题、保存失败与恢复，未泄题、漏读、重复或截断。 |

首轮切回练习窗 30 秒时尾部静默仅 520 ms，按 WARMUP_BUSY 作废。只在本次临时驱动中放宽启动等待到 105 秒，正式两轮分别在 31.432 / 31.476 秒达到 2.5 秒静默，无前台切换阻塞。系统记录 IMK 唤醒消息。动作仍按 35 秒上限及 1.5 秒静默判定。未保留音频，日志只证明起声与结束，不推断内容。

**历史候选 c1dc892**。2026-12-31 从明确 main `c1dc892` 构建的新签名候选完成自动实机复验；质量 33/33、双速与 400 键持续输入、课程抽测、复习/重置/重启、恢复身份与隐私静态/动态检查均通过。VoiceOver 实际输出音频会话已记录，但代理未做人耳语义核听，不能以 AX/通知或音频会话日志代替听测；T-LOOP-18 保留在册，T-LOOP-19 真人试点独立待办。

**历史记录（旧签名候选）**：a53ece9 的课程可达性、拆根、示范、旁白失败及 2026-12-30/31 的旧结果保留为历史归属，不复用为本轮结论。F/G 批 21–31 已合入 main（F #447 `8fb2c7e`、G #448 `c1dc892`）。

## 当前旁白验收标准（ADR-504）

| 时机 | 必做 | 通过条件 |
|---|---|---|
| 日常开发 | 复用 `python3 platforms/macos/tests/test-wubi-learning.py` | 界面、焦点、通知文本及次数、保存回归通过，不启动系统旁白 |
| 旁白相关改动集成 | 解锁后运行 `tools/macos-probe/voiceover/run.sh --practice` | 正常 9 项、保存异常 8 项各一次。检查界面、同步通知、起声、回静默及重试落盘。环境阻塞和超时须复测 |
| 签名候选 | 按 T-LOOP-18 验证实际输出和恢复；首次人工核听，后续按触发条件复听 | 记录源码、ZIP、执行 SHA、环境、触发理由、受影响事件和结论。首次确认不泄题、无遗漏、无重复及截断 |

播报内容、时序、焦点、语音环境改变或发现疑似漏读等异常时，只复听受影响场景。无触发时人工项记不适用并说明原因。起声和回静默不证明语义完整。隔离探针不能替代签名包实测。主观听感归 T-LOOP-19。

2027-01-01 隔离实测通过 17/17，日志 `platforms/macos/build/vo-p2/result-20270101-200225.log`。关窗出现系统 IMK 唤醒消息，未阻断下一路径。未换包，旁白已关闭，未核听语义。

**可选诊断**。仅排查波形差异时运行 `tools/macos-probe/voiceover/run.sh --compare`，保留原双遍和阈值。无参数的十轮固定句仅校准采音。两者均不作为发布门禁。下文 ADR-496 至 503 的命令及退出条件为历史试验记录。

## 首题就绪检查（ADR-503，2027-01-01）

运行 `tools/macos-probe/voiceover/run.sh --practice`。中性窗口静默后启动练习进程，前台键窗口可见、同一响应者稳定至少 1 秒后重新累计 2.5 秒静默。探针单独发送「测试准备」，确认有声及 2.5 秒尾静默，再复查焦点进入首题。未就绪则中止，准备提示不算产品事件。

日志 `result-20270101-194730.log`。就绪 4/4，界面、同步单通知、有声与回静默 34/34，无超时或前台阻塞。正常示范 17.820 / 17.404 秒，均为 18 段，时差 0.416 秒超限。保存异常路径示范 17.404 / 17.379 秒，18 段均匹配。上轮首次示范只有 7 段，本轮未复现，尚不能归因。启动时仍有 IMKCFRunLoopWakeUpReliable 系统消息。

整段 7/17，分段 6/17（正常 3/9，异常 3/8），退出码 1，REVIEW。除正常示范时差外，另 10 项仅首段相关低于 0.95。未证明整体匹配率改善或实际语义错误。未换包，旁白已关闭。

## 旁白超时分类与隔离复测（ADR-502，2027-01-01）

前台切换、锁屏、失焦优先阻塞。读管道每 100 毫秒检查环境，等待上限取事件剩余时间与 2 秒的较小值。所有音频只在内存处理。

| 结果 | 判定 |
|---|---|
| BLOCKED / FOREGROUND | 环境失去隔离，丢弃本轮结论 |
| CAPTURE_GAP / CAPTURE_EOF | 无持续采样或管道关闭，无法判断是否发声 |
| NO_ONSET | 有采样帧但未达到有声阈值，练习窗等待 5 秒静音，固定播报等待 16 秒 |
| NO_END | 已起声，固定播报 16 秒内未回到 1.2 秒静默，或练习窗 35 秒内未回到 1.5 秒静默 |
| WARMUP_BUSY / UI_TIMEOUT / PROBE_EXIT | 预热未静默、探针无应答或退出，另行排查 |
| PRODUCT_UI / PRODUCT_POST / PRODUCT_SAVE | 界面状态、每动作一次同步通知或重试落盘断言失败 |
| REVIEW | 波形不匹配，需要复核，不等同于产品错误 |

P1 `result-20270101-193014.log` 连续 10/10 轮、40/40 段匹配，反例拒绝 5/5。旧超时未复现，旧日志不足以确定类别。

P2 `result-20270101-193421.log` 真实练习窗四进程共 34 次界面检查通过，各有一次同步通知及有声帧，均回到静默，保存重试两遍写入非空文件。未见前台干扰或超时。整段 6/17、分段 9/17（正常 4/9，异常 5/8），REVIEW 退出码 1。正常首遍预热无声，示范 8.208 秒，第二遍预热已有声音，示范 17.489 秒；需核对启动播报是否跨入示范。进程切换出现 IMKCFRunLoopWakeUpReliable 系统消息，未确定因果。同步计数不覆盖迟到的异步通知，未核听语义。未换包，已关闭旁白。

## 旁白前台隔离（ADR-501，2027-01-01）

`tools/macos-probe/voiceover/run.sh` 和 `--practice` 共用无输入框的中性窗口。前台进程、键窗口和非文本焦点连续满足 20 次（每 50 毫秒检查一次）后才允许开启旁白。原有等待静默、预热、波形门槛不变。正常关窗前先返回中性窗口，旁白关闭后尝试恢复原应用。锁屏或外部应用激活触发 BLOCKED（退出码 4），丢弃本轮结论，不抢回焦点。仅检查前台应用身份，不读取外部输入框。检测和退出有延迟，不能保证切换瞬间系统不发声。

P1 本机注入另一无输入框窗口，触发 blocked 后关闭旁白。首次连续试跑 40 段匹配，漏字反例超时且退出阶段出现 blocked，不能计通过。增加关窗前交还焦点后，`result-20270101-192127.log` 前 31 段匹配，第 8 轮第 4 段超时，未见 blocked，退出码 1，旁白关闭。两轮均有系统 IMKCFRunLoopWakeUpReliable 消息，未确定因果。后续日志区分未起声与未回静默。尚未用新隔离流程复测真实练习窗；此前首段差异原因未定。

## 旁白连续采音试验（ADR-496，独立窗口）

在已解锁的 Mac 上关闭旁白后运行 `tools/macos-probe/voiceover/run.sh`。需要系统音频录制与辅助功能权限、Swift/Clang、Python 3 和 NumPy，当前只支持 48 kHz 浮点流。全程保持解锁，避免切换焦点。只对本轮启动的旁白执行关闭。音频不落盘，数值日志保存在忽略目录 `platforms/macos/build/vo-p1/`。

测试窗预热并等待静默，采集独立长短句参考，在同一会话连续十轮播报「这次进度未保存，请重试保存」两次、「月」一次、长句一次。每段等待有声后连续静默 1.2 秒，比较有声跨度及归一化互相关。真实播报漏字与错词，另在内存模拟截断、重复、静音。预热失败单列，不能算作成功轮次。离线边界测试用 `python3 -B tools/macos-probe/voiceover/test_check.py`。

2027-01-01 首次调试 7 次在进入计数前中止（采集无帧或预热无声，排查时确认屏幕已锁），已补锁屏预检。这 7 次未进入正式计数。

解锁后在 macOS 27.2.1 用 `dev 6d3f7e6` 的探针连续完成 **10/10 轮，40/40 段匹配，5/5 反例被拒绝**。长句 30 段均为 3.375 秒，短字 10 段均为 0.279 秒（日志精度 1 毫秒）。相关系数最低 0.99463，平均 0.99784，最高 0.99994。漏字、错词、截断、重复、静音分别为 0.55171、0.51592、0.87913、0.70711、0。数值日志 `result-20270101-092446.log`。已关闭旁白，未换包。仅证明同一会话内的重复性，未验证冷启动、跨版本匹配或签名候选语义。

## P2 真实练习窗采音（ADR-497，2027-01-01）

运行 `tools/macos-probe/voiceover/run.sh --practice`，环境要求同上。独立编译产品 PracticeWindow、引擎和首课资源，临时数据目录，窗口测试入口、按钮及作答视图 keyDown，不替换系统播报。首次因未复制首课资源中止，补齐后两条路径各启动两个新进程。每步等待起声及 1.5 秒静默。第一次作比较参考，沿用 ADR-496 阈值。非安装包、非 IMK 端到端验收。

**整段比较未通过，3/17**。34 次界面检查均通过且检测到声音。两次保存故障均在独答 JF 前将临时根设为只读，恢复权限后重试，核对失败提示消失和复习文件非空。未进行语义核听。

| 事件 | 正常路径相关系数 | 保存异常路径相关系数 |
|---|---:|---:|
| 示范 | 0.38679 | 0.66145 |
| 跟练 | 0.72371 | 0.65031 |
| 照打 JE | 0.87223 | 0.85533 |
| 找月键 | 0.69797 | 0.69410 |
| 输入 E | 0.87743 | 0.89852 |
| 独答前 | 0.74947 | 0.74041 |
| JF 错答 / 保存失败 | 0.99866 | 0.99885 |
| JE 重试 / 重试保存 | 0.85415 | 0.79065 |
| 进入试打 | 0.99814 | 未安排 |

日志 `platforms/macos/build/vo-p2/result-20270101-143754.log`。正常路径找月键两遍同为 8.205 秒，波形仍未匹配。不能由此判定读错、漏读或重复。下一步先记录各段起止和焦点变化，验证分段对齐，保留异常反例和原门槛。

## P2.1 静默分段（ADR-498，2027-01-01）

用 `tools/macos-probe/voiceover/run.sh --practice` 重跑上述两条路径。同一批 34 段事件音频，静默至少 45 毫秒处分段，按序逐段比较，段数必须相等，保留 0.95 相关下限及 0.15 秒片段和事件时长差上限。退出码 1，**未通过**。日志 `platforms/macos/build/vo-p2/result-20270101-163228.log` 仅含数值。

| 路径 | 整段 | 分段 | 未匹配事件的首段相关系数 |
|---|---|---|---|
| 正常 | 3/9 | 6/9 | 跟练 0.81612、照打 0.94454、独答前 0.90531 |
| 保存异常 | 0/8 | 6/8 | 跟练 0.87435、独答前 0.90226 |

17 对事件段数均一致，160 对片段中 155 对匹配。5 对差异都在首段，原因未定，未记录焦点时间线。保存失败和重试均通过。离线运行 `python3 -B tools/macos-probe/voiceover/test_segments.py`，模拟停顿偏移通过，漏段、错音、重复、截断、乱序、静音及过长停顿均拒绝。未验证语义，未换包。

## P2.2 首段时序（ADR-499，2027-01-01）

同一命令 `tools/macos-probe/voiceover/run.sh --practice`，仅探针编译副本插入通知及焦点处理日志。采集端记录首个有声帧读出时间，含管道和操作等待，不能直接推断播放延迟。日志 `platforms/macos/build/vo-p2/result-20270101-182235.log`，退出码 1。

本批整段 2/17、原分段和首段细分均 8/17（正常 4/9、保存异常 4/8）。上批 12/17 来自不同采集。两条路径的跟练、找月键、独答前，以及正常照打和异常路径输入 E 共 8 项首段前 100 毫秒相关 0.2301–0.6990，末 100 毫秒 0.9998–1.0000，均无可分的 5 毫秒静默。正常示范另有 0.717 秒时差，超限。没有跳过首段或下调门槛。

两遍重试保存均出现两次通知（相距约 7 和 3 毫秒），焦点处理后先为作答框再为按钮，分段匹配通过。不能由此推断实际重复播读。下一步定位两次通知来源及各自内容，检查启动音与语音重叠，暂停进一步缩短静默阈值。

## P2.3 重试保存恢复原题（ADR-500，2027-01-01）

修复前离屏点击重试保存，先播「二级简码，明」再播「已跳过当前题」并进入试打。原因是保存成功渲染后继续执行前进逻辑。修复后只渲染一次，保留原题、首次错误及结算时间。回归用例修复前失败、修复后通过。

沿用真实窗口探针，两个独立进程只读目录触发 JF 保存失败后恢复权限，重试均写入非空复习文件、保留「明」且焦点由按钮回到作答框，各发一次通知。重试保存整段相关 0.99650，分段也匹配。全组整段 5/17、分段 9/17，退出码 1。日志 `platforms/macos/build/vo-p2/result-20270101-185049.log`。未验证首音是否叠加，未核听语义，未换签名包。

## 新签名候选复验（2026-12-31，T-LOOP-18）

- **候选身份**：`main` `c1dc892beb68f4bbf1acf4bd46d3abb3e80be059`；macOS Acceptance Package run `52932769580`（`headSha` 与上述 main 一致，`success`）。更新载荷 ZIP SHA-256 `cb73d6566e7d5d1935834669086dfca6df92d92463502125a7fe7246ebe9ac02`；源归档校验通过；解包应用执行 SHA-256 `63e22b1e977bf24fd546ce909f65f42140a40ae8d0b94964f48801c4fc72ddbf`。`codesign --verify --strict --deep` 通过，identifier `cn.jokerhub.inputmethod.Lampyris`、Team ID `2N62934Y28`、hardened runtime；`spctl --assess --type execute` accepted（Notarized Developer ID）。
- **隔离与证据**：仅使用私有根 `platforms/macos/build/accept-m2-c1dc892/support*` 和隔离质量根 `quality-final/support`；原始证据在 `platforms/macos/build/accept-m2-c1dc892/`（本机忽略目录，不入库）。授权范围仅包含本轮换包、占用键鼠、隔离根测试与 VoiceOver 检查；未发版。
- **恢复身份**：验收后恢复 1.6.6 / build 63，执行 SHA `daa0e8fa792ac465bfd0831e6edb7e8c207d9d2647aca5b21582ed24a40c1a3f`；输入源 `com.apple.keylayout.ABC`；`LAMPYRIS_SUPPORT_DIR` 为空。日用 config `58083b8620c41eb7622733f3bd89c12392ac9fde919177066fde550808430375`、user-dictionary `9b5d0cfcc94e2652fbe16c41acffbad581d9bac78a29d6caa408f9c5835b97b7`（1178 行）、practice `620d25a0adb0983a5b262cb317213013859d3f3c2b2f4d806cf10b80e6c63b2a` 与开始一致；`weak-chars.tsv`、`practice-review.tsv` 仍不存在；恢复后宿主网络连接 0。

| 项目 | 结果 | 证据 / 限制 |
|---|---|---|
| 报告 345 开关窗/错答/重试/⌘W/返回文稿 | PASS | 隔离 TextEdit：`a`→「✗ 再试一次 · 你答 A」，`p`→「✓ 正确 · 你答 P」；⌘W 关闭后焦点回 TextEdit，文稿未写入练习字母，随后输入 `wqiy`→「你你」；`r345-wrong.ax`、`r345-retry.ax`、`test-course-l7.sh` 输出 |
| L0→兜底→复习→清除→重启；首错不被覆盖 | PASS | 短课 JE→找月 E→JF 首错线索「第一位对了…」→JE 重试→试打 `ming` 选「明」显示「文字一致…用了拼音兜底」；摘要只保留 `明 code2 wrong`，关闭重开后仍为 wrong；随后复习 JE→独立答对并升阶段 1 solo；重启后清除的文件不复活，复习空态；`lesson-*.ax`、`review-code2*.ax`、`reset-*.ax`、`steps.tsv` |
| 指定字与三类原能力回队 | PASS | 隔离指定「你」全码 WQIY→独立答对并写入 `你 code solo`；构造私有到期摘要后，拆根「休」按 亻木核对、词组「学习」IPNU、识别码「明」按 横/左右均独立答对并写回 solo；`spec2-*.ax`、`cap1-*`、`cap2-*`、`cap3-*`、`test-recognition.sh` |
| 实机课程抽测（非首组/切组/拆根/同码/短句/返回） | PASS | 工具栏课程菜单进入 `l3-split-1`（明示范、休实际拆 亻木），切到 `l3-split-2`（章示范、林实际排两个木）；`l6-same-code` 中路/踌躇按文字翻页、取消、改选踌躇→独立答对；`l7-sentence-ming` 用拼音输入整句，缺句号显示「第 10 个字不一致」，右移补「。」后「文字一致」且摘要不变；结束按「回去写字」回 TextEdit；`l3-*`、`l6-*`、`l7c-*` |
| 清除确认与重启 | PASS | 重置确认框取消保留原三文件；确认后 `practice.tsv`/`weak-chars.tsv`/`practice-review.tsv` 删除；宿主重启后复习为空且文件不复活；私有 config/user-dictionary 摘要未变；`reset-alert.ax`、`reset-done.ax`、`reset-review-empty.ax` |
| VoiceOver 实际音频 | 部分 PASS / 语义核听 BLOCKED | VoiceOver 已启用期间操作真实练习窗（含 JF 错答、JE 重试、换题及保存失败路径）；CoreAudio 日志记录到 VoiceOver 实际输出会话 `setPlayState Started/Stopped`（`vo-real-log.txt`、`vo-save-log.txt`）；真实窗口 AX 反馈与保存失败「这次进度未保存…重试保存」文本已核对。代理未做人耳核听或离线语音转写（未授权/不使用联网语音识别），故不判定「无遗漏、无重复」的语义结论；ADR-489 要求的人耳语义听测仍 BLOCKED |
| M1 质量样本 33 项回归 | PASS | 隔离根 `quality-samples.sh`：33/33，failed=0，blocked=0；`quality-final.log`、`quality-final/preflight.json` |
| 双速与 400 键持续输入 | PASS（本机测量，无同期旧包配对） | 慢档空格中位 2.375 ms / P95 4.27 ms（字母 2.76 / 5.90 ms），快档空格 2.06 / 3.08 ms（字母 2.45 / 5.09 ms）；两档各两轮正文正确。400 键持续输入 63.55 s、120 采样、CPU 2.077 s、能量 0.286 J、磁盘写入 114688 B、footprint 峰值 31.99 MiB；`m1-speed/speed.json`、`m1-speed/soak.json` |
| 隐私与恢复核对 | PASS | 候选宿主 `lsof -nP -i` 连接 0，候选可执行文件无已知网络符号；`make verify-no-network` 通过；恢复 1.6.6 后宿主网络连接 0、`99-post.txt` 与 `00-pre.txt` 身份一致；`candidate-net.txt`、`steps.tsv` |

**本轮结论**：ADR-495 冻结范围内的自动工程路径与恢复/隔离通过；唯一未闭合项是 ADR-489 明确的 VoiceOver 实际音频语义核听（需人耳，BLOCKED），因此 T-LOOP-18 不宣称通过，`#431/#432/#429` 保持开放。历史 a53ece9 的四项失败不覆盖本轮；旧包 / 旧授权结论未复用。

**最终门禁**：`make verify`、`make benchmark-test`（88 例）、`make macos-ui-snapshots`、`JOBS=2 make macos-offline-tests`（79 文件 / 436 例）、`test-docs-hygiene.py` / `test-docs-sync.py`（9 例）全部通过；证据日志位于 `platforms/macos/build/accept-m2-c1dc892/`。

## 历史执行身份（2026-12-30，旧候选 a53ece9）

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
