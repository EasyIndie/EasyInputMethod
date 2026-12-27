#!/usr/bin/env python3
"""把站点里的版本占位符替换成**已发布**版本的版本号、构建号与体积（报告 251）。

站点源文件 `site/index.html` 不再硬编码版本：只写 `{{VERSION}}`、`{{BUILD}}`、`{{SIZE_MB}}`，
由发布流水线（或人工）用真实 Release 数据盖章后部署。这样"忘了改版本行就 dispatch Pages"
的坑（2026-11-06 实际发生过一次，报告 250）不可能再出现。
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import xml.etree.ElementTree as ET
import shutil
import sys
from pathlib import Path

PLACEHOLDERS = ('{{VERSION}}', '{{BUILD}}', '{{SIZE_MB}}', '{{DMG_SHA256}}')
PLACEHOLDER_RE = re.compile(r'\{\{[A-Z0-9_]+\}\}')


def stamp(html: str, version: str, build: str, size_mb: str, dmg_sha256: str) -> str:
    """替换占位符；版本/构建号格式非法或替换后仍有占位符时抛 ValueError。"""
    parts = version.split('.')
    if len(parts) != 3 or not all(part.isdigit() for part in parts):
        raise ValueError(f'版本号必须是 X.Y.Z：{version!r}')
    if not build.isdigit() or int(build) < 1:
        raise ValueError(f'构建号必须是正整数：{build!r}')
    if not size_mb.replace('.', '', 1).isdigit():
        raise ValueError(f'体积必须是数字（MB）：{size_mb!r}')
    digest = dmg_sha256.strip().lower()
    if len(digest) != 64 or any(ch not in '0123456789abcdef' for ch in digest):
        raise ValueError(f'SHA-256 必须是 64 位十六进制：{dmg_sha256!r}')
    out = (html.replace('{{VERSION}}', version).replace('{{BUILD}}', build)
           .replace('{{SIZE_MB}}', size_mb).replace('{{DMG_SHA256}}', digest))
    left = PLACEHOLDER_RE.findall(out)
    if left:
        raise ValueError('仍有未替换的占位符：' + ', '.join(left))
    return out


def release_identity(release: dict, appcast: str, checksum: str) -> tuple[str, str, str, str]:
    tag = release['tagName']
    if not re.fullmatch(r'v[0-9]+[.][0-9]+[.][0-9]+', tag):
        raise ValueError('正式版标签格式不符')
    version = tag[1:]
    name = f'Lampyris-{version}-universal.dmg'
    dmg = next((a for a in release['assets'] if a['name'] == name), None)
    if not dmg or dmg['size'] <= 0:
        raise ValueError('缺少对应版本的 DMG 或安装包为空')
    fields = checksum.split()
    if len(fields) != 2 or fields[1] != name:
        raise ValueError('校验文件与 DMG 文件名不一致')
    digest = fields[0].lower()
    if dmg.get('digest') and dmg['digest'] != f'sha256:{digest}':
        raise ValueError('校验文件与 Release 摘要不一致')
    enclosure = ET.fromstring(appcast).find('./channel/item/enclosure')
    suffix = f'/download/{tag}/Lampyris-{version}-universal-update-payload.zip'
    if enclosure is None or not enclosure.get('url', '').endswith(suffix):
        raise ValueError('更新清单与发布版本不一致')
    build = enclosure.get('{http://www.andymatuschak.org/xml-namespaces/sparkle}version', '')
    return version, build, f"{dmg['size'] / 1_000_000:.1f}", digest


def latest_identity() -> tuple[str, str, str, str]:
    def gh(*args: str) -> str:
        return subprocess.check_output(['gh', 'release', *args], text=True)

    release = json.loads(gh('view', '--json', 'tagName,assets'))
    tag = release['tagName']
    if not re.fullmatch(r'v[0-9]+[.][0-9]+[.][0-9]+', tag):
        raise ValueError('正式版标签格式不符')

    def asset(name: str) -> str:
        return gh('download', tag, '--pattern', name, '--output', '-')

    return release_identity(release, asset('appcast.xml'),
                            asset(f'Lampyris-{tag[1:]}-universal.dmg.sha256'))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument('--latest', action='store_true', help='读取最新正式版的发布附件')
    parser.add_argument('--version')
    parser.add_argument('--build')
    parser.add_argument('--size-mb')
    parser.add_argument('--dmg-sha256',
                        help='DMG 的 SHA-256（64 位十六进制），取自发布资产的 .dmg.sha256')
    parser.add_argument('--src', default='site')
    parser.add_argument('--out', required=True)
    args = parser.parse_args()

    manual = (args.version, args.build, args.size_mb, args.dmg_sha256)
    if args.latest:
        if any(manual):
            parser.error('自动获取时不能同时指定版本参数')
        try:
            args.version, args.build, args.size_mb, args.dmg_sha256 = latest_identity()
        except (ValueError, ET.ParseError, subprocess.CalledProcessError, OSError) as error:
            parser.error(f'获取发布信息失败：{error}')
    elif not all(manual):
        parser.error('请指定 --latest 或提供全部四项版本参数')

    src, out = Path(args.src), Path(args.out)
    index = src / 'index.html'
    if not index.is_file():
        print(f'缺少站点首页：{index}', file=sys.stderr)
        return 2
    if out.exists():
        shutil.rmtree(out)
    shutil.copytree(src, out)
    try:
        stamped = stamp(index.read_text(encoding='utf-8'), args.version, args.build,
                        args.size_mb, args.dmg_sha256)
    except ValueError as error:
        print(f'盖章失败：{error}', file=sys.stderr)
        return 1
    (out / 'index.html').write_text(stamped, encoding='utf-8')
    print(f'已盖章：v{args.version} · 构建 {args.build} · 约 {args.size_mb} MB → {out}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
