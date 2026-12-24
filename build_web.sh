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

# WebKit can start in "interrupted". Resume on input and hold samples until running.
audio_js=karl2d/audio_backend_web_audio.js
suspended="this.audio_ctx.state === 'suspended'"
if [[ $(grep -Fc "$suspended" "$audio_js") != 2 ]]; then
  echo "Karl2D audio checks changed. Review the WebKit workaround." >&2
  exit 1
fi

mkdir -p bin
odin run karl2d/build_web -out:bin/build_web -- src -o:size -vet
out=src/bin/web
cp karl2d/LICENSE "$out/Karl2D-LICENSE.txt"
cp "$(odin root)/LICENSE" "$out/Odin-LICENSE.txt"

{
  echo "// Modified for Job Hunt Simulator to handle interrupted Web Audio contexts."
  sed "s/$suspended/this.audio_ctx.state !== 'running'/g" "$audio_js"
} > "$out/audio_backend_web_audio.js"
