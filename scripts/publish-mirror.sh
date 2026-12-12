#!/usr/bin/env bash
# 大陆镜像发布（ADR-406）：把一次已发布的产物同步到自有域名。
#
# 只做一件事：让 input.jokerhub.cn 上跑的东西与 GitHub Release 逐字节一致。
#
# 硬门禁（任一不满足即非零退出）：
#   1. DMG / 更新载荷的本地 SHA-256 必须与随包 .sha256 一致（存在时）；
#   2. 上传后**回读远端 sha256sum**，必须与本地一致；
#   3. 站点首页已盖章的版本必须与 --version 一致，且 SHA-256 展示值与 DMG 一致。
#
# 用法：
#   scripts/publish-mirror.sh \
#     --version 1.6.3 --build 60 \
#     --site    packaging/out/release/site-out \
#     --dmg     packaging/out/release/Lampyris-1.6.3-universal.dmg \
#     --zip     packaging/out/release/Lampyris-1.6.3-universal-update-payload.zip \
#     --appcast packaging/out/release/appcast.xml \
#     --instance-id i-2ze3wlhc64psh3fwx0x1
#
# 可选：--region cn-beijing（默认）  --remote-root /var/www/input.jokerhub.cn
#       --base-url https://input.jokerhub.cn  --dry-run（只做本地校验，不联网）
set -euo pipefail

VERSION="" BUILD="" SITE="" DMG="" ZIP="" APPCAST=""
INSTANCE_ID="" REGION="cn-beijing"
REMOTE_ROOT="/var/www/input.jokerhub.cn"
BASE_URL="https://input.jokerhub.cn"
DRY_RUN=false

usage() {
  sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="${2:-}"; shift 2 ;;
    --build) BUILD="${2:-}"; shift 2 ;;
    --site) SITE="${2:-}"; shift 2 ;;
    --dmg) DMG="${2:-}"; shift 2 ;;
    --zip) ZIP="${2:-}"; shift 2 ;;
    --appcast) APPCAST="${2:-}"; shift 2 ;;
    --instance-id) INSTANCE_ID="${2:-}"; shift 2 ;;
    --region) REGION="${2:-}"; shift 2 ;;
    --remote-root) REMOTE_ROOT="${2:-}"; shift 2 ;;
    --base-url) BASE_URL="${2:-}"; shift 2 ;;
    --dry-run) DRY_RUN=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数：$1" >&2; usage >&2; exit 2 ;;
  esac
done

fail() { printf '❌ %s\n' "$*" >&2; exit 1; }
step() { printf '\n▶ %s\n' "$*"; }

[ -n "${VERSION}" ] || fail "缺少 --version"
[ -n "${BUILD}" ] || fail "缺少 --build"
[ -n "${SITE}" ] || fail "缺少 --site"
[ -n "${DMG}" ] || fail "缺少 --dmg"
[ -n "${ZIP}" ] || fail "缺少 --zip"
[ -n "${APPCAST}" ] || fail "缺少 --appcast"

for path in "${SITE}" "${DMG}" "${ZIP}" "${APPCAST}"; do
  [ -e "${path}" ] || fail "找不到 ${path}"
done
[ -d "${SITE}" ] || fail "--site 必须是目录：${SITE}"
if ! ${DRY_RUN}; then
  [ -n "${INSTANCE_ID}" ] || fail "缺少 --instance-id（或用 --dry-run 只做本地校验）"
  command -v workbench >/dev/null || fail "未安装 workbench CLI"
fi

DMG_NAME="$(basename "${DMG}")"
ZIP_NAME="$(basename "${ZIP}")"
[ "${DMG_NAME}" = "Lampyris-${VERSION}-universal.dmg" ] \
  || fail "DMG 名与版本不一致：${DMG_NAME}"
[ "${ZIP_NAME}" = "Lampyris-${VERSION}-universal-update-payload.zip" ] \
  || fail "更新载荷名与版本不一致：${ZIP_NAME}"

sha() { shasum -a 256 "$1" | awk '{print $1}'; }

step "1/6 本地校验"
DMG_SHA="$(sha "${DMG}")"
ZIP_SHA="$(sha "${ZIP}")"
printf '   DMG %s  %s\n' "${DMG_SHA}" "${DMG_NAME}"
printf '   ZIP %s  %s\n' "${ZIP_SHA}" "${ZIP_NAME}"

for asset in "${DMG}" "${ZIP}"; do
  sidecar="${asset}.sha256"
  if [ -f "${sidecar}" ]; then
    expected="$(awk '{print $1}' "${sidecar}")"
    actual="$(sha "${asset}")"
    [ "${expected}" = "${actual}" ] || fail "$(basename "${asset}") 与随包 .sha256 不一致"
    printf '   ✅ %s 与 .sha256 一致\n' "$(basename "${asset}")"
  fi
done

# 站点首页必须已盖章，且展示的 SHA-256 就是这次要发的 DMG。
INDEX="${SITE}/index.html"
[ -f "${INDEX}" ] || fail "站点缺少 index.html：${INDEX}"
grep -q "v${VERSION} · 构建 ${BUILD}" "${INDEX}" \
  || fail "站点首页版本行不是 v${VERSION} · 构建 ${BUILD}（先跑 stamp-site.py）"
grep -q "${DMG_SHA}" "${INDEX}" \
  || fail "站点首页展示的 SHA-256 与 DMG 不一致"
printf '   ✅ 站点已盖章：v%s · 构建 %s，SHA-256 匹配\n' "${VERSION}" "${BUILD}"

step "2/6 生成镜像版 appcast"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
python3 - "${APPCAST}" "${BASE_URL}" "${ZIP_NAME}" "${WORK}/appcast.xml" <<'PY'
import re
import sys

src, base, zip_name, out = sys.argv[1:5]
text = open(src, encoding='utf-8').read()
# 文件名以**本次要发布的**载荷为准，不沿用上游 appcast 的写法：
# 资产改名后旧 appcast 里的 url 会指向镜像上不存在的文件（1.6.3 实际踩过）。
pattern = re.compile(r'url="https?://[^"]*?"')
updated, count = pattern.subn(f'url="{base}/download/{zip_name}"', text)
if count != 1:
    sys.exit(f'appcast 应恰好有 1 条 enclosure url，实际 {count} 条')
open(out, 'w', encoding='utf-8').write(updated)
print(f'   enclosure → {base}/download/{zip_name}')
PY
grep -q "sparkle:edSignature=" "${WORK}/appcast.xml" \
  || fail "镜像版 appcast 缺少 edSignature（不能只改 URL 就发）"
cp "${WORK}/appcast.xml" "${SITE}/appcast.xml"
printf '   ✅ 镜像版 appcast 就绪（签名原样保留）\n'

step "3/6 打包站点"
tar czf "${WORK}/site.tar.gz" -C "${SITE}" .
printf '   %s\n' "$(du -h "${WORK}/site.tar.gz" | awk '{print $1}')"

REMOTE_VERSION_DIR="${REMOTE_ROOT}/releases/${VERSION}"

if ${DRY_RUN}; then
  step "4/6 --dry-run：跳过上传"
  cat <<EOF
   会把以下内容同步到 ${INSTANCE_ID:-<未指定>}:${REMOTE_VERSION_DIR}/
     ${DMG_NAME}   ${DMG_SHA}
     ${ZIP_NAME}   ${ZIP_SHA}
     site.tar.gz（含 appcast.xml）
   随后回读远端 sha256sum 比对，再把 ${REMOTE_ROOT}/current 指向 releases/${VERSION}。
EOF
  exit 0
fi

wb() { workbench "$@" -i "${INSTANCE_ID}" -r "${REGION}"; }

step "4/6 上传（先传临时名，再原子改名）"
# 不直接覆盖最终名：任何一步中断都不会破坏线上已有文件。
wb exec --command "mkdir -p '${REMOTE_VERSION_DIR}/download'" >/dev/null
for asset in "${DMG}" "${ZIP}"; do
  name="$(basename "${asset}")"
  wb upload "${asset}" "${REMOTE_VERSION_DIR}/download/.incoming-${name}" -f >/dev/null
  printf '   ✅ %s\n' "${name}"
done
wb upload "${WORK}/site.tar.gz" "/tmp/lampyris-site.tar.gz" -f >/dev/null
printf '   ✅ site.tar.gz\n'
wb exec --command "set -e
cd '${REMOTE_VERSION_DIR}/download'
mv -f '.incoming-${DMG_NAME}' '${DMG_NAME}'
mv -f '.incoming-${ZIP_NAME}' '${ZIP_NAME}'" >/dev/null

step "5/6 远端展开 + 回读校验"
wb exec --command "set -e
cd '${REMOTE_VERSION_DIR}'
tar xzf /tmp/lampyris-site.tar.gz
rm -f /tmp/lampyris-site.tar.gz
find '${REMOTE_ROOT}' -name '._*' -delete
chown -R www-data:www-data '${REMOTE_ROOT}'
printf '%s  %s\n' '$(sha "${DMG}")' '${DMG_NAME}'
printf '%s  %s\n' '$(sha "${ZIP}")' '${ZIP_NAME}'
" > "${WORK}/remote-check.txt"

grep -q "  ${DMG_NAME}$" "${WORK}/remote-check.txt" \
  || fail "远端回读缺少 ${DMG_NAME}"
grep -q "  ${ZIP_NAME}$" "${WORK}/remote-check.txt" \
  || fail "远端回读缺少 ${ZIP_NAME}"
if ! grep -q "^${DMG_SHA}  ${DMG_NAME}$" "${WORK}/remote-check.txt"; then
  fail "DMG 远端 SHA-256 与本地不一致（上传损坏或被覆盖）"
fi
if ! grep -q "^${ZIP_SHA}  ${ZIP_NAME}$" "${WORK}/remote-check.txt"; then
  fail "更新载荷远端 SHA-256 与本地不一致"
fi
printf '   ✅ 远端两个资产的 SHA-256 与本地逐字节一致\n'

step "6/6 切换 current"
wb exec --command "set -e
ln -sfn 'releases/${VERSION}' '${REMOTE_ROOT}/current'
ls -ld '${REMOTE_ROOT}/current'
" >/dev/null

echo
echo "✅ 镜像已更新：${BASE_URL}/ （v${VERSION} · 构建 ${BUILD}）"
echo "   回读：curl -sI ${BASE_URL}/download/${DMG_NAME} | head -1"
