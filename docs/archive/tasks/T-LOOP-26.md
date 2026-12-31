# T-LOOP-26 · 让题面、错因和进位能被听见

- 状态：完成（2026-12-31，归档）
- 批次：F · #432
- 前置：25
- 范围：[ADR-495](../../决策记录.md)、[执行约定](../../M2执行交接.md)、[失败证据](../../../benchmark/m2-acceptance.md)。
- 入口：PracticeWindow.swift 的 announce、receiveLessonEvent、renderLesson、renderReview 与作答控件的可访问属性。

## 步骤

1. 让短课与复习共用按状态变化触发的反馈。题目就绪、首错线索、重试完成、换题与保存失败在控件更新后各读一次。以题实例和事件去重，不能按文本永久去重。重绘不重播，切走后不播旧题。
2. 让焦点落在当前可操作控件，处理键盘、跳过、看提示、继续与返回。独答前从题面、说明、键位图和 AX 帮助同时移除答案。为后续作答器保留同一通知路径。

## 验收

离屏注入通知接收器，验证 JF → JE → 下一题、相同错误再现、重复布局、失焦和保存失败的顺序、次数与内容。串测从入口到指定字、重启和清除。批次收口跑离线全量。实际系统音频只在 18 验。

```sh
python3 platforms/macos/tests/test-wubi-learning.py
python3 platforms/macos/tests/test-practice-window-memory.py
make macos-offline-tests
make verify
```

**边界**。AX 属性、通知测试或合成语音不能计实际朗读通过。本卡不启动系统旁白。仅用离屏测试和临时数据目录，不动日用环境。按执行约定记录证据、归档并单卡提交。

## 完成记录

- **变更**：`PracticeWindow` 增加可注入通知接收器，短课与复习按题实例和事件修订号生成播报（示范、题目就绪、首错线索、重试完成、相同错误再现、保存失败、完成），在控件更新后播报并聚焦当前可操作控件；重复布局/重绘不重播，失焦与模式切换不播旧题。独答前清除答案、键位高亮与 AX 可读答案；第二轮错答清空作答框重新输入。补上保存失败焦点与恢复；收尾串测入口→指定字→关闭重启→清除后重新播报。
- **证据**：`python3 platforms/macos/tests/test-wubi-learning.py`、`python3 platforms/macos/tests/test-practice-window-memory.py`、`JOBS=2 make macos-offline-tests`（79 文件 / 436 例；6 并发时并发 cargo 离线锁偶发失败，2 并发通过）、`make verify` 通过。离屏注入接收器验证 JF→JE→下一题、相同错误再现、重复布局、失焦、保存失败顺序与次数，AX 树无答案泄漏，入口/指定字/重启/清除切换正确；本卡未启用真实系统旁白，实际听感留 T-LOOP-18。
- **限制**：系统音频与真人听感不在本卡；后续拆根/识别码作答器沿用同一通知路径。
