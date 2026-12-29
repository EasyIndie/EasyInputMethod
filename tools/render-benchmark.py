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


def _find_row(data: dict, section_id: str, row_label: str) -> dict:
    section = next((item for item in data.get("sections", []) if item.get("id") == section_id), None)
    if section is None or section.get("kind") != "comparison":
        fail(f"对比表不存在：{section_id}")
    row = next((item for item in section.get("rows", []) if item.get("label") == row_label), None)
    if row is None:
        fail(f"对比行不存在：{section_id}/{row_label}")
    return row


def metric_values(data: dict, section_id: str, row_label: str, parse: str = "number") -> dict:
    row = _find_row(data, section_id, row_label)
    result = {}
    for product in data["product_order"]:
        raw = str(row["values"][product]).strip()
        if parse == "fraction":
            match = re.match(r"(\d+)\s*/\s*(\d+)", raw)
            if not match or int(match.group(2)) <= 0:
                fail(f"比例格式不符：{row_label}/{product}={raw!r}")
            num, den = int(match.group(1)), int(match.group(2))
            result[product] = dict(raw=raw, value=num / den, display=f"{num} / {den}")
        else:
            match = re.search(r"-?\d+(?:\.\d+)?", raw.replace(",", ""))
            if not match:
                fail(f"数值格式不符：{row_label}/{product}={raw!r}")
            result[product] = dict(raw=raw, value=float(match.group(0)), display=raw)
    return result


def compatibility_state(raw: str) -> str:
    raw = str(raw).strip()
    match = re.match(r"(\d+)\s*/\s*(\d+)", raw)
    if not match:
        return "blocked"
    passed, tested = int(match.group(1)), int(match.group(2))
    if tested == 0 or "预热 0" in raw:
        return "blocked"
    if passed == tested:
        return "pass"
    if passed > 0:
        return "partial"
    return "blocked"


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
    site = data.get("site")
    if not isinstance(site, dict):
        fail("缺少 site 展示配置")
    for key in ("lead", "method", "report_url"):
        if not isinstance(site.get(key), str) or not site[key].strip():
            fail(f"site 缺少 {key}")
    if root is not None and not (root / site["report_url"]).is_file():
        fail(f"site.report_url 不存在：{site['report_url']}")
    stats = site.get("stats")
    if not isinstance(stats, list) or not stats:
        fail("site.stats 非法")
    for item in stats:
        for key in ("value", "label", "note", "tone"):
            if not isinstance(item.get(key), str) or not item[key].strip():
                fail(f"site.stats 缺少 {key}")
        if item["tone"] not in ("good", "warn"):
            fail("site.stats tone 非法")
    charts = site.get("charts")
    if not isinstance(charts, list) or not charts:
        fail("site.charts 非法")
    chart_ids = set()
    for chart in charts:
        for key in ("id", "eyebrow", "title", "lead"):
            if not isinstance(chart.get(key), str) or not chart[key].strip():
                fail(f"site chart 缺少 {key}")
        if chart["id"] in chart_ids:
            fail(f"site chart id 重复：{chart['id']}")
        chart_ids.add(chart["id"])
        items = chart.get("items")
        if not isinstance(items, list) or not items:
            fail(f"site chart {chart['id']} 缺少 items")
        for item in items:
            for key in ("title", "hint", "section", "row", "better"):
                if not isinstance(item.get(key), str) or not item[key].strip():
                    fail(f"site chart {chart['id']} item 缺少 {key}")
            parse = item.get("parse", "number")
            if parse not in ("number", "fraction") or item["better"] not in ("lower", "higher"):
                fail(f"site chart {chart['id']} item 配置非法")
            metric_values(data, item["section"], item["row"], parse)
            if parse == "number" and not isinstance(item.get("unit", ""), str):
                fail("unit 非法")
    compatibility = site.get("compatibility")
    if not isinstance(compatibility, dict):
        fail("site.compatibility 非法")
    for key in ("eyebrow", "title", "lead", "note"):
        if not isinstance(compatibility.get(key), str) or not compatibility[key].strip():
            fail(f"site.compatibility 缺少 {key}")
    compat_rows = compatibility.get("rows")
    if not isinstance(compat_rows, list) or not compat_rows:
        fail("site.compatibility.rows 非法")
    for row in compat_rows:
        for key in ("label", "row"):
            if not isinstance(row.get(key), str) or not row[key].strip():
                fail(f"site.compatibility 行缺少 {key}")
        _find_row(data, "compatibility", row["row"])
    site_recs = site.get("recommendations")
    if not isinstance(site_recs, list) or not site_recs:
        fail("site.recommendations 非法")
    for item in site_recs:
        for key in ("tag", "title", "text", "goal"):
            if not isinstance(item.get(key), str) or not item[key].strip():
                fail(f"site.recommendations 缺少 {key}")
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
    site = data["site"]
    report_url = REPO + site["report_url"]

    def value_label(entry: dict, item: dict) -> str:
        raw = entry["raw"]
        unit = item.get("unit", "")
        if item.get("parse", "number") == "fraction":
            return raw.replace("/", " / ")
        return f"{raw} {unit}" if unit and unit not in raw else raw

    stats_html = "\n".join(
        f'''      <article class="stat stat-{html.escape(item["tone"])}">
        <strong>{h(item["value"])}</strong><span>{h(item["label"])}</span><small>{h(item["note"])}</small>
      </article>'''
        for item in site["stats"])

    chart_sections = []
    for index, chart in enumerate(site["charts"], 1):
        cards = []
        for item in chart["items"]:
            values = metric_values(data, item["section"], item["row"], item.get("parse", "number"))
            maximum = max((entry["value"] for entry in values.values()), default=0)
            ordered = sorted(order, key=lambda product: values[product]["value"],
                             reverse=item["better"] == "higher")
            rows_html = []
            for product in ordered:
                entry = values[product]
                width = 0 if maximum <= 0 else max(4, round(100 * entry["value"] / maximum, 1))
                rows_html.append(
                    f'''          <div class="bar-row{' own' if product in own else ''}">
            <span class="bar-label">{h(names[product])}</span>
            <span class="bar-track"><span class="bar-fill" style="width:{width}%"></span></span>
            <span class="bar-value">{h(value_label(entry, item))}</span>
          </div>''')
            aria = html.escape(item["title"] + "，按产品对比", quote=True)
            cards.append(f'''      <article class="chart-card">
        <div class="chart-head"><h3>{h(item["title"])}</h3><span>{h(item["hint"])}</span></div>
        <div class="bars" role="img" aria-label="{aria}">
{chr(10).join(rows_html)}
        </div>
      </article>''')
        chart_sections.append(f'''  <section class="section" id="{html.escape(chart["id"])}">
    <div class="section-head"><p class="section-label">{index:02d} · {h(chart["eyebrow"])}</p>
      <h2>{h(chart["title"])}</h2><p>{h(chart["lead"])}</p></div>
    <div class="chart-grid">
{chr(10).join(cards)}
    </div>
  </section>''')

    compat = site["compatibility"]
    compat_header = "".join(f'<div class="compat-head">{h(row["label"])}</div>' for row in compat["rows"])
    compat_rows = []
    for product in order:
        cells = []
        for row in compat["rows"]:
            raw = _find_row(data, "compatibility", row["row"])["values"][product]
            state = compatibility_state(raw)
            label = {"pass": "通过", "partial": "部分通过", "blocked": "未测"}[state]
            title = html.escape(str(raw), quote=True)
            cells.append(f'<div class="compat-cell compat-{state}" title="{title}"><span class="dot"></span>{label}</div>')
        compat_rows.append(f'        <div class="compat-row{" own" if product in own else ""}">'
                           f'<strong>{h(names[product])}</strong>{"".join(cells)}</div>')

    recommendations_html = "\n".join(
        f'''      <article class="next-card">
        <span class="next-tag">{h(item["tag"])}</span>
        <h3>{h(item["title"])}</h3>
        <p>{h(item["text"])}</p>
        <p class="goal"><strong>目标</strong> {h(item["goal"])}</p>
      </article>'''
        for item in site["recommendations"])

    return f'''<!DOCTYPE html>
<html lang="zh-Hans">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{h(data["title"])}，萤火虫 Lampyris</title>
<meta name="description" content="{html.escape(data["description"], quote=True)}">
<link rel="icon" href="favicon.ico" sizes="any">
<link rel="icon" type="image/png" sizes="64x64" href="assets/favicon.png">
<link rel="apple-touch-icon" href="assets/apple-touch-icon.png" sizes="180x180">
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
    <p class="lead">{h(site["lead"])}</p>
    <div class="actions">
      <a class="btn primary" href="#speed">看对比图表</a>
      <a class="btn" href="#next">下一步优化</a>
      <a class="btn" href="{html.escape(report_url, quote=True)}">完整技术报告</a>
    </div>
    <div class="trust"><span>5 款输入法</span><span>同一台 Mac</span><span>无加权总分</span></div>
  </section>

  <section class="stats" aria-label="关键数字">
{stats_html}
  </section>

{chr(10).join(chart_sections)}

  <section class="section" id="compatibility">
    <div class="section-head"><p class="section-label">{h(compat["eyebrow"])}</p>
      <h2>{h(compat["title"])}</h2><p>{h(compat["lead"])}</p></div>
    <div class="compat-card">
      <div class="compat-row compat-header"><strong>输入法</strong>{compat_header}</div>
{chr(10).join(compat_rows)}
    </div>
    <p class="compat-note">{h(compat["note"])}</p>
  </section>

  <section class="section" id="next">
    <div class="section-head"><p class="section-label">下一步优化</p>
      <h2>把力气花在用户能感受到的地方</h2>
      <p>每个方向都能回到同一套测试验证，不靠总分掩盖单项退化。</p></div>
    <div class="next-grid">
{recommendations_html}
    </div>
  </section>

  <section class="method-card">
    <p>{h(site["method"])}</p>
    <p class="method-links">
      <a href="{html.escape(report_url, quote=True)}">完整技术报告</a>
      <span>·</span>
      <a href="{REPO}benchmark/comparison.json">对比源数据</a>
      <span>·</span>
      <span>最近更新：{h(data["updated"])}</span>
    </p>
  </section>
</main>
{FOOTER}
</div>
</body>
</html>'''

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
