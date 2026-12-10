#!/usr/bin/env python3
"""Stage 2: give every clip of the training set another speaker's voice.

Uses Seed-VC (https://github.com/Plachtaa/seed-vc, version 1), which keeps the
accent, pacing and intonation of each clip and swaps in the vocal character of
a reference recording. The model is loaded once for the whole set.

    git clone https://github.com/Plachtaa/seed-vc
    pip install -r seed-vc/requirements.txt        # requirements-mac.txt on a Mac
    python3 2_convert.py --seed-vc seed-vc --corpus corpus --ref p227_023.wav --out corpus-archie

--ref is 10 to 25 seconds of the target speaker (only the first 25 s are used).
Writes <out>/wav/*.wav (22.05 kHz) and copies metadata.csv. Clips already
converted are skipped, so an interrupted run can be started again.
Try it first with --limit 12 and listen before converting the lot.
"""
import argparse
import os
import shutil
import sys
import tempfile
import time
from pathlib import Path


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--seed-vc", required=True, help="the cloned seed-vc folder")
    parser.add_argument("--corpus", required=True, help="output of 1_make_corpus.py")
    parser.add_argument("--ref", required=True, help="recording of the target speaker")
    parser.add_argument("--out", required=True)
    parser.add_argument("--steps", type=int, default=30, help="diffusion steps: 25-50, more is slower and cleaner")
    parser.add_argument("--limit", type=int, default=0, help="convert only the first N clips (for a trial)")
    parser.add_argument("--cfg", type=float, default=0.7,
                        help="how hard the result is pulled toward the reference (0-1); lower keeps more of the source's accent")
    parser.add_argument("--follow-pitch", action="store_true",
                        help="use the pitch-following model: the source's intonation is kept note for note, moved to the target's range")
    parser.add_argument("--tiny", action="store_true", help="use the small XLSR-based model instead of the default")
    parser.add_argument("--half", action="store_true",
                        help="half precision: faster on RTX cards, but gives silence or noise on GTX 16-series cards")
    parser.add_argument("--ref-seconds", type=float, default=25, help="use only this much of the reference")
    args = parser.parse_args()

    corpus, out, ref = Path(args.corpus).resolve(), Path(args.out).resolve(), Path(args.ref).resolve()
    (out / "wav").mkdir(parents=True, exist_ok=True)
    names = [line.split("|", 1)[0] for line in (corpus / "metadata.csv").read_text(encoding="utf-8").splitlines() if line]
    if args.limit:
        names = names[: args.limit]
    todo = [name for name in names if not (out / "wav" / name).exists()]
    print(f"{len(names)} clips, {len(todo)} still to convert")

    # Seed-VC finds its configs and checkpoints relative to its own folder.
    seed_vc = Path(args.seed_vc).resolve()
    os.chdir(seed_vc)
    sys.path.insert(0, str(seed_vc))
    import torch
    import inference

    # inference.main() loads the models on every call; keep the first load.
    load_models, loaded = inference.load_models, []

    def load_once(options):
        if not loaded:
            models = list(load_models(options))
            pitch = models[2]
            if pitch is not None:
                # The pitch tracker returns 64-bit numbers, which Apple GPUs refuse.
                models[2] = lambda *a, **k: pitch(*a, **k).astype("float32")
            loaded.append(tuple(models))
        return loaded[0]

    inference.load_models = load_once

    # Recent torchaudio releases need an extra package (torchcodec) to save a
    # file; write the wav with soundfile instead, which Seed-VC already installs.
    import soundfile

    def save(path, wave, sample_rate, **_):
        wave = wave.squeeze(0).numpy()
        if sample_rate != 22050:  # the pitch-following model works at 44.1 kHz; Piper trains at 22.05
            import librosa
            wave = librosa.resample(wave, orig_sr=sample_rate, target_sr=22050)
        soundfile.write(path, wave, 22050, subtype="PCM_16")

    inference.torchaudio.save = save

    scratch = Path(tempfile.mkdtemp(prefix="seedvc-"))
    work = Path(tempfile.mkdtemp(prefix="seedvc-ref-"))
    reference, rate = soundfile.read(str(ref))
    ref = work / "reference.wav"
    soundfile.write(str(ref), reference[: int(args.ref_seconds * rate)], rate)

    checkpoint = config = None
    if args.tiny:
        from hf_utils import load_custom_model_from_hf
        checkpoint, config = load_custom_model_from_hf(
            "Plachta/Seed-VC", "DiT_uvit_tat_xlsr_ema.pth", "config_dit_mel_seed_uvit_xlsr_tiny.yml")
    started = time.time()
    for count, name in enumerate(todo, 1):
        options = argparse.Namespace(
            source=str(corpus / "wav" / name), target=str(ref), output=str(scratch),
            diffusion_steps=args.steps, length_adjust=1.0, inference_cfg_rate=args.cfg,
            f0_condition=args.follow_pitch, auto_f0_adjust=args.follow_pitch, semi_tone_shift=0,
            checkpoint=checkpoint, config=config, fp16=args.half and torch.cuda.is_available(),
        )
        inference.main(options)
        made = list(scratch.glob("*.wav"))
        if len(made) != 1:
            sys.exit(f"expected one converted file for {name}, found {len(made)}")
        shutil.move(str(made[0]), str(out / "wav" / name))
        if count % 50 == 0:
            rate = (time.time() - started) / count
            print(f"{count}/{len(todo)}, about {rate * (len(todo) - count) / 3600:.1f} h left")
    shutil.rmtree(scratch, ignore_errors=True)
    shutil.rmtree(work, ignore_errors=True)

    if not args.limit:
        shutil.copy(corpus / "metadata.csv", out / "metadata.csv")
    print(f"done: {out}")


if __name__ == "__main__":
    main()
