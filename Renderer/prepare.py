"""Apply the macOS renderer additions to a locally supplied Type Garden page."""

import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parent
SUPPORTED_TEMPLATE = "4d19fb86e7ecd725e10ba8aafa0866f0597c94c83051c26457b89329895d916f"
TEMPLATE = re.compile(r'<script type="__bundler/template">(.*?)</script>', re.DOTALL)


def prepare(source, output):
    page = source.read_text(encoding="utf-8")
    match = TEMPLATE.search(page)
    if not match:
        raise ValueError("Save the original page source as HTML. A rendered or partial page is incompatible.")

    template = json.loads(match[1])
    if hashlib.sha256(template.encode("utf-8")).hexdigest() != SUPPORTED_TEMPLATE:
        raise ValueError("This version of the original Type Garden page is incompatible with the renderer patch.")

    with TemporaryDirectory() as work:
        template_file = Path(work, "template.html")
        template_file.write_text(template, encoding="utf-8")
        subprocess.run(["git", "apply", "--whitespace=nowarn", str(ROOT / "desktop.patch")], cwd=work, check=True)
        patched = template_file.read_text(encoding="utf-8")

    for name in ("Scenes.js", "Lyrics.js", "vendor/js-yaml.js"):
        placeholder = f"/* DESKTOP_SOURCE:{name} */\n"
        if patched.count(placeholder) != 1:
            raise ValueError(f"Cannot locate {name} in the renderer patch.")
        additions = (ROOT / name).read_text(encoding="utf-8")
        patched = patched.replace(placeholder, additions)

    encoded = json.dumps(patched, ensure_ascii=True).replace("</", "<\\/")
    output.write_text(page[:match.start(1)] + encoded + page[match.end(1):], encoding="utf-8")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("Usage: prepare.py ORIGINAL_HTML OUTPUT_HTML")
    try:
        prepare(Path(sys.argv[1]), Path(sys.argv[2]))
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
