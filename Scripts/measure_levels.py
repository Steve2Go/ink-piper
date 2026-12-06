#!/usr/bin/env python3
"""Measure how loud each voice in voices.json speaks.

Writes Scripts/voice_levels.json, which curate_voices.py turns into the
`gain_db` / `speaker_gains` fields the apps apply so voices play at a similar
level. Run it again only when voices are added; it skips voices it has already
measured.

Needs:  pip install piper-tts unicode-rbnf   and   ffmpeg on the PATH.

    python3 Scripts/measure_levels.py            # measure what is missing
    python3 Scripts/measure_levels.py en_GB-cori-medium ...   # just these

Each voice is downloaded to a temporary folder, measured and deleted. The
audio is taken straight from the model, as the apps' engine produces it (the
Python package's own levelling is turned off).
"""

import json
import re
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request
import wave
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "voices.json"
LEVELS = ROOT / "Scripts" / "voice_levels.json"
BASE_URL = "https://huggingface.co/IhorShevchuk/piper1-voices-fp16-quantized/resolve/main"
# The same voices at full size. A few of the compact files will not run in the
# Python engine; the full-size file speaks at the same level, so it is measured
# in their place.
FULL_SIZE_URL = "https://huggingface.co/rhasspy/piper-voices/resolve/main"

# A few plain sentences per language: enough speech for a steady reading.
TEXT = {
    "ar": "كان الطقس جميلاً هذا الصباح، فخرجنا نمشي على شاطئ البحر. تحدثنا طويلاً عن الكتب التي قرأناها في الصيف الماضي.",
    "bg": "Тази сутрин времето беше хубаво и излязохме на разходка край реката. Говорихме дълго за книгите, които прочетохме миналото лято.",
    "bn": "আজ সকালে আবহাওয়া খুব সুন্দর ছিল, তাই আমরা নদীর ধারে হাঁটতে গেলাম। গত গ্রীষ্মে পড়া বইগুলো নিয়ে অনেকক্ষণ কথা বললাম।",
    "ca": "Aquest matí feia bon temps i vam sortir a passejar vora el riu. Vam parlar molta estona dels llibres que havíem llegit l'estiu passat.",
    "cs": "Dnes ráno bylo hezké počasí, a tak jsme šli na procházku k řece. Dlouho jsme mluvili o knihách, které jsme četli loni v létě.",
    "cy": "Roedd y tywydd yn braf y bore yma, felly aethom am dro wrth yr afon. Buom yn siarad am amser hir am y llyfrau a ddarllenasom yr haf diwethaf.",
    "da": "Vejret var dejligt i morges, så vi gik en tur langs floden. Vi talte længe om de bøger, vi læste sidste sommer.",
    "de": "Heute Morgen war das Wetter schön, also gingen wir am Fluss spazieren. Wir sprachen lange über die Bücher, die wir im letzten Sommer gelesen hatten.",
    "el": "Σήμερα το πρωί ο καιρός ήταν ωραίος και βγήκαμε για περίπατο δίπλα στο ποτάμι. Μιλήσαμε πολλή ώρα για τα βιβλία που διαβάσαμε το περασμένο καλοκαίρι.",
    "en": "The weather was lovely this morning, so we went for a walk beside the river. We talked for a long time about the books we had read last summer.",
    "es": "Esta mañana hacía buen tiempo, así que salimos a pasear junto al río. Hablamos durante mucho rato de los libros que leímos el verano pasado.",
    "et": "Täna hommikul oli ilus ilm ja me läksime jõe äärde jalutama. Rääkisime kaua raamatutest, mida eelmisel suvel lugesime.",
    "eu": "Gaur goizean eguraldi ona zegoen eta ibai ondora paseatzera joan ginen. Luze hitz egin genuen joan den udan irakurri genituen liburuez.",
    "fa": "امروز صبح هوا خیلی خوب بود و ما برای قدم زدن کنار رودخانه رفتیم. مدت زیادی درباره کتاب‌هایی که تابستان گذشته خوانده بودیم صحبت کردیم.",
    "fi": "Tänä aamuna sää oli kaunis, joten lähdimme kävelylle joen rantaan. Puhuimme pitkään kirjoista, jotka luimme viime kesänä.",
    "fr": "Ce matin il faisait beau, alors nous sommes allés nous promener au bord de la rivière. Nous avons longuement parlé des livres que nous avions lus l'été dernier.",
    "hu": "Ma reggel szép idő volt, ezért sétálni mentünk a folyó partjára. Sokáig beszélgettünk azokról a könyvekről, amelyeket tavaly nyáron olvastunk.",
    "is": "Veðrið var gott í morgun svo við fórum í göngutúr meðfram ánni. Við töluðum lengi um bækurnar sem við lásum síðasta sumar.",
    "it": "Stamattina il tempo era bello, così siamo andati a passeggiare lungo il fiume. Abbiamo parlato a lungo dei libri che avevamo letto l'estate scorsa.",
    "kk": "Бүгін таңертең ауа райы жақсы болды, сондықтан біз өзен жағасына серуендеуге шықтық. Өткен жазда оқыған кітаптарымыз туралы ұзақ әңгімелестік.",
    "lt": "Šį rytą oras buvo gražus, todėl išėjome pasivaikščioti prie upės. Ilgai kalbėjomės apie knygas, kurias skaitėme praėjusią vasarą.",
    "lv": "Šorīt laiks bija jauks, tāpēc mēs devāmies pastaigā gar upi. Mēs ilgi runājām par grāmatām, kuras lasījām pagājušajā vasarā.",
    "mr": "आज सकाळी हवा खूप छान होती, म्हणून आम्ही नदीकाठी फिरायला गेलो. गेल्या उन्हाळ्यात वाचलेल्या पुस्तकांबद्दल आम्ही बराच वेळ बोललो.",
    "ne": "आज बिहान मौसम धेरै राम्रो थियो, त्यसैले हामी नदी किनारमा घुम्न गयौं। गत गर्मीमा पढेका किताबहरूको बारेमा हामीले धेरै बेर कुरा गर्‍यौं।",
    "nl": "Vanochtend was het mooi weer, dus gingen we wandelen langs de rivier. We praatten lang over de boeken die we afgelopen zomer hadden gelezen.",
    "no": "Været var fint i morges, så vi gikk en tur langs elven. Vi snakket lenge om bøkene vi leste i fjor sommer.",
    "pl": "Dziś rano była ładna pogoda, więc poszliśmy na spacer nad rzekę. Długo rozmawialiśmy o książkach, które czytaliśmy zeszłego lata.",
    "pt": "Esta manhã o tempo estava bom, por isso fomos passear junto ao rio. Falámos durante muito tempo sobre os livros que lemos no verão passado.",
    "ro": "În dimineața aceasta vremea a fost frumoasă, așa că am ieșit la plimbare pe malul râului. Am vorbit mult despre cărțile pe care le-am citit vara trecută.",
    "ru": "Сегодня утром была хорошая погода, и мы пошли гулять вдоль реки. Мы долго говорили о книгах, которые прочитали прошлым летом.",
    "sk": "Dnes ráno bolo pekné počasie, a tak sme sa išli prejsť k rieke. Dlho sme hovorili o knihách, ktoré sme čítali minulé leto.",
    "sl": "Danes zjutraj je bilo lepo vreme, zato smo šli na sprehod ob reki. Dolgo smo govorili o knjigah, ki smo jih brali lansko poletje.",
    "sq": "Sot në mëngjes moti ishte i bukur, prandaj dolëm për një shëtitje pranë lumit. Folëm gjatë për librat që kishim lexuar verën e kaluar.",
    "sv": "Vädret var fint i morse, så vi tog en promenad längs floden. Vi pratade länge om böckerna vi läste förra sommaren.",
    "te": "ఈ ఉదయం వాతావరణం చాలా బాగుంది, అందుకే మేము నది ఒడ్డున నడవడానికి వెళ్ళాము. గత వేసవిలో చదివిన పుస్తకాల గురించి చాలాసేపు మాట్లాడుకున్నాము.",
    "tr": "Bu sabah hava çok güzeldi, bu yüzden nehir kenarında yürüyüşe çıktık. Geçen yaz okuduğumuz kitaplar hakkında uzun uzun konuştuk.",
    "uk": "Сьогодні вранці була гарна погода, тож ми пішли гуляти вздовж річки. Ми довго говорили про книжки, які прочитали минулого літа.",
    "ur": "آج صبح موسم بہت اچھا تھا، اس لیے ہم دریا کے کنارے سیر کے لیے گئے۔ ہم نے پچھلی گرمیوں میں پڑھی ہوئی کتابوں کے بارے میں دیر تک بات کی۔",
    "vi": "Sáng nay thời tiết rất đẹp nên chúng tôi đi dạo bên bờ sông. Chúng tôi đã nói chuyện rất lâu về những cuốn sách đã đọc mùa hè năm ngoái.",
    "zh": "今天早上天气很好，所以我们去河边散步。我们聊了很久去年夏天读过的那些书。",
}


def fetch(url: str, dest: Path) -> None:
    request = urllib.request.Request(url, headers={"User-Agent": "voice-levels"})
    with urllib.request.urlopen(request, timeout=120) as response, open(dest, "wb") as out:
        while True:
            block = response.read(1 << 20)
            if not block:
                break
            out.write(block)


def loudness(samples: np.ndarray, rate: int, folder: Path) -> dict:
    """Integrated loudness (LUFS) and true peak (dBTP), measured by ffmpeg."""
    path = folder / "speech.wav"
    pcm = (np.clip(samples, -1.0, 1.0) * 32767.0).astype(np.int16)
    with wave.open(str(path), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(rate)
        out.writeframes(pcm.tobytes())
    result = subprocess.run(
        ["ffmpeg", "-hide_banner", "-nostats", "-i", str(path),
         "-af", "loudnorm=print_format=json", "-f", "null", "-"],
        capture_output=True, text=True, check=False)
    found = re.search(r"\{[^{}]*\"input_i\"[^{}]*\}", result.stderr)
    if not found:
        raise RuntimeError("ffmpeg gave no loudness reading")
    reading = json.loads(found.group(0))
    return {
        "lufs": round(float(reading["input_i"]), 2),
        "peak": round(float(reading["input_tp"]), 2),
        "raw_peak": round(float(20 * np.log10(max(float(np.abs(samples).max()), 1e-9))), 2),
    }


def measure(key: str, voice: dict, folder: Path) -> dict:
    try:
        return measure_from(BASE_URL, voice, folder)
    except Exception as error:
        if voice.get("file_urls"):
            raise
        print(f"  {key}: compact file failed ({type(error).__name__}); trying the full-size file", flush=True)
        return measure_from(FULL_SIZE_URL, voice, folder)


def measure_from(base_url: str, voice: dict, folder: Path) -> dict:
    from piper import PiperVoice, SynthesisConfig

    paths = [p for p in voice["files"] if p.endswith(".onnx") or p.endswith(".onnx.json")]
    local = {}
    for path in paths:
        url = (voice.get("file_urls") or {}).get(path) or f"{base_url}/{urllib.parse.quote(path)}"
        dest = folder / Path(path).name
        fetch(url, dest)
        local["config" if path.endswith(".json") else "model"] = dest

    text = TEXT.get(voice["language"]["code"].split("_")[0])
    if not text:
        raise RuntimeError(f"no test text for {voice['language']['code']}")

    try:
        engine = PiperVoice.load(str(local["model"]), config_path=str(local["config"]))
        speakers = voice.get("speaker_id_map") or {}
        if len(speakers) <= 1:
            speakers = {"": None}
        out = {}
        for name, speaker_id in speakers.items():
            config = SynthesisConfig(speaker_id=speaker_id, normalize_audio=False, volume=1.0)
            chunks = list(engine.synthesize(text, config))
            samples = np.concatenate([c.audio_float_array for c in chunks])
            out[name] = loudness(samples, chunks[0].sample_rate, folder)
        return out
    finally:
        for path in local.values():
            path.unlink(missing_ok=True)


def main() -> None:
    catalog = json.loads(CATALOG.read_text())
    levels = json.loads(LEVELS.read_text()) if LEVELS.exists() else {}
    wanted = sys.argv[1:] or [k for k in catalog if k not in levels]
    for index, key in enumerate(wanted, 1):
        if key not in catalog:
            print(f"{key}: not in voices.json", flush=True)
            continue
        with tempfile.TemporaryDirectory() as folder:
            try:
                levels[key] = {"speakers": measure(key, catalog[key], Path(folder))}
                first = next(iter(levels[key]["speakers"].values()))
                print(f"[{index}/{len(wanted)}] {key}: {first['lufs']} LUFS, peak {first['peak']}"
                      f" ({len(levels[key]['speakers'])} speaker(s))", flush=True)
            except Exception as error:  # keep going; report at the end
                print(f"[{index}/{len(wanted)}] {key}: FAILED {error!r}", flush=True)
                continue
        LEVELS.write_text(json.dumps(dict(sorted(levels.items())), indent=1, ensure_ascii=False) + "\n")
    missing = [k for k in catalog if k not in levels]
    print(f"measured {len(levels)} of {len(catalog)}; missing: {missing}", flush=True)


if __name__ == "__main__":
    main()
