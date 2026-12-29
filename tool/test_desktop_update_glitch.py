import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest


ROOT = Path(__file__).resolve().parent.parent


class DesktopUpdateCheck(unittest.TestCase):
    def test_public_metadata_and_missing_package(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            for platform in ('macos', 'windows-x64'):
                (path / f'mangayomi-glitch-test-{platform}.zip').write_bytes(b'package')
            linux = path / 'mangayomi-glitch-test-linux-x86_64.AppImage'
            linux.write_bytes(b'linux package')
            command = ['sh', str(ROOT / 'tool/desktop_update_feed_glitch.sh'), directory, 'https://example.com']
            data = json.loads(subprocess.check_output(command))
            self.assertEqual(data['macos']['sha256'], hashlib.sha256(b'package').hexdigest())
            self.assertEqual(data['windows']['size'], 7)
            self.assertEqual(data['linux']['sha256'], hashlib.sha256(b'linux package').hexdigest())
            linux.unlink()
            self.assertNotEqual(subprocess.run(command, stdout=subprocess.DEVNULL).returncode, 0)
            linux.write_bytes(b'linux package')
            (path / 'mangayomi-glitch-test-windows-x64.zip').unlink()
            self.assertNotEqual(subprocess.run(command, stdout=subprocess.DEVNULL).returncode, 0)

    @unittest.skipUnless(os.uname().sysname == 'Darwin', 'macOS helper')
    def test_wait_replace_restart_and_rollback(self):
        for success in (True, False):
            with self.subTest(success=success), tempfile.TemporaryDirectory(prefix='update spaces [] ') as directory:
                root = Path(directory)
                target = root / 'Mangayomi Glitch.app'
                target.mkdir()
                (target / 'old').write_text('previous version')
                (root / 'personal.db').write_text('keep')
                work = root / '.mangayomi-update-test'
                executable = work / 'new/Mangayomi Glitch.app/Contents/MacOS/Mangayomi Glitch'
                executable.parent.mkdir(parents=True)
                executable.write_text('#!/bin/sh\n' + (
                    'echo $$ > "$MANGAYOMI_UPDATE_WORK/../child.pid"\ntouch "$MANGAYOMI_UPDATE_WORK/app-ready"\nexec /bin/sleep 30\n'
                    if success else 'exit 9\n'))
                executable.chmod(0o755)
                script = work / 'install.sh'
                shutil.copy(ROOT / 'assets/desktop_update_glitch/desktop_update_glitch.sh', script)
                parent = subprocess.Popen(['sleep', '1'])
                helper = subprocess.Popen(['sh', str(script), str(work), str(target), str(parent.pid)])
                try:
                    time.sleep(.2)
                    self.assertTrue((target / 'old').exists(), 'must wait for the current app to exit')
                    parent.wait(timeout=5)
                    code = helper.wait(timeout=15)
                    self.assertEqual(code, 0 if success else 1)
                    self.assertEqual((root / 'personal.db').read_text(), 'keep')
                    if success:
                        self.assertFalse((target / 'old').exists())
                        self.assertFalse(work.exists())
                    else:
                        self.assertEqual((target / 'old').read_text(), 'previous version')
                        self.assertTrue((work / 'failed.app').exists())
                finally:
                    if parent.poll() is None: parent.kill()
                    if helper.poll() is None: helper.kill()
                    child = root / 'child.pid'
                    if child.exists():
                        try: os.kill(int(child.read_text()), 15)
                        except ProcessLookupError: pass


if __name__ == '__main__':
    unittest.main()
