"""CI runner policy regression (ADR-464)."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[3]
WORKFLOWS = ROOT / '.github' / 'workflows'


class CiRunnerPolicyTests(unittest.TestCase):
    def read(self, name):
        return (WORKFLOWS / name).read_text(encoding='utf-8')

    def test_required_macos_job_pins_arm64(self):
        text = self.read('ci.yml')
        self.assertIn("lane == 'docs' && 'ubuntu-latest' || 'macos-26'", text)

    def test_nightly_and_specialized_workflows_pin_primary_arch(self):
        self.assertIn('runs-on: macos-26\n', self.read('macos-nightly.yml'))
        for name in ('isolated-imk-notary.yml', 'isolated-update-drill.yml',
                     'update-signing-check.yml', 'video.yml'):
            self.assertIn('runs-on: macos-26\n', self.read(name), name)

    def test_acceptance_and_release_default_to_macos_26_with_override(self):
        for name in ('macos-acceptance.yml', 'release.yml'):
            text = self.read(name)
            self.assertIn('default: macos-26\n', text, name)
            self.assertIn("inputs.runner || 'macos-26'", text, name)
            self.assertIn('macos-26-intel', text, name)

    def test_no_workflow_uses_floating_or_deprecated_macos_label(self):
        for path in sorted(WORKFLOWS.glob('*.yml')):
            text = path.read_text(encoding='utf-8')
            self.assertNotIn('macos-latest', text, path.name)
            self.assertNotIn('macos-15', text, path.name)


class CiActionPinTests(unittest.TestCase):
    """GitHub Actions must be pinned and must not keep Node.js 20 runtimes."""

    NODE20_PINS = {
        'actions/checkout@11d5960a326750d5838078e36cf38b85af677262',
        'actions/upload-artifact@ea165f8d65b6e75b540449e92b4886f43607fa02',
        'actions/configure-pages@983d7736d9b0ae728b81ab479565c72886d7745b',
        'actions/deploy-pages@d6db90164ac5ed86f2b6aed7e0febac5b3c0c03e',
        'actions/upload-pages-artifact@56afc609e74202658d3ffba0e8f6dda462b719fa',
    }

    def test_workflow_actions_are_commit_pinned(self):
        for path in sorted(WORKFLOWS.glob('*.yml')):
            for line in path.read_text(encoding='utf-8').splitlines():
                if 'uses:' not in line:
                    continue
                action = line.split('uses:', 1)[1].strip()
                if action.startswith('./'):
                    continue
                self.assertRegex(action, r'^[^\s]+@[0-9a-f]{40}(?:\s+#\s+\S+)?$', f'{path.name}: {line.strip()}')

    def test_no_node20_deprecated_action_pins(self):
        for path in sorted(WORKFLOWS.glob('*.yml')):
            text = path.read_text(encoding='utf-8')
            for pin in self.NODE20_PINS:
                self.assertNotIn(pin, text, f'{path.name} 仍使用 Node.js 20 Action：{pin}')


if __name__ == '__main__':
    unittest.main()
