# T-CRED-03：扩展真实应用兼容性矩阵（#426）

- 状态：待认领（先核对应用可用性与环境）
- 模型建议：pro（真实控件、清场与跨应用协议）
- 批次：M3-C · #426
- 前置：ADR-505；`benchmark/cross.sh` 与 `benchmark/cross_report.py` 现有基线
- 目标：把真实应用兼容性从现有编辑区/Chrome/Xcode 场景扩展到真实表格与 Electron/代码编辑器等日常场景。

## 步骤

1. 先读 AGENTS、HANDOFF、[M3 可信度设计](../M3可信度.md)、`benchmark/README.md` 的跨应用章节、`benchmark/cross.py`/`cross.sh` 与 [ADR-460/461/462](../决策记录.md)。
2. 在测试环境核对可用的真实应用（Numbers/Excel、Visual Studio Code 或其他 Electron 应用、Notes/多行富文本等）；记录应用版本与可用性。缺失应用按规范写 `SKIP` 证据，不用网页控件冒充真实电子表格。
3. 设计并实现最小扩展场景：至少覆盖一个真实电子表格和其中一个 Electron/代码编辑器的可复现任务，或明确记录环境缺失的 `SKIP`。沿用 `cross.sh --extended` 的双轮预热、五项任务、清场和输入源/配置还原门禁；新增场景需先在 ADR 说明控件、焦点、初始输入源/语言与清场方式，不读取用户真实文稿。
4. 运行前提醒用户并预留键鼠时段；每次投键前 `guard-focus`，失焦/锁屏/环境变化立即终止。仅打开临时空白/合成文稿，脚本必须 `trap … EXIT INT TERM` 并调用 `cleanup-windows.sh` 只清理本轮资源。
5. 每轮结果与还原校验通过后，写报告（更新 `benchmark/cross.md` 或经 ADR 的独立报告），保留阻塞/未测边界，现有 60/60 与 140/140 基线不得回归；缺失场景不计通过。
6. 核对后更新 `benchmark/comparison.json`、`make benchmark-report` 与站点对比页；不把新场景与旧批次拼接。
7. 运行：

```sh
make benchmark-test
make macos-offline-tests
make verify
python3 tools/render-benchmark.py --check
```

8. 收尾：提交同批 `dev` 变更并跟进 `dev → main` PR；更新 HANDOFF、ROADMAP 与 #426 依据。

## 验收

- 至少补齐真实电子表格与一个 Electron/代码编辑器的可复现场景，或记录环境缺失的 SKIP 证据；
- 每个新场景两轮预热 + 五项任务、清场、输入源/配置还原通过，现有萤火虫 60/60 不回归；
- 报告保留阻塞/未测边界，对比快照与站点一致；`make verify`、`make macos-offline-tests`、`make benchmark-test` 通过。

- 铁律提醒：只用自建/临时文稿与合成内容；不读取私人文档；清场只回收本轮资源。
- 禁止：以网页表格冒充真实电子表格；把自动化选源问题误记成产品兼容性失败；把 `SKIP` 当 `PASS`；提交原始回放。
- 收尾：按 AGENTS 更新 HANDOFF/ROADMAP 与任务卡。
