#!/usr/bin/env python3
"""离线回归：站点版本行必须由发布数据盖章生成，不能硬编码（报告 251）。

2026-11-06 实际踩过一次：`site/index.html` 里版本行是硬编码的，1.1.0 发布后 dispatch Pages
部署出去的还是 1.0.2 的页面（报告 250）。现在源文件只保留占位符，由
`tools/stamp-site.py` 用真实 Release 数据替换，这里钉死三件事：
1. 源文件不得残留任何具体版本号（只允许占位符）；
2. 盖章后的页面必须自洽：版本行带构建号、正文只有这一个版本号、下载链接指向同一版；
3. 盖章函数对非法输入（缺构建号、版本格式错、占位符未替换）必须报错。
"""
import importlib.util
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[3]
SITE = ROOT / "site/index.html"
STANDARDS = ROOT / "site/standards.html"
BENCHMARK = ROOT / "site/benchmark.html"
COMPARISON = ROOT / "benchmark/comparison.json"
COMPARISON_MD = ROOT / "benchmark/comparison.md"

spec = importlib.util.spec_from_file_location("stamp_site", ROOT / "tools/stamp-site.py")
stamp_site = importlib.util.module_from_spec(spec)
spec.loader.exec_module(stamp_site)

bench_spec = importlib.util.spec_from_file_location("render_benchmark", ROOT / "tools/render-benchmark.py")
render_benchmark = importlib.util.module_from_spec(bench_spec)
bench_spec.loader.exec_module(render_benchmark)

VERSION_LINE = re.compile(r"v(\d+)\.(\d+)\.(\d+)，构建 ([1-9][0-9]{0,3})")
DOWNLOAD_LINK = re.compile(r"/download/v[0-9.]+/(Lampyris-[^\"]+\.dmg)")
ANY_VERSION = re.compile(r"v(\d+\.\d+\.\d+)")


def problems(html):
    """盖章后的页面自洽性检查；返回空列表表示通过。"""
    found = VERSION_LINE.search(html)
    if found is None:
        return ["版本行必须写成 `vX.Y.Z，构建 NN`（精确到构建号）"]
    major, minor, patch, _build = found.groups()
    version = f"{major}.{minor}.{patch}"
    issues = []
    for found_version in ANY_VERSION.findall(html):
        if found_version != version:
            issues.append(f"页面残留第二个版本号 v{found_version}")
    links = DOWNLOAD_LINK.findall(html)
    if not links:
        issues.append("页面没有下载链接")
    for name in links:
        if name != f"Lampyris-{version}-universal.dmg":
            issues.append(f"下载链接与本页版本不一致：{name}")
    if not re.search(r'<code class="full">[0-9a-f]{64}</code>', html):
        issues.append("页面必须展示完整的 64 位 SHA-256")
    if 'class="checksum"' not in html:
        issues.append("校验和必须放在可收起的 details 里，避免撑坏侧栏布局")
    if stamp_site.PLACEHOLDER_RE.search(html):
        issues.append("页面仍有未替换的占位符")
    return issues


class SiteSourceTests(unittest.TestCase):
    def test_films_share_stable_links_without_eager_loading(self):
        page = SITE.read_text()
        readme = (ROOT / "README.md").read_text()
        workflow = (ROOT / ".github/workflows/pages.yml").read_text()
        for name in ("Brand", "Guide"):
            anchor = name.lower() + "-film"
            asset = f"Lampyris-{name}.mp4"
            self.assertIn(f'https://input.jokerhub.cn/#{anchor}', readme)
            self.assertIn(f'id="{anchor}" href="media/{asset}"', page)
            self.assertIn(asset, workflow)
        self.assertIn('video/release.json', workflow)
        self.assertIn('src="assets/films.js"', page)
        self.assertIn('<video controls playsinline preload="none"', page)
        self.assertNotRegex(page, r'<(?:video|source)\b[^>]*\bsrc=')
        self.assertFalse(list(SITE.parent.rglob("*.mp4")))

    def test_source_page_uses_placeholders(self):
        html = SITE.read_text(encoding="utf-8")
        for placeholder in stamp_site.PLACEHOLDERS:
            self.assertIn(placeholder, html)
        self.assertEqual(ANY_VERSION.findall(html), [], "站点源文件不得硬编码版本号")

    def test_stamped_page_is_consistent(self):
        html = SITE.read_text(encoding="utf-8")
        stamped = stamp_site.stamp(html, "1.1.0", "38", "7.0", "a" * 64)
        self.assertEqual(problems(stamped), [])
        self.assertIn("v1.1.0，构建 38", stamped)
        self.assertIn("Lampyris-1.1.0-universal.dmg", stamped)


    def test_downloads_and_command_use_the_same_release(self):
        page = stamp_site.stamp(SITE.read_text(), "2.3.4", "100", "21.2", "f" * 64)
        self.assertEqual(page.count("/releases/download/v2.3.4/Lampyris-2.3.4-universal.dmg"), 2)
        self.assertIn('shasum -a 256 "$HOME/Downloads/Lampyris-2.3.4-universal.dmg"', page)
        self.assertNotIn("/latest/download/", page)

    def test_mac_shortcuts_and_platform_status(self):
        html = SITE.read_text()
        for shortcut in ("Option + L", "Option + K", "Control + Space"):
            self.assertIn(f'aria-label="{shortcut}"', html)
        self.assertEqual(html.count('<kbd class="modifier"><svg'), 3)
        plans = html.split('<ul class="plans"', 1)[1].split("</ul>", 1)[0]
        self.assertEqual(plans.count('class="platform-icon"'), 5)
        self.assertEqual(plans.count('aria-label="已支持"'), 1)
        self.assertEqual(plans.count('aria-label="计划支持"'), 4)
        self.assertEqual(plans.count('Todo'), 4)
        self.assertIn("macOS", plans.split("</li>", 1)[0])

    def test_learning_and_practice_shortcuts_match_their_screenshots(self):
        html = SITE.read_text()
        caption = html.split("<figcaption>", 1)[1].split("</figcaption>", 1)[0]
        practice = html.split('<section id="features"', 1)[1].split("</section>", 1)[0]
        self.assertIn("Option + L", caption)
        self.assertNotIn("Option + K", caption)
        self.assertIn("Option + K", practice)
        self.assertNotIn("Option + L", practice)
        self.assertNotIn("学习区", practice)

    def test_local_icons_and_copy_only(self):
        for path in (SITE, STANDARDS):
            page = path.read_text()
            self.assertNotRegex(page, r"[↗↓✓⌃⌥→]")
            self.assertIn('class="snippet"', page)
            self.assertIn('src="assets/copy.js"', page)
        self.assertNotRegex((SITE.parent / "assets/copy.js").read_text(), r"readText|fetch\(")


class FaviconTests(unittest.TestCase):
    def test_all_site_pages_declare_local_favicon(self):
        icon_png = ROOT / "site/assets/favicon.png"
        icon_ico = ROOT / "site/favicon.ico"
        touch = ROOT / "site/assets/apple-touch-icon.png"
        self.assertTrue(icon_png.is_file(), "缺少 assets/favicon.png")
        self.assertTrue(icon_ico.is_file(), "缺少 favicon.ico")
        self.assertTrue(touch.is_file(), "缺少 assets/apple-touch-icon.png")
        self.assertEqual(icon_png.read_bytes()[:8], b"\x89PNG\r\n\x1a\n")
        self.assertEqual(icon_ico.read_bytes()[:4], b"\x00\x00\x01\x00")
        self.assertEqual(touch.read_bytes()[:8], b"\x89PNG\r\n\x1a\n")
        # PNG color type 6 = RGBA: rounded corners must keep transparency.
        self.assertEqual(icon_png.read_bytes()[25], 6)
        self.assertEqual(touch.read_bytes()[25], 6)
        for page in (SITE, STANDARDS, BENCHMARK):
            html = page.read_text(encoding="utf-8")
            self.assertIn('rel="icon" href="favicon.ico"', html, f"{page.name} 缺少 ICO favicon")
            self.assertIn('href="assets/favicon.png"', html, f"{page.name} 缺少 PNG favicon")
            self.assertIn('href="assets/apple-touch-icon.png"', html, f"{page.name} 缺少触屏图标")


class BenchmarkReportTests(unittest.TestCase):
    """对比报告由 JSON 生成，站点页与 Markdown 必须同步且自包含。"""

    def test_comparison_page_exists_and_is_linked(self):
        self.assertTrue(BENCHMARK.is_file(), "缺少 site/benchmark.html")
        for page in (SITE, STANDARDS):
            self.assertIn('href="benchmark.html"', page.read_text(encoding="utf-8"),
                          f"{page.name} 必须链到对比页")

    def test_comparison_page_is_self_contained(self):
        html = BENCHMARK.read_text(encoding="utf-8")
        self.assertNotRegex(html, r'src="https?://', "对比页不得加载第三方资源")
        self.assertNotRegex(html, r'<link[^>]+href="https?://', "对比页样式必须本地")
        self.assertIn('href="assets/common.css"', html)
        self.assertIn('href="assets/benchmark.css"', html)
        self.assertNotRegex(html, r"<script")
        for text in ("五款输入法，同机实测", "打字手感", "下一步优化", "完整技术报告"):
            self.assertIn(text, html)
        self.assertIn('class="chart-card"', html)
        self.assertIn('class="bar-row', html)
        self.assertIn('class="compat-card"', html)
        self.assertNotIn("<table", html)
        css = (ROOT / "site/assets/benchmark.css").read_text(encoding="utf-8")
        self.assertNotIn("url(http", css)
        self.assertNotIn("@import", css)

    def test_pages_workflow_checks_snapshot_before_deploy(self):
        workflow = (ROOT / ".github/workflows/pages.yml").read_text(encoding="utf-8")
        self.assertIn("python3 tools/render-benchmark.py --check", workflow)

    def test_generated_outputs_are_current(self):
        data = render_benchmark.load(COMPARISON)
        render_benchmark.validate(data, ROOT)
        self.assertEqual(COMPARISON_MD.read_text(encoding="utf-8"), render_benchmark.render_markdown(data))
        self.assertEqual(BENCHMARK.read_text(encoding="utf-8"), render_benchmark.render_html(data))

    def test_validation_rejects_missing_product_or_evidence(self):
        data = render_benchmark.load(COMPARISON)
        broken = dict(data)
        broken["sections"] = [dict(section) for section in data["sections"]]
        comparison = next(section for section in broken["sections"] if section["kind"] == "comparison")
        comparison = dict(comparison)
        comparison["rows"] = [dict(row, values=dict(row["values"])) for row in comparison["rows"]]
        del comparison["rows"][0]["values"][data["product_order"][0]]
        broken["sections"] = [comparison]
        with self.assertRaises(ValueError):
            render_benchmark.validate(broken)


class ReleaseIdentityTests(unittest.TestCase):
    name = "Lampyris-2.3.4-universal.dmg"
    release = {"tagName": "v2.3.4", "assets": [
        {"name": "Lampyris-2.3.4-universal-update-payload.zip", "size": 9000000},
        {"name": name, "size": 18231560, "digest": "sha256:" + "a" * 64},
    ]}
    appcast = ('<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">'
               '<channel><item><enclosure sparkle:version="123" '
               'url="/download/v2.3.4/Lampyris-2.3.4-universal-update-payload.zip"/>'
               '</item></channel></rss>')
    checksum = "a" * 64 + "  " + name

    def test_uses_dmg_size(self):
        self.assertEqual(stamp_site.release_identity(self.release, self.appcast, self.checksum),
                         ("2.3.4", "123", "18.2", "a" * 64))

    def test_rejects_mixed_assets(self):
        for manifest, checksum in [
            (self.appcast.replace("v2.3.4", "v2.3.3"), self.checksum),
            (self.appcast, self.checksum.replace("2.3.4", "2.3.3")),
            (self.appcast, "b" + self.checksum[1:]),
        ]:
            with self.assertRaises(ValueError):
                stamp_site.release_identity(self.release, manifest, checksum)


class StampRuleTests(unittest.TestCase):
    """防止盖章函数与校验本身失效。"""

    def test_rejects_bad_version(self):
        with self.assertRaises(ValueError):
            stamp_site.stamp("{{VERSION}}", "1.2", "38", "7.0", "a" * 64)

    def test_rejects_bad_build(self):
        with self.assertRaises(ValueError):
            stamp_site.stamp("{{BUILD}}", "1.1.0", "0", "7.0", "a" * 64)

    def test_rejects_leftover_placeholder(self):
        with self.assertRaises(ValueError):
            stamp_site.stamp("{{VERSION}} {{BUILD}} {{SIZE_MB}} {{OTHER}}", "1.1.0", "38", "7.0", "a" * 64)

    def test_page_without_build_number_is_rejected(self):
        page = ("<p>v1.1.0 · 约 7 MB</p>\n"
                '<a href="https://github.com/o/r/releases/download/v1.1.0/Lampyris-1.1.0-universal.dmg">下载</a>')
        self.assertTrue(problems(page))

    def test_mixed_versions_are_rejected(self):
        page = ("<p class=\"meta\">v1.1.0，构建 38</p>\n"
                '<a href="https://github.com/o/r/releases/download/v1.1.0/Lampyris-1.1.0-universal.dmg">新</a>\n'
                '<a href="https://github.com/o/r/releases/download/v1.0.2/Lampyris-1.0.2-universal.dmg">旧</a>')
        self.assertTrue(problems(page))


class StandardsPageTests(unittest.TestCase):
    """LWS-86 标准页（S-2）：可发现、自包含、把边界写清楚。"""

    def test_standards_page_exists_and_is_linked(self):
        self.assertTrue(STANDARDS.is_file(), "缺少 site/standards.html")
        index = SITE.read_text(encoding="utf-8")
        self.assertIn('href="standards.html"', index, "首页导航必须链到标准页")

    def test_standards_page_is_self_contained(self):
        html = STANDARDS.read_text(encoding="utf-8")
        self.assertNotRegex(html, r'src="https?://|href="https?://(?!github\.com/EasyIndie/EasyInputMethod)',
                            "标准页不得加载第三方资源（只允许指向本仓库）")
        self.assertEqual(re.findall(r"<script[^>]*>", html), ['<script defer src="assets/copy.js">'])
        self.assertIn("LWS-86-1.0.zip", html, "必须给出数据包下载入口")

    def test_standards_page_states_independence_and_scope(self):
        html = STANDARDS.read_text(encoding="utf-8")
        self.assertIn("独立制定", html, "必须声明独立制定、非官方")
        self.assertIn("3,755", html, "必须写明覆盖范围（GB2312 一级 3,755 字）")
        self.assertIn("partial", html, "必须写明范围外 27 条待核验（partial）")
        self.assertIn("CC-BY-SA-4.0", html)


if __name__ == "__main__":
    unittest.main()
