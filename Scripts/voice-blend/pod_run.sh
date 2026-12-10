#!/usr/bin/env bash
# All three stages on one rented GPU machine (written for a Runpod PyTorch pod,
# where you are root). Nothing has to be uploaded but this folder: the source
# voice, the reference recording and the books are all downloaded.
#
#   tmux new -s blend
#   ./pod_run.sh 2>&1 | tee /workspace/blend.log
#
# Safe to run again: every stage skips what is already done. Keep ROOT on the
# pod's volume (/workspace) so a restart loses nothing.
#
# Settings, as environment variables:
#   ROOT       where everything is kept       (default /workspace/blend)
#   MODEL_URL  the accent source voice (.onnx; its .onnx.json is fetched from beside it)
#   REF_URL    10-25 s recording of the target speaker
#   HOURS      size of the training set       (default 2)
#   CFG        2_convert.py --cfg             (default 0, keeps most of the source accent)
#   VOICE, EPOCHS, BATCH, ESPEAK              passed to 3_train.sh (BATCH defaults to 32 here)
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${ROOT:-/workspace/blend}"
MODEL_URL="${MODEL_URL:-https://huggingface.co/openensemble/piper-voices/resolve/aa9aa2506e515ddaca3afc2b8b73e82e8ee63dcc/en/en_AU/OE_custom/medium/en_AU-OE_custom-medium.onnx}"
REF_URL="${REF_URL:-https://huggingface.co/kyutai/tts-voices/resolve/main/vctk/p227_023.wav}"
HOURS="${HOURS:-2}"
CFG="${CFG:-0}"
export BATCH="${BATCH:-32}"
export WORK="${WORK:-$ROOT/piper-train}"
# Runpod images turn on a Hugging Face downloader that our environments do not install.
export HF_HUB_ENABLE_HF_TRANSFER=0

mkdir -p "$ROOT/source"
cd "$ROOT"

echo "== tools"
if ! command -v cmake >/dev/null || ! command -v ninja >/dev/null || ! command -v ffmpeg >/dev/null; then
    apt-get update
    apt-get install -y build-essential cmake ninja-build git curl ffmpeg python3-venv python3-dev
fi
export PATH="$HOME/.local/bin:$PATH"
command -v uv >/dev/null || curl -LsSf https://astral.sh/uv/install.sh | sh
nvidia-smi --query-gpu=name,memory.total --format=csv,noheader

echo "== stage 1: the source voice reads the training set"
model="$ROOT/source/$(basename "$MODEL_URL")"
[ -f "$model" ] || { curl -L --fail -o "$model.part" "$MODEL_URL" && mv "$model.part" "$model"; }
[ -f "$model.json" ] || curl -L --fail -o "$model.json" "$MODEL_URL.json"
[ -d env-corpus ] || uv venv --python 3.11 env-corpus
uv pip install --python env-corpus/bin/python -q piper-tts
env-corpus/bin/python "$HERE/1_make_corpus.py" --model "$model" --out "$ROOT/corpus" --hours "$HOURS"

echo "== stage 2: every clip is converted to the target speaker"
ref="$ROOT/source/$(basename "$REF_URL")"
[ -f "$ref" ] || curl -L --fail -o "$ref" "$REF_URL"
[ -d seed-vc/.git ] || git clone https://github.com/Plachtaa/seed-vc
if [ ! -f env-vc/.ready ]; then
    uv venv --python 3.10 env-vc
    # Seed-VC's own requirements file pins torch with options uv refuses; install torch first.
    uv pip install --python env-vc/bin/python torch==2.4.0 torchvision==0.19.0 torchaudio==2.4.0 \
        --index-url https://download.pytorch.org/whl/cu121
    grep -v -e "--pre" -e "^torch" seed-vc/requirements.txt > seedvc-req.txt
    uv pip install --python env-vc/bin/python -r seedvc-req.txt
    touch env-vc/.ready
fi
env-vc/bin/python "$HERE/2_convert.py" --seed-vc "$ROOT/seed-vc" --corpus "$ROOT/corpus" \
    --ref "$ref" --out "$ROOT/corpus-converted" --cfg "$CFG" --half

echo "== stage 3: train"
"$HERE/3_train.sh" all "$ROOT/corpus-converted"
echo "== finished: the voice is in $WORK/voice"
