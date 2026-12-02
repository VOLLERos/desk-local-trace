#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD

if [[ -f "$root/config.local.sh" ]]; then
    # shellcheck disable=SC1091
    source "$root/config.local.sh"
fi

resolve_python() {
    local cand
    for cand in \
        "${TRACE_PYTHON-}" \
        "${PYTHON_BIN-}" \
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

[[ -d 本机请求台.app && -x .build/engine/bin/python ]] || ./build.sh
codesign --verify --strict 本机请求台.app
export TRACE_PYTHON="$(resolve_python)"
export TRACE_ENGINE="$PWD/本机请求台.app/Contents/Resources/engine.py"
.build/engine/bin/python tests/verify.py
