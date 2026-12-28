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

## 文本编辑连续实录（可选，ADR-436）

只在本地交互式执行，不进入 video-all 和 CI。需 macOS 15 及以上、屏幕录制与辅助功能授权、可容纳 960×540 文稿的主屏、已安装并启用目标标签的萤火虫。使用实际配置和个人词库，正常学习可能写入词库。演示要求混输、中文标点与学习区开启。不要在有私密候选、其他输入探针或有人同时使用键鼠时录制。

1. 确认文本编辑未运行，执行 `make video-record`。约 15 秒内让文稿保持前台。通过临时 RTF 提供上下文，逐键投递 n、i、6 和英文句点，检查结果「今晚，想见你。」。录制期间只包含文本编辑和输入法进程在文稿区域的影像，无系统声音或麦克风。失焦、宿主版本不符或上屏不符时停止。临时文件在 .cache/take.*，失败的片段也可能保留在本机。
2. 复看 out/lampyris-版本-TextEdit.mp4，确认原片前 9 秒内出现完整候选、学习区、第六项「你」和中文句号，无个人信息。重录会替换该版本的原片与校验清单。若不符合，勿合成或发布。
3. 准备同版 Promo.mp4 及清单（如缺失先 make video-render）。执行 `make video-live`，输出独立 Live.mp4。将实录前 9 秒按原速置于第 4 至 13 秒，保留原配乐与其余镜头。其余界面采用上文的原生状态回放。换机复用须单独备份原片和同名 JSON，video-clean 会删除 out。
