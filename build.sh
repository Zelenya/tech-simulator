#!/bin/bash
set -eu
cd "$(dirname "$0")"

OUT=bin/desktop/job-hunt-simulator
mkdir -p bin/desktop

case "${1:-run}" in
  run)
    odin build src -out:"$OUT" -debug -vet
    exec "$OUT"
    ;;
  release)
    odin build src -out:"${OUT}-release" -o:speed -vet
    ;;
  *)
    echo "Usage: $0 [run|release] (for web, use ./build_web.sh)" >&2
    exit 1
    ;;
esac
