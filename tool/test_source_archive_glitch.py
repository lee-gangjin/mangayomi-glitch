import pathlib
import shutil
import subprocess
import tempfile
import unittest
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]


class SourceArchiveTest(unittest.TestCase):
    def test_archive_keeps_source_and_licenses_without_local_or_signing_files(self):
        with tempfile.TemporaryDirectory() as temporary:
            repo = pathlib.Path(temporary)
            subprocess.run(['git', 'init', '-q', str(repo)], check=True)
            for name, content in {
                'lib/main.dart': 'void main() {}',
                'LICENSE': 'license fixture',
                'config/.env': 'PRIVATE_SENTINEL',
                'android/key.properties': 'PRIVATE_SENTINEL',
                'android/upload.jks': 'PRIVATE_SENTINEL',
                'ios/AuthKey.p8': 'PRIVATE_SENTINEL',
                'private.pem': 'PRIVATE_SENTINEL',
                'id_ed25519': 'PRIVATE_SENTINEL',
                '.netrc': 'PRIVATE_SENTINEL',
                'test/glitch/services/http/fixtures/tls_glitch.pem': 'localhost fixture',
                '.orca/session.json': 'PRIVATE_SENTINEL',
                'build.log': 'PRIVATE_SENTINEL',
                'rust/models_glitch/x.bin': 'PRIVATE_SENTINEL',
                'rust/models_glitch/x.param': 'param fixture',
                'assets/npu_glitch/x.onnx': 'PRIVATE_SENTINEL',
                'assets/coreml_glitch/x.mlmodelc/weights/weight.bin': 'PRIVATE_SENTINEL',
                'android/app/libs/libmtorrentserver.aar': 'PRIVATE_SENTINEL',
                'ios/Frameworks/Libmtorrentserver.xcframework/ios-arm64/Libmtorrentserver.framework/Libmtorrentserver': 'PRIVATE_SENTINEL',
                'repo/images/templates/Archive.7z': 'PRIVATE_SENTINEL',
            }.items():
                path = repo / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(content)
            shutil.copyfile(ROOT / '.gitattributes', repo / '.gitattributes')
            subprocess.run(['git', 'add', '.'], cwd=repo, check=True)
            subprocess.run(['git', '-c', 'user.name=Fixture', '-c',
                            'user.email=fixture@example.invalid', 'commit', '-qm',
                            'fixture'], cwd=repo, check=True)
            (repo / 'untracked-secret').write_text('PRIVATE_SENTINEL')
            output = repo / 'public'
            subprocess.run(['sh', str(ROOT / 'tool/source_archive_glitch.sh'),
                            str(output), 'v1.2.3'], cwd=repo, check=True)
            name = 'mangayomi-glitch-v1.2.3-source.zip'
            with zipfile.ZipFile(output / name) as archive:
                self.assertIsNone(archive.testzip())
                files = archive.namelist()
                self.assertIn('mangayomi-glitch-v1.2.3/lib/main.dart', files)
                self.assertIn('mangayomi-glitch-v1.2.3/LICENSE', files)
                self.assertIn('mangayomi-glitch-v1.2.3/rust/models_glitch/x.param', files)
                self.assertIn('mangayomi-glitch-v1.2.3/test/glitch/services/http/fixtures/tls_glitch.pem', files)
                self.assertFalse(any('/.git/' in item for item in files))
                self.assertFalse(any(b'PRIVATE_SENTINEL' in archive.read(item)
                                     for item in files if not item.endswith('/')))
            (output / 'mangayomi-glitch-v1.2.3-linux-x86_64.AppImage').write_bytes(b'x')
            subprocess.run(['sh', str(ROOT / 'tool/pages_index_glitch.sh'),
                            str(output), 'https://example.invalid', '1.2.3'], check=True)
            page = (output / 'index.html').read_text()
            self.assertNotIn(name, page)
            self.assertNotRegex(page.lower(), r'livesync|compose\.ya?ml|\.env\b')
            self.assertIn('<b>Linux · AppImage</b><small>mangayomi-glitch-v1.2.3-linux-x86_64.AppImage</small>', page)
            result = subprocess.run(['sh', str(ROOT / 'tool/source_archive_glitch.sh'),
                                     str(output), '../escape'], cwd=repo)
            self.assertNotEqual(result.returncode, 0)


if __name__ == '__main__':
    unittest.main()
