# T-LOOP-23 · 核准整次试打的输入来源

- 状态：待认领
- 批次：F · #432、#431
- 前置：22
- 范围：[ADR-495](../决策记录.md)、[执行约定](../M2执行交接.md)、[失败证据](../../benchmark/m2-acceptance.md)。
- 入口：InHostTextInput.swift 的练习字段提交回调，PracticeWindow.swift 的 controlTextDidChange、submitTrialField 与试打反馈。

## 步骤

1. 先复现先拼音后五笔、先粘贴后五笔时末次提交覆盖帮助。每次试打在内存累计可证实的来源，显式粘贴才标粘贴，删除、修改、撤销不凭空判为粘贴。来源不明只说文字是否一致。
2. 覆盖键盘和鼠标选词、逐字与整词、四码自动上屏。合成期间回车交给输入会话，取消不提交，核对不能重复上屏。切题、重新开始、退出和关闭清空本题来源与合成。

## 验收

真实练习字段夹具覆盖 ming 选明再五笔天、粘贴明再输入天、编辑后重输、纯五笔和失焦取消。结果不覆盖 21–22 的首答。比较练习前后合成词库文件与正常候选次序，不只测布尔值注入。

```sh
python3 platforms/macos/tests/test-wubi-learning.py
cargo test -p ime-ffi --test practice_session
make verify
```

**边界**。不得新增日常输入观察、持久来源日志或读系统剪贴板历史。需要改变 FFI 协议先返回 GPT。仅用离屏测试和临时数据目录，不动日用环境。按执行约定记录证据、归档并单卡提交。
