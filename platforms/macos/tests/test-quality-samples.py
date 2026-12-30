#!/usr/bin/env python3
"""Run the acceptance scripts with fake macOS processes, focus, keys and documents."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

TESTS = Path(__file__).resolve().parent
PROBE = TESTS.parents[2] / "tools/macos-probe"


def stub(path, body=":"):
    path.unlink(missing_ok=True)
    path.write_text("#!/bin/bash\nset -eu\n" + body + "\n")
    path.chmod(0o700)


class QualitySamples(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = home = Path(temp.name).resolve()
        self.probe = probe = home / "tools/macos-probe"
        tests = home / "platforms/macos/tests"
        cli = home / "target/release/ime-cli"
        tools = home / "bin"
        for path in [probe / "bin", tests, cli.parent, tools, home / "Library/Input Methods/Lampyris.app"]:
            path.mkdir(parents=True)
        shutil.copy(TESTS / "owned-resources.sh", tests)
        for name in ("quality-samples.sh", "isolated-host.sh", "expect-text.sh", "acceptance-auto.sh", "acceptance-full.sh"):
            shutil.copy(PROBE / name, probe)
        # No fallback to real GUI, launchctl, process control, or installed input methods.
        for name in "dirname basename mkdir mktemp head wc tr cat grep seq ls cp rm date sed awk tail".split():
            (tools / name).symlink_to(shutil.which(name))
        (tools / "python3").symlink_to(sys.executable)
        stub(tools / "sleep")
        stub(tools / "open", '[ -s "$OUT/support/config.toml" ]; : > "$HOME/host"')
        stub(tools / "pgrep", '[ "$2" = TextEdit ] || [ -f "$HOME/host" ] || exit 1; echo 123')
        stub(tools / "pkill", 'rm -f "$HOME/host"')
        stub(tools / "ps", 'echo "LAMPYRIS_SUPPORT_DIR=$OUT/support"')
        stub(tools / "launchctl", '[ "$1:$FAULT" != unsetenv:restore ]')
        stub(probe / "acceptance-preflight.sh", ': > "$OUT/ready"')
        stub(probe / "ime-state.sh", '[ "$SUPPORT" != "$OUT/support" ] || [ -f "$OUT/ready" ]')
        stub(probe / "guard-focus.sh", '[ "$FAULT" != focus ]')
        stub(probe / "cleanup-windows.sh", '[ "$3" = --processes-only ]')
        stub(probe / "bin/session", r"""
locked=false
if [ "$FAULT" = locked ]; then locked=true; fi
if [ "$FAULT" = relocked ] && [ -f "$HOME/created" ]; then locked=true; fi
printf '{"locked":%s,"on_console":true}\n' "$locked"
""")
        stub(probe / "bin/tissrc", r"""
if [ "$1" = select ]; then echo "$2" > "$HOME/restored"; exit 0; fi
if [ ! -f "$HOME/host" ] || [ -f "$HOME/restored" ]; then
    echo "current com.apple.keylayout.ABC"
else
    echo "current cn.jokerhub.inputmethod.Lampyris.default"
fi
""")
        stub(cli, r"""
[ "$1" = --config ] && [ "$2" = "$OUT/support/config.toml" ] || exit 1
read -r _ key value
if [ "$FAULT" != seed ]; then echo "$key = $value" >> "$2"; fi
echo "已设置 $key = $value"
""")
        stub(tools / "osascript", r"""
if [ "$1" = -e ]; then
    [[ "$2" = *"id of front window"*"AXFocusedUIElement"*"unix id"* ]] || exit 1
    [ "$FAULT" != identity ] || exit 1
    echo 123
    exit
fi
case "$2" in
    create) echo "$$ $3" >> "$HOME/created"; echo $$ ;;
    clear) : > "$HOME/body" ;;
    read) [ ! -f "$HOME/unreadable" ] || exit 1; cat "$HOME/body"; echo ;;
    close) echo "$5 $3" >> "$HOME/closed"; [ "$FAULT" != close ] ;;
    *) exit 1 ;;
esac""")
        stub(probe / "type-session.sh", r"""
[ "$2" = --source ]
case "$1:$3" in
    wqiy:cn.jokerhub.inputmethod.Lampyris.default) text=你 ;;
    abc:com.apple.keylayout.ABC) text=abc ;;
    'nihao ':cn.jokerhub.inputmethod.Lampyris.default) text=你好 ;;
    *) exit 1 ;;
esac
source=$3
if [ "$FAULT" = source ]; then source=wrong; fi
printf '{"text":"%s","current_source":"%s"}\n' "$text" "$source"
""")
        stub(probe / "bin/keytopid", r"""
[ "$1" = 123 ] && [ "$5" = --hid ] || exit 1
echo "$2" >> "$HOME/keys"
case "$FAULT" in
    delivery) exit 3 ;;
    skip) echo "skip token: $2" ;;
esac
case "$2" in
    ctrl) text='' ;;
    shiftc) if [ -f "$HOME/en" ]; then rm "$HOME/en"; else : > "$HOME/en"; fi; text='' ;;
    'wq ') if [ -f "$HOME/en" ]; then text='wq '; else text=你; fi ;;
    wqiy|'nihao[') text=你 ;;
    'r ') text=的 ;;
    'nihao ') if [ -f "$HOME/en" ]; then text='nihao '; else text=你好; fi ;;
    'zhongguo ') text=中国 ;;
    'zhonghuarenmingongheguo ') text=中华人民共和国 ;;
    'nihao .') text=你好。 ;;
    'nihao ,') text=你好， ;;
    "';'") text=‘’ ;;
    cg1) text=骊 ;;
    cg=1) text=马到成功 ;;
    cmd+z) text=''; if [ "$FAULT" = undo ]; then : > "$HOME/unreadable"; fi ;;
    'nihao nihao nihao nihao wqiy') text=你好你好你好你好你 ;;
    3.14|3,14) text=$2 ;;
    'nih '|'nihc ') text=你好 ;;
    'nihao]') text=好 ;;
    'beijing;opt+2;[') text=背 ;;
    'beijing;opt+2;]') text=景 ;;
    'beijing;opt+2;space') text=背景 ;;
    'nihaoshijie2;return') text=你好shijie ;;
    '12;shift+semicolon;30') text=12:30 ;;
    'shift+/') text=？ ;;
    'shift+semicolon') text=： ;;
    'nihao;semicolon;return') text=你hao ;;
    'riqi ') text=$(date '+%Y年%-m月%-d日') ;;
    'shijian ') text=$(date +%H:%M) ;;
    'xingqi ') days=(日 一 二 三 四 五 六); text=星期${days[$(date +%w)]} ;;
    'jgh ') text=是 ;;
    'zhuang ') text=装; printf '装\t1\n' > "$OUT/support/weak-chars.tsv" ;;
    *) exit 1 ;;
esac
if [ "$FAULT" = wrong ] && [ ! -f "$HOME/en" ]; then
    case "$2" in
        wqiy) text=你你 ;;
        'r ') text=错 ;;
        'nihao ') text=错你好 ;;
        'nihao .') text=。 ;;
        'zhongguo ') text=$'中国\n' ;;
        'jgh ') text=$'是\n多' ;;
        cg=1) text=骊 ;;
        'beijing;opt+2;[') text=北 ;;
        'nihao nihao nihao nihao wqiy') text=你好你好你好你好 ;;
    esac
fi
printf %s "$text" > "$HOME/body"
echo "posted to $1"
""")

    def probe_run(self, fault="", code=0):
        home = self.home
        out = home / ("out-" + fault)
        for name in ("host", "restored"):
            (home / name).unlink(missing_ok=True)
        result = subprocess.run(
            ["/bin/bash", self.probe / "quality-samples.sh"], cwd=home,
            env=dict(PATH=str(home / "bin"), HOME=str(home), OUT=str(out), FAULT=fault, LANG="en_US.UTF-8"),
            capture_output=True, text=True, timeout=90,
        )
        self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        if (home / "created").exists():
            self.assertCountEqual((home / "created").read_text().splitlines(),
                                  (home / "closed").read_text().splitlines())
        if code == 78:
            self.assertNotIn('"result": "PASS"', result.stdout)
            self.assertIn("BLOCKED", result.stdout + result.stderr)
        return result.stdout

    def test_hotkeys_require_exact_text_and_successful_perf(self):
        config = self.home / "config.toml"
        config.write_text('mode = "mixed"\n')
        stub(self.probe / "type-session.sh", r"""
case "$1" in
    'wq ') if [ -f "$HOME/en" ]; then text='wq '; else text=你; fi ;;
    'shiftc;abc') : > "$HOME/en"; text=abc ;;
    shiftc) rm "$HOME/en"; exit ;;
    'shiftc;shiftc;wq '|'opt+m;opt+m;opt+m;wq ')
        if [ "$FAULT" = wrong ]; then text=错; else text=你; fi ;;
    'opt+p;.;opt+p;.') text=.。 ;;
    'opt+f;12;opt+f;12') text=１２12 ;;
    'opt+t;xuexi ') if [ -f "$HOME/t" ]; then rm "$HOME/t"; text=学习; else : > "$HOME/t"; text=學習; fi ;;
    *) exit 1 ;;
esac
printf '{"text":"%s","current_source":"%s"}\n' "$text" "$3"
""")
        stub(self.probe / "perf-session.sh", """echo '{"result": "PASS"}'
[ "$FAULT" != perf ]""")
        for fault, code in [("", 0), ("wrong", 1), ("perf", 1)]:
            result = subprocess.run(
                ["/bin/sh", self.probe / "acceptance-auto.sh"], cwd=self.home,
                env=dict(PATH=str(self.home / "bin"), HOME=str(self.home), SUPPORT=str(self.home),
                         OUT=str(self.home / "auto"), FAULT=fault),
                capture_output=True, text=True, timeout=30,
            )
            self.assertEqual(result.returncode, code, result.stdout + result.stderr)
            self.assertEqual(json.loads(result.stdout.splitlines()[-1])["result"], "FAIL" if code else "PASS")
            if fault == "wrong":
                for name in ("Shift 切回中文", "⌥M 模式循环"):
                    self.assertRegex(result.stdout, rf"(?m)^{name} +FAIL")

    def test_partial_delivery_never_replays_or_accepts_early_output(self):
        home = self.home
        tools = home / "bin"
        shutil.copy(PROBE / "type-session.sh", self.probe)
        stub(tools / "open")
        stub(tools / "pgrep", "echo 123")
        stub(tools / "mktemp", 'echo "$HOME/report"')
        stub(tools / "sleep", "/bin/sleep 0.02")
        stub(tools / "osascript", 'echo "$2" >> "$HOME/activations"')
        stub(self.probe / "cleanup-windows.sh")
        stub(self.probe / "bin/keytopid", r"""
if [ "$2" = ctrl ]; then
    if [ "$FAULT" = background ] && [ ! -f "$HOME/activations" ]; then exit 3; fi
    exit 0
fi
echo "$2" >> "$HOME/sent"
if [ "$FAULT" = before ] && [ ! -f "$HOME/retry" ]; then
    : > "$HOME/retry"
    exit 3
fi
[ "$FAULT" != partial ] || exit 5
echo '{"text":"你","keys_seen":4}' > "$HOME/report"
if [ "$FAULT" = early ]; then exit 5; fi
""")
        for fault, code, count in [("partial", 78, 1), ("early", 78, 1), ("before", 0, 2),
                                   ("background", 0, 1)]:
            with self.subTest(fault=fault):
                (home / "sent").unlink(missing_ok=True)
                result = subprocess.run(
                    ["/bin/sh", self.probe / "type-session.sh", "wqiy"],
                    env=dict(PATH=str(tools), HOME=str(home), FAULT=fault),
                    capture_output=True, text=True, timeout=20)
                self.assertEqual(result.returncode, code, result.stdout + result.stderr)
                self.assertEqual((home / "sent").read_text().splitlines(), ["wqiy"] * count)
                activations = home / "activations"
                if fault == "background":
                    request, = activations.read_text().splitlines()
                    self.assertIn('unix id is 123 and name is "imetype"', request)
                else:
                    self.assertFalse(activations.exists())
                if code == 0:
                    self.assertEqual(json.loads(result.stdout)["text"], "你")

    def test_soak_stays_isolated_and_restores_after_delivery_failure(self):
        home = self.home
        shutil.copy(PROBE / "soak-session.sh", self.probe)
        stub(self.probe / "bin/footprint", "echo 31")
        stub(home / "bin/lsof", "echo p123")
        stub(self.probe / "ime-state.sh", r"""
[ "$SUPPORT" = "$OUT/support" ] && [ "$1" = --snapshot ] || exit 1
echo 'mode=mixed punctuation=chinese full_width=half chinese_variant=simplified' > "$2"
""")
        stub(self.probe / "type-session.sh", ': > "$HOME/attempted"; exit 78')
        for fault in ("locked", "delivery"):
            result = subprocess.run(
                ["/bin/bash", self.probe / "soak-session.sh"], cwd=home,
                env=dict(PATH=str(home / "bin"), HOME=str(home), ISOLATE="0", FAULT=fault,
                         OUT=str(home / "soak"), MINUTES="1"), capture_output=True, text=True, timeout=20)
            self.assertEqual(result.returncode, 78, result.stdout + result.stderr)
            self.assertNotIn('"PASS"', result.stdout)
            self.assertEqual((home / "attempted").exists(), fault == "delivery")
        self.assertEqual((home / "restored").read_text().strip(), "com.apple.keylayout.ABC")

    def test_full_stops_before_memory_when_quality_blocked(self):
        stub(self.probe / "acceptance-auto.sh")
        stub(self.probe / "quality-samples.sh", "exit 78")
        stub(self.probe / "memory-gate.sh", ': > "$HOME/memory"')
        result = subprocess.run(
            ["/bin/sh", self.probe / "acceptance-full.sh"], cwd=self.home,
            env=dict(PATH=str(self.home / "bin"), HOME=str(self.home), OUT=str(self.home / "full")),
            capture_output=True, text=True, timeout=30,
        )
        self.assertEqual(result.returncode, 78, result.stdout + result.stderr)
        self.assertEqual(json.loads(result.stdout.splitlines()[-1])["result"], "BLOCKED")
        self.assertFalse((self.home / "memory").exists())

    def test_full_runs_soak_once_and_reports_incomplete_evidence(self):
        home = self.home
        stub(self.probe / "acceptance-auto.sh", 'echo "$SOAK_MINUTES" >> "$HOME/auto"')
        stub(self.probe / "quality-samples.sh")
        stub(self.probe / "soak-session.sh", 'echo "$MINUTES" >> "$HOME/soak"; exit 78')
        result = subprocess.run(
            ["/bin/sh", self.probe / "acceptance-full.sh"], cwd=home,
            env=dict(PATH=str(home / "bin"), HOME=str(home), OUT=str(home / "full"),
                     SKIP_MEMORY="1", SOAK_MINUTES="30", SKIP_SOAK="0"),
            capture_output=True, text=True, timeout=20)
        self.assertEqual(result.returncode, 78, result.stdout + result.stderr)
        self.assertEqual(json.loads(result.stdout.splitlines()[-1])["result"], "BLOCKED")
        self.assertEqual((home / "auto").read_text(), "0\n")
        self.assertEqual((home / "soak").read_text(), "30\n")

    def test_all_samples(self):
        report = json.loads(self.probe_run().splitlines()[-1])
        self.assertEqual((self.home / "restored").read_text().strip(), "com.apple.keylayout.ABC")
        self.assertEqual((report["total"], report["failed"], report["blocked"], report["result"]),
                         (33, 0, 0, "PASS"))

    def test_wrong_full_text_and_disabled_paging_fail(self):
        output = self.probe_run("wrong", 1)
        self.assertRegex(output, r"(?m)^高亮词取首字 +FAIL +期望「背」，实得「北」$")
        self.assertEqual(json.loads(output.splitlines()[-1])["total"], 33)
        for name in ("五笔四码自动上屏", "五笔一级简码", "混输拼音兜底（两字）", "中文标点句号",
                     "全拼双字词", "三级简码", "组合态翻页选词", "长文本不丢字", "撤销回到空态", "失焦再回来不丢字"):
            self.assertRegex(output, rf"(?m)^{name} +FAIL")
        self.assertEqual(json.loads(output.splitlines()[-1])["result"], "FAIL")

    def test_no_keys_without_focus_or_identity(self):
        for fault in ("focus", "identity", "relocked"):
            with self.subTest(fault=fault):
                self.probe_run(fault, 78)
                self.assertFalse((self.home / "keys").exists())

    def test_invalid_evidence_or_cleanup_blocks(self):
        for fault in ("skip", "delivery", "source", "close", "restore", "undo"):
            with self.subTest(fault=fault):
                self.probe_run(fault, 78)

    def test_locked_console_does_not_restart_host(self):
        self.probe_run("locked", 78)
        self.assertFalse((self.home / "host").exists())
        self.assertFalse((self.home / "out-locked/support").exists())

    def test_missing_seed_blocks_before_restart(self):
        self.probe_run("seed", 78)
        for marker in ("host", "keys", "out-seed/ready"):
            self.assertFalse((self.home / marker).exists())

    def test_stale_support_rejected_before_typing(self):
        (self.home / "out-stale/support").mkdir(parents=True)
        self.probe_run("stale", 78)
        self.assertFalse((self.home / "keys").exists())


if __name__ == "__main__":
    unittest.main()
