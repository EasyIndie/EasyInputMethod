# 萤火虫输入法 — 规范命令
# 用法: make help
SHELL := /bin/bash
CARGO ?= cargo
CLEAN ?= ./scripts/check-clean.sh   # 零诊断门禁：见 docs/开发工作流.md §4
# 离线回归/本地验收需要 Python ≥3.11（tomllib）；macOS 13 自带的 python3 是 3.9，所以优先挑新版（报告200）。
PYTHON ?= $(shell for p in python3.13 python3.12 python3.11 python3; do command -v $$p >/dev/null 2>&1 && { echo $$p; break; }; done)
FUZZ_SECONDS ?= 30

.PHONY: help verify fast fmt fmt-check lint test deny verify-no-network fuzz clean check-workspace usage-report macos-preview macos-dev macos-imk-dev macos-offline-tests macos-local-acceptance macos-probe-build macos-auto-acceptance macos-acceptance-full acceptance-evidence macos-soak macos-multi-display macos-ui-contrast macos-ui-snapshots macos-clean-install macos-fast-reinstall macos-installer-build wubi86-standard wubi86-package handoff hooks

macos-offline-tests: ## 执行 macOS/分发全部离线 Python 回归（不操作桌面）
	PYTHONDONTWRITEBYTECODE=1 $(PYTHON) platforms/macos/tests/run-offline-tests.py

macos-local-acceptance: ## 已废弃的入口别名：等于 macos-offline-tests（报告230 合并两套 runner）
	@echo "⚠️  macos-local-acceptance 已在报告230 废弃：它和离线回归跑同一批测试，且契约早已过期。"
	@echo "    现在统一用 make macos-offline-tests（单一 runner、可并行：JOBS=N）。"
	@$(MAKE) --no-print-directory macos-offline-tests

wubi86-standard: ## 生成 LWS-86 数据包并自检（ADR-381）
	$(PYTHON) tools/wubi86-std-bundle.py --out build/wubi86-std-1.0
	$(PYTHON) tools/wubi86-std-check.py --bundle build/wubi86-std-1.0 --level L4

wubi86-package: wubi86-standard ## 打包成可复现的发布资产（zip + sha256）并做独立实现验证
	$(PYTHON) tools/wubi86-std-package.py --bundle build/wubi86-std-1.0 --out packaging/out/release
	rm -rf build/lws86-impl && $(PYTHON) tools/lws86-reference-impl.py --bundle build/wubi86-std-1.0 --out build/lws86-impl
	$(PYTHON) tools/wubi86-std-check.py --bundle build/wubi86-std-1.0 --impl build/lws86-impl --level L4

macos-probe-build: ## 构建 macOS 实机探针（tools/macos-probe/bin，不安装）
	$(MAKE) -C tools/macos-probe

macos-auto-acceptance: macos-probe-build ## 一键自动验收：热键/上屏 + 五客户端 + 键入延迟/内存/零外联（报告191；FAST=1 约省一半时间）
	OUT=$(or $(OUT),/tmp/lampyris-acceptance-$$(date -u +%Y%m%dT%H%M%SZ)) ROUNDS=$(or $(ROUNDS),10) FAST=$(or $(FAST),0) ./tools/macos-probe/acceptance-auto.sh

macos-multi-display: macos-probe-build ## 多屏/缩放/全屏下的候选窗落点（报告202）：逐屏 + 全屏各测一次
	OUT=$(or $(OUT),/tmp/lampyris-multidisplay-$$(date -u +%Y%m%dT%H%M%SZ)) ./tools/macos-probe/multi-display.sh

acceptance-evidence: ## 按产物执行 SHA 查已有验收证据（ADR-293；SHA=<值> 可指定）
	$(PYTHON) scripts/acceptance-evidence.py $(if $(SHA),for $(SHA),current)

.PHONY: macos-probe-config
macos-probe-config:
	$(CLEAN) $(CARGO) build --locked --release -p ime-cli --bin ime-cli

macos-acceptance-full: macos-probe-build macos-probe-config ## 一条命令跑完单机验收（preflight→自动验收→质量样本→内存→汇总；SKIP_MEMORY=1 跳过会重启宿主的一项）
	OUT=$(or $(OUT),/tmp/lampyris-acceptance-full-$$(date -u +%Y%m%dT%H%M%SZ)) SKIP_MEMORY=$(or $(SKIP_MEMORY),0) ./tools/macos-probe/acceptance-full.sh

macos-soak: macos-probe-build macos-probe-config ## 私有根久用验收，连续键入 MINUTES 分钟，核对外联、内存、延迟和词库重启持久化
	MINUTES=$(or $(MINUTES),5) OUT="$(or $(OUT),/tmp/lampyris-soak-$$(date -u +%Y%m%dT%H%M%SZ))" ./tools/macos-probe/soak-session.sh

macos-ui-snapshots: ## 离屏渲染候选/关于/设置/诊断面板（亮/暗），几秒看 UI 改动，不操作桌面
	./scripts/ui-snapshots.sh

macos-ui-contrast: ## 离屏快照 + 对比度判定（IT-22 机器可判部分，报告197）
	./scripts/ui-snapshots.sh
	python3 tools/macos-probe/contrast-report.py

macos-clean-install: ## 登录后一条命令全新安装（先切 ABC、移除输入源、注销；APP=<bundle 路径>）
	./scripts/clean-install.sh --app "$(APP)" $(ARGS)

macos-fast-reinstall: ## 本地迭代换包（不注销；输入源已移除 + 宿主空闲；APP=<bundle 路径> [ARGS=--stop-host]）
	./scripts/macos-fast-reinstall.sh --app "$(APP)" $(ARGS)

handoff: ## 采集交接状态（只读；SCENARIO=compact|session|agent|device，PROMPT=1 出提示词骨架）
	./scripts/handoff-status.sh $(if $(SCENARIO),--for=$(SCENARIO)) $(if $(PROMPT),--prompt)

macos-imk-dev: ## 固定IMK开发身份：ACTION=init|root|install APP=<签名包> [ARGS=--stop-host]
	python3 scripts/macos-imk-dev.py $(or $(ACTION),root) $(if $(APP),--app "$(APP)") $(ARGS)

macos-dev: ## 重建并启动隔离验收窗口（私有配置/词库与正式菜单组件）
	./platforms/macos/tests/run-panel-acceptance.sh --interactive

macos-preview: ## 历史调试窗口（使用真实配置；日常迭代推荐 macos-dev）
	./platforms/macos/dev-preview.sh

help: ## 列出所有命令
	@grep -hE '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}'

check-workspace: ## 内部：确认 workspace 已存在（不存在则报错退出）
	@test -f Cargo.toml || { \
		echo "ℹ️  尚无 Cargo workspace（将在 P1-M0 创建）。当前处于文档阶段。"; \
		exit 1; }

fmt: check-workspace ## 格式化代码
	$(CARGO) fmt --all

fmt-check: check-workspace ## 检查格式（不改动）
	$(CARGO) fmt --all -- --check

lint: check-workspace ## Clippy（warnings 视为错误；零诊断门禁）
	$(CLEAN) $(CARGO) clippy --workspace --all-targets -- -D warnings

test: check-workspace ## 运行全部测试（零诊断门禁）
	$(CLEAN) $(CARGO) test --workspace

fast: check-workspace ## 内环快检（fmt-check + clippy + test；不含依赖/隐私断言）
	$(CARGO) fmt --all -- --check
	$(CLEAN) $(CARGO) clippy --workspace --all-targets -- -D warnings
	$(CLEAN) $(CARGO) test --workspace

hooks: ## 安装本地 git hooks（pre-push 自动跑 make verify）
	./scripts/install-hooks.sh

deny: check-workspace ## 依赖许可 / 漏洞 / 重复依赖检查（零诊断门禁）
	$(CLEAN) $(CARGO) deny check

bootstrap: ## 安装开发依赖（版本固定，见 MVP 审计 SEC-07）
	./scripts/install-cargo-deny.sh
	cargo install cargo-fuzz --version 0.13.2 --locked

EVAL_SAMPLES ?= tools/eval/samples.tsv
EVAL_TABLE ?= data/generated/wubi86-core.tsv
EVAL_JSON ?= tools/eval/last-run.json

verify-no-network: ## 静态扫描已知网络依赖/符号（不代替最终包动态外联核验）
	./scripts/verify-no-network.sh

eval-candidates: ## 候选排序评测（样本集对比；写 tools/eval/last-run.json）
	$(CLEAN) $(CARGO) run -q -p ime-cli --bin ime-eval -- \
		--samples $(EVAL_SAMPLES) --table $(EVAL_TABLE) --json $(EVAL_JSON)

usage-report: ## 汇总用量/成本（纯本地，不花 token）
	./scripts/usage-report.sh

# verify 是提交前唯一入口：文档阶段只跑隐私断言；编码阶段跑全套。
verify: ## 提交前全量验证（文档阶段只跑隐私断言）
	@if [ -f Cargo.toml ]; then \
		set -e; \
		$(CARGO) fmt --all -- --check; \
		$(CLEAN) $(CARGO) clippy --workspace --all-targets -- -D warnings; \
		$(CLEAN) $(CARGO) test --workspace; \
		if command -v cargo-deny >/dev/null 2>&1; then \
			$(CLEAN) $(CARGO) deny check; \
		elif [ "$${ALLOW_MISSING_DENY:-}" = "1" ]; then \
			echo "⚠️  降级：cargo-deny 未安装，已跳过依赖/许可审计 —— 此结果不可提交（先 make bootstrap）" >&2; \
		else \
			echo "❌ cargo-deny 未安装，无法完成依赖/许可审计。请运行 make bootstrap；如仅作本地探查可 ALLOW_MISSING_DENY=1 make verify" >&2; \
			exit 1; \
		fi; \
		./scripts/verify-no-network.sh --require-artifacts; \
		echo "✅ make verify 全部通过（编码阶段）"; \
	else \
		echo "ℹ️  文档阶段：编译类检查跳过，仅运行隐私断言。"; \
		$(MAKE) verify-no-network; \
	fi

fuzz: check-workspace ## 解析器 fuzz（需 nightly + cargo-fuzz；FUZZ_SECONDS 可调）
	$(CARGO) +nightly fuzz run dict_parser -- -max_total_time=$(FUZZ_SECONDS)
	$(CARGO) +nightly fuzz run table_parser -- -max_total_time=$(FUZZ_SECONDS)
	$(CARGO) +nightly fuzz run pinyin_parser -- -max_total_time=$(FUZZ_SECONDS)

clean: ## 清理构建产物
	$(CARGO) clean || true

.PHONY: macos-updater-tests macos-updater-build macos-installcore-tests
macos-updater-tests: ## 独立更新检查离线安全/严格并发回归（不请求feed）
	python3 platforms/macos/Updater/verify-vendor.py
	cargo build --locked --release -p ime-ffi
	$(CLEAN) swift test --package-path platforms/macos/Updater --scratch-path platforms/macos/build/updater-tests -Xswiftc -warnings-as-errors -Xswiftc -strict-concurrency=complete -Xswiftc -I$(PWD)/crates/ime-ffi/include -Xlinker $(PWD)/target/release/libime_ffi.a
	$(MAKE) macos-installcore-tests

macos-installcore-tests: ## 共享安装核心（ADR-295）的严格并发/替换回滚回归
	$(CLEAN) swift test --package-path platforms/macos/InstallCore --scratch-path platforms/macos/build/installcore-tests -Xswiftc -warnings-as-errors -Xswiftc -strict-concurrency=complete

macos-updater-build: ## 构建默认关闭的独立更新检查程序（不安装、不联网）
	cargo build --locked --release -p ime-ffi
	$(CLEAN) python3 platforms/macos/Updater/build.py

macos-installer-build: ## 构建 DMG 图形安装器/卸载器（不安装、不联网）
	$(CLEAN) python3 platforms/macos/Installer/build.py
	$(CLEAN) python3 platforms/macos/Uninstaller/build.py

VIDEO_TARGETS := video-setup video-preview video-check video-render video-demo video-short video-all video-clean video-record video-live video-brand video-guide-record video-guide video-guide-preview video-guide-audio video-media
.PHONY: $(VIDEO_TARGETS)
$(VIDEO_TARGETS):
	$(MAKE) -C video $(@:video-%=%)

.PHONY: benchmark benchmark-packages benchmark-build benchmark-test benchmark-report
benchmark-report:
	python3 tools/render-benchmark.py
	python3 tools/render-benchmark.py --check

benchmark-build:
	cargo build --release --locked -p ime-ffi
	cargo build --release --locked -p ime-cli --bin ime-eval
	mkdir -p benchmark/out
	swiftc -O -warnings-as-errors -I crates/ime-ffi/include benchmark/main.swift target/release/libime_ffi.a -o benchmark/out/engine
benchmark: benchmark-build
	python3 benchmark/suite.py
benchmark-packages: benchmark-build
	python3 benchmark/suite.py --packages
benchmark-test:
	python3 -m unittest discover -s benchmark
