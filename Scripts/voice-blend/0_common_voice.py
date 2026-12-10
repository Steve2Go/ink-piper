#!/usr/bin/env python3
"""Stage 1, the other way: a training set from real speakers in Mozilla Common Voice.

Use this in place of 1_make_corpus.py when there is no good synthetic voice
for an accent. It picks the clips of one accent out of a Common Voice
download (CC0), whose folder holds validated.tsv and clips/.

    # 1. Who are the speakers? Lists them and writes a 25-second sample of each.
    python3 0_common_voice.py speakers --cv cv-corpus-25.0/en --accent "New Zealand" --out nz

    # 2. Listen to nz/audition/*.wav. Note the speakers that do not sound right.
    #    One of the good ones can be the --ref for 2_convert.py.

    # 3. Build the training set from everyone else.
    python3 0_common_voice.py build --cv cv-corpus-25.0/en --accent "New Zealand" --out nz \\
        --exclude 07 12 --hours 3

Writes <out>/wav/00001.wav ... and <out>/metadata.csv, the same shape
1_make_corpus.py writes, ready for 2_convert.py. Needs ffmpeg on the PATH.
Speakers are numbered 01, 02 ... by how many clips they have; the numbers are
the same in both steps.
"""
import argparse
import csv
import re
import subprocess
import sys
from collections import Counter, defaultdict
from pathlib import Path

ALLOWED = re.compile(r"^[A-Za-z ,.;:!?'\-]+$")


def clips_of(cv: Path, accent: str):
    """The accent's validated clips, grouped by speaker, most prolific first."""
    csv.field_size_limit(sys.maxsize)
    speakers = defaultdict(list)
    with (cv / "validated.tsv").open(encoding="utf-8", newline="") as table:
        for row in csv.DictReader(table, delimiter="\t", quoting=csv.QUOTE_NONE):
            if accent.lower() not in (row.get("accents") or row.get("accent") or "").lower():
                continue
            if int(row.get("down_votes") or 0) > 0:
                continue  # somebody heard a mistake in it
            speakers[row["client_id"]].append(row)
    return sorted(speakers.values(), key=len, reverse=True)


def to_wav(source: Path, dest: Path, seconds: float = 0) -> bool:
    command = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", str(source)]
    if seconds:
        command += ["-t", str(seconds)]
    command += ["-ar", "22050", "-ac", "1", "-c:a", "pcm_s16le", str(dest)]
    return subprocess.run(command, check=False).returncode == 0 and dest.exists()


def list_speakers(args) -> None:
    cv, out = Path(args.cv), Path(args.out)
    audition = out / "audition"
    audition.mkdir(parents=True, exist_ok=True)
    speakers = clips_of(cv, args.accent)
    print(f"{len(speakers)} speakers, {sum(map(len, speakers))} clips tagged '{args.accent}'")
    for number, rows in enumerate(speakers, 1):
        first = rows[0]
        tags = Counter(row.get("accents") or row.get("accent") or "" for row in rows).most_common(1)[0][0]
        print(f"{number:02d}  {len(rows):5d} clips  {first.get('gender') or '?':22} {first.get('age') or '?':10} {tags}")
        if number > args.top:
            continue
        # About 25 seconds: the first six clips, one after another.
        listing = audition / "list.txt"
        parts = []
        for index, row in enumerate(rows[:6]):
            part = audition / f"part{index}.wav"
            if to_wav(cv / "clips" / row["path"], part):
                parts.append(part)
        listing.write_text("".join(f"file '{part.resolve()}'\n" for part in parts), encoding="utf-8")
        subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "concat", "-safe", "0",
                        "-i", str(listing), "-t", "25", "-c:a", "pcm_s16le", str(audition / f"{number:02d}.wav")],
                       check=False)
        for part in parts + [listing]:
            part.unlink(missing_ok=True)
    print(f"samples of the first {args.top} speakers are in {audition}")


def build(args) -> None:
    cv, out = Path(args.cv), Path(args.out)
    (out / "wav").mkdir(parents=True, exist_ok=True)
    speakers = clips_of(cv, args.accent)
    excluded = {int(number) for number in args.exclude}
    only = {int(number) for number in args.only}
    # Take clips from the speakers in turn, so no single one dominates.
    queues = [list(rows) for number, rows in enumerate(speakers, 1)
              if number not in excluded and (not only or number in only)]
    target, seconds, count, seen = args.hours * 3600, 0.0, 0, set()
    with (out / "metadata.csv").open("w", encoding="utf-8") as listing:
        while queues and seconds < target:
            for rows in list(queues):
                if not rows:
                    queues.remove(rows)
                    continue
                row = rows.pop(0)
                text = " ".join((row.get("sentence") or "").replace("’", "'").replace('"', "").split())
                if not text or text in seen or not ALLOWED.match(text):
                    continue
                name = f"{count + 1:05d}.wav"
                if not to_wav(cv / "clips" / row["path"], out / "wav" / name):
                    continue
                seen.add(text)
                count += 1
                seconds += (out / "wav" / name).stat().st_size / (22050 * 2)
                listing.write(f"{name}|{text}\n")
                if count % 500 == 0:
                    print(f"{count} clips, {seconds / 3600:.2f} h")
                if seconds >= target:
                    break
    print(f"done: {count} clips, {seconds / 3600:.2f} h in {out}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("speakers", "build"):
        command = commands.add_parser(name)
        command.add_argument("--cv", required=True, help="the Common Voice language folder (holds validated.tsv and clips/)")
        command.add_argument("--accent", required=True, help='text the accent tag must contain, e.g. "New Zealand"')
        command.add_argument("--out", required=True)
        if name == "speakers":
            command.add_argument("--top", type=int, default=30, help="how many speakers to write samples of")
        else:
            command.add_argument("--hours", type=float, default=3.0)
            command.add_argument("--exclude", nargs="*", default=[], help="speaker numbers to leave out")
            command.add_argument("--only", nargs="*", default=[], help="use only these speaker numbers")
    args = parser.parse_args()
    list_speakers(args) if args.command == "speakers" else build(args)


if __name__ == "__main__":
    main()
