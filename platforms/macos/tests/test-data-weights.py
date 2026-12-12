"""码表权重口径不变量（ADR-400/401）。

长约束是两条：
1. **单字/词组同源**：权重 ≥2 的条目必须等于 jieba `dict.txt` 的词频（ADR-400 更正了"两套语料"的旧说法）；
2. **兜底可区分**：jieba 的最小词频是 2，所以 0/1 只可能是兜底——
   单字 1 = GB2312 内、0 = GB2312 集外；多字条目 1 = 非 jieba 来源（D15/D16 自编组合词）。
数据或生成器漂移时这里会红。
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[3]


def rows(path, *, comments=True):
    out = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line or (comments and line.startswith("#")):
            continue
        out.append(line.split("\t"))
    return out


class DataWeightTests(unittest.TestCase):
    def setUp(self):
        self.jieba = {}
        jieba_path = ROOT / "data/sources/jieba-dict.txt"
        # jieba dict 是**下载**来的源数据（MIT，不入库）：CI 的某些作业不下载它，此时跳过依赖它的断言。
        if jieba_path.exists():
            for line in jieba_path.read_text(encoding="utf-8").splitlines():
                p = line.split()
                if len(p) >= 2 and p[1].isdigit():
                    self.jieba[p[0]] = max(self.jieba.get(p[0], 0), int(p[1]))
        self.core = [
            (r[0], r[1], int(r[2]))
            for r in rows(ROOT / "data/generated/wubi86-core.tsv")
            if len(r) >= 3 and r[2].lstrip("-").isdigit()
        ]
        self.gb2312 = set()
        for name in ("gb2312-level1.txt", "gb2312-level2.txt"):
            text = (ROOT / "data/generated" / name).read_text(encoding="utf-8")
            self.gb2312.update(ch for ch in text if not ch.isspace() and ch != "#")

    def test_jieba_minimum_leaves_room_for_priors(self):
        if not self.jieba:
            self.skipTest("jieba dict 未下载（fetch-jieba-dict.sh）；该断言只在有源数据时生效")
        self.assertGreaterEqual(min(self.jieba.values()), 2,
                                "jieba 词频出现 0/1：兜底权重不再可区分（ADR-401 的前提被破坏）")

    def test_single_char_weights_equal_jieba_or_documented_prior(self):
        if not self.jieba:
            self.skipTest("jieba dict 未下载（fetch-jieba-dict.sh）；该断言只在有源数据时生效")
        bad = []
        for code, text, weight in self.core:
            if len(text) != 1:
                continue
            expected = self.jieba.get(text)
            if expected is not None:
                if weight != expected:
                    bad.append((code, text, weight, expected))
            else:
                prior = 1 if text in self.gb2312 else 0
                if weight != prior:
                    bad.append((code, text, weight, prior))
        self.assertEqual(bad[:10], [], f"单字权重与 jieba/兜底档不符（{len(bad)} 条）")

    def test_multi_char_weights_never_use_the_prior_lane(self):
        bad = [row for row in self.core if len(row[1]) > 1 and row[2] == 0]
        self.assertEqual(bad[:10], [], f"多字条目不该用 0 兜底（{len(bad)} 条）")

    def test_prior_lanes_are_populated(self):
        singles = [(t, w) for _, t, w in self.core if len(t) == 1]
        inside = [t for t, w in singles if w == 1]
        outside = [t for t, w in singles if w == 0]
        self.assertGreater(len(inside), 0, "GB2312 内兜底档不应为空")
        self.assertGreater(len(outside), 0, "GB2312 集外兜底档不应为空")
        self.assertTrue(all(t in self.gb2312 for t in inside), "权重 1 的单字必须都在 GB2312 内")
        self.assertTrue(all(t not in self.gb2312 for t in outside), "权重 0 的单字必须都在 GB2312 外")


if __name__ == "__main__":
    unittest.main()
