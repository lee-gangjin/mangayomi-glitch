import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parent.parent


class HostLaunchTest(unittest.TestCase):
    def test_appimage_children_restore_host_environment_and_literal_arguments(self):
        with tempfile.TemporaryDirectory(prefix="linux host launch ") as directory:
            root = Path(directory).resolve()
            binary = root / "usr/bin/mangayomi-glitch"
            helper = root / "usr/libexec/gio-launch-desktop"
            binary.parent.mkdir(parents=True)
            helper.parent.mkdir(parents=True)
            (root / "runtime").mkdir()
            script = (ROOT / "tool/package_linux_glitch.sh").read_text()
            launcher = script.split("<<'EOF'\n", 1)[1].split("\nEOF\n", 1)[0]
            (root / "AppRun").write_text(launcher)
            binary.write_text('#!/bin/sh\nexec "$GIO_LAUNCH_DESKTOP" "$@"\n')
            helper.write_text(
                f"#!{sys.executable}\n"
                "import json, os, sys\n"
                "print(json.dumps([sys.argv[1:], dict(os.environ), os.getcwd()]))\n"
            )
            host_launch = helper.with_name("host-launch-glitch.sh")
            shutil.copyfile(ROOT / "linux/packaging/host-launch-glitch.sh", host_launch)
            for executable in (binary, helper, host_launch):
                executable.chmod(0o755)
            url = "http://127.0.0.1:8765/?q=a b&x=$(touch SHOULD_NOT_EXIST)"
            host_path = os.environ["PATH"]
            for host_settings in ({}, {
                "LD_LIBRARY_PATH": "/host/library path",
                "GTK_IM_MODULE": "fcitx:ibus",
                "GTK_IM_MODULE_FILE": "/host/input method cache",
                "GIO_LAUNCH_DESKTOP": str(helper),
            }, {
                "LD_LIBRARY_PATH": "",
                "GTK_IM_MODULE": "",
                "GTK_IM_MODULE_FILE": "",
            }):
                with self.subTest(host_settings=host_settings):
                    environment = {
                        "PATH": host_path,
                        "HOME": str(root),
                        "XDG_RUNTIME_DIR": str(root / "runtime"),
                        "WAYLAND_DISPLAY": "wayland-test",
                        "DBUS_SESSION_BUS_ADDRESS": "unix:path=/host/session",
                        **host_settings,
                    }
                    result = subprocess.run(
                        ["sh", str(root / "AppRun"), "browser", url],
                        env=environment, capture_output=True, text=True, check=True,
                    )
                    arguments, child, cwd = json.loads(result.stdout)
                    self.assertEqual(cwd, os.getcwd())
                    self.assertEqual(arguments, ["browser", url])
                    self.assertEqual(child["PATH"], host_path)
                    for key in ("LD_LIBRARY_PATH", "GTK_IM_MODULE", "GTK_IM_MODULE_FILE", "GIO_LAUNCH_DESKTOP"):
                        self.assertEqual(child.get(key), host_settings.get(key))
                    for key in ("HOME", "XDG_RUNTIME_DIR", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS"):
                        self.assertEqual(child[key], environment[key])
                    self.assertFalse(any(key.startswith("GLITCH_HOST_") for key in child))
                    self.assertFalse((root / "SHOULD_NOT_EXIST").exists())
                    binary.write_text(
                        '#!/bin/sh\ncd "$HOME/runtime"\n'
                        'exec "$GIO_LAUNCH_DESKTOP" "$@"\n'
                    )
                    result = subprocess.run(
                        ["sh", str(root / "AppRun"), "browser", url],
                        env=environment, capture_output=True, text=True, check=True,
                    )
                    self.assertEqual(json.loads(result.stdout)[2], str(root / "runtime"))
                    binary.write_text('#!/bin/sh\nexec "$GIO_LAUNCH_DESKTOP" "$@"\n')

    def test_bundled_fallbacks_load_only_when_the_host_lacks_them(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            script = (ROOT / "tool/package_linux_glitch.sh").read_text()
            (root / "AppRun").write_text(script.split("<<'EOF'\n", 1)[1].split("\nEOF\n", 1)[0])
            binary = root / "usr/bin/mangayomi-glitch"
            binary.parent.mkdir(parents=True)
            binary.write_text('#!/bin/sh\nprintf %s "$LD_LIBRARY_PATH"\n')
            binary.chmod(0o755)
            for name in ("libhost.so.6", "libhost.so.60", "libwrongarch.so.1", "libmissing.so.9"):
                (root / "usr/fallback" / name).mkdir(parents=True)
            ldconfig = root / "ldconfig"
            ldconfig.write_text(
                "#!/bin/sh\nprintf '\\t%s\\n' 'libhost.so.6 (libc6,x86-64) => /lib64/libhost.so.6' "
                "'libwrongarch.so.1 (libc6) => /lib32/libwrongarch.so.1'\n"
            )
            ldconfig.chmod(0o755)
            result = subprocess.run(
                ["sh", str(root / "AppRun")], env={"PATH": f"{root}:{os.environ['PATH']}", "HOME": directory},
                capture_output=True, text=True, check=True,
            )
            self.assertEqual(
                result.stdout.split(":"),
                [f"{root}/usr/{path}" for path in (
                    "bin/lib", "lib", "fallback/libhost.so.60", "fallback/libmissing.so.9", "fallback/libwrongarch.so.1",
                )],
            )


if __name__ == "__main__":
    unittest.main()
