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

- **Sienna** (`en_AU-sienna-medium`): published by
  [openensemble](https://huggingface.co/openensemble/piper-voices) as `en_AU-OE_custom-medium`. Its
  repository states no licence; it is listed on the assumption of CC BY 4.0, which openensemble's
  other releases use. "Sienna" is this app's name for it. The copy of its config in `voices/` adds
  the dataset name, language and quality this app needs; nothing else is changed.
- **Archie** (`en_AU-archie-medium`): made for this app with the scripts in `Scripts/voice-blend`.
  Sienna read about two hours of public-domain books, each clip was converted to the sound of
  speaker p227 of the [VCTK corpus](https://datashare.ed.ac.uk/handle/10283/3443) (CC BY 4.0), and a
  voice was trained on the result. Its terms follow Sienna's, so it is listed on the same assumption
  of CC BY 4.0. The model is kept in `voices/`.
- **ManyVoice American English Voice Pack** (`en_US-manyvoice-medium`): trained by
  [Bryce Beattie](https://brycebeattie.com/files/tts/) from public-domain LibriVox recordings and
  released into the public domain. Eight of its sixteen readers are offered: Kara Shallenberg,
  Kristin Hughes, Mike Pelton, Michael Scherer, progressingamerica, Steve C, Owlivia and Emily Cripps.
  The copy of its config in `voices/` lists those readers and adds the language and quality this app
  needs; nothing else is changed.
- **Jenny Dioco**: Jenny (Dioco), <https://github.com/dioco-group/jenny-tts-dataset>.

Every other voice's source and licence is in its catalogue entry and shown in the app.

## Pronunciation fixes

[`word-fixes.txt`](word-fixes.txt) is a list of corrections applied to text just before a voice speaks
it: titles ("Mrs." without a pause), Roman numerals ("Henry VIII"), decades ("the 1960s") and words
said two ways depending on the sentence ("he read it", "John lives here", "wind the clock"). The file
explains its own format at the top.

Pull requests are welcome, for English and for other languages. Each rule needs an example line, and
the examples are run as tests. A rule belongs in the list when the voices' pronunciation step gets the
word wrong; a fault in a single voice goes under that voice's own heading.

Status: InkReader applies the list to these voices on every platform. The apps themselves do not
yet, so other apps using the voices hear them without the fixes.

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
