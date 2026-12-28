# 萤火虫宣传片

在 macOS 上准备 Node.js、npm、Google Chrome、FFmpeg（含 ffprobe）、Python 3 和完整 Git 历史。根目录运行：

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

1. 核对最新发布标签、产品 SHA 和官网资源提交，更新 release.json。检查脚本从标签读取构建号，从官网提交提取四项资源到 public，并逐字节比对工作树及标签内报告 343 的两张原图。首次使用或换机需要获取这些提交。未来换图时同步更新 build.py 的证据路径并复核版式，不覆盖历史证据。
2. 对照发布记录复核混输顺序、拆字、练习和隐私。当前使用原生界面截图加动画示意，无桌面录屏。更新 src/story.json 中的秒数和标题、src/index.tsx 内的按键时点与裁切框，以及 build.py 的字幕、配乐时间和封面时间。按 30 fps 计算，混输镜头至少 8 秒。
3. 样片检查 ni 的「悄」与第六项「你」，主片检查 NIEG、禾对应 T、官网地址。检查竖版平移时目标是否在屏内。联系表只能辅助检查，发布前需播放成片并复核授权。
4. out/lampyris-* 包括 MP4、SRT、封面、联系表和 JSON。out 下短文件名为静音中间片。make video-clean 只删除 out 和 public。不要提交产物、缓存、字体或录屏。手动工作流仅保存静音制品 7 天，不发布。

## 配乐

本次由 Sound 生成原创器乐，校验值见 release.json。原始 theme.wav 与续作文件保存在本机 video/.cache 下，不入库。换机需单独复制 theme.wav 到相同路径。缺少配乐时输出静音版，清单 sound 为 false。校验不符时停止。主片在 19 秒开始交叉淡化复用开头，短片取前 15 秒。未配置远端音频存储。
