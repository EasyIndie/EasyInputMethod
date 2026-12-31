# T-LOOP-26 · 让题面、错因和进位能被听见

- 状态：待认领
- 批次：F · #432
- 前置：25
- 范围：[ADR-495](../决策记录.md)、[执行约定](../M2执行交接.md)、[失败证据](../../benchmark/m2-acceptance.md)。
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
