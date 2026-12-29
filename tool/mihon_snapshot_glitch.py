import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys


root = Path(__file__).resolve().parents[1] / "rust" / "mihon_apk_runtime_glitch"
pin = root / "source.json"


def check(source=None, revision=None):
    if source:
        def git(*args):
            return subprocess.check_output(["git", "-C", source, *args])

        commit = revision or json.loads(pin.read_text())["commit"]
        if not re.fullmatch("[0-9a-f]{40}", commit):
            sys.exit("Use a full commit ID")
        names = ["Cargo.toml", "LICENSE"]
        for name in git("ls-tree", "-r", "--name-only", commit, "--", "src").decode().splitlines():
            if not re.fullmatch("src/([a-z0-9_]+/)?[a-z0-9_]+[.]rs", name) and name != "src/http/jsoup/live.rs":
                sys.exit("Review new source paths before importing " + name)
            names.append(name)
        data = {name: git("show", f"{commit}:{name}") for name in names}
        manifest = data["Cargo.toml"].decode()
        if 'license = "Apache-2.0"' not in manifest or 'name = "mihon-apk-runtime"' not in manifest:
            sys.exit("Check crate identity and license")
        info = {
            "crate": "mihon-apk-runtime",
            "version": re.search(r'^version = "([^"]+)"', manifest, re.M)[1],
            "commit": commit,
            "sha256": {key: hashlib.sha256(value).hexdigest() for key, value in data.items()},
        }
        if revision:
            for name, value in data.items():
                dest = root / name
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(value)
            pin.write_text(json.dumps(info, indent=2) + "\n")
        elif json.loads(pin.read_text()) != info:
            sys.exit("Snapshot differs from the pinned source")
    hashes = json.loads(pin.read_text())["sha256"]
    files = {p.relative_to(root).as_posix(): p for p in root.rglob("*") if p.is_file() and p != pin}
    if files.keys() != hashes.keys():
        sys.exit("Snapshot file list changed")
    for name, path in files.items():
        if path.is_symlink() or hashlib.sha256(path.read_bytes()).hexdigest() != hashes[name]:
            sys.exit("Snapshot changed in " + name)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Check the bundled Mihon runtime against its pin or a local upstream checkout.")
    parser.add_argument("--source", type=Path, help="Path to a local mihon-apk-runtime repository")
    parser.add_argument("--update", help="Refresh from this reviewed full commit ID")
    args = parser.parse_args()
    if args.update and not args.source:
        parser.error("--update requires --source")
    check(args.source, args.update)
