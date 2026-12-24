#!/bin/bash
# Fetches the whisper.cpp model (466 MB) the host uses to write down what is
# said in a video or a sound recording. Without it the host still works, but
# Claude does not get the words. Usage: scripts/get_speech_model.sh [data folder]
set -euo pipefail

readonly URL="https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin"
readonly SHA256="1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b"

data=${1:-${XDG_DATA_HOME:-$HOME/.local/share}/plainfix}
model=$data/speech-model.bin

fits() { sha256sum --check --status <<<"$SHA256  $1" 2>/dev/null; }

if [[ -f $model ]] && fits "$model"; then
    echo "already there: $model"
    exit 0
fi
mkdir -p "$data"
curl -fL --retry 3 -C - -o "$model.part" "$URL"
fits "$model.part" || {
    rm -f "$model.part"
    echo "the file does not match its checksum; run this again" >&2
    exit 1
}
mv "$model.part" "$model"
echo "ready: $model"
command -v whisper-cli >/dev/null || echo "still missing: whisper-cli (whisper.cpp)" >&2
