#!/usr/bin/env bash
# 萤火虫输入法 — 静态隐私门禁（不做进程外联/抓包验证）。
#
# 两重检查：
#   1) 源码级：核心 crate 的 Cargo.toml 是否依赖已知网络/遥测库；
#   2) 产物级：Cargo 实际目标目录下的本项目程序、动态库是否含已知未定义网络符号。
#
# 退出码：0 = 上述静态检查通过（--require-artifacts 要求实际扫描产物），1 = 断言失败。
# 最终候选仍需单独记录宿主进程动态外联核验（docs/隐私与安全.md §4）。
# 见 AGENTS.md 铁律 1、docs/隐私与安全.md。

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

CORE_CRATES=(ime-core ime-table ime-pinyin ime-dict ime-config)
NET_CRATES='reqwest|hyper|ureq|isahc|curl|surf|awc|tonic|sentry|opentelemetry|mixpanel'
NET_SYMBOLS='socket$|connect$|getaddrinfo|gethostbyname|getnameinfo|sendto$|recvfrom$|inet_addr|inet_pton|curl_easy|SSL_connect'

fail=0

echo "▶ 1/2 源码级检查：核心 crate 依赖"
if [ ! -f Cargo.toml ]; then
  echo "  ℹ️  尚无 Cargo workspace（P1-M0 创建），跳过。"
else
  for c in "${CORE_CRATES[@]}"; do
    manifest="crates/$c/Cargo.toml"
    [ -f "$manifest" ] || continue
    if grep -Eq "$NET_CRATES" "$manifest"; then
      echo "  ❌ $manifest 依赖了网络/遥测库："
      grep -En "$NET_CRATES" "$manifest" | sed 's/^/     /'
      fail=1
    else
      echo "  ✅ $c"
    fi
  done
fi

echo "▶ 2/2 产物级检查：符号表"
if [ -f Cargo.toml ]; then
  python3 - "$NET_SYMBOLS" "${1:-}" <<'PY'
import json, pathlib, re, subprocess, sys

manifest = json.loads(subprocess.check_output(
    ["cargo", "metadata", "--format-version", "1", "--offline", "--no-deps"]))
root = pathlib.Path(manifest["target_directory"])
names = set()
for package in manifest["packages"]:
    if package["id"] not in manifest["workspace_members"]:
        continue
    for target in package["targets"]:
        name = target["name"]
        if "bin" in target["kind"]:
            names.add(name)
        if "cdylib" in target["kind"]:
            names.update(("lib" + name + ".dylib", "lib" + name + ".so"))

# Cargo test also produces the FFI library in deps. Avoid following arbitrary
# links into build scripts and third-party tools. Count hard links only once.
seen = set()
for profile in ("debug", "release"):
    for directory in (root / profile, root / profile / "deps"):
        for name in sorted(names):
            path = directory / name
            if not path.is_file():
                continue
            stat = path.stat()
            identity = stat.st_dev, stat.st_ino
            if identity in seen:
                continue
            try:
                symbols = subprocess.check_output(["nm", "-u", path], text=True)
            except (OSError, subprocess.CalledProcessError) as exc:
                sys.exit(f"❌ 无法读取符号表 {path}，{exc}")
            seen.add(identity)
            for line in symbols.splitlines():
                if re.search(sys.argv[1], line.split("@", 1)[0]):
                    sys.exit(f"❌ 发现网络符号 {path} {line.strip()}")
if not seen:
    if sys.argv[2] == "--require-artifacts":
        sys.exit(f"❌ 严格检查未找到工作区可执行文件或动态库 {root}")
    print("  SKIP 尚无工作区产物，未检查符号表")
else:
    print(f"  已检查 {len(seen)} 个工作区产物。")
PY
fi
if [ "$fail" -eq 0 ]; then
  echo "✅ 以上已执行的静态检查通过；未执行最终候选的进程外联核验。"
else
  echo "❌ 隐私断言失败：见上方条目（AGENTS.md 铁律 1）。"
  exit 1
fi
