#!/usr/bin/env bash
# Stage 3: train a Piper voice from a training set (wav/ + metadata.csv).
#
# Runs on Linux with an NVIDIA GPU. On Windows that means WSL2 (see README.md);
# native Windows does not work. Safe to run again: setup steps that are done are
# skipped, and training resumes from the last saved epoch.
#
#   ./3_train.sh setup                 install the training code and the starting checkpoint
#   ./3_train.sh train  <corpus-dir>   train (or resume)
#   ./3_train.sh export                write the finished voice to voice/
#   ./3_train.sh all    <corpus-dir>   the three in order
#
# Settings, as environment variables:
#   VOICE    name of the voice files            (default en_AU-archie-medium)
#   EPOCHS   length of the run                  (default 2000, the usual figure for under 5 h of audio)
#   BATCH    clips per step                     (default 16; try 24-32 with 24 GB of VRAM, 8 with 8 GB)
#   ESPEAK   pronunciation the text is read in  (default en-gb-x-rp, what the source voice uses)
#   WORK     where everything is kept           (default ./piper-train beside this script)
set -euo pipefail

VOICE="${VOICE:-en_AU-archie-medium}"
EPOCHS="${EPOCHS:-2000}"
BATCH="${BATCH:-16}"
ESPEAK="${ESPEAK:-en-gb-x-rp}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="${WORK:-$HERE/piper-train}"
REPO="$WORK/piper1-gpl"
RUN="$WORK/runs/$VOICE"
# Starting point: Piper's "john" voice, a single male speaker. Its recordings are
# public-domain LibriVox, and it was trained from "kristin", itself trained from
# scratch on public-domain recordings, so nothing restricted is inherited.
BASE_URL="https://huggingface.co/datasets/rhasspy/piper-checkpoints/resolve/main/en/en_US/john/medium/john-2599.ckpt"
BASE="$WORK/base/en_US-john-medium.ckpt"

setup() {
    for tool in git cmake ninja gcc curl python3 nvidia-smi; do
        command -v "$tool" >/dev/null 2>&1 || {
            echo "missing: $tool"
            echo "  sudo apt install build-essential cmake ninja-build git curl python3-venv python3-dev"
            echo "  (nvidia-smi comes with the NVIDIA driver; under WSL2 install the driver on Windows)"
            exit 1
        }
    done
    mkdir -p "$WORK/base"
    [ -d "$REPO/.git" ] || git clone https://github.com/OHF-voice/piper1-gpl.git "$REPO"
    cd "$REPO"
    [ -d .venv ] || python3 -m venv .venv
    # shellcheck disable=SC1091
    source .venv/bin/activate
    if ! python -c "import piper_tts.train" 2>/dev/null; then
        python -m pip install --upgrade pip setuptools wheel scikit-build
        python -m pip install "torch==2.8.0" "torchaudio==2.8.0" --index-url https://download.pytorch.org/whl/cu128
        python -m pip install -e '.[train]'
        ./build_monotonic_align.sh
        python setup.py build_ext --inplace
    fi
    python -c "import torch; assert torch.cuda.is_available(), 'PyTorch cannot see the GPU'; print('GPU:', torch.cuda.get_device_name(0))"
    if [ ! -f "$BASE" ]; then
        echo "downloading the starting checkpoint (about 850 MB)"
        curl -L --fail --progress-bar -o "$BASE.part" "$BASE_URL"
        mv "$BASE.part" "$BASE"
    fi
    echo "setup done"
}

train() {
    local corpus="${1:?give the training set folder (the one holding wav/ and metadata.csv)}"
    corpus="$(cd "$corpus" && pwd)"
    [ -f "$corpus/metadata.csv" ] && [ -d "$corpus/wav" ] || { echo "no metadata.csv and wav/ in $corpus"; exit 1; }
    # shellcheck disable=SC1091
    source "$REPO/.venv/bin/activate"
    mkdir -p "$RUN" "$WORK/cache/$VOICE"
    local last start=()
    last="$(ls -t "$RUN"/lightning_logs/version_*/checkpoints/last.ckpt 2>/dev/null | head -1 || true)"
    if [ -n "$last" ]; then
        echo "resuming from $last"
        start=(--ckpt_path "$last")
    else
        start=(--model.warmstart_ckpt "$BASE")
    fi
    echo "training $VOICE: $(wc -l < "$corpus/metadata.csv") clips, $EPOCHS epochs, batch $BATCH"
    cd "$REPO"
    python -m piper_tts.train fit \
        --data.voice_name "$VOICE" \
        --data.csv_path "$corpus/metadata.csv" \
        --data.audio_dir "$corpus/wav" \
        --model.sample_rate 22050 \
        --data.espeak_voice "$ESPEAK" \
        --data.cache_dir "$WORK/cache/$VOICE" \
        --data.config_path "$RUN/$VOICE.onnx.json" \
        --data.batch_size "$BATCH" \
        --data.num_workers "${WORKERS:-8}" \
        --data.length_bucketing true \
        --trainer.max_epochs "$EPOCHS" \
        --trainer.default_root_dir "$RUN" \
        "${start[@]}"
}

export_voice() {
    # shellcheck disable=SC1091
    source "$REPO/.venv/bin/activate"
    local last
    last="$(ls -t "$RUN"/lightning_logs/version_*/checkpoints/last.ckpt 2>/dev/null | head -1 || true)"
    [ -n "$last" ] || { echo "no checkpoint under $RUN yet"; exit 1; }
    mkdir -p "$WORK/voice"
    cd "$REPO"
    python -m piper_tts.train.export_onnx --checkpoint "$last" --output-file "$WORK/voice/$VOICE.onnx"
    cp "$RUN/$VOICE.onnx.json" "$WORK/voice/$VOICE.onnx.json"
    echo "Good night. Yes. Not yet. Chapter one. It was a bit of a walk to the top of the hill, but he did it in an hour or so." |
        python -m piper -m "$WORK/voice/$VOICE.onnx" -f "$WORK/voice/sample.wav"
    echo "voice written to $WORK/voice (send back $VOICE.onnx, $VOICE.onnx.json and sample.wav)"
}

case "${1:-}" in
    setup)  setup ;;
    train)  train "${2:-}" ;;
    export) export_voice ;;
    all)    setup; train "${2:-}"; export_voice ;;
    *)      sed -n '2,19p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
