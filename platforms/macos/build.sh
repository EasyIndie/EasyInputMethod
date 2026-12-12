#!/usr/bin/env bash
# 萤火虫输入法 · macOS 宿主构建脚本
#
# 纯命令行构建（本机无 Xcode 亦可）：
#   cargo 构建 ime-ffi staticlib → swiftc 编译 Swift 宿主 → 拼装 .app bundle。
#
# 用法：./platforms/macos/build.sh [--strict] [--universal] [--sandbox] [--mas-probe]
#   --strict     发布构建：缺少正式数据文件即失败
#   --universal  同时构建 arm64 + x86_64，lipo 成通用可执行文件
#                （需先：rustup target add aarch64-apple-darwin x86_64-apple-darwin）
#   --sandbox    额外产出一份开启 App Sandbox 的本地原型 LampyrisSandbox.app
#                （ADR-260，仅供商店可行性验证；不安装、不分发）
#   --mas-probe  额外产出一份可跑 `--mas-probe` 的沙盒探针 LampyrisStoreProbe.app
#                （Gate 1 / ADR-402：判定沙盒下输入源能否被 TIS 注册；不安装、不分发）
#   --mas-probe-1b  同上，但改用 1B 档 entitlements（额外申请 ~/Library/Input Methods 写入例外）
#
# 产物：platforms/macos/build/Lampyris.app
#       （--sandbox 时另有 LampyrisSandbox.app；--mas-probe 时另有 LampyrisStoreProbe.app）
#
# ⚠️ 必须是 .app：macOS 13 的 LaunchServices 无法扫描 .inputmethod（实测 -10811）。
# ⚠️ bundle 名与 CFBundleName 用 ASCII（Lampyris）；中文显示名由 InfoPlist.strings 提供。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
BUILD_DIR="${SCRIPT_DIR}/build"
APP_NAME="Lampyris"
APP_DIR="${BUILD_DIR}/${APP_NAME}.app"
EXECUTABLE="Lampyris"

INCLUDE_DIR="${ROOT}/crates/ime-ffi/include"
GENERATED="${ROOT}/data/generated"
STRICT=false
UNIVERSAL=false
SANDBOX=false
MAS_PROBE=false
# Gate 1 探针身份：独立 bundle id / connection / 输入源 ID，绝不沿用网站渠道身份（ADR-284）。
PROBE_ID="${PROBE_ID:-cn.jokerhub.inputmethod.Lampyris.storeprobe}"
PROBE_ENTITLEMENTS_FILE="Lampyris-mas-probe.entitlements"
for arg in "$@"; do
  case "${arg}" in
    --strict) STRICT=true ;;
    --universal) UNIVERSAL=true ;;
    --sandbox) SANDBOX=true ;;
    --mas-probe) MAS_PROBE=true ;;
    --mas-probe-1b) MAS_PROBE=true; PROBE_ENTITLEMENTS_FILE="Lampyris-mas-probe-1b.entitlements" ;;
    *) echo "用法：$0 [--strict] [--universal] [--sandbox] [--mas-probe|--mas-probe-1b]" >&2; exit 2 ;;
  esac
done
SWIFT_DEFINES=()
if ${MAS_PROBE}; then SWIFT_DEFINES+=(-D MAS_PROBE); fi
HOST_ARCH="$(uname -m)"
if ${UNIVERSAL}; then
  ARCHES=(arm64 x86_64)
else
  ARCHES=("${HOST_ARCH}")
fi
if ${STRICT}; then
  for name in wubi86-core.tsv pinyin-chars.tsv pinyin-core.tsv variant-s2t.tsv; do
    [ -s "${GENERATED}/${name}" ] || { echo "发布构建缺少 ${name}" >&2; exit 1; }
  done
fi

echo "▶ 1/5 构建各架构 staticlib + Swift 宿主：${ARCHES[*]}"
INSTALLED_TARGETS="$(rustup target list --installed)"
for arch in "${ARCHES[@]}"; do
  case "$arch" in arm64) triple="aarch64-apple-darwin" ;; *) triple="${arch}-apple-darwin" ;; esac
  if ! printf '%s\n' "$INSTALLED_TARGETS" | grep -Fxq "$triple"; then
    echo "缺少Rust目标${triple}；请先运行：rustup target add ${triple}" >&2
    exit 1
  fi
done
EXE_DIR="${BUILD_DIR}/tmp"
rm -rf "${EXE_DIR}"
mkdir -p "${EXE_DIR}"
build_arch() {
  local arch="$1" lib_dir triple
  local -a target_args=()
  case "${arch}" in
    arm64) triple="aarch64-apple-darwin" ;;
    *) triple="${arch}-apple-darwin" ;;
  esac
  if [ "${arch}" = "${HOST_ARCH}" ] && ! ${UNIVERSAL}; then
    lib_dir="target/release"
  else
    target_args=(--target "${triple}")
    lib_dir="target/${triple}/release"
  fi
  printf '   • %s\n' "${arch}"
  (
    cd "${ROOT}"
    CARGO_ENCODED_RUSTFLAGS="$(python3 "${ROOT}/tools/build-rust-flags.py" "${ROOT}")" \
      cargo build --locked --release ${target_args[@]+"${target_args[@]}"} -p ime-ffi
    if [ ! -f "${lib_dir}/libime_ffi.a" ]; then
      echo "❌ 找不到 staticlib：${lib_dir}/libime_ffi.a" >&2
      echo "   （--universal 需先：rustup target add ${triple}）" >&2
      exit 1
    fi
    swiftc -O -whole-module-optimization -warnings-as-errors \
      ${SWIFT_DEFINES[@]+"${SWIFT_DEFINES[@]}"} \
      -target "${arch}-apple-macosx13.0" \
      -Xlinker -oso_prefix -Xlinker "${ROOT}/" -Xlinker -reproducible -Xlinker -S \
      -file-prefix-map "${ROOT}=/lampyris-src" \
      -module-name Lampyris \
      -I "crates/ime-ffi/include" \
      platforms/macos/Sources/*.swift \
      modules/keymap/Sources/*.swift \
      -Xlinker "${lib_dir}/libime_ffi.a" \
      -Xlinker -dead_strip \
      -framework AppKit \
      -framework InputMethodKit \
      -framework CoreFoundation \
      -o "${EXE_DIR}/Lampyris-${arch}"
    swiftc -O -warnings-as-errors \
      -target "${arch}-apple-macosx13.0" \
      -module-cache-path "${BUILD_DIR}/tmp/module-cache-${arch}" \
      platforms/macos/tools/tis-source.swift \
      -framework Carbon \
      -o "${EXE_DIR}/LampyrisTIS-${arch}"
  )
}
for arch in "${ARCHES[@]}"; do build_arch "${arch}"; done

echo "▶ 2/5 重置 bundle 目录"
rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"
python3 "${ROOT}/tools/macos-build-metadata.py" write "${SCRIPT_DIR}/Info.plist" "${APP_DIR}/Contents/Info.plist"
REPO_ROOT="$(git -C "${ROOT}" rev-parse --show-toplevel 2>/dev/null || true)"
if [ "${REPO_ROOT}" = "${ROOT}" ]; then
  git -C "${ROOT}" rev-parse HEAD > "${APP_DIR}/Contents/Resources/SOURCE-COMMIT"
elif [ -s "${ROOT}/SOURCE-COMMIT" ]; then
  cp "${ROOT}/SOURCE-COMMIT" "${APP_DIR}/Contents/Resources/SOURCE-COMMIT"
else
  echo "无法确定对应源码提交" >&2; exit 1
fi
# PkgInfo：IMK/LaunchServices 期望的 8 字节类型/签名
printf 'APPL????' > "${APP_DIR}/Contents/PkgInfo"
# 图标 + 本地化显示名
cp "${ROOT}/assets/icons/yinghuo-official-app.icns" "${APP_DIR}/Contents/Resources/Lampyris.icns"
cp "${SCRIPT_DIR}/Resources/"*.png "${APP_DIR}/Contents/Resources/"
for lproj in "${SCRIPT_DIR}/Resources/"*.lproj; do
  [ -d "${lproj}" ] || continue
  cp -R "${lproj}" "${APP_DIR}/Contents/Resources/"
done

echo "▶ 3/5 复制数据文件（清单：runtime-resources.txt；缺失的给出复现提示）"
copy_data() {
  local src="$1" name="$2"
  if [ -f "${src}" ]; then
    cp "${src}" "${APP_DIR}/Contents/Resources/${name}"
    printf '   ✅ %s\n' "${name}"
  else
    printf '   ⚠️  缺少 %s（宿主将回退到样本/降级）\n' "${src}"
  fi
}
while read -r relative name; do
  [ -n "${relative}" ] || continue
  case "${relative}" in \#*) continue ;; esac
  copy_data "${ROOT}/${relative}" "${name}"
done < "${SCRIPT_DIR}/runtime-resources.txt"
if [ ! -f "${GENERATED}/pinyin-core.tsv" ]; then
  echo "      （可由 data/sources/fetch-*.sh + 'cargo run -p ime-pinyin --example generate_pinyin' 复现）"
fi

echo "▶ 4/5 合成可执行文件（lipo）"
exe_inputs=()
for arch in "${ARCHES[@]}"; do exe_inputs+=("${EXE_DIR}/Lampyris-${arch}"); done
if [ "${#exe_inputs[@]}" -eq 1 ]; then
  cp "${exe_inputs[0]}" "${APP_DIR}/Contents/MacOS/${EXECUTABLE}"
else
  lipo -create "${exe_inputs[@]}" -output "${APP_DIR}/Contents/MacOS/${EXECUTABLE}"
fi
printf '   架构：%s\n' "$(lipo -archs "${APP_DIR}/Contents/MacOS/${EXECUTABLE}")"
mkdir -p "${APP_DIR}/Contents/Helpers"
if [ "${#ARCHES[@]}" -eq 1 ]; then
  cp "${EXE_DIR}/LampyrisTIS-${ARCHES[0]}" "${APP_DIR}/Contents/Helpers/LampyrisTIS"
else
  lipo -create "${EXE_DIR}"/LampyrisTIS-* -output "${APP_DIR}/Contents/Helpers/LampyrisTIS"
fi
chmod +x "${APP_DIR}/Contents/Helpers/LampyrisTIS"
printf '   输入源 helper：%s\n' "$(lipo -archs "${APP_DIR}/Contents/Helpers/LampyrisTIS")"

# The Rust staticlib contains unused std::net code. Reject network imports in the
# linked host (not just target/ intermediates); check both slices before signing.
for arch in "${ARCHES[@]}"; do
  if ! imports="$(nm -u -arch "${arch}" "${APP_DIR}/Contents/MacOS/${EXECUTABLE}")"; then
    echo "❌ 无法核验 ${arch} 宿主的网络导入" >&2
    exit 1
  fi
  forbidden="$(printf '%s\n' "${imports}" | grep -E '(^|[[:space:]])_(socket|socketpair|connect|getaddrinfo|gethostbyname|getnameinfo|sendto|recvfrom|inet_addr|inet_pton|SSL_connect|curl_easy)$' || true)"
  if [ -n "${forbidden}" ]; then
    echo "❌ ${arch} 输入宿主含网络导入：${forbidden}" >&2
    exit 1
  fi
done
echo "   ✅ 宿主逐架构网络导入检查通过"

echo "▶ 5/5 校验 Info.plist + ad-hoc 签名"
plutil -lint "${APP_DIR}/Contents/Info.plist"
if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "${APP_DIR}" >/dev/null
  echo "   ✅ ad-hoc 签名完成"
  if ${SANDBOX}; then
    SANDBOX_APP="${BUILD_DIR}/LampyrisSandbox.app"
    rm -rf "${SANDBOX_APP}"
    ditto "${APP_DIR}" "${SANDBOX_APP}"
    codesign --force --deep --sign - --entitlements "${SCRIPT_DIR}/Lampyris-sandbox.entitlements" "${SANDBOX_APP}" >/dev/null
    echo "   ✅ 沙盒原型：${SANDBOX_APP}（entitlements：app-sandbox + mach-register 例外）"
  fi
  if ${MAS_PROBE}; then
    PROBE_APP="${BUILD_DIR}/LampyrisStoreProbe.app"
    rm -rf "${PROBE_APP}"
    ditto "${APP_DIR}" "${PROBE_APP}"
    python3 - "${PROBE_APP}/Contents/Info.plist" "${PROBE_ID}" <<'PY'
import plistlib, sys
path, probe_id = sys.argv[1], sys.argv[2]
old_id = 'cn.jokerhub.inputmethod.Lampyris'
old_source, new_source = old_id + '.default', probe_id + '.default'
with open(path, 'rb') as handle:
    info = plistlib.load(handle)
info['CFBundleIdentifier'] = probe_id
info['InputMethodConnectionName'] = probe_id + '_Connection'
def rewrite(node):
    if isinstance(node, dict):
        return {(new_source if key == old_source else key): rewrite(value)
                for key, value in node.items()}
    if isinstance(node, list):
        return [rewrite(item) for item in node]
    if isinstance(node, str) and node == old_source:
        return new_source
    return node
info = rewrite(info)
with open(path, 'wb') as handle:
    plistlib.dump(info, handle)
PY
    PROBE_ENTITLEMENTS="${SCRIPT_DIR}/${PROBE_ENTITLEMENTS_FILE}"
    if [ -n "${MAS_PROBE_SIGN_ID:-}" ]; then
      codesign --force --deep --sign "${MAS_PROBE_SIGN_ID}" --entitlements "${PROBE_ENTITLEMENTS}" "${PROBE_APP}" >/dev/null
      echo "   ✅ MAS 探针：${PROBE_APP}（签名：${MAS_PROBE_SIGN_ID}）"
    else
      codesign --force --deep --sign - --entitlements "${PROBE_ENTITLEMENTS}" "${PROBE_APP}" >/dev/null
      echo "   ✅ MAS 探针：${PROBE_APP}（ad-hoc 签名，${PROBE_ENTITLEMENTS_FILE}；真实 MAS 行为请用 MAS_PROBE_SIGN_ID 复验）"
    fi
    echo "   ▶ 运行：'${PROBE_APP}/Contents/MacOS/Lampyris' --mas-probe"
  fi
else
  echo "   ⚠️  未找到 codesign，跳过签名（装载时可能被 Gatekeeper 拦截）"
fi

echo
echo "✅ 构建完成：${APP_DIR}"
echo "   此 ad-hoc 构建仅供开发验证；日常运行 make macos-preview。"
echo "   分发签名/公证及可信安装流程见 packaging/README.md。"
