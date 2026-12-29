#!/usr/bin/env python3
"""Guard the ADR-293 evidence index and the CI lane classifier."""
import importlib.util
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[3]
SCRIPT = ROOT / 'scripts/acceptance-evidence.py'


def load():
    spec = importlib.util.spec_from_file_location('acceptance_evidence', SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class EvidenceIndex(unittest.TestCase):
    """ADR-293：证据绑定产物执行 SHA，索引要能按 SHA 找到报告与覆盖项。"""

    def test_index_reads_reports_and_items(self):
        module = load()
        sha = 'a' * 64
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            reviews = root / 'docs/reviews'
            reviews.mkdir(parents=True)
            (reviews / '300-demo.md').write_text(
                f'# 300 演示报告\n\n| 执行 SHA | {sha} |\n\n质量样本 16/16；VoiceOver 播报已确认。\n',
                encoding='utf-8')
            data = module.index(root)
            self.assertIn(sha, data)
            row = data[sha][0]
            self.assertEqual(row['report'], 'docs/reviews/300-demo.md')
            self.assertIn('quality', row['items'])
            self.assertIn('voiceover', row['items'])

    def test_short_sha_in_report_matches_full_query(self):
        """早期报告只写了前 8 位（`a165f05c…`），按完整 SHA 查询也要命中。"""
        module = load()
        full = 'a165f05c' + 'b' * 56
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            reviews = root / 'docs/reviews'
            reviews.mkdir(parents=True)
            (reviews / '301-short.md').write_text('# 301 短 SHA\n\n执行 SHA `a165f05c…`，睡眠唤醒 PASS。\n',
                                                  encoding='utf-8')
            result = subprocess.run(['python3', str(SCRIPT), 'for', full, '--root', str(root), '--json'],
                                    capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn('docs/reviews/301-short.md', result.stdout)
            self.assertIn('sleep', result.stdout)

    def test_unknown_sha_exits_nonzero(self):
        module = load()  # noqa: F841 - 只确认模块可加载
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            (root / 'docs/reviews').mkdir(parents=True)
            result = subprocess.run(['python3', str(SCRIPT), 'for', 'f' * 64, '--root', str(root)],
                                    capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, 1)
            self.assertIn('没有找到', result.stdout)

    def test_template_report_is_skipped(self):
        module = load()
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            reviews = root / 'docs/reviews'
            reviews.mkdir(parents=True)
            (reviews / 'TEMPLATE-report.md').write_text('# 模板\n\n' + 'c' * 64 + '\n', encoding='utf-8')
            self.assertEqual(module.index(root), {})


class CiLanes(unittest.TestCase):
    """ADR-293：CI 三条泳道，产品码 full、工具 tooling、文档 docs。"""

    def detect(self, files, event="pull_request", missing=False, release=None):
        script = ROOT / 'scripts/ci-detect-code-changes.sh'
        with tempfile.TemporaryDirectory() as directory:
            repo = pathlib.Path(directory)
            run = ['git', 'init', '-q', str(repo)]
            subprocess.run(run, check=True)
            subprocess.run(['git', '-C', str(repo), 'config', 'user.email', 't@example.com'], check=True)
            subprocess.run(['git', '-C', str(repo), 'config', 'user.name', 'test'], check=True)
            if release is not None:
                workflow = repo / '.github/workflows/release.yml'
                workflow.parent.mkdir(parents=True)
                workflow.write_text('jobs:\n  publish: {}\n')
            (repo / 'seed').write_text('x')
            subprocess.run(['git', '-C', str(repo), 'add', '.'], check=True)
            subprocess.run(['git', '-C', str(repo), 'commit', '-qm', 'seed'], check=True)
            base = subprocess.run(['git', '-C', str(repo), 'rev-parse', 'HEAD'],
                                  capture_output=True, text=True, check=True).stdout.strip()
            for name in files:
                target = repo / name
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(release if name.endswith('/release.yml') else 'y')
            subprocess.run(['git', '-C', str(repo), 'add', '.'], check=True)
            subprocess.run(['git', '-C', str(repo), 'commit', '-qm', 'change'], check=True)
            result = subprocess.run(['bash', str(script)], cwd=repo, capture_output=True, text=True,
                                    check=True,
                                    env={'GITHUB_EVENT_NAME': event, 'GITHUB_BASE_SHA': '0' * 40 if missing else base,
                                         'PATH': '/usr/bin:/bin:/usr/sbin:/sbin'})
            return dict(line.split('=', 1) for line in result.stdout.split())

    def test_docs_and_site_merges(self):
        docs = ['HANDOFF.md', 'ROADMAP.md', 'docs/README.md', 'docs/releases/1.6.6.md', 'benchmark/comparison.json', 'benchmark/comparison.md']
        site = ['HANDOFF.md', 'ROADMAP.md', 'docs/design/产品页视觉规范.md', 'docs/决策记录.md',
                'docs/更新与发布流程.md', '.github/workflows/pages.yml', '.github/workflows/release.yml',
                'tools/stamp-site.py', 'tools/render-benchmark.py', 'packaging/macos/tests/test-site-version.py', 'site/index.html',
                'site/standards.html', 'site/benchmark.html', 'site/assets/common.css', 'site/assets/benchmark.css', 'site/assets/copy.js', 'site/favicon.ico', 'site/assets/favicon.png', 'site/assets/apple-touch-icon.png', 'tools/make-favicon.swift',
                'site/assets/dusk.svg', 'site/assets/candidate.png', 'site/assets/practice.png']
        for event in ('push', 'pull_request'):
            for files in (docs, site):
                out = self.detect(files, event, release='jobs:\n  publish: {}\n\n  pages:\n    needs: publish\n')
                self.assertEqual((out['lane'], out['fuzz']), ('docs', 'false'))
        changed = self.detect(site, release='jobs:\n  publish: {needs: build}\n  pages: {}\n')
        self.assertEqual(changed['lane'], 'tooling')

    def test_independent_fuzz_and_fallback(self):
        for files, lane, fuzz in [
            (['fuzz/fuzz_targets/table_parser.rs'], 'docs', 'true'),
            (['tools/build.py', 'fuzz/Cargo.toml'], 'tooling', 'true'),
            (['site/index.html', 'platforms/macos/App.swift'], 'full', 'false'),
            (['crates/ime-table/src/tests/parser.rs'], 'full', 'true'),
            (['unknown'], 'full', 'true'),
        ]:
            out = self.detect(files)
            self.assertEqual((out['lane'], out['fuzz']), (lane, fuzz))
        out = self.detect(['HANDOFF.md'], 'push', missing=True)
        self.assertEqual((out['lane'], out['fuzz']), ('full', 'true'))

    def test_product_change_is_full(self):
        self.assertEqual(self.detect(['platforms/macos/Sources/CandidateWindow.swift'])['lane'], 'full')
        self.assertEqual(self.detect(['crates/ime-core/src/lib.rs'])['lane'], 'full')

    def test_tooling_change_is_tooling(self):
        self.assertEqual(self.detect(['tools/macos-probe/README.md'])['lane'], 'tooling')
        self.assertEqual(self.detect(['scripts/check-clean.sh'])['lane'], 'tooling')

    def test_docs_change_is_docs(self):
        out = self.detect(['docs/reviews/212-demo.md'])
        self.assertEqual(out['lane'], 'docs')
        self.assertEqual(out['code'], 'false')

    def test_product_wins_over_tooling(self):
        self.assertEqual(self.detect(['tools/x.sh', 'crates/ime-core/src/lib.rs'])['lane'], 'full')

    def test_test_only_paths_are_tooling(self):
        """测试代码不进入产物字节，不该触发 universal 构建（报告212 里这类 PR 白跑 10 分钟）。"""
        self.assertEqual(self.detect(['platforms/macos/tests/test-demo.py'])['lane'], 'tooling')
        self.assertEqual(self.detect(['crates/ime-core/tests/roundtrip.rs'])['lane'], 'tooling')


if __name__ == '__main__':
    unittest.main()
