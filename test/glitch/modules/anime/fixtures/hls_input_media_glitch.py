import pathlib
import subprocess
import sys

root = pathlib.Path(sys.argv[1])
root.mkdir(parents=True, exist_ok=True)
for name, size in [("low", "160x90"), ("high", "320x180")]:
    directory = root / name
    directory.mkdir(exist_ok=True)
    subprocess.run([
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "lavfi",
        "-i", f"color=c=black:s={size}:r=10:d=14", "-c:v", "libx264",
        "-preset", "ultrafast", "-pix_fmt", "yuv420p", "-g", "20",
        "-hls_time", "2", "-hls_playlist_type", "vod", str(directory / "index.m3u8")
    ], check=True)
for name in ["en", "ja"]:
    directory = root / name
    directory.mkdir(exist_ok=True)
    subprocess.run([
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "lavfi",
        "-i", "anullsrc=r=48000:cl=mono", "-t", "14", "-c:a", "aac",
        "-hls_time", "2", "-hls_playlist_type", "vod", str(directory / "index.m3u8")
    ], check=True)
(root / "english.ass").write_text(
    "[Script Info]\nScriptType: v4.00+\nPlayResX: 320\nPlayResY: 180\n"
    "[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n"
    "Dialogue: 0,0:00:00.00,0:00:13.00,Default,,0,0,0,,Synthetic dialogue\n"
)
print("Created two silent synthetic video qualities, two silent audio renditions and ASS.")
