import pathlib
import struct
import subprocess
import sys


root = pathlib.Path(sys.argv[1])
root.mkdir(parents=True, exist_ok=True)
srt = "1\n00:00:00,000 --> 00:00:09,000\nEnglish dialogue\n\n2\n00:00:10,000 --> 00:00:19,000\nEnglish later\n\n3\n00:00:20,000 --> 00:00:34,000\nEnglish last\n"
for name, text in [("english", srt), ("arabic", srt.replace("English", "Arabic")),
                   ("forced", srt.replace("English", "Forced"))]:
    (root / f"{name}.srt").write_text(text)


def ffmpeg(*args):
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", *map(str, args)], check=True)


def segment(kind, data, seconds=1):
    return b"PG" + struct.pack(">IIBH", seconds * 90000, 0, kind, len(data)) + data


pcs = struct.pack(">HHBHBBBB", 160, 90, 0x10, 0, 0x80, 0, 0, 1)
pcs += struct.pack(">HBBHH", 0, 0, 0, 20, 20)
wds = struct.pack(">BBHHHH", 1, 0, 20, 20, 4, 4)
pds = bytes([0, 0, 1, 235, 128, 128, 255])
rle = bytes([1, 1, 1, 1, 0, 0]) * 4
ods = struct.pack(">HBB", 0, 0, 0xC0) + (len(rle) + 4).to_bytes(3, "big")
ods += struct.pack(">HH", 4, 4) + rle
pgs = b"".join(segment(kind, data) for kind, data in
               [(0x16, pcs), (0x17, wds), (0x14, pds), (0x15, ods), (0x80, b"")])
pgs += segment(0x16, struct.pack(">HHBHBBBB", 160, 90, 0x10, 1, 0, 0, 0, 0), 8)
pgs += segment(0x80, b"", 8)
(root / "bitmap.sup").write_bytes(pgs)
ffmpeg("-f", "lavfi", "-i", "color=c=black:s=160x90:r=10:d=35",
       "-c:v", "libx264", "-pix_fmt", "yuv420p", root / "silent.mp4")
ffmpeg("-i", root / "english.srt", root / "english.ass")
ffmpeg("-i", root / "silent.mp4", "-i", root / "arabic.srt", "-i", root / "english.ass",
       "-i", root / "forced.srt", "-i", root / "english.srt", "-i", root / "bitmap.sup",
       "-map", "0:v", "-map", "1", "-map", "1", "-map", "1", "-map", "2", "-map", "3", "-map", "4", "-map", "5",
       "-c", "copy", "-metadata:s:s:0", "language=ara", "-metadata:s:s:3", "title=English Full",
       "-metadata:s:s:4", "title=English Forced", "-metadata:s:s:5", "title=English SRT",
       "-metadata:s:s:6", "title=Bitmap", root / "mixed.mkv")
probe = subprocess.check_output(["ffprobe", "-v", "error", "-show_entries", "stream=codec_name",
                                 "-of", "csv=p=0", str(root / "mixed.mkv")], text=True)
assert "ass" in probe and "subrip" in probe and "hdmv_pgs_subtitle" in probe, probe
print("Created silent video and seven synthetic subtitle tracks (ASS, SRT, PGS).")
