#!/usr/bin/env python3
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(sys.platform == 'darwin', 'Requires Apple toolchain')
class PageOcrVmTest(unittest.TestCase):
    def test_region_walk(self):
        source = (ROOT / 'native_glitch/apple/PageOcrGlitch.swift').read_text()
        snapshot = source.split('  static func vmSnapshot(', 1)[1].split('\n  private func compile(', 1)[0]
        snapshot = '  static func vmSnapshot(' + snapshot
        for name in ('vm_region_recurse_64', 'mmap', 'munmap'):
            snapshot = snapshot.replace(name + '(', 'fake_' + name + '(')
        fixture = (ROOT / 'tool/test_page_ocr_vm_glitch.swift').read_text()
        with tempfile.TemporaryDirectory(prefix='page-ocr-vm-glitch-') as folder:
            root = Path(folder)
            main = root / 'main.swift'
            main.write_text('import Foundation\nimport Darwin\nenum Ocr {\n' + snapshot + '\n}\n' + fixture)
            binary = root / 'test'
            env = dict(os.environ, HOME=folder, CFFIXED_USER_HOME=folder)
            keychain = root / 'test.keychain-db'
            def security(*args):
                subprocess.run(['security', *args], check=True, env=env, capture_output=True)
            security('create-keychain', '-p', 'test-only', str(keychain))
            try:
                security('list-keychains', '-d', 'user', '-s', str(keychain))
                security('default-keychain', '-d', 'user', '-s', str(keychain))
                for optimization in ('-Onone', '-O'):
                    subprocess.run(['xcrun', 'swiftc', optimization, str(main), '-o', str(binary)],
                                   check=True, env=env, timeout=120)
                    result = subprocess.run([str(binary)], check=True, capture_output=True,
                                            text=True, env=env, timeout=15)
                    self.assertIn('PASS 13 region walks', result.stdout)
            finally:
                security('delete-keychain', str(keychain))


if __name__ == '__main__':
    unittest.main()
