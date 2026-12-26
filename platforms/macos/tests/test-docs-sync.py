"""版本、发布稿、HANDOFF、ROADMAP 必须互相对得上（报告235）。

踩过的坑：HANDOFF 停 1.0.0 而仓库已到 1.1.0；发布说明停在 0.1.15 而实际已发 1.0.2。
这类偏差靠"记得更新"解决不了，这里做成机器检查。
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[3]


def cargo_version() -> str:
    text = (ROOT / 'Cargo.toml').read_text(encoding='utf-8')
    return re.search(r'^version\s*=\s*"([^"]+)"', text, re.M).group(1)


def build_number() -> str:
    return (ROOT / 'packaging/build-number').read_text(encoding='utf-8').strip()


class DocsSyncTests(unittest.TestCase):
    def setUp(self):
        self.version = cargo_version()
        self.build = build_number()
        self.handoff = (ROOT / 'HANDOFF.md').read_text(encoding='utf-8')
        self.roadmap = (ROOT / 'ROADMAP.md').read_text(encoding='utf-8')

    def test_release_notes_exist_for_released_versions(self):
        """已打 tag 的版本必须有发布稿；开发中的版本（还没 tag）允许暂缺。"""
        tags = subprocess.run(['git', 'tag', '--list', f'v{self.version}'], cwd=ROOT,
                              capture_output=True, text=True).stdout.strip()
        notes = ROOT / 'docs/releases' / f'{self.version}.md'
        if tags:
            self.assertTrue(notes.is_file(), f'v{self.version} 已打 tag，但缺少 docs/releases/{self.version}.md')
        else:
            self.assertTrue(notes.is_file() or self.version.endswith('.0'),
                            f'开发中的 {self.version} 应至少能说明发布稿计划')

    def test_roadmap_has_current_train(self):
        """ROADMAP 顶部要有发布列车小节，且当前 Cargo 版本必须出现在里面。"""
        self.assertIn('## 当前发布列车', self.roadmap, 'ROADMAP 顶部缺少「当前发布列车」小节')
        start = self.roadmap.index('## 当前发布列车')
        end = self.roadmap.find('## 历史任务', start)
        train = self.roadmap[start:end if end != -1 else len(self.roadmap)]
        self.assertIn(self.version, train,
                      f'当前版本 {self.version} 没出现在发布列车小节里（Cargo 与 ROADMAP 脱节）')
        self.assertIn('### 发布对账', self.roadmap, 'ROADMAP 必须保留发布对账清单')
        self.assertIn('## 历史任务', self.roadmap, 'ROADMAP 必须把历史任务与当前列车分开')

    def test_handoff_matches_version_and_build(self):
        current = self.handoff.split("## 1.", 1)[0]
        self.assertRegex(current, rf"(?m)^- \*\*{re.escape(self.version)} / build {self.build}\b")

    def test_generated_handoff_uses_checkout_and_protected_workflow(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            scripts = root / "scripts"
            scripts.mkdir()
            (root / "HANDOFF.md").write_text(self.handoff)
            script = scripts / "handoff-status.sh"
            shutil.copy(ROOT / "scripts" / script.name, script)
            for args in (["init", "-q", "-b", "fixture"], ["-c", "user.name=Test",
                         "-c", "user.email=test@example.org", "commit", "--allow-empty",
                         "--no-gpg-sign", "-qm", "fixture"]):
                subprocess.run(["git", *args], cwd=root, check=True, env=env_for(root))
            sha = subprocess.check_output(["git", "rev-parse", "--short", "HEAD"],
                                          cwd=root, text=True, env=env_for(root)).strip()
            output = subprocess.check_output(["/bin/bash", script, "--for=device", "--prompt"],
                                             cwd=root, text=True, env=env_for(root))
            prompt = output.split("```text", 1)[1]
            self.assertIn(f"分支：fixture @ {sha}", prompt)
            self.assertIn("git switch dev && git pull --ff-only origin dev", prompt)
            self.assertIn("dev → main", prompt)
            self.assertIn("ZIP SHA 和执行 SHA", prompt)
            self.assertNotRegex(prompt, r"(checkout|switch|推送|直推|push(?: origin)?)\s*main\b|待装包：")


def env_for(root):
    return {"HOME": str(root), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "GIT_CONFIG_NOSYSTEM": "1"}


if __name__ == '__main__':
    unittest.main()
