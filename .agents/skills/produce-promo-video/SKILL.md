---
name: produce-promo-video
description: 按发布标签更新萤火虫宣传片、候选演示和竖版短片，验收字幕与画面。
---

1. 先读 HANDOFF、目标发布记录和 video/README.md，取得标签及对应源码与词库，比较旧版以来的引擎、宿主、词库和隐私变更。
2. 按真实证据核对候选顺序、完整码、字根及下载入口。调整 release.json 和受影响镜头，用隔离原生采集核对默认候选、可选学习区、输入结果和真实判分反馈，禁止伪造响应。
3. 执行 make video-setup、make video-check、make video-demo。核对第 1、6 项及上屏后再 make video-all。
4. 检查横竖版联系表和实际成片，检查中文、裁切、音画、字幕、隐私及 manifest。静音版须明确标注。仅提交源码与清单，按仓库规则验证交接，不自动对外发布。
