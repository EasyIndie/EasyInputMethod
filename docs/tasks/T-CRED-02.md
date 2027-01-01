# T-CRED-02：冷启动、小时级持续输入与整机能耗边界（#428）

- 状态：待认领（前置：T-CRED-01 隔离环境与用户较长键鼠授权）
- 模型建议：pro（采样协议、分段统计与阻塞边界）
- 批次：M3-B · #428
- 前置：ADR-505、T-CRED-01；`docs/M3可信度.md` §3
- 目标：补齐当前 1.7.0 的冷启动、小时级持续输入与进程/整机能耗边界证据。

## 步骤

1. 先读 AGENTS、HANDOFF、[M3 可信度设计](../M3可信度.md)、`benchmark/README.md`、`benchmark/endurance.md` 与 `benchmark/sample.py`。确认本次只扩展测量证据，不修改产品默认行为。
2. 在 `imebench` 隔离环境或经用户明确授权的独立测试环境准备；确认解锁、接电、低电量模式关闭、无其他探针、固定显示器/刷新率，提前提醒用户预留连续键鼠时段。没有长时段授权时停在准备阶段，不把短时数据外推。
3. 先写清本批协议（时长、采样间隔、冷启动定义、停止回落窗口、失败/失焦中止条件）；若需要新增协议字段、脚本或对外对比字段，先在 `docs/决策记录.md` 补 ADR，再改脚本。最小要求：萤火虫 1.7.0 至少完成一次小时级持续输入与冷启动首键/空闲→输入→停止回落采样；如要扩展五款同口径，必须单独立批并记录边界，不能把单款数据写成横向排名。
4. 采集分段数据：用现有 `benchmark/sample.py` / `benchmark/rusage.swift` 或经 ADR 的扩展脚本，记录每段 CPU、内存/footprint、首键/回调延迟、进程能量记账 `ri_energy_nj`、磁盘写入、wakeups 与尾段漂移；若用户单独授权 root，可补 `powermetrics` 整机瓦特采样并说明口径；否则明确记录整机瓦特不可得的阻塞条件。
5. 冷启动测试前先记录宿主状态；需要退出/重启宿主时取得用户单独授权并核对执行 SHA/未持有 deleted 二进制；结束后恢复原宿主与输入源，关闭本轮窗口并核对数据摘要。
6. 输出：更新 `benchmark/endurance.md` 或经 ADR 的新报告，包含原始批次目录、分段图表/表格、内存增长、延迟漂移、CPU/能量/磁盘写入结论与阻塞条件；核对后更新 `benchmark/comparison.json`、`make benchmark-report` 生成物和站点关键数字（只引用同批证据）。
7. 运行：

```sh
make benchmark-test
make macos-offline-tests
make verify
python3 tools/render-benchmark.py --check
```

8. 收尾：按流程提交同批 `dev` 变更并跟进 `dev → main` PR；更新 HANDOFF、ROADMAP 与 #428 依据；原始数据留在本机忽略目录。

## 验收

- 当前 1.7.0 至少有可复算的小时级/冷启动分段证据，批次完整且已还原；
- 报告明确区分进程能量记账与整机瓦特、短时与长时，列出 root/环境阻塞；
- `benchmark/comparison.json`、Markdown 与站点一致，`make verify`、`make macos-offline-tests`、`make benchmark-test` 通过。

- 铁律提醒：不联网、不新增遥测；投键前提醒并独占键鼠；root 命令另需授权；不把进程能量记账写成整机瓦数。
- 禁止：用旧 63 秒批次冒充小时级数据；跨产品拼数；修改产品以「优化」采样结果；读取个人输入内容。
- 收尾：记录恢复点与边界，不用下一卡掩盖失败。
