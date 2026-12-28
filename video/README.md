# 萤火虫宣传片

在 macOS 上准备 Xcode 命令行工具、仓库固定的 Rust 工具链、Node.js、npm、Google Chrome、FFmpeg（含 ffprobe）、Python 3 和完整 Git 历史。根目录运行：

```sh
make video-setup    # 按锁文件安装独立工具链
make video-check    # 类型、版本、截图、配乐、入库文件检查
make video-demo     # 10 秒静音混输样片
make video-render   # 45 秒横版
make video-short    # 15 秒竖版
make video-all      # 全部
```

交互调试用 `make video-preview`，结束按 Ctrl-C。预览只看画面，声音在封装时加入。默认使用系统 Chrome 与苹方，其他环境回退至 Remotion 浏览器并可能需要下载。不同系统的字体与编码结果可能不同。React 为 MIT，TypeScript 为 Apache-2.0，制作者须符合 [Remotion 许可](https://www.remotion.dev/docs/license/pricing)。独立安装，工具链不进入产品。

## 更新

1. 核对最新标签、产品 SHA 和官网图标来源，更新 release.json。build.py 校验标签、构建号、图标与采集源码。目标版本的 crates、Swift 宿主、键位模块、词库与依赖锁文件必须与采集工作树一致，避免新版界面冒充旧版。
2. capture.sh 编译同版本的 Rust FFI 和原生 Swift 视图。main.swift 通过临时根初始化 ime-config，用核心词库和混合输入逐键处理 n、i、6，采集 NSTextView 标记文字、候选窗、上屏结果。默认不显示学习区，单独开启后核对「悄」的 NIEG。练习窗口在独立进度下翻到「禾」，向原生作答控件输入 T，判分通过才保存反馈。采集不显示窗口、不发全局按键、不切换输入源。
3. 这是原生状态回放。使用深色外观，编辑区域与候选窗独立采集后排版，按键、标题和提示是视频注解。未录制第三方应用的 IMK 会话，不以剪辑间隔展示输入延迟。不同配置、学习词库及系统外观会影响实际显示。
4. 调整 src/story.json、src/index.tsx、src/Night.tsx 和 build.py 中的字幕与时间。样片核对候选顺序和「今晚，想见你」上屏。主片检查学习区与练习判分，竖版检查候选行和圆角图标，发布前复核全片、音轨和授权。
5. out/lampyris-* 包括 MP4、SRT、封面、联系表和 JSON。out 下短文件名为静音中间片。make video-clean 只删除 out 和 public。不要提交产物、缓存、字体或录屏。手动工作流仅保存静音制品 7 天，不发布。

## 配乐

本次由 Sound 生成原创器乐，校验值见 release.json。原始 theme.wav 与续作文件保存在本机 video/.cache 下，不入库。换机需单独复制 theme.wav 到相同路径。缺少配乐时输出静音版，清单 sound 为 false。校验不符时停止。主片使用连续 45 秒，短片取前 15 秒，均作淡入淡出，目标 −19 LUFS。未配置远端音频存储。
