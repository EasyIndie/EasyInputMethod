# T-LOOP-28 · 用真实控件完成拆根和识别码

- 状态：完成（2026-12-31，归档）
- 批次：G · #432
- 前置：27
- 范围：[ADR-495](../../决策记录.md)、[执行约定](../../M2执行交接.md)、[失败证据](../../../benchmark/m2-acceptance.md)。
- 入口：Practice.swift 的 SplitQuestion、SplitPracticeSession、PracticeDiagnosis，PracticeWindow.swift 的题型分派和现有识别码控件。

## 步骤

1. 拆根用可选根实例，替代只收字母的作答框。按序放入、撤销、明确核对、重试、跳过。满槽不自动进位。按显示顺序支持方向键、空格、删除和回车。读出可辨根名、选中状态，不泄漏正确顺序和键码。
2. 识别码复用现有末笔与结构控件及诊断。按题目要求分别核对识别码或完整码。合法简码不当错全码提前提交。课内控制器须能在 30 的复习中复用。

## 验收

从真实窗口完成「休」亻木、林的两个木、错序重试与撤销，验证口与囗可区分。明 JEF 与 JEG、安 PVF、JE 未打满、partial 与缺资料降级，首错不重写。键盘和 AX 状态同验。

```sh
python3 platforms/macos/tests/test-wubi-learning.py
python3 platforms/macos/tests/test-practice-window-memory.py
make verify
```

**边界**。不得放宽全局字母框、允许粘贴根串代替排根或用布局猜多键根。仅用离屏测试和临时数据目录，不动日用环境。按执行约定记录证据、归档并单卡提交。
