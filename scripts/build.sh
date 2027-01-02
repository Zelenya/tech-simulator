#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

OUT=bin/desktop/job-hunt-simulator
mkdir -p bin/desktop

case "${1:-run}" in
  run)
    odin build src -out:"$OUT" -debug -vet
    exec "$OUT"
    ;;
  release)
    flags=(-o:speed -vet -source-code-locations:none)
    if [[ $(uname -s) == Darwin ]]; then
      flags+=(-minimum-os-version:11.0.0)
    fi
    odin build src -out:"${OUT}-release" "${flags[@]}"
    ;;
  *)
    echo "Usage: $0 [run|release] (for web, use ./scripts/build_web.sh)" >&2
    exit 1
    ;;
esac
