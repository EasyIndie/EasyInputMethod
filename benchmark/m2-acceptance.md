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
| 签名候选从明确 main 构建与摘要核对 | BLOCKED | 本轮未获构建/签名/换包授权；D/E 批次尚待 `dev → main` 合并后由发布流程构建签名包，不复用 M1 候选 |
| 实机换包、占用键鼠、人工 VoiceOver 听测、L0→兜底→复习→清除→重启 | BLOCKED（待授权） | 需要单独授权与人工验收；不得用本轮离屏结果、旧 1.6.6 或 M1 实机记录顶替 |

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
