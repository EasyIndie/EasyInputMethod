# T-LOOP-27 · 按组进入课程，修复示范与下一组

- 状态：待认领
- 批次：G · #432、#431
- 前置：26、F 批合入 main
- 范围：[ADR-495](../决策记录.md)、[执行约定](../M2执行交接.md)、[失败证据](../../benchmark/m2-acceptance.md)。
- 入口：Practice.swift 的 LessonCourse，PracticeWindow.swift 的 openCourseUnit、enterLesson、receiveLessonEvent、renderLesson。

## 步骤

1. 按 D30 的单元和组 ID 导航，替换只取 firstGroup 的路径。沿用「自己选练习」可直达任意组。同窗返回定位到原行。只列 L1–L7 教学组，五个 placement 夹具不进入菜单。L3、L6、L7 的专用操作由后两卡完成。
2. 示范读取当前组步骤的 prompt，不能一律查 FirstLessonScript。结束引用当前目标，下一组按资源顺序，单元末可返回目录或写字。缺组、重复 ID 或缺步骤须安全返回，不回退首课，不崩溃。
3. 测验题干不能提示同键同格答案。保留示范与换例，显式给答案的项目按跟练处理。若调整 D30 提示，先按 add-data-source 核对生成器、来源与 SHA，保留 D28 排除规则。

## 验收

从窗口菜单遍历 26/25/8/16/65/4/2 组，共 146 个唯一组。逐组比对实际示范、换例和题序，分别报告可进入与可完成。首末、跨单元、返回、缺资料均断言。不能用生成 TSV 成功代替断言。

```sh
python3 platforms/macos/tests/test-wubi-learning.py
python3 tools/build-m2-course.py --check
python3 platforms/macos/tests/test-learning-consistency.py
make verify
```

**边界**。不得减少组数掩盖失败，不扩大字表，不把定位小测接到首屏。仅用离屏测试和临时数据目录，不动日用环境。按执行约定记录证据、归档并单卡提交。
