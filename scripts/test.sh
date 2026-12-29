#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mkdir -p test-results
log="test-results/$(date -u +%Y%m%dT%H%M%SZ).log"
exec > >(tee "$log") 2>&1
for script in scripts/*.sh; do bash -n "$script"; done
python3 - <<'CHECK'
from pathlib import Path
for script in Path("scripts").glob("*.py"):
    compile(script.read_bytes(), str(script), "exec")
CHECK
xcrun swift test --disable-xctest
xcrun swift build --product GentleNight
python3 scripts/test-cli.py
if [[ "${1:-}" == "--with-display" || "${1:-}" == "--full-screen" ]]; then
    python3 scripts/test-audio.py
    .build/debug/GentleNight --self-test
    python3 scripts/test-windows.py
elif [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    # Probe each capability. Do not put windows on a self-hosted runner.
    device=$(xcrun swift -e 'import Metal; print(MTLCreateSystemDefaultDevice() != nil)')
    if [[ "$device" == true ]]; then
        .build/debug/GentleNight --self-test
        if [[ "${RUNNER_ENVIRONMENT:-}" == github-hosted ]] && \
            [[ "$(xcrun swift -e 'import AppKit; print(!NSScreen.screens.isEmpty)')" == true ]]; then
            if xcrun swift scripts/probe-presentation.swift; then
                python3 scripts/test-windows.py
            else
                status=$?
                if [[ "$status" != 77 ]]; then exit "$status"; fi
                printf 'WINDOW SKIP: independent MetalKit control received no positive presentation times.\n'
            fi
        else
            printf 'WINDOW SKIP: requires a GitHub-hosted graphical session.\n'
        fi
    else
        printf 'GPU and WINDOW SKIP: no default Metal device on this worker.\n'
    fi
    printf 'Audio and full-screen checks skipped in CI.\n'
else
    printf 'Audio, GPU and window checks skipped. Use --with-display on a logged-in Mac.\n'
fi
bash scripts/build-app.sh
codesign --verify --strict "dist/Gentle Night.app"
if [[ "${1:-}" == "--full-screen" ]]; then
    python3 scripts/test-live.py
fi
printf 'PASS: requested automated checks complete. Receipt: %s\n' "$log"
