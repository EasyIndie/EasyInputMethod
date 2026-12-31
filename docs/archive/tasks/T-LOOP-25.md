# T-LOOP-25 · 简化入口并按需显示手位与键位帮助

- 状态：完成（2026-12-31，归档）
- 批次：F · #432
- 前置：24
- 范围：[ADR-495](../../决策记录.md)、[执行约定](../../M2执行交接.md)、[失败证据](../../../benchmark/m2-acceptance.md)。
- 入口：PracticeWindow.swift 的 show、工具栏、短课和键位图。复用 KeymapPanelView、KeyboardMapView、KeyRootLayout。

## 步骤

1. 在原练习窗突出「学打明」「自己选练习」。有可练到期摘要才原位建议复习，仍留首课入口。自选先接 24、现有课程和专项，保留跟打。原练习进行中重新激活不得重置。27 扩展组目录。
2. 手位只给可略过的 F/J、八指与空格位置、D 移到 E 后轻归位图文，自由用指。复用已有图与口诀，无强制步骤。跟练和独答切换时清除答案、高亮和 AX 值，测验中主动打开帮助即标记。临时收图不覆盖原偏好。
3. 保留明确跳过、退出及返回原文稿。反馈点明做对的部分，结束只给一个相关下一步和退出。不据未知来源或单次成功宣称熟练。

## 验收

新根首课、已有到期、直接选字、手位提示不吞键、无图独答、未展开不构建图、缺图降级、窄窗和关闭释放。手位帮助中的 D 不进入答案。普通测验可跳过，失焦不抢回，⌘W 不写 W。

```sh
python3 platforms/macos/tests/test-wubi-learning.py
python3 modules/keymap/tests/test-key-roots.py
python3 platforms/macos/tests/test-practice-window-memory.py
make verify
```

**边界**。不新增首次使用配置、定位测试、手位闯关或新教材。口诀只用已有资源，不修改日用输入菜单。仅用离屏测试和临时数据目录，不动日用环境。按执行约定记录证据、归档并单卡提交。
