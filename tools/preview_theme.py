#!/usr/bin/env python3
"""Run the Bookee theme editor on loopback with the current launcher artwork."""
import argparse
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from brand_icon import ARTWORK, BACKGROUND, ROOT


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8765)
    args = parser.parse_args()
    web = ROOT / "web"
    if not (web / "index.html").is_file():
        subprocess.run([sys.executable, "tools/prepare_platforms.py"], cwd=ROOT, check=True)

    with tempfile.TemporaryDirectory(dir=web, prefix="theme-preview-") as assets:
        icon = Path(assets) / ARTWORK.name
        shutil.copyfile(ARTWORK, icon)
        return subprocess.call([
            "flutter", "run", "-d", "web-server", "--web-hostname", "127.0.0.1",
            "--web-port", str(args.port), "--no-web-resources-cdn",
            "--target", "tools/theme_preview.dart",
            f"--dart-define=BOOKEE_ICON_BACKGROUND={BACKGROUND}",
            f"--dart-define=BOOKEE_ICON_PATH={icon.relative_to(web).as_posix()}",
        ], cwd=ROOT)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
