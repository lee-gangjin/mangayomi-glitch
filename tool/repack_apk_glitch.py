import ctypes as c
import hashlib
from pathlib import Path
import struct
import sys
import zipfile


def libdeflate():
    if sys.platform == 'darwin':
        name = next((f'{prefix}/opt/libdeflate/lib/libdeflate.dylib'
                     for prefix in ('/opt/homebrew', '/usr/local')
                     if Path(prefix, 'opt/libdeflate/lib/libdeflate.dylib').exists()),
                    'libdeflate.dylib')
    else:
        name = 'libdeflate.so.0'
    lib = c.CDLL(name)
    lib.libdeflate_alloc_compressor.argtypes = [c.c_int]
    lib.libdeflate_alloc_compressor.restype = c.c_void_p
    lib.libdeflate_free_compressor.argtypes = [c.c_void_p]
    lib.libdeflate_free_compressor.restype = None
    lib.libdeflate_deflate_compress.argtypes = [
        c.c_void_p, c.c_void_p, c.c_size_t, c.c_void_p, c.c_size_t]
    lib.libdeflate_deflate_compress.restype = c.c_size_t
    return lib


def check_arm64(name, raw):
    # Qualcomm Hexagon DSP/HTP skeleton libraries (32-bit ELF, EM_QDSP6=164)
    # are loaded by FastRPC, not by the Android arm64 linker.
    if raw[:6] == b'\x7fELF\x01\x01' and len(raw) > 20 and struct.unpack_from('<H', raw, 18)[0] == 164:
        return
    if raw[:6] != b'\x7fELF\x02\x01' or struct.unpack_from('<H', raw, 18)[0] != 183:
        raise ValueError(f'Expected arm64 ELF: {name}')
    offset = struct.unpack_from('<Q', raw, 32)[0]
    stride, count = struct.unpack_from('<HH', raw, 54)
    loads = 0
    for index in range(count):
        kind, _, file_offset, address, _, _, _, align = struct.unpack_from(
            '<II6Q', raw, offset + index * stride)
        if kind == 1:
            loads += 1
            if align < 16384 or align & (align - 1) or (address - file_offset) % align:
                raise ValueError(f'Invalid PT_LOAD alignment: {name}')
    if not loads:
        raise ValueError(f'No PT_LOAD: {name}')


def repack(source, destination):
    lib = libdeflate()
    compressor = lib.libdeflate_alloc_compressor(12)
    if not compressor:
        raise MemoryError('libdeflate')
    try:
        with zipfile.ZipFile(source) as apk, open(destination, 'xb') as output:
            apk.fp.seek(apk.start_dir)
            directory = bytearray(apk.fp.read())
            if directory[-22:-18] != b'PK\x05\x06' or apk.comment:
                raise ValueError('Expected a classic AGP APK')
            apk.fp.seek(apk.start_dir - 16)
            if apk.fp.read(16) == b'APK Sig Block 42':
                raise ValueError('APK already signed')
            cursor = 0
            digests = []
            for entry in apk.infolist():
                if (entry.flag_bits & 9 or entry.filename.upper().endswith(('.SF', '.RSA', '.DSA', '.EC'))
                        or directory[cursor:cursor + 4] != b'PK\x01\x02'):
                    raise ValueError(f'Unsupported or signed entry: {entry.filename}')
                raw = apk.read(entry)
                if entry.filename.startswith('lib/arm64-v8a/') and entry.filename.endswith('.so'):
                    check_arm64(entry.filename, raw)
                digests.append(hashlib.sha256(raw).digest())
                apk.fp.seek(entry.header_offset)
                header = bytearray(apk.fp.read(30))
                name, extra = struct.unpack_from('<HH', header, 26)
                header.extend(apk.fp.read(name + extra))
                struct.pack_into('<I', directory, cursor + 42, output.tell())
                data = apk.fp.read(entry.compress_size)
                if entry.compress_type == zipfile.ZIP_DEFLATED:
                    candidate = c.create_string_buffer(len(data))
                    size = lib.libdeflate_deflate_compress(
                        compressor, raw, len(raw), candidate, len(data))
                    if 0 < size < len(data):
                        data = candidate[:size]
                        struct.pack_into('<I', header, 18, size)
                        struct.pack_into('<I', directory, cursor + 20, size)
                elif entry.compress_type == zipfile.ZIP_STORED:
                    alignment = 16384 if entry.filename.endswith('.so') else 4
                    pad = -(output.tell() + len(header)) % alignment
                    header.extend(bytes(pad))
                    struct.pack_into('<H', header, 28, extra + pad)
                output.write(header)
                output.write(data)
                cursor += 46 + sum(struct.unpack_from('<HHH', directory, cursor + 28))
            if cursor != len(directory) - 22:
                raise ValueError('Unexpected APK central directory')
            struct.pack_into('<I', directory, cursor + 16, output.tell())
            output.write(directory)
    finally:
        lib.libdeflate_free_compressor(compressor)
    with zipfile.ZipFile(destination) as result:
        if (result.namelist() != apk.namelist() or
                [hashlib.sha256(result.read(i)).digest() for i in result.infolist()] != digests):
            raise ValueError('APK contents changed')
    print(f'{len(digests)} entries verified, saved {Path(source).stat().st_size - Path(destination).stat().st_size} bytes')


if __name__ == '__main__':
    repack(*sys.argv[1:])
