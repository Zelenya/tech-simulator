#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ ${1:-release} != release ]]; then
  echo "Usage: $0 [release]" >&2
  exit 1
fi

odin_path="$PATH"
if [[ -x /usr/lib/llvm-21/bin/wasm-ld ]]; then
  odin_path="/usr/lib/llvm-21/bin:$PATH"
elif command -v brew >/dev/null; then
  odin_path="$(brew --prefix)/opt/lld@21/bin:$PATH"
fi
if ! PATH="$odin_path" wasm-ld --version | grep -Eq 'LLD 21[.]'; then
  echo "Expected wasm-ld 21. Install lld-21 on Ubuntu or lld@21 with Homebrew." >&2
  exit 1
fi

mkdir -p bin
PATH="$odin_path" odin run karl2d/build_web -out:bin/build_web -- src \
  -o:size -vet -extra-linker-flags:--strip-debug -source-code-locations:none

stage=$(mktemp -d "$PWD/bin/web.XXXXXX")
trap 'rm -rf "$stage"' EXIT
(cd src/bin/web && zip -qr -MM "$stage/job-hunt-simulator-web.zip" .)
mv "$stage/job-hunt-simulator-web.zip" bin/
