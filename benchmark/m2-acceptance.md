# M2 学练用工程验收与限制（T-LOOP-18）

[任务卡](../docs/tasks/T-LOOP-18.md) · [设计](../docs/M2学练用.md) · [迁移协议](transfer.md) · [试点材料](../docs/experiments/m2-pilot/README.md)

本报告只记录**离屏/合成/隔离**证据；本轮没有获得新的换包与占用键鼠授权，未执行签名候选实机复测，不使用 M1 授权、旧包或离屏结果顶替实机结论。

## 当前执行身份

- 工程验证树：`dev` `5149661`（含 M2 A–D 批次；签名候选必须从合并后的明确 `main` 构建，本轮未构建/安装候选包）。
- 设备：air / arm64 / macOS 27.2.1；沿用已安装 1.6.6，不对日用输入法换包或切源。
- 数据边界：只用临时私有根与隔离夹具；本轮未投放系统按键、未改日用配置/词库/输入源。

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
| 人工 VoiceOver 听测 | BLOCKED（待人工） | AX 树标签/焦点与 `axobserve` 可用性已检查；**人耳逐项听读**未由代理执行，保留待人工确认 |
| M1 质量样本 33 项回归 | BLOCKED（harness） | `quality-samples.sh` 本轮在 TextEdit 创建阶段报「测试窗口ID重复 -2700」，未进入输入质量断言；不归因于候选功能，未用历史 33/33 顶替 |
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
- 未完成/限制：**人工 VoiceOver 听测**需人耳执行（AX 标签/焦点已自动核对，不冒充听测）；`quality-samples.sh` 因 TextEdit 创建窗口 ID 重复（-2700）在 harness 阶段 BLOCKED，未把它算作候选 PASS；T-LOOP-19 真人 T0–T3 仍无参与者数据。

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

- 实机验收恢复命令：待明确 main 签名候选与本轮授权后，按 `.agents/skills/iterate-macos-ime/SKILL.md` 与报告 345 执行；先核对包/执行 SHA、输入源、配置与词库摘要。
- 任何授权缺失、失焦/泄漏/资源不符或摘要不一致：停止并保留原因，记录 BLOCKED，不补写 PASS。
- M2 真人迁移试点材料见 [docs/experiments/m2-pilot/README.md](../docs/experiments/m2-pilot/README.md)，当前无明确同意参与者，T-LOOP-19 保持 BLOCKED；#431/#432/#429 不因本报告关闭。
