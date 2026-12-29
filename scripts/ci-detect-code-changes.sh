#!/usr/bin/env bash
# ADR-433：lane 决定 macOS 任务，fuzz 独立累积。兼容旧 code 输出。
set -euo pipefail
lane=docs
fuzz=false
emit() {
  echo "lane=$lane"
  echo "fuzz=$fuzz"
  if [[ $lane == docs && $fuzz == false ]]; then echo code=false; else echo code=true; fi
}
fallback() {
  lane=full
  fuzz=true
  emit
  exit 0
}
case ${GITHUB_EVENT_NAME:-} in
  pull_request|push) base=${GITHUB_BASE_SHA:-} ;;
  *) fallback ;;
esac
[[ $base =~ ^[0-9a-f]{40}$ ]] || fallback
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# 同时检查重命名前后的路径，保留非 ASCII 字符、换行等文件名。
git diff --no-renames --name-only -z "$base" HEAD -- > "$tmp/files" || fallback
[[ -s $tmp/files ]] || fallback

pages_only() {
  local rev
  for rev in "$base" HEAD; do
    git show "$rev:$path" > "$tmp/source" || return 1
    # 仅允许末尾独立的 pages job，若后面还有其他 job 则保守处理。
    awk '/^  pages:$/ { if (pages) exit 1; pages=1; next }
         pages && NF && !/^    / { exit 1 }
         !pages { print }' "$tmp/source" > "$tmp/$rev" || return 1
  done
  # 新增 job 时允许分隔空行。
  diff -B "$tmp/$base" "$tmp/HEAD" >/dev/null
}

while IFS= read -r -d '' path; do
  if [[ $path =~ ^(platforms/[^/]+/tests/|crates/[^/]+/(tests|benches)/) ]]; then
    if [[ $lane == docs ]]; then lane=tooling; fi
    continue
  fi
  case "$path" in
    docs/*|site/*|tools/stamp-site.py|tools/render-benchmark.py|tools/make-favicon.swift|benchmark/*.md|benchmark/comparison.json|packaging/macos/tests/test-site-version.py|.github/workflows/pages.yml) continue ;;
    .github/workflows/release.yml) if pages_only; then continue; fi ;;
    fuzz/*) fuzz=true; continue ;;
    crates/ime-core/*|crates/ime-dict/*|crates/ime-pinyin/*|crates/ime-table/*|Cargo.toml|Cargo.lock|rust-toolchain.toml|.cargo/*) fallback ;;
    platforms/*|crates/*|data/*|deny.toml) lane=full; continue ;;
    tools/*|scripts/*|packaging/*|.github/*|Makefile) ;;
    */*) fallback ;;
    *.md) continue ;;
    *) fallback ;;
  esac
  if [[ $lane == docs ]]; then lane=tooling; fi
done < "$tmp/files"
emit
