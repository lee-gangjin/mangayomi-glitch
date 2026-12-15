import hashlib
import http.client
import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

sys.path.insert(0, str(Path(__file__).resolve().parent))
import download_build_dependency_glitch as dependency


class DownloadTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.destination = self.root / 'artifact'
        self.data = b'verified dependency'
        self.digest = hashlib.sha256(self.data).hexdigest()
        self.sleep = patch.object(dependency.time, 'sleep').start()
        self.addCleanup(patch.stopall)

    def test_transient_error_then_corrupt_response_then_success(self):
        error = HTTPError('https://example.com/a', 504, 'timeout', None, None)
        with patch.object(dependency, 'urlopen', side_effect=[error, io.BytesIO(b'bad'), io.BytesIO(self.data)]) as request:
            dependency.download('https://example.com/a', self.destination, self.digest)
        self.assertEqual(request.call_count, 3)
        self.assertEqual(request.call_args_list[1].args[0], 'https://example.com/a?download=1')
        self.assertEqual(self.destination.read_bytes(), self.data)
        self.assertEqual(list(self.root.iterdir()), [self.destination])

    def test_partial_failure_does_not_publish_or_leave_temporary_file(self):
        with patch.object(dependency, 'urlopen', side_effect=lambda *a, **k: io.BytesIO(self.data)):
            with patch.object(dependency.shutil, 'copyfileobj', side_effect=http.client.IncompleteRead(b'partial')):
                with self.assertRaises(http.client.IncompleteRead):
                    dependency.download('https://example.com/a', self.destination, self.digest)
        self.assertEqual(list(self.root.iterdir()), [])

    def test_valid_cache_does_not_use_network(self):
        self.destination.write_bytes(self.data)
        with patch.object(dependency, 'urlopen') as request:
            dependency.download('https://example.com/a', self.destination, self.digest)
        request.assert_not_called()

    def test_authenticated_retry_keeps_headers_and_checks_size(self):
        error = HTTPError('https://example.com/a', 429, 'retry', None, None)
        with patch.object(dependency, 'urlopen', side_effect=[error, io.BytesIO(self.data)]) as request:
            dependency.download('https://example.com/a?x=1', self.destination, self.digest,
                                headers={'JOB-TOKEN': 'secret'}, size=len(self.data))
        self.assertEqual(request.call_count, 2)
        self.assertEqual(request.call_args_list[1].args[0].full_url, 'https://example.com/a?x=1&download=1')
        for call in request.call_args_list:
            self.assertEqual(call.args[0].get_header('Job-token'), 'secret')
        with patch.object(dependency, 'urlopen', side_effect=lambda *a, **k: io.BytesIO(self.data)) as request:
            with self.assertRaises(ValueError):
                dependency.download('https://example.com/a', self.destination, self.digest, size=len(self.data) + 1)
        self.assertEqual(request.call_count, 4)
        self.assertEqual(self.destination.read_bytes(), self.data)
        self.assertEqual(list(self.root.iterdir()), [self.destination])

    def test_corrupt_cache_replaced_only_with_verified_data(self):
        self.destination.write_bytes(b'old corrupt data')
        with patch.object(dependency, 'urlopen', side_effect=lambda *a, **k: io.BytesIO(b'bad')):
            with self.assertRaises(ValueError):
                dependency.download('https://example.com/a', self.destination, self.digest)
        self.assertEqual(self.destination.read_bytes(), b'old corrupt data')
        with patch.object(dependency, 'urlopen', return_value=io.BytesIO(self.data)):
            dependency.download('https://example.com/a', self.destination, self.digest)
        self.assertEqual(self.destination.read_bytes(), self.data)

    def test_permanent_http_error_is_not_retried(self):
        with patch.object(dependency, 'urlopen', side_effect=HTTPError('', 404, 'missing', None, None)) as request:
            with self.assertRaises(HTTPError):
                dependency.download('https://example.com/a', self.destination, self.digest)
        self.assertEqual(request.call_count, 1)
        self.sleep.assert_not_called()

    def test_md5_matches_existing_media_checks(self):
        with patch.object(dependency, 'urlopen', return_value=io.BytesIO(self.data)):
            dependency.download('https://example.com/a', self.destination, hashlib.md5(self.data).hexdigest(), 'md5')
        self.assertEqual(self.destination.read_bytes(), self.data)

    def test_media_placement_and_cache_are_platform_specific(self):
        def downloaded(url, destination, digest, algorithm):
            self.assertEqual(algorithm, 'md5')
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(url.encode())
            return destination
        with patch.object(dependency, 'download', side_effect=downloaded) as request:
            dependency.prepare_media('android', self.root)
            self.assertEqual(request.call_count, 4)
            self.assertEqual(len(list((self.root / 'build/media_kit_libs_android_video/v1.1.5').glob('*.jar'))), 4)
            dependency.prepare_media('windows', self.root)
            self.assertEqual(request.call_count, 6)
            self.assertEqual(len(list((self.root / 'build/windows/x64').iterdir())), 2)


if __name__ == '__main__':
    unittest.main()
