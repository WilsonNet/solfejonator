# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy"]
# ///
"""Downloads the sampled instruments and writes assets/sounds/<name>/<midi>.ogg.

    uv run tools/sounds/fetch.py

Only the notes the app plays are kept: one soft-to-medium layer, trimmed and faded.
The pitch of every file is measured, so a wrong octave in a file name cannot slip through.
Licences and credits: assets/sounds/CREDITS.md
"""

import subprocess
import tempfile
import urllib.parse
import urllib.request
from pathlib import Path

import numpy as np

SR = 44100
OUT = Path(__file__).resolve().parents[2] / "assets" / "sounds"
PCS = {"C": 0, "C#": 1, "D": 2, "D#": 3, "E": 4, "F": 5, "F#": 6, "G": 7, "G#": 8, "A": 9, "A#": 10, "B": 11}
VCSL = "https://raw.githubusercontent.com/sgossner/VCSL/master/"

SETS = {
    # name: (address with {n}, notes, seconds kept, fade seconds)
    "piano": (
        "https://raw.githubusercontent.com/sfzinstruments/SalamanderGrandPiano/master/Samples/{n}v8.flac",
        "C2 D#2 F#2 A2 C3 D#3 F#3 A3 C4 D#4 F#4 A4 C5 D#5 F#5 A5 C6".split(),
        6.0,
        1.5,
    ),
    "electric": (
        "https://media.githubusercontent.com/media/sfzinstruments/jlearman.jRhodes3d/master/jRhodes3d-mono/A_{m}__{n}_2.flac",
        "E2 A2 D3 G3 B3 D4 F4 B4 E5 A5 D6".split(),
        6.0,
        1.5,
    ),
    "vibraphone": (
        VCSL + "Idiophones/Struck Idiophones/Vibraphone/Soft Mallets/Vibes_soft_{n}_v2_rr1_Main.wav",
        "F2 A2 C3 E3 G3 B3 D4 F4 A4 C5 E5".split(),
        6.0,
        1.5,
    ),
    "organ": (
        VCSL + "Aerophones/Edge-blown Aerophones/Pipe Organ/Quiet/NT5_Man3Quiet_{n}_rr1.wav",
        "C2 D#2 F#2 A2 C3 D#3 F#3 A3 C4 D#4 F#4 A4 C5 D#5 F#5 A5".split(),
        5.0,
        0.4,
    ),
}


def midi_of(name):
    return PCS[name[:-1]] + 12 * (int(name[-1]) + 1)


def get(url):
    for u in (url, url.replace("media.githubusercontent.com/media", "raw.githubusercontent.com")):
        try:
            req = urllib.request.Request(urllib.parse.quote(u, safe=":/"), headers={"User-Agent": "sample-fetch/1.0"})
            data = urllib.request.urlopen(req, timeout=60).read()
        except OSError:
            continue
        if not data.startswith(b"version https://git-lfs"):
            return data
    raise SystemExit("could not download " + url)


def decode(path):
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(path), "-f", "f32le", "-ar", str(SR), "-ac", "1", "-"], capture_output=True, check=True
    ).stdout
    return np.frombuffer(raw, np.float32).copy()


def measure(y, near):
    """MIDI pitch, searched over the octaves around `near`."""
    seg = y[int(0.25 * SR) : int(0.25 * SR) + 32768]
    spec = np.abs(np.fft.rfft(seg * np.hanning(len(seg)), 1 << 18))
    hz = lambda m: 440 * 2 ** ((m - 69) / 12)

    def score(m):
        ks = [hz(m) * h * (1 << 18) / SR for h in range(1, 7)]
        odd = [hz(m) * (h + 0.5) * (1 << 18) / SR for h in range(0, 6)]
        at = lambda k: spec[int(k)] if k < len(spec) else 0.0
        return sum(at(k) / h for h, k in enumerate(ks, 1)) - 0.5 * sum(at(k) for k in odd)

    grid = np.concatenate([np.arange(near + o * 12 - 0.6, near + o * 12 + 0.6, 0.02) for o in (-1, 0, 1)])
    return float(grid[int(np.argmax([score(m) for m in grid]))])


def main():
    for name, (address, notes, keep, fade) in SETS.items():
        folder = OUT / name
        folder.mkdir(parents=True, exist_ok=True)
        for old in folder.glob("*.ogg"):
            old.unlink()
        sounds = []
        for note in notes:
            midi = midi_of(note)
            with tempfile.TemporaryDirectory() as t:
                src = Path(t) / "in.audio"
                src.write_bytes(get(address.format(n=note, m="%03d" % midi)))
                y = decode(src)
            loud = np.flatnonzero(np.abs(y) > np.abs(y).max() * 0.02)[0]
            y = y[max(loud - 64, 0) :][: int(keep * SR)]
            n = min(int(fade * SR), len(y))
            y[-n:] *= np.linspace(1, 0, n) ** 2
            y[:64] *= np.linspace(0, 1, 64)
            y *= min(0.11 / np.sqrt((y[: SR // 2] ** 2).mean()), 0.9 / np.abs(y).max())
            sounds.append((note, midi, y, measure(y, midi)))
        # Libraries disagree on which C is C4. One low note can fool the measurement, most cannot.
        octave = 12 * round(float(np.median([(p - m) / 12 for _, m, _, p in sounds])))
        for note, midi, y, pitch in sounds:
            midi += octave
            cents = 100 * ((pitch - midi + 6) % 12 - 6)
            subprocess.run(
                ["ffmpeg", "-y", "-v", "error", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-", "-c:a", "libvorbis", "-q:a", "3"]
                + ["-map_metadata", "-1", str(folder / ("%d.ogg" % midi))],
                input=y.astype(np.float32).tobytes(),
                check=True,
            )
            print("%-11s %-4s midi %d  %+5.1f cents" % (name, note, midi, cents))


main()
