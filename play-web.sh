#!/bin/bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
godot='/Applications/Godot.app/Contents/MacOS/Godot'
port="${GOGO_WEB_PORT:-8061}"
cd "$repo_dir"
commit="$(git rev-parse --verify HEAD)"

if [[ ! -x "$godot" ]]; then
    printf 'Godot was not found at %s\n' "$godot" >&2
    exit 1
fi
if ! command -v python3 >/dev/null; then
    printf 'Python 3 is required to serve the Web build.\n' >&2
    exit 1
fi

temp_dir="$(mktemp -d "${TMPDIR:-/tmp}/gogo-web.XXXXXXXX")"
trap 'rm -rf -- "$temp_dir"' EXIT
mkdir -p "$temp_dir/project" "$temp_dir/site"
git archive --format=tar --output="$temp_dir/project.tar" "$commit" group-project
/usr/bin/tar -xf "$temp_dir/project.tar" -C "$temp_dir/project" --strip-components=1

printf 'Building Gogo for the Web from commit %.12s...\n' "$commit"
if ! "$godot" --headless --path "$temp_dir/project" --editor --import >"$temp_dir/import.log" 2>&1; then
    cat "$temp_dir/import.log" >&2
    exit 1
fi
if ! "$godot" --headless --path "$temp_dir/project" --export-release Web "$temp_dir/site/index.html" >"$temp_dir/export.log" 2>&1 \
    || [[ ! -s "$temp_dir/site/index.html" || ! -s "$temp_dir/site/index.pck" || ! -s "$temp_dir/site/index.wasm" ]]; then
    cat "$temp_dir/export.log" >&2
    printf 'Web export failed. Check that the matching Godot export templates are installed.\n' >&2
    exit 1
fi

python3 - "$temp_dir/site" "$port" <<'PY'
import subprocess
import sys
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer


class WebBuildHandler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        super().end_headers()


directory, port_text = sys.argv[1:]
try:
    port = int(port_text)
    if not 1 <= port <= 65535:
        raise ValueError
except ValueError:
    sys.exit("GOGO_WEB_PORT must be an integer from 1 to 65535.")

handler = partial(WebBuildHandler, directory=directory)
try:
    server = ThreadingHTTPServer(("127.0.0.1", port), handler)
except OSError as error:
    sys.exit(f"Cannot listen on localhost port {port}: {error}. Try another GOGO_WEB_PORT.")

with server:
    url = f"http://127.0.0.1:{port}/"
    print(f"Serving Gogo at {url}. Press Ctrl-C to stop.", flush=True)
    if subprocess.run(["/usr/bin/open", "-a", "Firefox", url]).returncode:
        print(f"Firefox could not open automatically. Open {url} in Firefox.", file=sys.stderr)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
PY
