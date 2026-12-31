# T-LOOP-27 · 按组进入课程，修复示范与下一组

- 状态：完成（2026-12-31，归档）
- 批次：G · #432、#431
- 前置：26、F 批合入 main
- 范围：[ADR-495](../../决策记录.md)、[执行约定](../../M2执行交接.md)、[失败证据](../../../benchmark/m2-acceptance.md)。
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

## 完成记录

- **变更**：课程菜单与「自己选练习」课程子菜单按 D30 单元/组 ID 列出全部 146 个 L1–L7 教学组（排除 5 个 placement 夹具），当前组菜单项带选中态；`enterLesson` 支持按组 ID 进入，示范提示读取当前组步骤 prompt，不再回退首课；结束页引用当前目标，按资源顺序提供「下一组」，单元末提供「返回目录」与「回去写字」；缺组、重复组/步骤 ID、缺步骤安全失败并保留原专项。更新 D30 生成器提示：L1 不再写「同键」、L4 不再写「同格」、L4 合法简码题不提前给 PV、L6 示范不写换例词码，重生成 `course-v1.tsv` 并同步登记 SHA（`aeaf7d24fe…`）。题干显式包含答案的测验按跟练角色处理。
- **证据**：`python3 platforms/macos/tests/test-wubi-learning.py`、`python3 tools/build-m2-course.py --check`、`python3 platforms/macos/tests/test-learning-consistency.py`、`make verify` 通过。离屏逐组实际进入/继续/跳过完成 146/146，核对组计数 26/25/8/16/65/4/2、示范与换例 prompt/题序、结束目标与下一组/目录定位、跨单元与首末组、缺组/重复 ID/缺步骤拒绝；未把定位夹具接入菜单。
- **限制**：L3 拆根、L6/L7 词句的专用作答器由 28/29 接入；完整窗口路径断言由 31 收口；真实签名候选不在本卡。
