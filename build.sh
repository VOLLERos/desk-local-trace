#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
root=$PWD

env_sign_id="${SIGN_ID-}"
env_bundle_id_prefix="${BUNDLE_ID_PREFIX-}"
env_bundle_id="${BUNDLE_ID-}"
env_python_bin="${PYTHON_BIN-${TRACE_PYTHON-}}"
env_icon_path="${ICON_PATH-}"

if [[ -f "$root/config.local.sh" ]]; then
    # shellcheck disable=SC1091
    source "$root/config.local.sh"
fi

SIGN_ID="${env_sign_id:-${SIGN_ID:--}}"
BUNDLE_ID_PREFIX="${env_bundle_id_prefix:-${BUNDLE_ID_PREFIX:-io.github.volleros}}"
BUNDLE_ID="${env_bundle_id:-${BUNDLE_ID:-${BUNDLE_ID_PREFIX}.desk-local-trace}}"
PYTHON_BIN="${env_python_bin:-${PYTHON_BIN-}}"
icon="${env_icon_path:-${ICON_PATH:-$root/assets/icon/DeskIcon.icns}}"

resolve_python() {
    local cand
    for cand in \
        "$PYTHON_BIN" \
        "/opt/homebrew/opt/python@3.13/bin/python3.13" \
        "/usr/local/opt/python@3.13/bin/python3.13" \
        "/Library/Frameworks/Python.framework/Versions/3.13/bin/python3.13" \
        "$(command -v python3.13 2>/dev/null || true)" \
        "$(command -v python3 2>/dev/null || true)"; do
        if [[ -n "$cand" && -x "$cand" ]]; then
            if "$cand" -c 'import sys; raise SystemExit(0 if sys.version_info[:2] == (3, 13) else 1)' 2>/dev/null; then
                echo "$cand"
                return 0
            fi
        fi
    done
    return 1
}

python=$(resolve_python || true)
if [[ -z "$python" ]]; then
    echo "需要 Python 3.13（可通过 PYTHON_BIN 或 TRACE_PYTHON 指定路径，或运行 brew install python@3.13）" >&2
    exit 1
fi
command -v uv >/dev/null 2>&1 || { echo "需要 uv（可运行 brew install uv）" >&2; exit 1; }
[[ -f "$icon" ]] || { echo "未找到应用图标文件：${icon}" >&2; exit 1; }

mkdir -p .build
venv=.build/engine
uv venv --allow-existing --python "$python" "$venv"
uv pip sync --python "$venv/bin/python" upstream/requirements.txt

stage=$(mktemp -d "$PWD/.build/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/本机请求台.app"
res="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$res/vendor" "$res/Licenses/python-packages"

xcrun swiftc -parse-as-library -O -target "$(uname -m)-apple-macosx14.0" Sources/*.swift -o "$app/Contents/MacOS/LocalTrace"
install -m 644 Info.plist "$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$app/Contents/Info.plist"
install -m 644 "$icon" "$res/DeskIcon.icns"
ditto zh-Hans.lproj "$res/zh-Hans.lproj"
install -m 644 Sources/{engine,share}.py "$res/"
rsync -a --exclude='__pycache__' --exclude='*.pyc' --exclude='/_virtualenv*' --exclude='/*.pth' "$venv/lib/python3.13/site-packages/" "$res/vendor/"

# Bundle repository license, third-party notices, and per-package license texts.
install -m 644 "$root/LICENSE" "$res/Licenses/LICENSE"
install -m 644 "$root/THIRD_PARTY_NOTICES.md" "$res/Licenses/THIRD_PARTY_NOTICES.md"
install -m 644 "$root/upstream/mitmproxy-LICENSE" "$res/Licenses/mitmproxy-LICENSE"
"$venv/bin/python" - "$venv/lib/python3.13/site-packages" "$res/Licenses/python-packages" <<'PY'
from pathlib import Path
import shutil
import sys

site = Path(sys.argv[1])
dest = Path(sys.argv[2])
for dist_info in sorted(site.glob("*.dist-info")):
    pkg_dir = dest / dist_info.name.removesuffix(".dist-info")
    for p in dist_info.rglob("*"):
        if not p.is_file():
            continue
        rel = p.relative_to(dist_info)
        low = str(rel).lower()
        if any(k in low for k in ("license", "copying", "notice", "authors")):
            target = pkg_dir / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(p, target)
PY

codesign --force --sign "$SIGN_ID" "$app"
codesign --verify --strict "$app"

if [[ -d "本机请求台.app" ]]; then mv "本机请求台.app" "$stage/previous.app"; fi
if ! mv "$app" "本机请求台.app"; then
    [[ ! -d "$stage/previous.app" ]] || mv "$stage/previous.app" "本机请求台.app"
    exit 1
fi
echo "已构建 ${root}/本机请求台.app（Bundle ID: ${BUNDLE_ID}，签名: ${SIGN_ID}）"
