#!/bin/bash
set -eu
cd "$(dirname "$0")"

if [[ ${1:-release} != release ]]; then
  echo "Usage: $0 [release]" >&2
  exit 1
fi

# Homebrew can install wasm-ld outside PATH.
if ! command -v wasm-ld >/dev/null && command -v brew >/dev/null; then
  for dir in "$(brew --prefix)"/opt/lld{,@*}/bin; do
    [[ -x "$dir/wasm-ld" ]] || continue
    export PATH="$dir:$PATH"
    break
  done
fi

mkdir -p bin
odin run karl2d/build_web -out:bin/build_web -- src -o:size -vet -define:KARL2D_WEB_GAMEPADS=false
out=src/bin/web
cp karl2d/LICENSE "$out/Karl2D-LICENSE.txt"
cp "$(odin root)/LICENSE" "$out/Odin-LICENSE.txt"
