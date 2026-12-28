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

## 文字与色彩

开场和隐私主句使用宋体，品牌名与操作提示使用系统黑体，键位及编码用等宽字。横竖版与实录边框共用 src/index.tsx 中的排版定义。正文玉白 #eef7f2、重点薄荷绿 #8ce4c3 取自官网暗色主题，次要说明用灰绿 #c4dbd4。暖色保留给光标和夜景。只用本机字体，缺少宋体时回退至系统黑体。复核竖版断行、片尾网址和实录下沿字幕，不改应用画面中的原生文字。

## 更新

演示例句统一在 src/example.json 维护。开场、候选与练习文案见 src/story.json。更换例句后需复核光标与提示位置，更新实录；合成时检查原片清单中的例句校验值。

1. 核对最新标签、产品 SHA 和官网图标来源，更新 release.json。build.py 校验标签、构建号、图标与采集源码。目标版本的 crates、Swift 宿主、键位模块、词库与依赖锁文件必须与采集工作树一致，避免新版界面冒充旧版。
2. capture.sh 编译同版本的 Rust FFI 和原生 Swift 视图。main.swift 通过临时根初始化 ime-config，用核心词库和混合输入逐键处理 n、i、6，采集 NSTextView 标记文字、候选窗、上屏结果。默认不显示学习区，单独开启后核对「悄」的 NIEG。练习窗口在独立进度下翻到「禾」，向原生作答控件输入 T，判分通过才保存反馈。采集不显示窗口、不发全局按键、不切换输入源。
3. 这是原生状态回放。使用深色外观，编辑区域与候选窗独立采集后排版，按键、标题和提示是视频注解。未录制第三方应用的 IMK 会话，不以剪辑间隔展示输入延迟。不同配置、学习词库及系统外观会影响实际显示。
4. 调整 src/story.json、src/index.tsx、src/Night.tsx 和 build.py 中的字幕与时间。样片核对候选顺序和「谢谢你」上屏。主片检查学习区与练习判分，竖版检查候选行和圆角图标，发布前复核全片、音轨和授权。
5. out/lampyris-* 包括 MP4、SRT、封面、联系表和 JSON。out 下短文件名为静音中间片。make video-clean 只删除 out 和 public。不要提交产物、缓存、字体或录屏。手动工作流仅保存静音制品 7 天，不发布。

## 配乐

本次由 Sound 生成原创器乐，校验值见 release.json。原始 theme.wav 与续作文件保存在本机 video/.cache 下，不入库。换机需单独复制 theme.wav 到相同路径。缺少配乐时输出静音版，清单 sound 为 false。校验不符时停止。主片使用连续 45 秒，短片取前 15 秒，均作淡入淡出，目标 −19 LUFS。未配置远端音频存储。

## 文本编辑连续实录（可选，ADR-436）

只在本地交互式执行，不进入 video-all 和 CI。需 macOS 15 及以上、屏幕录制与辅助功能授权、可容纳 960×540 文稿的主屏、已安装并启用目标标签的萤火虫。使用实际配置和个人词库，正常学习可能写入词库。演示要求混输、中文标点与学习区开启。不要在有私密候选、其他输入探针或有人同时使用键鼠时录制。

1. 确认文本编辑未运行，执行 `make video-record`。约 15 秒内让文稿保持前台。通过临时 RTF 预填「谢谢」，逐键投递 n、i、6 和英文句点，检查结果「谢谢你。」。录制期间只包含文本编辑和输入法进程在文稿区域的影像，无系统声音或麦克风。失焦、宿主版本不符或上屏不符时停止。临时文件在 .cache/take.*，失败的片段也可能保留在本机。
2. 复看 out/lampyris-版本-TextEdit.mp4，确认原片前 9 秒内出现完整候选、学习区、第六项「你」和中文句号，无个人信息。重录会替换该版本的原片与校验清单。若不符合，勿合成或发布。
3. 准备同版 Promo.mp4 及清单（如缺失先 make video-render）。执行 `make video-live`，输出独立 Live.mp4。将实录前 9 秒按原速置于第 4 至 13 秒，保留原配乐与其余镜头。其余界面采用上文的原生状态回放。换机复用须单独备份原片和同名 JSON，video-clean 会删除 out。

## 两片交付（ADR-439）

- `make video-brand` 单独生成 19 秒横版 Brand（混输、学练、离线隐私各 5 秒，品牌落款 4 秒，无网址及平台），配乐沿用本机 theme.wav。适合首次介绍产品。传统 Promo、Live、Demo 和 Short 保留，不自动触发指南录屏。
- Guide 是独立的轻配乐实机教学片。脚本在 src/guide.json，每行依次为章节、键位、提示和按键步骤（探针键名、按完等待毫秒）。仅在确认可以独占键鼠后执行。实际时长随系统响应变化。

1. 沿用实录权限与独立文稿条件，主屏可用区域至少 1280×720，鼠标在主屏，关闭已有符号和练习窗口。确认默认快捷键、文本编辑中文输入、混合模式、半角、简体、中文标点及字根练习页。录制会学习本地词频，符号历史可能变化。
2. `make video-guide-record` 依次循环模式、切换中英文、全半角、繁简和标点，切换学习区两次，选择符号，回车插入并按 Esc 关闭面板，最后打开练习页。录制时勿操作键鼠。中断后核对上述设置、学习区与窗口，脚本不直接改写配置。
3. 复看 out 下 GuideTake.mp4，核实每个快捷键对应反馈、符号插入、练习内容、无裁切和无私人信息。时间、校验清单与原片一起保留。任何一项不符先修正重录。
4. `make video-guide` 输出同版 Guide.mp4（原速，含八个章节）、SRT 与清单。键位与说明位于文稿外，依据实录时间切换。脚本、时间或版本不匹配会拒绝合成。不要在备份前运行 video-clean。

用 `make video-guide-preview` 可离线查看八章键帽与提示，每章 3 秒，输出 out/GuidePreview.mp4，中央留给实录。组合键同时按下，Shift 单独轻按。

品牌片首帧直接呈现首句与完整夜景。指南以宋体品牌名、苹方章节名与说明、等宽章节序号区分信息层级。macOS 已安装 Chrome 时通过 chrome-cpu.sh 禁用 GPU 栅格化，避免偶发的画面平铺。Brand 和 GuideFrame 输出后自动检查每帧月亮区域和相邻帧亮度变化，少量异常时按原时间点单线程重渲染对应区间，合成后再全片检查。复检仍异常或异常帧过多时停止并报告从零开始的帧号。若调整夜景构图或加入硬切，需复核 check-night.py 的采样位置与阈值。

## 媒体发行（ADR-441）

指南使用同一份 45 秒主题音乐，两段之间交叉淡化 3 秒，目标 −24 LUFS。缺少配乐时新生成的指南静音。已有指南用 `make video-guide-audio` 单独更新音轨，保留画面和章节。原曲长度变化时复核衔接。

1. 媒体版本只改 release.json 的 media 字段，依次使用 media-v1、media-v2 等。发布前核对产品版本、画面隐私、字幕、音轨及配乐使用权。
2. 运行 `make video-media` 仅在本地 out/媒体标签 备齐 Lampyris-Brand.mp4 和 Lampyris-Guide.mp4。禁止上传整个目录、原片、个人练习记录、配乐源文件或缓存。视频不进入 Git 或 LFS。
3. 仅在获准公开后，从仓库根目录运行 `(cd video && python3 media.py --publish)`。创建独立 Release，标签指向远端 main，不替换已有标签，不标记为 Latest。下载路径为 `https://github.com/EasyIndie/EasyInputMethod/releases/download/<媒体标签>/<文件名>`。发布后复核两个附件摘要及产品 Latest 和 appcast 入口。

官网部署时从 media 指定的 Release 读取两部 MP4，只放进 Pages 临时产物。更新发行后在 main 上手动运行 Pages，核对官网 #brand-film 和 #guide-film 两个入口。README 复用这两个地址。调整片长后同步两处时长提示。
