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
HIDDEN: set[str] = {
    # Hidden for now: their voices are only letter codes or numbers (ARCTIC's
    # 18, LibriTTS's 904 and 2,306), with no names to show.
    "en_US-arctic-medium",
    "en_US-libritts-high",
    "en_US-libritts_r-medium",
    # Cut to keep the English list short.
    "en_GB-southern_english_male-medium",
    "en_GB-northern_english_male-medium",
    "en_GB-cori-high",
    # The British list is Alba, Miro and the Semaine pack only.
    "en_GB-aru-medium",
    "en_GB-cori-medium",
    "en_GB-southern_english_female-low",
    # Other languages: the smallest ("x_low") builds where the language has
    # anything better, and "low" builds of a voice that also comes in a
    # better one. Chosen by the stated quality, not by listening.
    "ca_ES-upc_ona-x_low",
    "ca_ES-upc_pau-x_low",
    "cs_CZ-jirka-low",
    "de_DE-eva_k-x_low",
    "de_DE-thorsten-low",
    "el_GR-rapunzelina-low",
    "es_ES-carlfm-x_low",
    "es_MX-ald-x_low",
    "fi_FI-harri-low",
    "fr_FR-siwis-low",
    "it_IT-riccardo-x_low",
    "kk_KZ-iseke-x_low",
    "kk_KZ-raya-x_low",
    "ne_NP-google-x_low",
    "nl_BE-nathalie-x_low",
    "nl_BE-rdh-x_low",
    "uk_UA-lada-x_low",
}

# The American list is the ManyVoice pack only (see ADDITIONS): every upstream
# en_US voice is left out, whatever its licence.
US_ONLY = "en_US-"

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
#   system_language    system language (BCP 47) of a one-voice model whose
#                      speaker's accent isn't the language it is filed under
#   file_urls          full address per file, for a voice hosted elsewhere
#   sample_url         a sample to play, when there is no sample.mp3 beside it
#   language_group     list the voice under this name instead of its language
#   gain_db            level correction in decibels, so voices play at a
#                      similar loudness; applied by the apps' speech engines
#   speaker_gains      the same per speaker key, for a pack
#   speed              pace correction: 1.1 speaks 10% faster than asked,
#                      for a voice that is naturally slow; applied by the
#                      apps' speech engines
#   intonation         how lively the pitch is, against the model's own
#                      setting: 1.15 a little livelier, 0.85 a little steadier
#   rhythm             how uneven the timing of sounds is, in the same way
#   also_languages     further languages (BCP 47) to list a one-voice model
#                      under, beside its own

# Loudness the voices are brought to (LUFS, as measured by
# Scripts/measure_levels.py into voice_levels.json). Raw voices sit well below
# this and several decibels apart.
TARGET_LUFS = -21.0
# A voice is not raised so far that its loudest measured moment comes within
# this many decibels of full scale, and never moved more than MAX_GAIN_DB.
PEAK_HEADROOM_DB = 1.5
MAX_GAIN_DB = 18.0
LEVELS = Path(__file__).with_name("voice_levels.json")


def gain_for(reading: dict) -> float:
    gain = min(TARGET_LUFS - reading["lufs"], -PEAK_HEADROOM_DB - reading["peak"])
    return round(max(-MAX_GAIN_DB, min(MAX_GAIN_DB, gain)), 1)


def level_fields(key: str, voice: dict, levels: dict) -> dict:
    """gain_db / speaker_gains for a voice, or nothing if it was not measured."""
    speakers = (levels.get(key) or {}).get("speakers") or {}
    if not speakers:
        return {}
    gains = {name: gain_for(reading) for name, reading in speakers.items()}
    if len(gains) == 1:
        return {"gain_db": next(iter(gains.values()))}
    known = voice.get("speaker_id_map") or {}
    ordered = sorted(gains.values())
    return {
        "gain_db": ordered[len(ordered) // 2],
        "speaker_gains": {name: gain for name, gain in gains.items() if name in known},
    }
#   speaker_languages  system language (BCP 47) per speaker key of a pack
# display_name of a one-voice model, and speaker_names/pack_name of a pack,
# also become the names of the installed system voices.
EXTRAS: dict[str, dict] = {
    # Jenny is Irish (her dataset says so); upstream files her under en_GB.
    "en_GB-jenny_dioco-medium": {
        "language_group": "en_IE",
        "system_language": "en-IE",
    },
    # The ARU corpus's twelve talkers are numbered 01-12. Its read-me gives
    # each one's sex and home county; the first names are invented to suit.
    "en_GB-aru-medium": {
        "display_name": "ARU British English Voice Pack",
        "pack_name": "ARU",
        "speaker_names": {
            "01": "Rupert", "02": "Rhys", "03": "Isabel", "04": "Penelope",
            "05": "Gareth", "06": "Hugo", "07": "Daisy", "08": "Molly",
            "09": "Hazel", "10": "Adam", "11": "Clara", "12": "Simon",
        },
        "speaker_details": {
            "01": "Avon", "02": "Ceredigion, Wales", "03": "Berkshire", "04": "Surrey",
            "05": "Denbighshire, Wales", "06": "Kent", "07": "Norfolk", "08": "Merseyside",
            "09": "Wirral", "10": "Cheshire", "11": "East Sussex", "12": "Leicestershire",
        },
    },
    "en_GB-semaine-medium": {
        "display_name": "Semaine British English Voice Pack",
        "recommended": True,
        "pack_name": "Semaine",
    },
}

# Voices that are not in the upstream catalogue at all.
#
# en_AU-sienna-medium: a single Australian woman's voice, published by
# openensemble as "en_AU-OE_custom-medium" (trained on "aussie-female-v1").
# Its repository states no licence; openensemble's other releases are
# CC BY 4.0 and this one is listed on that assumption until they say. The
# model is downloaded from their repository, pinned to one revision. Its
# config names no dataset, language or quality this app can use, so a
# completed copy is kept here in voices/. "Sienna" is our name for it.
_AU = "en_AU-sienna-medium"
_AU_FILE = ("https://huggingface.co/openensemble/piper-voices/resolve"
            "/aa9aa2506e515ddaca3afc2b8b73e82e8ee63dcc/en/en_AU/OE_custom/medium/en_AU-OE_custom-medium.onnx")
# en_AU-archie-medium: an Australian man's voice made for this app with
# Scripts/voice-blend: Sienna (above) read about two hours of public-domain
# books, each clip was converted to the sound of VCTK speaker p227 (CC BY 4.0),
# and a voice was trained on the result. Its terms follow Sienna's, so they
# are presumed the same way. The model is kept in voices/ for now.
_AR = "en_AU-archie-medium"
# en_US-manyvoice-medium: Bryce Beattie's "ManyVoice" (mv2), sixteen LibriVox
# readers trained from scratch on public-domain recordings and released into
# the public domain (https://brycebeattie.com/files/tts/). The model is
# downloaded from his site. Its config names no language or quality this app
# can use, so a completed copy is kept here in voices/.
# (speaker id in the model, LibriVox reader, name). Eight of the sixteen are
# offered: the best scored in Loudness.ai's "Open Piper TTS Voices Ranked"
# (LA-RB-2026-003), leaving out Cori Samuel, who is British (the pack mixes
# twelve American readers with four British ones). Names are the readers' own
# first names, changed where the reader gives none or it matches another voice.
_MV = "en_US-manyvoice-medium"
_MV_READERS = [
    (1, "Kara_Shallenberg", "Kara"), (2, "Kristin_Hughes", "Kristin"), (4, "Mike_Pelton", "Mike"),
    (6, "Michael_Scherer", "Michael"), (9, "progressingamerica", "Parker"), (10, "Steve_C", "Steve"),
    (11, "Owlivia", "Olive"), (14, "Emily_Cripps", "Emmeline"),
]
ADDITIONS = {
    _AU: {
        "key": _AU,
        "name": "sienna",
        "language": {
            "code": "en_AU", "family": "en", "region": "AU",
            "name_native": "English", "name_english": "English", "country_english": "Australia",
        },
        "quality": "medium",
        "num_speakers": 1,
        "speaker_id_map": {},
        "files": {
            f"{_AU}.onnx": {"size_bytes": 63511038, "md5_digest": "a434fdb5defa988fd95e3a09de485eae"},
            f"{_AU}.onnx.json": {"size_bytes": 3852, "md5_digest": "c564c5e52594a1e8d7abc8888a30f6c2"},
        },
        "file_urls": {
            f"{_AU}.onnx": _AU_FILE,
            f"{_AU}.onnx.json": f"https://raw.githubusercontent.com/Steve2Go/ink-piper/main/voices/{_AU}.onnx.json",
        },
        "aliases": [],
        "display_name": "Sienna",
        "recommended": True,
        "license": "CC-BY-4.0 (presumed: openensemble states no licence for this voice)",
        "model_license": "CC-BY-4.0 (presumed)",
    },
    _AR: {
        "key": _AR,
        "name": "archie",
        "language": {
            "code": "en_AU", "family": "en", "region": "AU",
            "name_native": "English", "name_english": "English", "country_english": "Australia",
        },
        "quality": "medium",
        "num_speakers": 1,
        "speaker_id_map": {},
        "files": {
            f"{_AR}.onnx": {"size_bytes": 63516050, "md5_digest": "aae9445f33cb5a39aad8f2f5b1c75297"},
            f"{_AR}.onnx.json": {"size_bytes": 5288, "md5_digest": "8db87ecccf80eb2e38c6a800c00ae4b8"},
        },
        "file_urls": {
            f"{_AR}.onnx": f"https://raw.githubusercontent.com/Steve2Go/ink-piper/main/voices/{_AR}.onnx",
            f"{_AR}.onnx.json": f"https://raw.githubusercontent.com/Steve2Go/ink-piper/main/voices/{_AR}.onnx.json",
        },
        "aliases": [],
        "display_name": "Archie",
        "recommended": True,
        "license": "CC-BY-4.0 (presumed: made from Sienna, whose publisher states no licence, and VCTK speaker p227)",
        "model_license": "CC-BY-4.0 (presumed)",
        "training_data": {"url": "https://datashare.ed.ac.uk/handle/10283/3443", "license": "CC-BY-4.0"},
    },
    _MV: {
        "key": _MV,
        "name": "manyvoice",
        "language": {
            "code": "en_US", "family": "en", "region": "US",
            "name_native": "English", "name_english": "English", "country_english": "United States",
        },
        "quality": "medium",
        "num_speakers": len(_MV_READERS),
        "speaker_id_map": {reader: index for index, reader, _ in _MV_READERS},
        "files": {
            f"{_MV}.onnx": {"size_bytes": 77100103, "md5_digest": "705b38474d2a57d694c1413e34b0bc21"},
            f"{_MV}.onnx.json": {"size_bytes": 4054, "md5_digest": "ef91256329f29ed1d378e3a7281b4a42"},
        },
        "file_urls": {
            f"{_MV}.onnx": "https://sfo3.digitaloceanspaces.com/bkmdls/mv2.onnx",
            f"{_MV}.onnx.json": f"https://raw.githubusercontent.com/Steve2Go/ink-piper/main/voices/{_MV}.onnx.json",
        },
        "aliases": [],
        "display_name": "ManyVoice American English Voice Pack",
        "pack_name": "ManyVoice",
        "recommended": True,
        "speaker_names": {reader: name for _, reader, name in _MV_READERS},
        "speaker_details": {
            reader: f"LibriVox reader {reader.replace('_', ' ')}" for _, reader, _ in _MV_READERS
        },
        "license": "Public domain (Bryce Beattie; LibriVox readers)",
        "model_license": "Public domain",
        "training_data": {"url": "https://librivox.org", "license": "Public domain"},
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


# The pack fills in the accents the list has no other voices for. Every
# speaker listed under British English is left out (English, Scottish, Welsh
# and Northern Irish), as are the American and Australian ones, since those
# lists have their own voices, and so are the speakers the corpus says
# nothing about. The one New Zealand speaker is left out too: she does not
# sound like a New Zealander. They are left out here and out of a config
# copy kept in voices/, which is what the apps list voices from; the model
# file is unchanged.
VCTK_LEFT_OUT = {"English", "Scottish", "Welsh", "NorthernIrish",
                 "American", "Australian", "NewZealand"}
VCTK_KEY = "en_GB-vctk-medium"
VCTK_CONFIG = Path(__file__).resolve().parent.parent / "voices" / f"{VCTK_KEY}.onnx.json"
VCTK_CONFIG_URL = f"https://raw.githubusercontent.com/Steve2Go/ink-piper/main/voices/{VCTK_KEY}.onnx.json"
UPSTREAM_FILES = UPSTREAM.rsplit("/", 1)[0]


def vctk_extras(voice: dict) -> dict:
    info = json.loads(VCTK_SPEAKERS.read_text(encoding="utf-8"))
    every_id = voice["speaker_id_map"]
    languages = {
        key: ACCENT_LANGUAGES[info[key]["accent"]]
        for key in every_id
        if key in info
    }
    kept = {key: index for key, index in every_id.items()
            if key in info and info[key]["accent"] not in VCTK_LEFT_OUT}
    # Names are handed out over the whole pack, so a speaker keeps the name
    # it had before the others were left out.
    names = vctk_speaker_names(every_id, info)
    details = vctk_speaker_details(every_id, info)
    config_path = next(path for path in voice["files"] if path.endswith(".onnx.json"))
    files = {path: entry for path, entry in voice["files"].items() if path != config_path}
    files[config_path] = vctk_config(config_path, kept)
    return {
        "display_name": "English International Voice Pack (VCTK Project)",
        "pack_name": "VCTK",
        "recommended": True,
        # A little livelier than the pack's own, rather flat, setting.
        "intonation": 1.15,
        "rhythm": 1.15,
        "language_group": "English, various",
        "num_speakers": len(kept),
        "speaker_id_map": kept,
        "files": files,
        "file_urls": {config_path: VCTK_CONFIG_URL},
        "speaker_names": {key: names[key] for key in kept},
        "speaker_details": {key: details[key] for key in kept if key in details},
        "speaker_languages": {key: languages[key] for key in kept},
    }


def vctk_config(config_path: str, kept: dict) -> dict:
    """Writes the config copy in voices/ (the upstream config with only the
    kept speakers) and returns its size and digest for the catalog."""
    import hashlib
    with urllib.request.urlopen(f"{UPSTREAM_FILES}/{config_path}") as response:
        config = json.load(response)
    config["speaker_id_map"] = kept
    data = (json.dumps(config, ensure_ascii=False, indent=1) + "\n").encode("utf-8")
    if not VCTK_CONFIG.exists() or VCTK_CONFIG.read_bytes() != data:
        VCTK_CONFIG.write_bytes(data)
    return {"size_bytes": len(data), "md5_digest": hashlib.md5(data).hexdigest()}


# VCTK's speakers are anonymous, so each gets an invented first name that
# suits their gender and accent; the apps add the pack: "Emma (VCTK)".
# Names are handed out in speaker-id order within each accent and gender, so
# they stay the same from one build of the list to the next. Never reorder or
# remove a name: replace one in place, or add new ones at the end.
VCTK_NAMES = {
    ("English", "F"): "Alice Beatrice Charlotte Eleanor Evie Florence Georgia Harriet Imogen"
                      " Jessica Lucy Millie Olivia Phoebe Rosie Sophie Verity Zara",
    ("English", "M"): "Alfie Archie Benjamin Charles Edward Freddie George Harry Henry Jack"
                      " James Lewis Oscar Thomas William",
    ("American", "F"): "Abigail Addison Ashley Avery Brianna Brooke Chloe Emma Grace Hailey"
                       " Hannah Kayla Madison Megan Natalie Savannah Taylor",
    ("American", "M"): "Austin Brandon Logan Tyler",
    ("Scottish", "F"): "Ailsa Eilidh Isla Kirsty Morag",
    ("Scottish", "M"): "Alasdair Angus Callum Craig Duncan Euan Fergus Finlay Fraser Gregor"
                       " Hamish Lachlan Murray Rory",
    ("Irish", "F"): "Aoife Ciara Niamh Orla Roisin Sinead",
    ("Irish", "M"): "Cian Conor Declan",
    ("NorthernIrish", "F"): "Aisling Catriona Erin Maeve",
    ("NorthernIrish", "M"): "Eoin Ronan",
    ("Canadian", "F"): "Claire Danielle Jenna Mackenzie Paige",
    ("Canadian", "M"): "Ethan Liam Noah",
    ("SouthAfrican", "F"): "Anika Lerato Thandi",
    ("SouthAfrican", "M"): "Pieter",
    ("Indian", "F"): "Priya",
    ("Indian", "M"): "Arjun Rohan",
    ("Australian", "M"): "Cooper Mitchell",
    ("Welsh", "F"): "Cerys",
    ("NewZealand", "F"): "Aroha",
}


# Names Apple uses for its own English system voices. An invented name must
# not match one: "Arthur" beside Apple's Arthur would be confusing. A name
# Apple uses only in another language (Thomas is French, Alice Italian) never
# sits beside ours, so it is fine.
APPLE_ENGLISH_VOICE_NAMES = set("""
Aaron Agnes Albert Alex Allison Aman Arthur Ava Bruce Catherine Daniel Eddy Emily Evan Fiona Flo Fred
Gordon Grandma Grandpa Isha Jamie Jester Joelle Junior Karen Kate Kathy Lee Malcolm Martha Matilda
Moira Nathan Nicky Noelle Oliver Princess Ralph Reed Rishi Rocko Samantha Sandy Sangeeta Serena
Shelley Stephanie Susan Tara Tessa Tom Veena Vicki Victoria Zoe
""".split())


def vctk_speaker_names(speaker_ids, info) -> dict[str, str]:
    pools = {group: names.split() for group, names in VCTK_NAMES.items()}
    every_name = [name for names in pools.values() for name in names]
    assert len(every_name) == len(set(every_name)), "VCTK_NAMES repeats a name"
    clashes = sorted(set(every_name) & APPLE_ENGLISH_VOICE_NAMES)
    assert not clashes, f"VCTK_NAMES uses Apple's English voice names: {clashes}"
    names = {}
    used: dict[tuple, int] = {}
    for key in sorted(k for k in speaker_ids if k in info):
        group = (info[key]["accent"], info[key]["gender"])
        index = used.get(group, 0)
        used[group] = index + 1
        # Fails loudly if a pool is too short, rather than reusing a name.
        names[key] = pools[group][index]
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


def check_invented_names() -> None:
    """Invented names (EXTRAS and VCTK) must be unique among themselves and
    must not match one of Apple's English voices."""
    names = [name for pool in VCTK_NAMES.values() for name in pool.split()]
    for extra in list(EXTRAS.values()) + list(ADDITIONS.values()):
        names += [label.split(" (")[0] for label in extra.get("speaker_names", {}).values()]
    repeats = sorted({name for name in names if names.count(name) > 1})
    assert not repeats, f"invented names used twice: {repeats}"
    clashes = sorted(set(names) & APPLE_ENGLISH_VOICE_NAMES)
    assert not clashes, f"invented names match Apple's English voices: {clashes}"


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
        and not key.startswith(US_ONLY)
    }
    kept.update(ADDITIONS)
    kept = dict(sorted(kept.items()))
    for key, extra in EXTRAS.items():
        if key in kept:
            kept[key] = {**kept[key], **extra}
    check_invented_names()
    for key, voice in kept.items():
        if voice.get("name") in INCLUDED_NAMES and "display_name" not in voice:
            # These models' own config files name themselves "working", which
            # is what the system voice list would show: name them properly.
            kept[key] = voice = {**voice, "display_name": voice["name"].replace("_", " ").title()}
        if voice.get("name") == "miro":
            # Miro speaks slowly for a book: every build runs 10% faster.
            kept[key] = voice = {**voice, "recommended": True, "speed": 1.1}
        if voice.get("name") == "vctk":
            kept[key] = {**voice, **vctk_extras(voice)}
    levels = json.loads(LEVELS.read_text(encoding="utf-8")) if LEVELS.exists() else {}
    unmeasured = []
    for key, voice in kept.items():
        fields = level_fields(key, voice, levels)
        if fields:
            kept[key] = {**voice, **fields}
        else:
            unmeasured.append(key)
    OUTPUT.write_text(
        json.dumps(kept, ensure_ascii=False, indent=1) + "\n", encoding="utf-8"
    )

    dropped = sorted(set(catalog) - set(kept))
    print(f"{len(kept)} voices ({len(ADDITIONS)} added to the upstream {len(catalog)}) -> {OUTPUT}")
    for key in dropped:
        print(f"  left out: {key} ({catalog[key].get('license')})")
    if unmeasured:
        print(f"  no level measured (run Scripts/measure_levels.py): {', '.join(unmeasured)}")


if __name__ == "__main__":
    main()
