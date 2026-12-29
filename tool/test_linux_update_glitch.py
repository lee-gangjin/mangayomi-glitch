import hashlib
import os
import pwd
from pathlib import Path
import shutil
import signal
import subprocess
import tempfile
import time
import unittest


SCRIPT = Path(__file__).resolve().parent.parent / 'assets/desktop_update_glitch/linux_update_glitch.sh'


@unittest.skipUnless(os.uname().sysname == 'Linux', 'Linux helper')
class LinuxUpdateCheck(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory(prefix='update spaces [] ')
        self.root = Path(self.folder.name)
        self.target = self.root / 'Mangayomi Glitch.AppImage'
        self.original = b'#!/bin/sh\numask > "${0%/*}/umask"\necho "$PATH" > "${0%/*}/restored"\n'
        self.target.write_bytes(self.original)
        self.target.chmod(0o700)
        self.work = self.root / '.mangayomi-update-test'
        self.work.mkdir(mode=0o700)
        self.script = self.work / 'linux_update_glitch.sh'
        shutil.copyfile(SCRIPT, self.script)
        self.new = self.work / 'package.AppImage'
        (self.work / 'config.json').write_text('{}')
        (self.root / 'personal.db').write_text('keep')
        self.processes = []

    def tearDown(self):
        for process in self.processes:
            if process.poll() is None:
                process.kill()
            process.wait(timeout=5)
        child = self.root / 'child.pid'
        if child.exists():
            try:
                os.killpg(int(child.read_text()), signal.SIGTERM)
            except ProcessLookupError:
                pass
        self.folder.cleanup()

    def check(self):
        return subprocess.run(['sh', str(SCRIPT), 'check', str(self.target)],
                              capture_output=True, text=True)

    def launch(self, success=True, corrupt=False, changed=False):
        code = ('#!/bin/sh\numask > "${0%/*}/umask"\necho "$PATH" > "${0%/*}/path"\necho $$ > "${0%/*}/child.pid"\n' +
                ('touch "$MANGAYOMI_UPDATE_WORK/app-ready"\nexec sleep 30\n'
                 if success else 'exec sleep 30\n' if success is None else 'exit 9\n'))
        self.new.write_text(code)
        digest = hashlib.sha256(self.new.read_bytes()).hexdigest()
        identity = self.check()
        self.assertEqual(identity.returncode, 0, identity.stderr)
        parent = subprocess.Popen(['sleep', '30'])
        self.processes.append(parent)
        if corrupt:
            self.new.write_text('bad')
        if changed:
            self.target.write_bytes(self.original + b'changed\n')
        helper = subprocess.Popen(['sh', str(self.script), 'install', str(self.work),
            str(self.target), str(parent.pid), identity.stdout.strip(),
            hashlib.sha256(self.original).hexdigest(), digest],
            env={**os.environ, 'HOME': str(self.root),
                 'GLITCH_HOST_PATH': '/host/bin:/usr/bin:/bin'},
            preexec_fn=lambda: os.umask(0o022))
        self.processes.append(helper)
        return parent, helper

    def ready(self, helper):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            if (self.work / 'helper-ready').exists():
                return
            if helper.poll() is not None:
                self.fail((self.work / 'install.log').read_text())
            time.sleep(.05)
        self.fail('helper did not become ready')

    def wait_for(self, path):
        deadline = time.monotonic() + 5
        while not (path.exists() and path.read_text()) and time.monotonic() < deadline:
            time.sleep(.05)
        self.assertTrue(path.exists())

    def test_replace_restart_preserves_data(self):
        parent, helper = self.launch()
        self.ready(helper)
        self.assertEqual(self.target.read_bytes(), self.original)
        parent.terminate()
        parent.wait()
        self.assertEqual(helper.wait(timeout=10), 0)
        self.assertFalse(self.work.exists())
        self.assertEqual((self.root / 'path').read_text(), '/host/bin:/usr/bin:/bin\n')
        self.assertEqual((self.root / 'umask').read_text(), '0022\n')
        self.assertEqual(self.target.stat().st_mode & 0o777, 0o700)
        self.assertEqual((self.root / 'personal.db').read_text(), 'keep')

    def test_failed_start_restores_original(self):
        parent, helper = self.launch(success=False)
        self.ready(helper)
        parent.terminate()
        parent.wait()
        self.assertNotEqual(helper.wait(timeout=10), 0)
        self.wait_for(self.root / 'restored')
        self.assertEqual((self.root / 'restored').read_text(), '/host/bin:/usr/bin:/bin\n')
        self.assertEqual((self.root / 'umask').read_text(), '0022\n')
        self.assertEqual(self.target.read_bytes(), self.original)
        self.assertEqual((self.root / 'personal.db').read_text(), 'keep')

    def test_delayed_parent_exit_keeps_original_until_exit(self):
        parent, helper = self.launch()
        self.ready(helper)
        time.sleep(2)
        self.assertIsNone(helper.poll())
        self.assertEqual(self.target.read_bytes(), self.original)
        self.assertFalse((self.root / 'child.pid').exists())
        parent.kill()
        parent.wait()
        self.assertEqual(helper.wait(timeout=10), 0)
        self.assertEqual((self.root / 'personal.db').read_text(), 'keep')

    def test_parent_exit_timeout_preserves_original(self):
        script = self.script.read_text()
        self.assertEqual(script.count('test "$n" -le 120'), 2)
        self.script.write_text(script.replace('test "$n" -le 120', 'test "$n" -le 3', 1))
        parent, helper = self.launch()
        self.ready(helper)
        self.assertNotEqual(helper.wait(timeout=10), 0)
        self.assertIsNone(parent.poll())
        self.assertEqual(self.target.read_bytes(), self.original)
        self.assertFalse((self.root / 'child.pid').exists())
        self.assertEqual((self.root / 'personal.db').read_text(), 'keep')

    def test_cancel_keeps_original(self):
        _, helper = self.launch()
        self.ready(helper)
        helper.terminate()
        helper.wait(timeout=5)
        self.assertEqual(self.target.read_bytes(), self.original)

    def test_interrupted_start_restores_original(self):
        parent, helper = self.launch(success=None)
        self.ready(helper)
        parent.terminate()
        parent.wait()
        self.wait_for(self.root / 'child.pid')
        helper.terminate()
        self.assertNotEqual(helper.wait(timeout=5), 0)
        self.assertEqual(self.target.read_bytes(), self.original)

    def test_corrupt_download_never_executes(self):
        _, helper = self.launch(corrupt=True)
        self.assertNotEqual(helper.wait(timeout=5), 0)
        self.assertEqual(self.target.read_bytes(), self.original)
        self.assertFalse((self.work / 'helper-ready').exists())

    def test_forced_kill_keeps_recovery_copy(self):
        parent, helper = self.launch(success=None)
        self.ready(helper)
        parent.terminate()
        parent.wait()
        self.wait_for(self.root / 'child.pid')
        helper.kill()
        helper.wait(timeout=5)
        self.assertEqual((self.work / 'previous.AppImage').read_bytes(), self.original)
        self.assertTrue(self.target.exists())
        self.assertEqual((self.root / 'personal.db').read_text(), 'keep')

    def test_changed_original_is_not_replaced(self):
        _, helper = self.launch(changed=True)
        self.assertNotEqual(helper.wait(timeout=5), 0)
        self.assertEqual(self.target.read_bytes(), self.original + b'changed\n')

    def test_refused_after_the_app_closed_starts_the_original_again(self):
        for reason in ('touched', 'corrupt', 'links'):
            with self.subTest(reason=reason):
                parent, helper = self.launch()
                self.ready(helper)
                if reason == 'touched':
                    os.utime(self.target, (1, 1))
                elif reason == 'corrupt':
                    self.new.write_text('bad')
                else:
                    os.mkdir(self.work / 'previous.AppImage')
                    (self.work / 'previous.AppImage/package.AppImage').write_text('')
                    (self.work / 'previous.AppImage' / self.target.name).write_text('')
                parent.terminate()
                parent.wait()
                self.assertNotEqual(helper.wait(timeout=10), 0)
                self.wait_for(self.root / 'restored')
                self.assertEqual(self.target.read_bytes(), self.original)
                self.assertFalse(self.new.exists())
                self.assertFalse((self.root / 'child.pid').exists())
                (self.root / 'restored').unlink()
                (self.work / 'helper-ready').unlink()

    def test_group_write_is_accepted_only_for_the_users_own_group(self):
        self.target.chmod(0o775)
        self.root.chmod(0o775)
        user = pwd.getpwuid(os.getuid()).pw_name
        gid = os.stat(self.target).st_gid
        for accepted, group, users in (
            (True, f'{user}:x:{gid}:', ''),
            (True, f'{user}:x:{gid}:{user}', ''),
            (False, f'{user}:x:{gid}:someone', ''),
            (False, f'{user}:x:{gid}:{user},someone', ''),
            (False, f'users:x:{gid}:', ''),
            (False, f'{user}:x:{gid}:', f'someone:x:4242:{gid}::/:/bin/sh'),
            (False, '', ''),
        ):
            with self.subTest(group=group, users=users):
                tools = self.root / 'tools'
                tools.mkdir(exist_ok=True)
                getent = tools / 'getent'
                getent.write_text(
                    f'#!/bin/sh\ncase "$1" in group) test -n "{group}" && echo "{group}";;'
                    f' passwd) echo "{user}:x:{os.getuid()}:{gid}::/:/bin/sh"; echo "{users}";; esac\n')
                getent.chmod(0o755)
                script = self.root / 'check.sh'
                text = SCRIPT.read_text()
                self.assertEqual(text.count('PATH=/usr/bin:/bin\n'), 1)
                script.write_text(text.replace('PATH=/usr/bin:/bin\n', f"PATH='{tools}':/usr/bin:/bin\n"))
                result = subprocess.run(['sh', str(script), 'check', str(self.target)], capture_output=True, text=True)
                self.assertEqual(result.returncode == 0, accepted, result.stderr)
        self.root.chmod(0o777)
        self.assertNotEqual(self.check().returncode, 0)

    def test_unsafe_paths_and_permissions_are_rejected(self):
        self.target.chmod(0o500)
        self.assertNotEqual(self.check().returncode, 0)
        self.target.chmod(0o702)
        self.assertNotEqual(self.check().returncode, 0)
        self.target.chmod(0o700)
        self.root.chmod(0o777)
        self.assertNotEqual(self.check().returncode, 0)
        self.root.chmod(0o700)
        linked = self.root / 'linked.AppImage'
        os.link(self.target, linked)
        self.assertNotEqual(self.check().returncode, 0)
        linked.unlink()
        self.target.rename(linked)
        self.target.symlink_to(linked)
        self.assertNotEqual(self.check().returncode, 0)


if __name__ == '__main__':
    if os.uname().sysname == 'Linux' and os.geteuid() == 0:
        os.setgroups([])
        os.setgid(65534)
        os.setuid(65534)
    unittest.main()
