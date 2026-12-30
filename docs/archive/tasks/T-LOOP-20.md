# T-LOOP-20 · 同步对比页和逐项收尾

- 状态：工程部分完成（2026-12-30，归档；真人/实机项保留待验）
- 模型建议：DeepSeek flash，按下列步骤执行
- 批次：E · #431、#432、#429
- 前置：18、19（若 19 阻塞，仅同步工程部分）（编号均指 T-LOOP 系列）
- 目标：用可验证证据更新公开表述和路线图。
- 参考：[M2 设计](../../M2学练用.md) §6、7、[ADR-473/474](../../决策记录.md)。先读 AGENTS、HANDOFF、ROADMAP 和本卡对应章节。

## 步骤

1. 从已审核汇总更新 benchmark/comparison.json 的学习结论、限制和来源。若 19 阻塞，只能发布工程证据并明确缺少真人结论。
2. 运行生成器，检查 Markdown、站点和真实来源链接，核对现有发布版本与候选差异。
3. 逐个对照 issue 原验收项。归档已完成卡，更新待办、ROADMAP 和 HANDOFF。按固定 dev 收口 PR，回读 CI 和实际部署状态。

## 验收

```sh
make benchmark-report && python3 packaging/macos/tests/test-site-version.py && make benchmark-test && make macos-offline-tests
make verify
```

同源产物一致、链接有效，每项关闭有对应证据；未验项仍开放。

- 铁律提醒：固定 dev，单卡单目的。设计、协议、行为变化先落 ADR，新数据先登记。只用隔离夹具，不动日用数据。
- 禁止：不手改生成物，不创建发布或宣传未经证实的收益。
- 收尾：按任务索引更新 ROADMAP、HANDOFF 和证据。失败记录恢复点，不用下一卡掩盖本卡问题。
