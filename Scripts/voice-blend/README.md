# Voice blend: one voice's accent, another speaker's sound

Makes a new Piper voice that speaks like one existing voice (its accent, pacing and intonation) with
the vocal character of a different speaker. The first use is an Australian voice with the sound of
VCTK speaker p227 ("Archie").

There are three stages. The first two run anywhere; the third needs an NVIDIA GPU.

| Stage | Script | What it does | Where | Time |
|---|---|---|---|---|
| 1 | `1_make_corpus.py` | The source voice reads about two hours of public-domain books | Any computer | Minutes |
| 2 | `2_convert.py` | Every clip is converted to the target speaker | A GPU is much faster; a Mac works | Hours |
| 3 | `3_train.sh` | A Piper voice is trained on the converted clips | Linux or WSL2 with an NVIDIA GPU | 1-2 days |

## Stage 1: make the training set

```sh
pip install piper-tts
python3 1_make_corpus.py --model en_AU-OE_custom-medium.onnx --out corpus --hours 2
```

The voice's `.onnx.json` must sit beside the `.onnx`. The result is `corpus/wav/` and
`corpus/metadata.csv`. One clip in five is a short phrase ("Yes.", "Chapter one."), so the new voice
learns to say those clearly.

## Stage 2: convert to the target speaker

The reference is 10-25 seconds of the target speaker. For p227:

```sh
curl -LO https://huggingface.co/kyutai/tts-voices/resolve/main/vctk/p227_023.wav
git clone https://github.com/Plachtaa/seed-vc
pip install -r seed-vc/requirements.txt          # requirements-mac.txt on a Mac
python3 2_convert.py --seed-vc seed-vc --corpus corpus --ref p227_023.wav --out trial --limit 12 --cfg 0
```

Listen to the twelve clips in `trial/wav/`. If the voice is right, convert everything:

```sh
python3 2_convert.py --seed-vc seed-vc --corpus corpus --ref p227_023.wav --out corpus-archie --cfg 0
```

`--cfg 0` is the setting that kept most of the source accent in our trial; the default (0.7) leans
further toward the reference speaker's own accent. It can be stopped and started again; finished
clips are skipped.

## Stage 3: train (Windows with an NVIDIA GPU)

Training does not run on Windows itself, only inside WSL2, which is Linux running on Windows.

1. Install the current NVIDIA driver on Windows.
2. In PowerShell as administrator: `wsl --install -d Ubuntu-24.04`, then restart and open "Ubuntu".
3. In Ubuntu:

   ```sh
   sudo apt update
   sudo apt install -y build-essential cmake ninja-build git curl python3-venv python3-dev
   nvidia-smi          # must list the graphics card
   ```

4. Copy this folder and the converted training set into the Ubuntu home folder, not under `/mnt/c`
   (training from the Windows drive is very slow). From Ubuntu, Windows files are at `/mnt/c/Users/<name>/`:

   ```sh
   cp -r /mnt/c/Users/<name>/Downloads/voice-blend ~/voice-blend
   cp -r /mnt/c/Users/<name>/Downloads/corpus-archie ~/corpus-archie
   ```

5. Train. Use `tmux` so it keeps going if the window closes:

   ```sh
   sudo apt install -y tmux && tmux new -s train
   cd ~/voice-blend && chmod +x 3_train.sh
   ./3_train.sh all ~/corpus-archie
   ```

   Detach with Ctrl-B then D; come back with `tmux attach -t train`. If it stops for any reason, run
   the same command again and it resumes.

6. When it finishes, send back the three files in `~/voice-blend/piper-train/voice/`.

Settings are environment variables, for example `BATCH=24 ./3_train.sh all ~/corpus-archie`:

| Variable | Default | Notes |
|---|---|---|
| `BATCH` | 16 | 8 for an 8 GB card, 24-32 for 24 GB. Lower it if training stops with "out of memory". |
| `EPOCHS` | 2000 | Piper's guidance for under five hours of audio. |
| `VOICE` | `en_AU-archie-medium` | Name of the files produced. |

Piper's guide puts a 3090 at roughly 25 seconds per epoch for each hour of audio, so two hours of
audio for 2000 epochs is a little over a day. To check progress by ear, run `./3_train.sh export` in
a second window at any time and play `piper-train/voice/sample.wav`.

## Sources and licences

- Training starts from Piper's `en_US-john-medium` checkpoint: public-domain LibriVox recordings, trained
  from `kristin`, which was trained from scratch on public-domain recordings. Many other Piper
  checkpoints were built on the Lessac voice, whose licence is research-only, so they are avoided.
- VCTK (the target speaker's recording) is CC BY 4.0.
- The books are Project Gutenberg texts in the public domain.
- Seed-VC and the Piper training code are GPL-3.0 tools. They are used to make the voice and are not
  part of it.
- The new voice also derives from the source voice, so it carries that voice's licence.
