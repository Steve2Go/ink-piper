# Ink: More Voices

Free, open-source neural voices for iPhone, iPad and Mac, installed as ordinary system voices that any
app can read aloud with.

Ink: More Voices is a fork of [Piper App for Apple platforms](https://github.com/piper-tts-apps/piper-app-apple)
by Ihor Shevchuk.

## Why it exists

Its one purpose is to make these voices easier to find and install for people who aren't technical.
The original app is excellent, and everything that speaks here is its work. But a new user opening it
meets some two hundred voices named after research datasets, voices that can't be used in every
setting, and packs whose contents are anonymous ids. This fork changes only that:

- a shorter, curated voice list (`voices.json`, built by `Scripts/curate_voices.py`)
- plain names in place of dataset names, and named voices inside packs
- packs with mixed accents listed under each language they contain
- smaller, simpler screens

It is renamed and uses its own identifiers so it can be installed beside the original. If you are
comfortable choosing voices yourself, use the original app: it offers more of them.

## Use it from your own app

The voices it installs are ordinary system voices, and the app can be opened at a language or a voice
with a simple link, returning to your app when the voice is ready. Any app is welcome to use both.
See [INTEGRATION.md](INTEGRATION.md).

InkReader, the reading app this fork was made for, uses those same links. The one thing it has that
other apps don't is a shared app group, which Apple only allows between apps from the same developer;
it uses that to know which voices are installed. INTEGRATION.md describes how to work that out
without it.

## Building

Requirements:

- Xcode 26 or later
- iOS 18.0 or later, macOS 14.0 or later
- Git LFS, which one of the engine packages needs: `brew install git-lfs && git lfs install`

```bash
git clone https://github.com/Steve2Go/ink-piper.git
cd ink-piper
open InkMoreVoices.xcodeproj
```

Build and run the **InkMoreVoices** scheme. Xcode fetches the Swift packages the first time.

To run on a device, set your own team and bundle identifiers for the `InkMoreVoices` and `PiperTTS`
targets (in `PiperApp/BuildScripts/Configs/`), and your own app group in both entitlements files and
in `PiperAppUtils/FileManager/FIleConstants.swift`.

Tests are in the **PiperTests** scheme.

## The voice list

`voices.json` at the top of this repository is the list the app shows. It is generated, not edited by
hand:

```bash
python3 Scripts/curate_voices.py
```

The script takes the upstream catalogue, leaves out voices whose terms don't clearly allow general
use, and adds the readable names, packs and recommendations. Each voice keeps its own licence, shown
in the app and in the file's `license` field.

Voices come at quite different volumes, so the list also carries a level correction for each one,
which the app applies as it speaks. `Scripts/measure_levels.py` measures the voices (it needs
`pip install piper-tts` and `ffmpeg`) into `Scripts/voice_levels.json`; run it when voices are added,
then run the list script again. A few voices are included under non-commercial terms;
they are named in the script.

### Voice credits

- **Australian English Voice Pack** (`en_AU-librivox-medium`): trained and published by
  [Data Craftsman Australia](https://huggingface.co/DataCraftsmanAustralia/piper-en_AU-librivox-medium)
  under CC BY 4.0, from public-domain LibriVox recordings by the readers `son_of_the_exiles`, `jenno`,
  `lucy_burgoyne_1950_2014`, `magdalena`, `algy_pug`, `timothy_ferguson`, `howard_skyman`,
  `ophelia_darcy`, `kirsty_leishman` and `jane_bennett`. It was built on the Jenny TTS dataset: the
  base voice is **Jenny (Dioco)**. The copy of its config in `voices/` adds the dataset name,
  language and quality this app needs; nothing else is changed.
- **Jenny Dioco**: Jenny (Dioco), <https://github.com/dioco-group/jenny-tts-dataset>.

Every other voice's source and licence is in its catalogue entry and shown in the app.

## Project structure

- `PiperApp` – the app for iPhone, iPad and Mac
- `PiperTTS` – the speech extension that provides the system voices
- `PiperTTSLogic` – the extension's logic, kept separate so it can be tested
- `PiperAppUtils` – code shared by the app and the extension
- `Packages/piper-objc` – Swift wrapper around the Piper engine, kept in this repository
- `PiperTests` – unit tests
- `Scripts` – the voice list builder
- `voices` – config files for voices hosted outside the upstream catalogue

## Licence

The speech extension and the engine it uses (Piper, eSpeak NG) are GPL-3.0. The app's own interface
code is MIT. See [LICENSES.md](LICENSES.md), `LICENSE-GPLv3` and `LICENSE-MIT`.

Modified from the original project from December 2026.
