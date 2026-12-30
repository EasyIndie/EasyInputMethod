# T-LOOP-05 · 建立练习专用引擎会话

- 状态：完成（2026-12-30，归档）
- 模型建议：DeepSeek flash，按下列步骤执行，跨层或实机结论须凭证据复核
- 批次：B · #432、#429
- 前置：04（编号均指 T-LOOP 系列）
- 目标：从构造开始隔离个人词库。
- 参考：[M2 设计](../../M2学练用.md) §5、[ADR-473/474](../../决策记录.md)。先读 AGENTS、HANDOFF、ROADMAP 和本卡对应章节。

## 步骤

1. 先在私有根复现普通 feed/configure/select/flush 的写入，留阳性对照。补窄 ABI 落地 ADR、ime.h 与导出清单。
2. 在 crates/ime-ffi/src/session.rs 复用加载器实现 §5 的专用构造。逐个检查 ensure_dictionary、learn、组词、flush、词库操作及错误 ABI，练习用途不得变为普通。
3. 补 FFI 回归，输入选项照常生效。只提交接口及测试，交 06 接线。

## 验收

```sh
cargo test -p ime-ffi
make verify
```

普通句柄可学习，练习句柄选词、反复 configure、定时/退出刷盘均无个人词库读写，空指针、坏数据和禁用操作安全。

- 铁律提醒：固定 dev，单卡单目的。设计、协议、行为变化先落 ADR，新数据先登记。只用隔离夹具，不动日用数据。新增 Swift 文件同步检查显式 swiftc 源清单。相关批次收口前串行跑 make macos-offline-tests。
- 禁止：不加全局静音标志、不改 Rust 核心排序、不绕过配置。
- 收尾：按任务索引更新 ROADMAP、HANDOFF 和证据。失败记录恢复点，不用下一卡掩盖本卡问题。
