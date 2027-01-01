# T-CRED-01：独立标准账户同初态五款受控基线（#427）

- 状态：待认领（前置：`imebench` 桌面、五款输入源/辅助功能权限与用户键鼠授权）
- 模型建议：pro（环境、受控初态与证据复核）
- 批次：M3-A · #427
- 前置：ADR-505；1.7.0 / build 64 已发布；`docs/M3可信度.md` §3
- 目标：在独立账户 `imebench` 完成同初态五款输入法的完整受控基线批次。

## 步骤

1. 先读 AGENTS、HANDOFF、[M3 可信度设计](../M3可信度.md)、[iterate-macos-ime 技能](../../.agents/skills/iterate-macos-ime/SKILL.md) 与 [benchmark/README.md](../../benchmark/README.md)。确认用户已授权键鼠时段并会在投键前收到提醒；否则停在准备阶段，不投键。
2. 切到 `imebench` 桌面（不要使用 `joker` 日常账户），核对 `/dev/console` 归属为 `imebench`、未锁屏、接电、低电量模式关闭、无其他探针运行。只操作 `~/IME-Benchmark` 与本批临时窗口，不读取个人文稿。
3. 由用户在系统设置中核对/添加 ABC、萤火虫、清歌、系统简体五笔、微明、鼠须管六类输入源，开启五款中文输入源所需辅助功能权限；记录 `benchmark/products.json` 对应版本、各应用包版本与执行 SHA、输入源列表与当前源。缺少任一款或权限时记录 `BLOCKED` 原因，不伪造通过。
4. 批前快照并写入本机忽略目录：萤火虫 `config.toml` SHA 与词库/练习文件摘要，其他四款配置/词库/缓存初态备份，记录输入源/模式、供电、低电量、网络与启动会话；确保是空初态或明确记录差异。清理/恢复只针对 `imebench` 测试账户。
5. 逐个完成独立批次；每批必须整批完成、退出还原并核对摘要，不能把中断批次或日常账户旧批拼接：
   - 同会话双轮回放：`bash benchmark/batch.sh --foreground`，报告 `python3 benchmark/panel_report.py <batch-dir>`；
   - 质量/词组、恢复、同码、双速、热态资源、持续输入按 `benchmark/README.md` 对应章节分别运行 `--words`、`--recovery`、`--choices`、`--speed`、`--resources`、`--endurance`，每批先核对预热与还原；
   - 基础跨应用：`bash benchmark/cross.sh --foreground`（如环境缺少必需应用，记录 `SKIP/BLOCKED`，不计通过）。
   每批运行前核对前台账户和焦点，投键前提醒用户；失焦、锁屏、设备变化或正文不符立即终止并保留证据。
6. 每批结束后恢复输入源、萤火虫配置/词库/练习数据与其他四款初态备份，复核摘要并关闭本轮启动的窗口/应用。失败批次保留目录并写原因，不重试拼接。
7. 汇总到独立证据文档 `benchmark/m3-controlled.md`（含批次编号、账户条件、版本/执行 SHA、初态摘要、各批结果、还原与边界），核对后更新 `benchmark/comparison.json` 与 `make benchmark-report` 生成物；不把日常账户旧批数字混入本批。
8. 运行：

```sh
make benchmark-test
make macos-offline-tests
make verify
python3 tools/render-benchmark.py --check
```

9. 收尾：提交同批 `dev` 变更并跟进 `dev → main` PR 到合并/关闭；更新 HANDOFF、ROADMAP、#427 评论与关闭依据；原始目录只保留本机忽略目录。

## 验收

- 独立账户 `imebench` 的批次完整、单批目录独立、可复算并通过对应报告脚本；
- 输入源、配置、词库/缓存与窗口全部还原并回读；
- 报告与对比快照/站点明确标注独立账户条件，未混入日常账户旧批；`make verify`、`make macos-offline-tests`、`make benchmark-test` 通过。

- 铁律提醒：默认离线零网络、数据只留本机、配置只经 `ime-config`；未经授权不换包/卸载/重启宿主/切输入源/投键。
- 禁止：读取或使用用户真实文稿、个人输入历史或私人数据；写 `com.apple.HIToolbox` plist；把 `BLOCKED`/`SKIP`/未完成批次写成通过；提交 `benchmark/out` 原始数据。
- 收尾：按 AGENTS 更新 HANDOFF/ROADMAP 与任务卡；失败保留恢复点，不用下一卡掩盖。
