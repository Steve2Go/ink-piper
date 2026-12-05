> **Ink: More Voices** is a fork of [Piper App for Apple platforms](https://github.com/piper-tts-apps/piper-app-apple)
> by Ihor Shevchuk.
>
> **Why it exists.** Its one purpose is to make these voices easier to find and install for people who
> aren't technical. The original app is excellent, and everything that speaks here is its work. But a new
> user opening it meets some two hundred voices named after research datasets, voices that can't be used
> in every setting, and packs whose contents are anonymous ids. This fork changes only that:
>
> - a shorter, curated voice list (`voices.json`, built by `Scripts/curate_voices.py`)
> - plain names in place of dataset names, and named voices inside packs
> - packs with mixed accents listed under each language they contain
> - smaller, simpler screens, and a button back to InkReader, the reading app it accompanies
>
> It is renamed and uses its own identifiers so it can be installed beside the original, and it is built
> from a plain Xcode project (`InkMoreVoices.xcodeproj`) in place of Tuist. Modified from December 2026.
> Licences are unchanged: see [LICENSES.md](LICENSES.md). If you are comfortable choosing voices
> yourself, use the original app: it offers more of them.
>
> **Use it from your own app.** The voices it installs are ordinary system voices, and the app can be
> opened at a language or a voice with a simple link. Any app is welcome to use both: see
> [INTEGRATION.md](INTEGRATION.md).
>
> The build instructions below describe the original project; for this fork, open
> `InkMoreVoices.xcodeproj` and build the `InkMoreVoices` scheme.

<p align="center">
  <a href="https://apps.apple.com/us/app/piper-neural-tts/id6759636010">
    <img src="PiperApp/Resources/piper_apple_app_logo.png" width="130"><br>
    <img src="https://developer.apple.com/assets/elements/badges/download-on-the-app-store.svg" width="180">
  </a>
</p>

<h3 align="center">
  Piper is now available on the App Store! 🎉<br>
  Experience high-quality <b>offline neural text-to-speech</b> directly on your device.<br><br>
  Want to try the latest features early?<br>
  Join the <a href="https://testflight.apple.com/join/Adkg5F5H">TestFlight Beta</a> 🚀
</h3>

<p align="center">
  <a href="https://testflight.apple.com/join/Adkg5F5H">
    <img src="https://camo.githubusercontent.com/f8394f7cf70cc272e627e53e2d46241bc3fc83f145ee9e95a09a248efa2e72e8/68747470733a2f2f616e6f746865726c656e732e6170702f74657374666c696768742d62616467652e706e67" width="180">
  </a>
</p>

[![Build](https://github.com/piper-tts-apps/piper-app-apple/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/piper-tts-apps/piper-app-apple/actions/workflows/build.yml)

# 📥 Cloning & Building Piper

## System Requirements

* iOS 18.0+
* macOS 13.3+
* Xcode 26+
* `mise`

---

## Getting the Sources

```bash
git clone https://github.com/piper-tts-apps/piper-app-apple.git
cd piper-app-apple
```

---

## Install Toolchain (via mise)

Piper uses `mise` to manage development tools.

Install mise

```bash
curl https://mise.run | sh
```

Then install tools:

```bash
mise install
```

This installs:

* Tuist
* SwiftLint

---

## Generate the Xcode Project

Piper uses **Tuist** with Swift Package Manager for dependencies. First resolve SPM dependencies, then generate the workspace:

```bash
mise run install
mise run generate
```

Open the generated `Piper.xcworkspace` in Xcode.

```bash
open Piper.xcworkspace
```

> **Note:** Run `mise run install` whenever `Package.swift` or dependencies change. Otherwise `mise run generate` alone is sufficient.

### Available Mise Tasks

| Task | Description |
|------|-------------|
| `mise run install` | Resolve SPM dependencies (`Package.swift`) |
| `mise run generate` | Generate Xcode project |
| `mise run build <number> [simulator\|device]` | Build from command line (for CI) |
| `mise run lint [--fix]` | Run SwiftLint |

---

# 📱 Running the App

## Simulator

1. Open the generated workspace
2. Select an iOS Simulator
3. Build & Run `Piper`

---

## Physical Device

1. Open the generated workspace
2. Select your device
3. Configure code signing for:
   * `Piper`
   * `PiperTTS`

---

# Project Structure

* `PiperApp` – Main iOS/macOS app
* `PiperTTS` – Audio Unit extension
* `PiperAppUtils` – Shared utilities, model management, constants
* `PiperTests` – Unit tests for `PiperAppUtils`
* `Screenshots` – UI tests for App Store screenshots

# License

MIT – see `LICENSE-MIT`, GPL-3.0 for bundled resources
