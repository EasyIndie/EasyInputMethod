"""CI runner policy regression (ADR-464)."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[3]
WORKFLOWS = ROOT / '.github' / 'workflows'


class CiRunnerPolicyTests(unittest.TestCase):
    def read(self, name):
        return (WORKFLOWS / name).read_text(encoding='utf-8')

    def test_required_macos_job_uses_intel_pool(self):
        text = self.read('ci.yml')
        self.assertIn("lane == 'docs' && 'ubuntu-latest' || 'macos-26-intel'", text)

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


if __name__ == '__main__':
    unittest.main()
