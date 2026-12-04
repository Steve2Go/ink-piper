#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Builds the app's voice catalog (voices.json at the top of this repository).

The app reads that file from GitHub. It is the upstream catalog with every
voice removed whose terms don't clearly allow use in a product: non-commercial,
research-only, personal-use-only and unknown licences are all left out.

    python3 Scripts/curate_voices.py            # fetch upstream, write voices.json
    python3 Scripts/curate_voices.py local.json # use a downloaded copy instead

To hide a voice for any other reason, add its key to HIDDEN below.
To rename a voice or label the voices inside a pack, add it to EXTRAS.
"""

import json
import sys
import urllib.request
from pathlib import Path

UPSTREAM = "https://huggingface.co/IhorShevchuk/piper1-voices-fp16-quantized/resolve/main/voices.json"
OUTPUT = Path(__file__).resolve().parent.parent / "voices.json"

# The catalog's overall "license" value for a voice must be one of these.
ALLOWED = {
    "MIT",
    "CC0-1.0",
    "Apache-2.0",
    "CC-BY-3.0",
    "CC-BY-4.0",
    "CC-BY-SA-3.0",
    "CC-BY-SA-4.0",
    "Custom (BSD-style, M-AILABS)",
    "Custom (BSD-style, CMU ARCTIC)",
    "Custom (attribution required; commercial use permitted)",
}

# Voices left out although their licence would allow them.
HIDDEN: set[str] = set()

# Voices kept although their licence is not in ALLOWED. Each one is a
# deliberate choice: check its terms before the app is distributed.
INCLUDED = {
    # CC-BY-NC-SA-4.0: non-commercial use only, attribution, share-alike.
    "en_GB-semaine-medium",
}

# Extra fields this app understands, added to catalog entries:
#   display_name   shown in the voice list instead of "<Name> <quality>"
#   speaker_names  label per speaker key, for the voices inside a pack
#   pack_name      short name added to each pack voice in the system voice
#                  list, e.g. "Prudence (Semaine)"
#   language_group     list the voice under this name instead of its language
#   speaker_languages  system language (BCP 47) per speaker key of a pack
# display_name of a one-voice model, and speaker_names/pack_name of a pack,
# also become the names of the installed system voices.
EXTRAS: dict[str, dict] = {
    "en_GB-semaine-medium": {
        "display_name": "Semaine British English Voice Pack",
        "pack_name": "Semaine",
    },
}

# VCTK's speakers are anonymous ids (p225...). The corpus's own
# speaker-info.txt gives each one's age, gender, accent and region.
VCTK_SPEAKERS = Path(__file__).resolve().parent / "vctk-speakers.json"
# The system language each VCTK accent is registered under. Speakers
# missing from speaker-info.txt stay under the model's own language.
ACCENT_LANGUAGES = {
    "English": "en-GB",
    "Scottish": "en-GB",
    "Welsh": "en-GB",
    "NorthernIrish": "en-GB",
    "Irish": "en-IE",
    "American": "en-US",
    "Canadian": "en-CA",
    "Australian": "en-AU",
    "NewZealand": "en-NZ",
    "SouthAfrican": "en-ZA",
    "Indian": "en-IN",
}
ACCENTS = {
    "NorthernIrish": "Northern Irish",
    "SouthAfrican": "South African",
    "NewZealand": "New Zealand",
}


def vctk_extras(speaker_ids) -> dict:
    info = json.loads(VCTK_SPEAKERS.read_text(encoding="utf-8"))
    languages = {
        key: ACCENT_LANGUAGES[info[key]["accent"]]
        for key in speaker_ids
        if key in info
    }
    return {
        "language_group": "English, various",
        "speaker_names": vctk_speaker_names(speaker_ids, info),
        "speaker_languages": languages,
    }


def vctk_speaker_names(speaker_ids, info) -> dict[str, str]:
    names = {}
    for key in speaker_ids:
        speaker = info.get(key)
        if not speaker:
            continue  # not in speaker-info.txt: the app shows the bare id
        accent = ACCENTS.get(speaker["accent"], speaker["accent"])
        person = "woman" if speaker["gender"] == "F" else "man"
        region = speaker["region"].removeprefix("English").strip()
        label = f"{key.capitalize()} \u2013 {accent} {person}"
        names[key] = f"{label}, {region}" if region else label
    return names


def main() -> None:
    if len(sys.argv) > 1:
        catalog = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    else:
        with urllib.request.urlopen(UPSTREAM) as response:
            catalog = json.load(response)

    kept = {
        key: voice
        for key, voice in sorted(catalog.items())
        if (voice.get("license") in ALLOWED or key in INCLUDED) and key not in HIDDEN
    }
    for key, extra in EXTRAS.items():
        if key in kept:
            kept[key] = {**kept[key], **extra}
    for key, voice in kept.items():
        if voice.get("name") == "vctk":
            kept[key] = {**voice, **vctk_extras(voice["speaker_id_map"])}
    OUTPUT.write_text(
        json.dumps(kept, ensure_ascii=False, indent=1) + "\n", encoding="utf-8"
    )

    dropped = sorted(set(catalog) - set(kept))
    print(f"kept {len(kept)} of {len(catalog)} voices -> {OUTPUT}")
    for key in dropped:
        print(f"  left out: {key} ({catalog[key].get('license')})")


if __name__ == "__main__":
    main()
