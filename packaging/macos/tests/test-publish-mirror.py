#!/usr/bin/env python3
"""离线契约：镜像发布脚本必须自带"上传后回读校验"这一硬门禁（ADR-406）。

这里只钉契约，不连服务器：SHA 不一致必须非零退出，且不允许把实例 ID 写死在脚本主体里。
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / 'scripts/publish-mirror.sh'


class PublishMirrorContractTests(unittest.TestCase):
    def setUp(self):
        self.text = SCRIPT.read_text(encoding='utf-8')

    def test_script_is_executable(self):
        self.assertTrue(SCRIPT.is_file())
        self.assertTrue(SCRIPT.stat().st_mode & 0o111, '发布脚本必须可执行')

    def test_supports_dry_run_without_network(self):
        self.assertIn('--dry-run', self.text)
        # dry-run 必须在任何 workbench 调用之前退出。
        self.assertLess(self.text.index('if ${DRY_RUN}; then'),
                        self.text.index('wb upload'))

    def test_reads_back_remote_checksum(self):
        self.assertIn('sha256', self.text.lower())
        self.assertIn('远端 SHA-256 与本地不一致', self.text)
        self.assertIn('exit 1', self.text)

    def test_no_hardcoded_instance(self):
        body = '\n'.join(line for line in self.text.splitlines()
                         if not line.lstrip().startswith('#'))
        self.assertNotIn('i-2ze3wlhc64psh3fwx0x1', body)

    def test_uploads_through_temporary_name(self):
        # 直接覆盖线上文件会让上传中断变成"站点 404"，必须先进临时名再原子改名。
        self.assertIn('.incoming-', self.text)
        self.assertIn("mv -f '.incoming-", self.text)


if __name__ == '__main__':
    unittest.main(verbosity=2)
