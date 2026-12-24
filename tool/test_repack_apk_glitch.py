from pathlib import Path
import struct
import tempfile
import unittest
import zipfile

from repack_apk_glitch import check_arm64, repack


class ApkTest(unittest.TestCase):
    def test_only_smaller_deflate_changes(self):
        with tempfile.TemporaryDirectory() as directory:
            before, after = [Path(directory, name) for name in ('in.apk', 'out.apk')]
            with zipfile.ZipFile(before, 'w') as apk:
                apk.writestr('classes.dex', b'dex' * 10000, zipfile.ZIP_DEFLATED, 1)
                apk.writestr('assets/mpv.zip', b'x', zipfile.ZIP_DEFLATED)
                apk.writestr('resources.arsc', b'unchanged')
            repack(before, after)
            with zipfile.ZipFile(before) as old, zipfile.ZipFile(after) as new:
                self.assertEqual(old.namelist(), new.namelist())
                for a, b in zip(old.infolist(), new.infolist()):
                    self.assertEqual(old.read(a), new.read(b))
                    self.assertEqual(a.compress_type, b.compress_type)
                    self.assertEqual(a.external_attr, b.external_attr)
                    if a.filename == 'classes.dex':
                        self.assertGreater(a.compress_size, b.compress_size)
                    else:
                        self.assertEqual(a.compress_size, b.compress_size)
                with new.open('resources.arsc'):
                    self.assertEqual(new.fp.tell() % 4, 0)

    def test_rejects_signed_input(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory, 'signed.apk')
            with zipfile.ZipFile(source, 'w') as apk:
                apk.writestr('META-INF/CERT.SF', b'signature')
            with self.assertRaisesRegex(ValueError, 'signed'):
                repack(source, Path(directory, 'out.apk'))

    def test_page_alignment_requires_size_and_congruence(self):
        elf = bytearray(120)
        elf[:6] = b'\x7fELF\x02\x01'
        struct.pack_into('<H', elf, 18, 183)
        struct.pack_into('<Q', elf, 32, 64)
        struct.pack_into('<HH', elf, 54, 56, 1)
        for alignment, address in [(4096, 0), (16384, 4096), (16384, 16384)]:
            struct.pack_into('<II6Q', elf, 64, 1, 0, 0, address, 0, 0, 0, alignment)
            if address == 16384:
                check_arm64('valid', elf)
            else:
                with self.assertRaisesRegex(ValueError, 'PT_LOAD'):
                    check_arm64('invalid', elf)


if __name__ == '__main__':
    unittest.main()
