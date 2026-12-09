# Using Ink: More Voices from your own app

Ink: More Voices installs open-source neural voices as ordinary system voices on iPhone, iPad and Mac.
Any app can speak with them, and any app can send its users here to get one. Nothing in this document
is reserved for InkReader: it uses exactly the links described below.

You do not link any of this project's code, so its GPL licence does not reach your app. Your app talks
to the system speech API and opens a link. Each voice has its own licence, though: see
[Voice licences](#voice-licences).

> The app is not on the App Store yet. Until it is, the store link below is a placeholder and you will
> need to build the app from this repository to try the links.

## 1. Speaking with an installed voice

Installed voices appear in the system voice list like any other:

```swift
let voices = AVSpeechSynthesisVoice.speechVoices()
    .filter { $0.identifier.hasPrefix("com.srgim.inkvoices.tts.") }
```

- Use them with `AVSpeechSynthesizer` as you would an Apple voice, for speaking or for `write(_:toBufferCallback:)`.
- `voice.name` is the readable name ("Cori", "Prudence (Semaine)", "Isla (p264)"). `voice.language` is
  the language the voice is registered under ("en-GB").
- Treat the rest of the identifier as opaque. Store the whole identifier if you need to remember a choice.
- These voices may not follow `AVSpeechUtterance.rate` the way Apple's do. InkReader renders them to
  audio and changes the speed in playback instead.

## 2. Finding out whether the app is installed

Add the scheme to your `Info.plist`:

```xml
<key>LSApplicationQueriesSchemes</key>
<array>
    <string>inkvoices</string>
</array>
```

```swift
// iPhone and iPad
let installed = UIApplication.shared.canOpenURL(URL(string: "inkvoices://open")!)
// Mac
let installed = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "inkvoices://open")!) != nil
```

## 3. Opening the app

| Link | What it does |
|---|---|
| `inkvoices://open` | Opens the app at its main list. |
| `inkvoices://open?L=en-GB` | Opens the voices for one language. |
| `inkvoices://open?voice=en_GB-cori-medium` | Opens that voice's language and starts downloading the voice, unless it is already installed. |
| `inkvoices://open?voice=en_GB-cori-medium&L=en-GB` | The same, showing the `L` language's list when the voice is listed there. Useful for packs that appear under several languages. |
| `…&callback=myapp%3A%2F%2Fdone` | As above, then opens your link when the voice is installed. See [Returning to your app](#returning-to-your-app). |

**`L`** accepts:

- a language tag in either form: `en-GB`, `en_GB`, `de-DE`
- `UK`, or a bare region of English: `AU`, `US`, `NZ`
- a bare language: `de`, `pt` (opens its first variant)

A tag with no exact match falls back to the first variant of the same language. An unknown value opens
the main list.

**`voice`** is a key from the catalogue (section 4). An unknown key is ignored.

If the app is not installed, send people to its App Store page:
`https://apps.apple.com/app/idXXXXXXXXXX` (placeholder).

### Returning to your app

Add `callback=<your link>` to a `voice=` link and the app opens that link once the voice is installed
(straight away if it already was):

```
inkvoices://open?voice=en_GB-cori-medium&L=en-GB&callback=myapp%3A%2F%2Fvoice-installed
```

Your link is opened with two parameters added:

| Parameter | Meaning |
|---|---|
| `voice` | The catalogue key that was requested. |
| `id` | The identifier of the system voice it became, ready for `AVSpeechSynthesisVoice(identifier:)`. For a pack, this is the first voice registered under the `L` language, or the pack's first voice. |

- The callback must be an app link. Web addresses, files and system actions such as phone calls are ignored.
- If the download is cancelled or fails, the callback is not opened.
- Without `callback`, people switch back themselves, so re-read the system voice list when your app
  comes to the front.

## 4. The voice catalogue

The list the app offers is a public JSON file you can read too, for example to show voices that are
not installed yet:

```
https://raw.githubusercontent.com/Steve2Go/ink-piper/main/voices.json
```

It is an object keyed by voice key. The fields that matter for listing:

| Field | Meaning |
|---|---|
| `key` | The id used in links: `en_GB-cori-medium`. |
| `name`, `quality` | The voice's own name (`northern_english_male`) and quality (`low`, `medium`, `high`). |
| `language.code` | The language it is filed under: `en_GB`. |
| `display_name` | Optional. A readable name that replaces `name` + `quality`. |
| `recommended` | Optional. `true` for voices we suggest first. |
| `speaker_id_map` | More than one entry means a pack: one download, several system voices. |
| `speaker_names` | Optional. Readable name per speaker in a pack. |
| `pack_name` | Optional. Added to each speaker's system name: "Prudence (Semaine)". |
| `speaker_languages` | Optional. System language per speaker, for packs with mixed accents. |
| `system_language` | Optional. System language of a single voice when it differs from `language.code` (an Irish speaker filed under `en_GB` is registered as `en-IE`). |
| `speaker_details` | Optional. Extra description per speaker ("Scottish, West Lothian"). |
| `language_group` | Optional. A named group the app lists the voice under ("English, various"). |
| `gain_db`, `speaker_gains` | Optional. Level correction in decibels (per speaker key for a pack) that the app's speech engine applies so voices play at a similar loudness. Already applied to what you hear from the system voice; nothing for your app to do. |
| `speed` | Optional. Pace correction for a naturally slow voice: `1.1` speaks 10% faster than the rate asked for. Applied by the app's speech engine; nothing for your app to do. |
| `intonation`, `rhythm` | Optional. How lively the pitch and how uneven the timing are, against the model's own settings: `1.15` a little more, `0.85` a little less. Applied by the app's speech engine; nothing for your app to do. |
| `also_languages` | Optional. Further languages (`en-AU`) to list a single voice under, beside its own. It is still registered with the system under its own language only. |
| `license`, `model_license`, `training_data` | The voice's licence terms. |

Other fields describe the downloadable files and are only needed by the app itself.

### Matching a catalogue voice to a system voice

A system voice's identifier is not known until its files are downloaded, so match on name and language:

- **Single voice:** the system name is `display_name` if present, otherwise `name` with underscores as
  spaces and each word capitalised (`jenny_dioco` becomes "Jenny Dioco"). Its language is
  `system_language` if present, otherwise `language.code`.
- **Pack:** one system voice per speaker. The name is the speaker's `speaker_names` entry (or its key,
  tidied the same way), followed by ` (pack_name)` when the pack has one. Its language is the speaker's
  `speaker_languages` entry, or `language.code`.

A catalogue voice is installed when a system voice with the `com.srgim.inkvoices.tts.` prefix has the
expected name and language.

## Voice licences

The app is free and open source, but every voice carries the licence of the recordings it was trained
on. Most are public domain, CC0, CC-BY or similar. Some are **non-commercial** (CC-BY-NC-SA): at the
time of writing, the Semaine pack and the Miro voices. Read each entry's `license` field and decide
what suits your app before you point people at a voice.

## Changes

The links and catalogue fields above are meant to stay stable. New optional fields and link parameters
may be added; ignore ones you do not recognise. If something here would work better for your app,
open an issue or a pull request.
