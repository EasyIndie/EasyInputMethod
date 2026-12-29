#!/usr/bin/env python3
"""Render the canonical benchmark comparison snapshot to Markdown and the Pages site.

The single source of truth is benchmark/comparison.json. Edit that file after a validated
benchmark batch, then run this tool and commit the regenerated Markdown and HTML.
"""
from __future__ import annotations

import argparse
import html
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPO = "https://github.com/EasyIndie/EasyInputMethod/blob/main/"
SECTION_KINDS = {"comparison", "custom"}


def fail(message: str) -> None:
    raise ValueError(message)


def load(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def validate(data: dict, root: Path | None = None) -> None:
    if data.get("schema") != 1:
        fail("schema 必须为 1")
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", str(data.get("updated", ""))):
        fail("updated 必须是 YYYY-MM-DD")
    for key in ("title", "site_title", "description", "intro"):
        if not isinstance(data.get(key), str) or not data[key].strip():
            fail(f"缺少 {key}")
    order = data.get("product_order")
    products = data.get("products")
    if not isinstance(order, list) or len(set(order)) < 2 or not isinstance(products, dict) or set(order) != set(products):
        fail("product_order 必须与 products 的键完全一致")
    for product in order:
        item = products[product]
        for key in ("name", "version", "mode", "download", "app_size", "link"):
            if not isinstance(item.get(key), str) or not item[key].strip():
                fail(f"产品 {product} 缺少 {key}")
        if not item["link"].startswith("https://"):
            fail(f"产品 {product} 链接必须是 HTTPS")
    evidence = data.get("evidence")
    if not isinstance(evidence, list) or not evidence:
        fail("缺少 evidence")
    evidence_ids = set()
    for item in evidence:
        for key in ("id", "title", "file", "batch"):
            if not isinstance(item.get(key), str) or not item[key].strip():
                fail(f"evidence 缺少 {key}")
        if item["id"] in evidence_ids:
            fail(f"evidence id 重复：{item['id']}")
        evidence_ids.add(item["id"])
        file = Path(item["file"])
        if file.is_absolute() or ".." in file.parts:
            fail(f"evidence 文件路径非法：{item['file']}")
        if root is not None and not (root / "benchmark" / file).is_file():
            fail(f"evidence 文件不存在：benchmark/{item['file']}")
    summary = data.get("summary")
    if not isinstance(summary, list) or not summary:
        fail("缺少 summary")
    for card in summary:
        for key in ("title", "value", "text"):
            if not isinstance(card.get(key), str) or not card[key].strip():
                fail(f"summary 卡片缺少 {key}")
    sections = data.get("sections")
    if not isinstance(sections, list) or not sections:
        fail("缺少 sections")
    section_ids = set()
    for section in sections:
        sid = section.get("id")
        if not isinstance(sid, str) or not re.fullmatch(r"[a-z0-9-]+", sid) or sid in section_ids:
            fail(f"section id 非法或重复：{sid!r}")
        section_ids.add(sid)
        for key in ("title", "lead"):
            if not isinstance(section.get(key), str) or not section[key].strip():
                fail(f"section {sid} 缺少 {key}")
        if section.get("kind") not in SECTION_KINDS:
            fail(f"section {sid} kind 非法")
        rows = section.get("rows")
        if not isinstance(rows, list) or not rows:
            fail(f"section {sid} 缺少 rows")
        if section["kind"] == "comparison":
            for row in rows:
                if not isinstance(row.get("label"), str) or not row["label"].strip():
                    fail(f"section {sid} 存在空行标签")
                values = row.get("values")
                if not isinstance(values, dict) or set(values) != set(order):
                    fail(f"section {sid} 行 {row['label']} 未覆盖全部产品")
                if any(not isinstance(v, str) or not v.strip() for v in values.values()):
                    fail(f"section {sid} 行 {row['label']} 存在空值")
        else:
            columns = section.get("columns")
            if not isinstance(columns, list) or len(columns) < 2 or any(not isinstance(c, str) or not c for c in columns):
                fail(f"section {sid} columns 非法")
            for row in rows:
                if not isinstance(row.get("label"), str) or not row["label"].strip():
                    fail(f"section {sid} 存在空行标签")
                cells = row.get("cells")
                if not isinstance(cells, list) or len(cells) != len(columns) - 1 or any(not isinstance(c, str) or not c for c in cells):
                    fail(f"section {sid} 行 {row['label']} 列数不符")
        notes = section.get("notes", [])
        if not isinstance(notes, list) or any(not isinstance(n, str) or not n for n in notes):
            fail(f"section {sid} notes 非法")
        refs = section.get("evidence", [])
        if not isinstance(refs, list) or not refs or any(ref not in evidence_ids for ref in refs):
            fail(f"section {sid} evidence 引用非法")
    recommendations = data.get("recommendations")
    if not isinstance(recommendations, list) or not recommendations:
        fail("缺少 recommendations")
    for item in recommendations:
        for key in ("priority", "title", "action", "target"):
            if not isinstance(item.get(key), str) or not item[key].strip():
                fail(f"recommendation 缺少 {key}")
        refs = item.get("evidence")
        if not isinstance(refs, list) or not refs or any(ref not in evidence_ids for ref in refs):
            fail("recommendation evidence 引用非法")
    gaps = data.get("gaps")
    if not isinstance(gaps, list) or not gaps or any(not isinstance(g, str) or not g for g in gaps):
        fail("gaps 非法")


def md_cell(value: str) -> str:
    return str(value).replace("|", "\\|").replace("\n", " ")


def md_link_evidence(evidence_by_id: dict, refs: list[str]) -> str:
    return "、".join(f"[{evidence_by_id[r]['title']}]({evidence_by_id[r]['file']})" for r in refs)


def render_markdown(data: dict) -> str:
    order = data["product_order"]
    names = {key: data["products"][key]["name"] for key in order}
    evidence_by_id = {item["id"]: item for item in data["evidence"]}
    lines = [f"# {data['title']}", "",
             f"> 更新于 {data['updated']}。本文件由 `benchmark/comparison.json` 生成，请勿手改；"
             "运行 `python3 tools/render-benchmark.py` 重新生成。", "",
             data["intro"], "", "## 口径与边界", ""]
    lines += [f"- {item}" for item in data["scope"]]
    lines += ["", "## 速览", ""]
    for card in data["summary"]:
        lines.append(f"- **{card['title']}**：{card['value']}。{card['text']}")
    lines += ["", "## 产品与版本", "",
              "| 产品 | 版本 | 测试配置 | 下载包 | 应用包 | 官方来源 |",
              "|---|---|---|---|---|---|"]
    for key in order:
        p = data["products"][key]
        lines.append(f"| {md_cell(p['name'])} | {md_cell(p['version'])} | {md_cell(p['mode'])} | "
                     f"{md_cell(p['download'])} | {md_cell(p['app_size'])} | [链接]({p['link']}) |")
    for index, section in enumerate(data["sections"], 1):
        lines += ["", f"## {index}. {section['title']}", "", section["lead"], ""]
        if section["kind"] == "comparison":
            header = ["指标"] + [names[key] for key in order]
            lines += ["| " + " | ".join(md_cell(x) for x in header) + " |",
                      "|---|" + "---|" * len(order)]
            for row in section["rows"]:
                cells = [row["values"][key] for key in order]
                lines.append("| " + " | ".join(md_cell(x) for x in [row["label"]] + cells) + " |")
        else:
            header = section["columns"]
            lines += ["| " + " | ".join(md_cell(x) for x in header) + " |",
                      "|---|" + "---|" * (len(header) - 1)]
            for row in section["rows"]:
                lines.append("| " + " | ".join(md_cell(x) for x in [row["label"]] + row["cells"]) + " |")
        notes = section.get("notes", [])
        if notes:
            lines.append("")
            lines += [f"- {note}" for note in notes]
        lines += ["", f"来源：{md_link_evidence(evidence_by_id, section['evidence'])}。"]
    lines += ["", "## 迭代建议", ""]
    for item in data["recommendations"]:
        lines += [f"### {item['priority']} · {item['title']}", "", item["action"], "",
                  f"**目标**：{item['target']}", "",
                  f"证据：{md_link_evidence(evidence_by_id, item['evidence'])}。", ""]
    lines += ["## 尚未覆盖的证据", ""] + [f"- {gap}" for gap in data["gaps"]]
    lines += ["", "## 证据索引", "", "| 报告 | 批次/日期 |", "|---|---|"]
    for item in data["evidence"]:
        lines.append(f"| [{item['title']}]({item['file']}) | {md_cell(item['batch'])} |")
    lines += ["", "维护：更新 `benchmark/comparison.json`，运行 "
              "`python3 tools/render-benchmark.py`，再执行站点与离线回归。", ""]
    return "\n".join(lines)


def h(text: str) -> str:
    escaped = html.escape(str(text), quote=True)
    return re.sub(r"`([^`]+)`", r"<code>\1</code>", escaped)


HEADER = '''<header class="site-bar">
  <a class="brand" href="index.html"><img src="assets/lampyris-icon.png" alt="">萤火虫 <small>Lampyris</small></a>
  <nav aria-label="页面导航">
    <div class="links">
      <a href="index.html#features"><svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M3 5h18v14H3z M6 9h.2m3.8 0h.2m3.8 0h.2m3.8 0h.2M6 12h.2m3.8 0h.2m3.8 0h.2m3.8 0h.2M9 15h6"/></svg>练习</a>
      <a href="index.html#privacy"><svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 2 3 6v5q0 7 9 11 9-4 9-11V6z M8 12l3 3 5-6"/></svg>隐私</a>
      <a href="index.html#platforms"><svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M2 4h20v13H2z M12 17v4m-5 0h10"/></svg>平台</a>
      <a href="index.html#install"><svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0 M9 9a3 3 0 1 1 5 2.2Q12 12.5 12 14m0 3h.1"/></svg>帮助</a>
      <a href="benchmark.html" aria-current="page"><svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 20V10m6 10V4m6 16v-7m4 7H2"/></svg>对比</a>
    </div>
    <a href="https://github.com/EasyIndie/EasyInputMethod" class="repo"><svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="m7 7-5 5 5 5m10-10 5 5-5 5M14 4l-4 16"/></svg>GitHub</a>
  </nav>
</header>'''

FOOTER = '''<footer class="site-bar">
  <div><strong>萤火虫 Lampyris</strong><small>GPL-3.0-or-later</small></div>
  <nav aria-label="页脚导航">
    <a href="index.html#privacy"><svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 2 3 6v5q0 7 9 11 9-4 9-11V6z M8 12l3 3 5-6"/></svg>隐私</a>
    <a href="benchmark.html" aria-current="page"><svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 20V10m6 10V4m6 16v-7m4 7H2"/></svg>评测对比</a>
    <a href="standards.html"><svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 6Q8 3 2 5v15q6-2 10 1 4-3 10-1V5q-6-2-10 1v15"/></svg>拆字标准</a>
    <a href="https://github.com/EasyIndie/EasyInputMethod/blob/main/docs/常见问题.md"><svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0 M9 9a3 3 0 1 1 5 2.2Q12 12.5 12 14m0 3h.1"/></svg>常见问题</a>
    <a href="https://github.com/EasyIndie/EasyInputMethod/blob/main/docs/故障恢复.md"><svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3a9 9 0 1 0 0 18 9 9 0 1 0 0-18M12 8a4 4 0 1 0 0 8 4 4 0 1 0 0-8M6 6l3 3m6 6 3 3M6 18l3-3m6-6 3-3"/></svg>故障恢复</a>
    <a href="https://github.com/EasyIndie/EasyInputMethod/releases/latest"><svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 5v5h5M4 10a8.5 8.5 0 1 1 1 7M12 7v5l3 2"/></svg>发布记录</a>
  </nav>
</footer>'''


def render_html(data: dict) -> str:
    order = data["product_order"]
    names = {key: data["products"][key]["name"] for key in order}
    own = {key for key in order if data["products"][key].get("own")}
    evidence_by_id = {item["id"]: item for item in data["evidence"]}

    def evidence_links(refs: list[str]) -> str:
        return "、".join(
            f'<a href="{REPO}benchmark/{html.escape(evidence_by_id[r]["file"])}">{h(evidence_by_id[r]["title"])}</a>'
            for r in refs)

    parts = [f'''<!DOCTYPE html>
<html lang="zh-Hans">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{h(data["title"])}，萤火虫 Lampyris</title>
<meta name="description" content="{html.escape(data["description"], quote=True)}">
<link rel="icon" href="favicon.ico" sizes="any">
<link rel="icon" type="image/png" sizes="64x64" href="assets/favicon.png">
<link rel="apple-touch-icon" href="assets/lampyris-icon.png">
<link rel="stylesheet" href="assets/common.css">
<link rel="stylesheet" href="assets/benchmark.css">
</head>
<body>
<div class="wrap">
{HEADER}
<main>
  <section class="hero">
    <p class="eyebrow">同机评测 · 更新于 {h(data["updated"])}</p>
    <h1>{h(data["site_title"])}</h1>
    <p class="lead">{h(data["intro"])}</p>
    <div class="actions">
      <a class="btn primary" href="#latency">查看延迟与提交路径</a>
      <a class="btn" href="#recommendations">查看迭代建议</a>
      <a class="btn" href="{REPO}benchmark/comparison.md">GitHub 源报告</a>
    </div>
    <div class="trust"><span>5 款输入法</span><span>无加权总分</span><span>数据与批次可复核</span></div>
  </section>
''']
    parts.append('  <section class="section" id="summary">\n    <div class="section-head"><p class="section-label">速览</p><h2>先看差异，再看证据。</h2></div>\n    <div class="cards">')
    for card in data["summary"]:
        parts.append(f'      <article class="card"><h3>{h(card["title"])}</h3><p class="card-value">{h(card["value"])}</p><p>{h(card["text"])}</p></article>')
    parts.append('    </div>\n  </section>\n')

    parts.append('''  <section class="section" id="scope">
    <div class="section-head"><p class="section-label">口径</p><h2>这些数字能说明什么</h2></div>
    <ul class="scope-list">''')
    for item in data["scope"]:
        parts.append(f'      <li>{h(item)}</li>')
    parts.append('    </ul>\n  </section>\n')

    parts.append('''  <section class="section" id="products">
    <div class="section-head"><p class="section-label">产品</p><h2>版本与测试配置</h2></div>
    <div class="table-wrap"><table>
      <thead><tr><th>产品</th><th>版本</th><th>测试配置</th><th>下载包</th><th>应用包</th><th>来源</th></tr></thead>
      <tbody>''')
    for key in order:
        p = data["products"][key]
        cls = ' class="own"' if key in own else ""
        parts.append(f'<tr{cls}><td><strong>{h(p["name"])}</strong></td><td>{h(p["version"])}</td><td>{h(p["mode"])}</td>'
                     f'<td>{h(p["download"])}</td><td>{h(p["app_size"])}</td><td><a href="{html.escape(p["link"], quote=True)}">链接</a></td></tr>')
    parts.append('      </tbody>\n    </table></div>\n  </section>\n')

    for index, section in enumerate(data["sections"], 1):
        parts.append(f'  <section class="section" id="{section["id"]}">\n'
                     f'    <div class="section-head"><p class="section-label">{index:02d} · 对比</p>'
                     f'<h2>{h(section["title"])}</h2><p>{h(section["lead"])}</p></div>\n'
                     '    <div class="table-wrap"><table>\n      <thead><tr>')
        if section["kind"] == "comparison":
            parts.append('<th>指标</th>' + "".join(
                f'<th{" class=\"own\"" if key in own else ""}>{h(names[key])}</th>' for key in order))
            parts.append('</tr></thead>\n      <tbody>')
            for row in section["rows"]:
                parts.append(f'<tr><th scope="row">{h(row["label"])}</th>' + "".join(
                    f'<td{" class=\"own\"" if key in own else ""}>{h(row["values"][key])}</td>' for key in order) + '</tr>')
        else:
            parts.append("".join(f'<th>{h(col)}</th>' for col in section["columns"]))
            parts.append('</tr></thead>\n      <tbody>')
            for row in section["rows"]:
                parts.append(f'<tr><th scope="row">{h(row["label"])}</th>' + "".join(
                    f'<td>{h(cell)}</td>' for cell in row["cells"]) + '</tr>')
        parts.append('      </tbody>\n    </table></div>\n')
        if section.get("notes"):
            parts.append('    <ul class="notes">')
            for note in section["notes"]:
                parts.append(f'<li>{h(note)}</li>')
            parts.append('    </ul>')
        parts.append(f'    <p class="source">来源：{evidence_links(section["evidence"])}</p>\n  </section>\n')

    parts.append('''  <section class="section" id="recommendations">
    <div class="section-head"><p class="section-label">迭代建议</p><h2>下一步把力气花在哪里</h2><p>按证据排序；每项都应回到同一套 Benchmark 验证，不用总分掩盖单项退化。</p></div>
    <div class="recommendations">''')
    for item in data["recommendations"]:
        parts.append(f'''      <article class="recommendation">
        <div class="recommendation-head"><span class="badge priority-{html.escape(item["priority"].lower())}">{h(item["priority"])}</span><h3>{h(item["title"])}</h3></div>
        <p>{h(item["action"])}</p>
        <p class="target"><strong>目标：</strong>{h(item["target"])}</p>
        <p class="source">证据：{evidence_links(item["evidence"])}</p>
      </article>''')
    parts.append('    </div>\n  </section>\n')

    parts.append('''  <section class="section" id="gaps">
    <div class="section-head"><p class="section-label">边界</p><h2>尚未覆盖的证据</h2></div>
    <ul class="scope-list">''')
    for gap in data["gaps"]:
        parts.append(f'      <li>{h(gap)}</li>')
    parts.append('    </ul>\n  </section>\n')

    parts.append('''  <section class="section" id="evidence">
    <div class="section-head"><p class="section-label">证据</p><h2>报告与批次索引</h2><p>数值均来自仓库内的报告；原始回放目录保留在本机 benchmark/out，不入库。</p></div>
    <div class="table-wrap"><table>
      <thead><tr><th>报告</th><th>批次 / 日期</th></tr></thead>
      <tbody>''')
    for item in data["evidence"]:
        parts.append(f'<tr><td><a href="{REPO}benchmark/{html.escape(item["file"])}">{h(item["title"])}</a></td><td>{h(item["batch"])}</td></tr>')
    parts.append(f'''      </tbody>
    </table></div>
    <p class="source">本页由 <code>benchmark/comparison.json</code> 生成；更新后运行 <code>python3 tools/render-benchmark.py</code>，再跑站点与离线回归。最近更新：{h(data["updated"])}。</p>
  </section>
</main>
{FOOTER}
</div>
</body>
</html>''')
    return "\n".join(parts) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=ROOT / "benchmark/comparison.json")
    parser.add_argument("--markdown", type=Path, default=ROOT / "benchmark/comparison.md")
    parser.add_argument("--html", type=Path, default=ROOT / "site/benchmark.html")
    parser.add_argument("--check", action="store_true", help="只检查生成物是否最新，不写文件")
    args = parser.parse_args()
    try:
        data = load(args.data)
        validate(data, ROOT)
    except (OSError, ValueError, json.JSONDecodeError) as error:
        print(f"BLOCKED：{error}", file=sys.stderr)
        return 1
    markdown = render_markdown(data)
    page = render_html(data)
    if args.check:
        stale = []
        for path, expected in ((args.markdown, markdown), (args.html, page)):
            if not path.is_file() or path.read_text(encoding="utf-8") != expected:
                stale.append(str(path))
        if stale:
            print("BLOCKED：生成物过期：" + "、".join(stale), file=sys.stderr)
            return 1
        print(f"OK：{args.data} 与生成物一致")
        return 0
    args.markdown.parent.mkdir(parents=True, exist_ok=True)
    args.html.parent.mkdir(parents=True, exist_ok=True)
    args.markdown.write_text(markdown, encoding="utf-8")
    args.html.write_text(page, encoding="utf-8")
    print(f"已生成 {args.markdown} 与 {args.html}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
