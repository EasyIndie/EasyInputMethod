# T-LOOP-31 · 把全部窗口路径变成可失败的验收断言

- 状态：完成（2026-12-31，归档）
- 批次：G · #432、#431、#429
- 前置：30
- 范围：[ADR-495](../../决策记录.md)、[执行约定](../../M2执行交接.md)、[失败证据](../../../benchmark/m2-acceptance.md)。
- 入口：platforms/macos/tests/wubi-learning.swift、test-wubi-learning.py、关联离屏测试与 benchmark/m2-acceptance.md。

## 步骤

1. 将原 course-audit.tsv 的观察项升级为可失败断言。通过实际工具栏、组选择、作答控件与继续动作遍历 146 组。可达、示范对应、换例正确完成、退出分别计数。不能直接向会话提交答案替代 UI，不能只写报告。按实际教学角色保留三类合成路径覆盖。
2. 回放首课、指定字、三种回队、帮助与试打来源、保存失败重试、重启清除、键盘、焦点、关窗内存及 AX 通知。留一组本地反例确认错误示范或不可输入会使测试失败，再恢复正确夹具。长测试可拆分，禁止跳过失败项。
3. 同步 FAQ、五笔输入原理、任务索引、验收报告与必要的对比源及生成物。区分历史实测、本次离屏结果和待验。合并后回 T-LOOP-18，不自行发版。

## 验收

逐组 146/146 可达且可正确完成，五组定位不计。报告使用实际运行结果，保留原四项失败的历史归属。真实旁白与候选复验仍待 18。各批 CI 与本地命令均绿再交接。

```sh
python3 platforms/macos/tests/test-wubi-learning.py
python3 tools/build-m2-course.py --check
python3 platforms/macos/tests/test-practice-window-memory.py
make benchmark-test
make macos-offline-tests
make macos-ui-snapshots
make benchmark-report
python3 packaging/macos/tests/test-site-version.py
make verify
```

**边界**。任何一组失败均不能把 18 标通过。新签名候选只从已合入 main 的明确提交构建。仅用离屏测试和临时数据目录，不动日用环境。按执行约定记录证据、归档并单卡提交。

## 完成记录

- **变更**：新增窗口审计断言，从真实工具栏 `NSMenuToolbarItem` 的课程菜单遍历 L1–L7 共 146 个教学组（计数 26/25/8/16/65/4/2，排除 5 个定位夹具），逐组实际执行菜单动作、核对示范/换例、用字母框/拆根瓦片/识别码按钮/同码候选/试打字段完成换例并继续到结束、核对当前目标与回去写字/下一组/目录动作并退出；保留首批反例（错误示范提示与错误按键不通过）和三类合成路径回归。同步验收报告与对比源/生成物，明确旧签名候选失败为历史证据、F/G 后离线结果和待 18 实机/旁白/真人项。
- **证据**：`python3 platforms/macos/tests/test-wubi-learning.py`（146/146 可达、示范对应、实际作答、退出；含反例）、`python3 tools/build-m2-course.py --check`、`python3 platforms/macos/tests/test-practice-window-memory.py`、`make benchmark-test`、`JOBS=2 make macos-offline-tests`（79 文件 / 436 例）、`make macos-ui-snapshots`、`make benchmark-report`、`python3 packaging/macos/tests/test-site-version.py`、`make verify` 通过。
- **限制**：未发版、未换包、未占用系统键鼠；T-LOOP-18 新签名候选实机复验和实际系统旁白仍需新授权，T-LOOP-19 真人试点独立待办；#431/#432/#429 保持开放。
