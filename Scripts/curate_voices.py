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
# The same, by voice name: every language's build of these voices is kept.
INCLUDED_NAMES = {
    # CC-BY-NC-SA-4.0 (model licence): non-commercial use only.
    "miro",
    "sa_miro",
    "sa_miro_v2",
}

# Extra fields this app understands, added to catalog entries:
#   display_name   shown in the voice list instead of "<Name> <quality>"
#   speaker_names  label per speaker key, for the voices inside a pack
#   pack_name      short name added to each pack voice in the system voice
#                  list, e.g. "Prudence (Semaine)"
#   speaker_details    extra description per speaker key, shown in the app only
#   recommended        true: "(Recommended)" after the name, and listed first
#   language_group     list the voice under this name instead of its language
#   speaker_languages  system language (BCP 47) per speaker key of a pack
# display_name of a one-voice model, and speaker_names/pack_name of a pack,
# also become the names of the installed system voices.
EXTRAS: dict[str, dict] = {
    "en_GB-semaine-medium": {
        "display_name": "Semaine British English Voice Pack",
        "recommended": True,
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
        "display_name": "English International Voice Pack (VCTK Project)",
        "recommended": True,
        "language_group": "English, various",
        "speaker_names": vctk_speaker_names(speaker_ids, info),
        "speaker_details": vctk_speaker_details(speaker_ids, info),
        "speaker_languages": languages,
    }


# VCTK's speakers are anonymous, so each gets an invented first name that
# suits their gender and accent, followed by the corpus id: "Isla (p264)".
# Names are handed out in speaker-id order within each accent and gender, so
# they stay the same from one build of the list to the next. Never reorder or
# remove a name: replace one in place, or add new ones at the end.
VCTK_NAMES = {
    ("English", "F"): "Amelia Beatrice Charlotte Eleanor Evie Florence Georgia Harriet Imogen"
                      " Jessica Lucy Millie Olivia Phoebe Rosie Sophie Verity Zara",
    ("English", "M"): "Alfie Archie Benjamin Charles Edward Freddie George Harry Henry Jack"
                      " James Lewis Oscar Toby William",
    ("American", "F"): "Abigail Addison Ashley Avery Brianna Brooke Chloe Ella Grace Hailey"
                       " Hannah Kayla Madison Megan Natalie Savannah Taylor",
    ("American", "M"): "Austin Brandon Logan Tyler",
    ("Scottish", "F"): "Ailsa Eilidh Isla Kirsty Morag",
    ("Scottish", "M"): "Alasdair Angus Callum Craig Duncan Euan Fergus Finlay Fraser Gregor"
                       " Hamish Lachlan Murray Rory",
    ("Irish", "F"): "Aoife Ciara Niamh Orla Roisin Sinead",
    ("Irish", "M"): "Cian Conor Declan",
    ("NorthernIrish", "F"): "Aisling Catriona Erin Maeve",
    ("NorthernIrish", "M"): "Eoin Ronan",
    ("Canadian", "F"): "Courtney Danielle Jenna Mackenzie Paige",
    ("Canadian", "M"): "Ethan Liam Noah",
    ("SouthAfrican", "F"): "Anika Lerato Thandi",
    ("SouthAfrican", "M"): "Pieter",
    ("Indian", "F"): "Priya",
    ("Indian", "M"): "Arjun Rohan",
    ("Australian", "M"): "Cooper Mitchell",
    ("Welsh", "F"): "Cerys",
    ("NewZealand", "F"): "Aroha",
}


# Names Apple uses for its own system voices, in any language. An invented
# name must not match one: "Arthur" beside Apple's Arthur would be confusing.
APPLE_VOICE_NAMES = set("""
Aaron Agnes Albert Alex Alice Allison Alva Aman Amelie Amira Angelica Anna Arthur Audrey Aurelie Ava
Bin Bruce Carlos Carmit Catarina Catherine Cem Chantal Claire Damayanti Daniel Daria Diego Eddy Ellen
Emily Emma Evan Ewa Federica Felipe Fernanda Fiona Flo Francisca Fred Geeta Gordon Grandma Grandpa Han
Hattori Helena Henrik Ioana Isabela Isha Iveta Jacques Jamie Jester Jian Joana Joaquim Joelle Jordi
Jorge Juan Junior Kanya Karen Kate Kathy Katya Kiyara Krzysztof Kyoko Laila Lana Laura Lee Lekha Lesya
Lili Linh Luca Luciana Maged Magnus Majed Malcolm Mariam Marie Marisol Markus Martha Martin Matilda
Melina Milena Minsu Moira Monica Montse Narisa Nathan Nicky Nicolas Nikos Noelle Nora Oliver Onni
Oskar Otoya Paola Pau Paulina Petra Princess Ralph Reed Rishi Rocko Sakura Samantha Sandy Sangeeta Sara
Satu Serena Shelley Soledad Sora Stephanie Suhyun Susan Tara Tarik Tessa Thomas Tina Tom Veena Vicki
Victoria Viktor Xander Yannick Yelda Yuna Yuri Zoe Zosia Zuzana
""".split())


def vctk_speaker_names(speaker_ids, info) -> dict[str, str]:
    pools = {group: names.split() for group, names in VCTK_NAMES.items()}
    every_name = [name for names in pools.values() for name in names]
    assert len(every_name) == len(set(every_name)), "VCTK_NAMES repeats a name"
    clashes = sorted(set(every_name) & APPLE_VOICE_NAMES)
    assert not clashes, f"VCTK_NAMES uses Apple voice names: {clashes}"
    names = {}
    used: dict[tuple, int] = {}
    for key in sorted(k for k in speaker_ids if k in info):
        group = (info[key]["accent"], info[key]["gender"])
        index = used.get(group, 0)
        used[group] = index + 1
        # Fails loudly if a pool is too short, rather than reusing a name.
        names[key] = f"{pools[group][index]} ({key})"
    return names


def vctk_speaker_details(speaker_ids, info) -> dict[str, str]:
    details = {}
    for key in speaker_ids:
        speaker = info.get(key)
        if not speaker:
            continue
        accent = ACCENTS.get(speaker["accent"], speaker["accent"])
        region = speaker["region"].removeprefix("English").strip()
        details[key] = f"{accent}, {region}" if region else accent
    return details


def main() -> None:
    if len(sys.argv) > 1:
        catalog = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    else:
        with urllib.request.urlopen(UPSTREAM) as response:
            catalog = json.load(response)

    kept = {
        key: voice
        for key, voice in sorted(catalog.items())
        if (
            voice.get("license") in ALLOWED
            or key in INCLUDED
            or voice.get("name") in INCLUDED_NAMES
        )
        and key not in HIDDEN
    }
    for key, extra in EXTRAS.items():
        if key in kept:
            kept[key] = {**kept[key], **extra}
    for key, voice in kept.items():
        if voice.get("name") in INCLUDED_NAMES and "display_name" not in voice:
            # These models' own config files name themselves "working", which
            # is what the system voice list would show: name them properly.
            kept[key] = voice = {**voice, "display_name": voice["name"].replace("_", " ").title()}
        if voice.get("name") == "miro":
            kept[key] = voice = {**voice, "recommended": True}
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
