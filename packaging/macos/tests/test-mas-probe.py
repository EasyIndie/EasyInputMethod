#!/usr/bin/env python3
"""离线回归：MAS Gate 1 探针的签名边界与判定契约（ADR-402）。

守两件事：
  1. 探针身份/entitlements 必须是"最干净的一档"（1A）——
     只有 app-sandbox + mach-register，没有网络，也没有文件系统临时例外；
     任何一项被悄悄放开，Gate 1 的绿灯就不再能证明商店可用。
  2. 探针的判定口径固定：注册 + 回读 + 自清场，且不批量启用输入源、
     不写真实 Application Support。

运行态检查（会真的调用 TIS 注册，需人工确认）默认关闭：
    LAMPYRIS_MAS_PROBE_RUN=1 python3 packaging/macos/tests/test-mas-probe.py
"""
import json
import os
from pathlib import Path
import plistlib
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[3]
ENTITLEMENTS = ROOT / 'platforms/macos/Lampyris-mas-probe.entitlements'
ENTITLEMENTS_1B = ROOT / 'platforms/macos/Lampyris-mas-probe-1b.entitlements'
BUILD_SH = ROOT / 'platforms/macos/build.sh'
MAIN_SWIFT = ROOT / 'platforms/macos/Sources/main.swift'
PROBE_SWIFT = ROOT / 'platforms/macos/Sources/MasProbe.swift'
PROBE_APP = ROOT / 'platforms/macos/build/LampyrisStoreProbe.app'
PROBE_ID = 'cn.jokerhub.inputmethod.Lampyris.storeprobe'
CONNECTION = PROBE_ID + '_Connection'
SOURCE_ID = PROBE_ID + '.default'


class MasProbeContractTests(unittest.TestCase):
    def test_entitlements_stay_minimal(self):
        data = plistlib.loads(ENTITLEMENTS.read_bytes())
        self.assertIs(data.get('com.apple.security.app-sandbox'), True)
        self.assertEqual(data.get('com.apple.security.temporary-exception.mach-register.global-name'),
                         CONNECTION)
        # 1A 档的定义：不申请网络、不申请任何文件系统例外。
        # 若将来启用 1B（home-relative-path.read-write），必须另开文件并重写本断言。
        for key in data:
            self.assertFalse(key.startswith('com.apple.security.network.'),
                             f'探针不得申请网络权限：{key}')
            self.assertFalse(key.startswith('com.apple.security.temporary-exception.files.'),
                             f'探针 1A 档不得申请文件系统例外：{key}')
        self.assertEqual(set(data), {
            'com.apple.security.app-sandbox',
            'com.apple.security.temporary-exception.mach-register.global-name',
        })

    def test_1b_exception_is_narrow(self):
        # 1B 档才允许文件例外；它必须只放行输入法扫描目录，不得顺手放开别的路径。
        data = plistlib.loads(ENTITLEMENTS_1B.read_bytes())
        self.assertIs(data.get('com.apple.security.app-sandbox'), True)
        self.assertEqual(
            data.get('com.apple.security.temporary-exception.files.home-relative-path.read-write'),
            ['/Library/Input Methods/'])
        for key in data:
            self.assertFalse(key.startswith('com.apple.security.network.'), f'不得申请网络：{key}')
        # 1A 与 1B 必须只差这一条，防止两档漂移后判定失去对照意义。
        minimal = plistlib.loads(ENTITLEMENTS.read_bytes())
        self.assertEqual(set(data) - set(minimal),
                         {'com.apple.security.temporary-exception.files.home-relative-path.read-write'})
        self.assertEqual(set(minimal) - set(data), set())

    def test_build_script_defines_probe_lane(self):
        script = BUILD_SH.read_text(encoding='utf-8')
        self.assertIn('--mas-probe)', script)
        self.assertIn(f'PROBE_ID="${{PROBE_ID:-{PROBE_ID}}}"', script)
        self.assertIn('Lampyris-mas-probe.entitlements', script)
        self.assertIn('-D MAS_PROBE', script)
        self.assertEqual(script.count('--mas-probe)'), 1, '只应有一个参数分支')
        self.assertIn('--mas-probe-1b)', script)
        self.assertIn('Lampyris-mas-probe-1b.entitlements', script)

    def test_main_routes_probe_before_any_init(self):
        main = MAIN_SWIFT.read_text(encoding='utf-8')
        self.assertIn('#if MAS_PROBE', main)
        self.assertIn('MasProbe.run()', main)
        # 探针必须在 ime_config_init / IMKServer 之前接管。
        self.assertLess(main.index('MasProbe.run()'), main.index('ime_config_init('))
        self.assertLess(main.index('MasProbe.run()'), main.index('IMKServer('))

    def test_probe_verdict_is_register_plus_readback(self):
        probe = PROBE_SWIFT.read_text(encoding='utf-8')
        self.assertIn('TISRegisterInputSource', probe)
        self.assertIn('TISCreateInputSourceList(nil, true)', probe)
        self.assertIn('tsInputModeListKey', probe)
        self.assertIn('expectedSourceID', probe)
        self.assertIn('TISDisableInputSource', probe)
        self.assertLess(probe.index('TISRegisterInputSource'), probe.index('TISDisableInputSource'))
        # 不得批量启用输入源或切换用户当前输入源。
        self.assertNotIn('TISEnableInputSource', probe)
        self.assertNotIn('TISSelectInputSource', probe)
        # 配置只经 ime-config；不得直接写用户真实目录。
        self.assertIn('ime_config_init', probe)
        self.assertNotIn('NSHomeDirectory() + "/Library/Application Support', probe)

    def test_identity_is_not_the_website_channel(self):
        probe = PROBE_SWIFT.read_text(encoding='utf-8')
        entitlements = plistlib.loads(ENTITLEMENTS.read_bytes())
        script = BUILD_SH.read_text(encoding='utf-8')
        for text in (probe, script):
            self.assertNotIn('cn.jokerhub.inputmethod.Lampyris.default', text)
        self.assertEqual(entitlements['com.apple.security.temporary-exception.mach-register.global-name'],
                         CONNECTION)


@unittest.skipUnless(os.environ.get('LAMPYRIS_MAS_PROBE_RUN') == '1',
                     '设置 LAMPYRIS_MAS_PROBE_RUN=1 才执行（会真的注册输入源）')
@unittest.skipUnless(os.uname().sysname == 'Darwin', 'requires macOS')
class MasProbeRuntimeTests(unittest.TestCase):
    def test_probe_reports_gate1_verdict(self):
        self.assertTrue(PROBE_APP.is_dir(), f'先跑：./platforms/macos/build.sh --mas-probe')
        binary = PROBE_APP / 'Contents/MacOS/Lampyris'
        completed = subprocess.run([str(binary), '--mas-probe'],
                                   capture_output=True, text=True, timeout=60)
        self.assertTrue(completed.stdout.strip(), f'探针无输出：{completed.stderr}')
        result = json.loads(completed.stdout.strip().splitlines()[-1])
        self.assertTrue(result.get('sandboxed'), '探针必须在沙盒进程内运行')
        self.assertTrue(result['sandboxed'], '探针必须在沙盒进程内运行')
        self.assertTrue(result['config']['in_container'], '配置必须落在容器内')
        self.assertEqual(result['config'].get('read'), '7')
        self.assertIn(result.get('gate1'), {'ENABLED', 'BLOCKED'})
        if result['gate1'] == 'BLOCKED':
            self.fail(f"Gate 1 BLOCKED：register_status={result.get('register_status')} "
                      f"matched={result.get('matched')}")


if __name__ == '__main__':
    unittest.main(verbosity=2)
