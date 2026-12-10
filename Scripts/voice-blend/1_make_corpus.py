#!/usr/bin/env python3
"""Stage 1: read public-domain text aloud with a Piper voice.

Writes a training set: <out>/wav/00001.wav ... and <out>/metadata.csv
("00001.wav|The sentence that was read."). Because the text is chosen here,
the transcripts are exact, and a share of the clips are short phrases
("Yes.", "Not yet.") so a model trained on them learns to say those properly.

    pip install piper-tts
    python3 1_make_corpus.py --model en_AU-OE_custom-medium.onnx --out corpus --hours 2

Runs on any machine; no GPU needed (about 30x faster than real time on a laptop).
Run it again with the same --out to continue an interrupted run.
"""
import argparse
import os
import random
import re
import urllib.request
import wave
from pathlib import Path

# Project Gutenberg plain-text books (public domain), chosen for plain prose
# with plenty of dialogue. Two are Australian.
BOOKS = {
    1342: "Pride and Prejudice",
    289: "The Wind in the Willows",
    308: "Three Men in a Boat",
    558: "The Thirty-Nine Steps",
    11620: "My Brilliant Career",
    4731: "Seven Little Australians",
}

# Used first among the short phrases, whatever the books contain.
SHORT_PHRASES = """
Yes. No. Oh. Well. Why? Who? Go. So. Now. Ah. Hm. Stop. What? Hush. Look. Wait. Gone. Never.
Indeed. Perhaps. Tomorrow. Please. Sorry. Thanks. Here. There. Come. Quick. Listen. Enough.
Nothing. Always. Maybe. Again. Tonight. Today. Hello. Goodbye. Really? Where? When? How?
I see. Not yet. Of course. At once. Come in. Thank you. Good night. Good morning. The end.
Quite so. Is it? He did. Not I. Very well. Go on. All right. Not at all. I know. No doubt.
Chapter one. Chapter two. Chapter three. Chapter four. Chapter five. Chapter six. Chapter seven.
Chapter eight. Chapter nine. Chapter ten. Chapter eleven. Chapter twelve. Chapter twenty.
Part one. Part two. Part three. Book one. Book two. Prologue. Epilogue. Contents. Introduction.
"""

ALLOWED = re.compile(r"^[A-Za-z ,.;:!?'\-]+$")
NO_SPLIT = re.compile(r"\b(Mr|Mrs|Ms|Dr|St|Mt|Messrs|Esq|Rev|Hon|Col|Capt|Lieut|No)\.$")


def book_text(number: int, cache: Path) -> str:
    path = cache / f"pg{number}.txt"
    if not path.exists():
        url = f"https://www.gutenberg.org/cache/epub/{number}/pg{number}.txt"
        print(f"downloading {BOOKS[number]} ...")
        with urllib.request.urlopen(url) as response:
            path.write_bytes(response.read())
    text = path.read_text(encoding="utf-8", errors="ignore")
    start = re.search(r"\*\*\* ?START OF.*?\*\*\*", text)
    end = re.search(r"\*\*\* ?END OF", text)
    return text[start.end() if start else 0: end.start() if end else len(text)]


def sentences(text: str):
    text = text.replace("\r", "")
    for old, new in {"“": "", "”": "", '"': "", "‘": "'", "’": "'", "—": ", ", "–": ", ", "_": "", "*": ""}.items():
        text = text.replace(old, new)
    for paragraph in re.split(r"\n\s*\n", text):
        paragraph = re.sub(r"\s+", " ", paragraph).strip()
        if not paragraph or paragraph.isupper():
            continue
        current = ""
        for piece in re.split(r"(?<=[.!?])\s+", paragraph):
            current = f"{current} {piece}".strip()
            if NO_SPLIT.search(current):
                continue  # "Mr." is not the end of a sentence
            yield current
            current = ""


def clean(sentence: str):
    sentence = sentence.strip(" '-,;:")
    sentence = re.sub(r"\s+([,.;:!?])", r"\1", sentence)
    sentence = re.sub(r",\s*,", ",", sentence)
    if not sentence or not ALLOWED.match(sentence) or sentence[-1] not in ".!?":
        return None
    if not sentence[0].isupper() or len(sentence) > 220:
        return None
    return sentence


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--model", required=True, help="the Piper voice to read with (.onnx, with its .onnx.json beside it)")
    parser.add_argument("--out", default="corpus")
    parser.add_argument("--hours", type=float, default=2.0, help="how much audio to make")
    parser.add_argument("--short-share", type=float, default=0.2, help="share of clips that are 1-3 words")
    parser.add_argument("--speaker", type=int, default=None, help="speaker id, for a multi-speaker voice")
    parser.add_argument("--seed", type=int, default=1)
    args = parser.parse_args()

    out = Path(args.out)
    (out / "wav").mkdir(parents=True, exist_ok=True)
    cache = out / "books"
    cache.mkdir(exist_ok=True)

    seen, short, long = set(), [], []
    for phrase in re.split(r"(?<=[.!?])\s+", SHORT_PHRASES.strip()):
        if phrase and phrase not in seen:
            seen.add(phrase)
            short.append(phrase)
    fixed = len(short)
    for number in BOOKS:
        for sentence in sentences(book_text(number, cache)):
            sentence = clean(sentence)
            if not sentence or sentence in seen:
                continue
            seen.add(sentence)
            words = len(sentence.split())
            if words <= 3:
                short.append(sentence)
            elif words <= 40:
                long.append(sentence)
    rng = random.Random(args.seed)
    book_short = short[fixed:]
    rng.shuffle(book_short)
    rng.shuffle(long)
    short = short[:fixed] + book_short
    print(f"{len(long)} sentences and {len(short)} short phrases to choose from")

    # Interleave so the share of short clips holds however far the run gets.
    order, s, l = [], 0, 0
    while l < len(long):
        if s < len(short) and s < args.short_share * (s + l + 1):
            order.append(short[s]); s += 1
        else:
            order.append(long[l]); l += 1

    from piper import PiperVoice, SynthesisConfig
    # onnxruntime starts one thread per core of the host, which on a rented
    # container with a CPU limit is far more than it may use, and crawls.
    import onnxruntime
    threads = max(1, min(8, len(os.sched_getaffinity(0)) if hasattr(os, "sched_getaffinity") else os.cpu_count() or 1))
    make_session = onnxruntime.InferenceSession
    def limited_session(*a, **k):
        options = k.get("sess_options") or onnxruntime.SessionOptions()
        options.intra_op_num_threads = threads
        k["sess_options"] = options
        return make_session(*a, **k)
    onnxruntime.InferenceSession = limited_session
    voice = PiperVoice.load(args.model)
    config = SynthesisConfig(speaker_id=args.speaker)

    metadata = out / "metadata.csv"
    done = {}
    if metadata.exists():
        for line in metadata.read_text(encoding="utf-8").splitlines():
            name, text = line.split("|", 1)
            done[text] = name
    seconds = 0.0
    for name in done.values():
        with wave.open(str(out / "wav" / name), "rb") as clip:
            seconds += clip.getnframes() / clip.getframerate()
    target = args.hours * 3600
    number = len(done)
    with metadata.open("a", encoding="utf-8") as listing:
        for text in order:
            if seconds >= target:
                break
            if text in done:
                continue
            number += 1
            name = f"{number:05d}.wav"
            with wave.open(str(out / "wav" / name), "wb") as clip:
                voice.synthesize_wav(text, clip, config)
            with wave.open(str(out / "wav" / name), "rb") as clip:
                seconds += clip.getnframes() / clip.getframerate()
            listing.write(f"{name}|{text}\n")
            if number % 200 == 0:
                listing.flush()
                print(f"{number} clips, {seconds / 3600:.2f} h")
    print(f"done: {number} clips, {seconds / 3600:.2f} h in {out}")
    if seconds < target:
        print("the books ran out before the target; add more to BOOKS for a longer set")


if __name__ == "__main__":
    main()
