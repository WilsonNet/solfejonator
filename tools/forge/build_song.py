# /// script
# requires-python = ">=3.11,<3.14"
# dependencies = [
#   "torch==2.8.0",
#   "torchaudio==2.8.0",
#   "numpy<3",
#   "scipy",
#   "librosa",
#   "soundfile",
#   "soxr",
#   "requests",
#   "uroman",
#   "torchfcpe==0.0.4",
#   "demucs==4.1.0",
#   "bs-roformer-infer==0.1.5",
#   "yt-dlp[default,deno]",
#   "imageio-ffmpeg",
#   "onnx",
#   "onnxruntime-webgpu==1.27.0; platform_machine == 'x86_64' or platform_machine == 'AMD64' or platform_system == 'Darwin'",
# ]
#
# [[tool.uv.index]]
# name = "torch-cpu"
# url = "https://download.pytorch.org/whl/cpu"
# explicit = true
#
# [tool.uv.sources]
# torch = { index = "torch-cpu" }
# torchaudio = { index = "torch-cpu" }
# ///
"""Song builder: turns a recording into a .solpak (docs/FORMAT.md).

    build_song.py JOB_DIR       JOB_DIR/job.json describes the job (written by the app)

It takes the lead voice out of the recording, listens to that voice for its melody, finds the key,
and times the lyrics. A .vikingloot from VikingForge works as the recording too: its stems, lyrics
and cover are reused. Progress goes to stdout, one JSON object per line. Finished steps are kept in
JOB_DIR and reused on a second run.

Audio, separation, cover and lyrics steps come from VikingForge's song forge.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import time
import warnings
import zipfile
from pathlib import Path

warnings.filterwarnings("ignore")
os.environ.setdefault("HF_HUB_DISABLE_PROGRESS_BARS", "1")

import numpy as np

import melody

SR = 44100
AGENT = {"User-Agent": "SongImporter/1.0"}
SW_URL = "https://huggingface.co/enerjazzer/BS-ROFO-SW-Fixed/resolve/a443a2985534b3bc815ef54a5d446c6a0390f974/BS-Rofo-SW-Fixed.ckpt"
SW_SHA256 = "24e7d35ee9c64415673d3fd33e06a67cac2c103c5df6267ba1576459c775916e"


def say(step, state, p=0.0, msg=""):
    print(json.dumps({"step": step, "state": state, "p": round(float(p), 3), "msg": msg}), flush=True)


def cache_dir():
    base = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    # The models are the ones VikingForge uses: 700 MB that need not be on the disk twice
    d = base / "vikingforge" / "models"
    if not d.is_dir():
        d = base / "solfejonator" / "models"
    d.mkdir(parents=True, exist_ok=True)
    return d


def ffmpeg():
    if not hasattr(ffmpeg, "path"):
        ffmpeg.path = shutil.which("ffmpeg")
        if not ffmpeg.path:
            import imageio_ffmpeg

            ffmpeg.path = imageio_ffmpeg.get_ffmpeg_exe()
    return ffmpeg.path


def run(cmd):
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        lines = [l for l in r.stderr.strip().splitlines() if l.strip()]
        errors = [l for l in lines if "ERROR" in l]
        raise RuntimeError((errors or lines or ["%s failed" % cmd[0]])[-1][:300])
    return r.stdout


def encode_ogg(wav, path, quality):
    """float32 [2, n] -> OGG Vorbis at SR."""
    tmp = path.with_suffix(".part.ogg")
    p = subprocess.Popen(
        [
            ffmpeg(),
            "-y",
            "-v",
            "error",
            "-f",
            "f32le",
            "-ar",
            str(SR),
            "-ac",
            "2",
            "-i",
            "-",
            "-c:a",
            "libvorbis",
            "-q:a",
            str(quality),
            str(tmp),
        ],
        stdin=subprocess.PIPE,
    )
    p.stdin.write(np.ascontiguousarray(wav.T, dtype=np.float32).tobytes())
    p.stdin.close()
    if p.wait() != 0:
        raise RuntimeError("ffmpeg could not encode %s" % path.name)
    tmp.replace(path)


def decode(path, sr=SR, channels=2):
    r = subprocess.run(
        [ffmpeg(), "-v", "error", "-i", str(path), "-vn", "-f", "f32le", "-ar", str(sr), "-ac", str(channels), "-"], capture_output=True
    )
    if r.returncode != 0 or not r.stdout:
        raise RuntimeError("Could not read the audio in %s" % Path(path).name)
    return np.frombuffer(r.stdout, np.float32).reshape(-1, channels).T.copy()


# ---------------------------------------------------------------------------
# Audio
# ---------------------------------------------------------------------------


# Browsers yt-dlp can take a YouTube session from. Used only when the player picked one.
BROWSERS = ("firefox", "chrome", "chromium", "brave", "edge", "vivaldi", "safari")


def audio_quality(f):
    """Sort key: sound without a picture first, then the better sound, then the smaller download."""
    alone = f.get("vcodec") == "none"
    rate = f.get("abr") or (f.get("tbr") if alone else 0) or 0
    if not rate:  # films with sound rarely say how good it is
        codec = str(f.get("acodec") or "")
        rate = 48 if codec == "mp4a.40.5" else 96 if f.get("format_id") == "18" else 128
    return (alone, rate, -(f.get("tbr") or 0))


def pick_audio(info):
    """The id of the best format that has sound, None when there is none."""
    found = [
        f
        for f in info.get("formats") or []
        if f.get("format_id") and f.get("acodec") != "none" and f.get("ext") != "mhtml" and not f.get("has_drm")
        and (f.get("acodec") or f.get("vcodec") != "none")
    ]
    return max(found, key=audio_quality)["format_id"] if found else None


def download(src, d, browser):
    """Asks what the link offers, then fetches the best sound. Several ways are tried on YouTube:
    what it offers depends on the player that asks. The browser session comes last."""
    ytdlp = [shutil.which("yt-dlp")] if shutil.which("yt-dlp") else [sys.executable, "-m", "yt_dlp"]
    ways = [[]]
    if re.match(r"https?://([\w-]+\.)*(youtube\.com|youtu\.be)/", src, re.I):
        embedded = ["--extractor-args", "youtube:player_client=web_embedded"]
        ways.append(embedded)
        if browser in BROWSERS:
            session = ["--cookies-from-browser", browser]
            ways += [session, session + embedded]
    listing = d / "source-info.json"
    problems = []
    for way in ways:
        base = ytdlp + way + ["--no-playlist", "--no-warnings"]
        try:
            info = run(base + ["-J", "--", src])
            fmt = pick_audio(json.loads(info))
            if not fmt:
                raise RuntimeError("no sound offered")
            listing.write_text(info)
            run(
                base
                + ["-q", "-f", fmt, "--fixup", "never", "--max-filesize", "500M"]
                + ["-o", str(d / "source.%(ext)s"), "--load-info-json", str(listing)]
            )
            found = [f for f in d.glob("source.*") if f.suffix != ".part"]
            if found:
                return found[0]
            raise RuntimeError("no sound offered")
        except (RuntimeError, ValueError) as e:
            problems.append(str(e))
            for old in d.glob("source.*"):
                old.unlink()
        finally:
            listing.unlink(missing_ok=True)
    print("\n".join(problems), file=sys.stderr)  # kept in the log
    raise RuntimeError(download_problem(problems, browser if len(ways) > 2 else ""))


def download_problem(problems, browser):
    """What went wrong with a link, in words the player can act on. The app looks for "signed in"."""
    text = " ".join(problems).lower()
    if browser and "cookies" in problems[-1].lower() and "not a bot" not in problems[-1].lower():
        return "Could not read the signed in session of %s. Close it or pick another browser" % browser.capitalize()
    if "not a bot" in text or "sign in to confirm" in text:
        if browser:
            return "YouTube refused this video, also signed in with %s. Try another upload or an audio file" % browser.capitalize()
        return "YouTube wants you to be signed in. Pick the browser you use for YouTube, or use an audio file"
    if "no sound offered" in text or "format is not available" in text:
        return "This link offers no sound to download. Try another upload or an audio file"
    return problems[0]


def step_audio(job, d):
    out = d / "full.ogg"
    if out.exists():
        return out
    src = job.get("audio", "").strip()
    if re.match(r"https?://", src):
        say("audio", "run", 0.05, "Downloading")
        for old in d.glob("source.*"):
            old.unlink()
        src = download(src, d, job.get("browser", ""))
    elif not Path(src).is_file():
        raise RuntimeError("Audio file not found: %s" % src)
    say("audio", "run", 0.7, "Converting")
    encode_ogg(decode(src), out, 7)
    for old in d.glob("source.*"):
        old.unlink()
    return out


# ---------------------------------------------------------------------------
# Separation
# ---------------------------------------------------------------------------


def fetch_sw_model():
    import hashlib

    import requests

    path = cache_dir() / "BS-Rofo-SW-Fixed.ckpt"
    if path.exists():
        return path
    tmp = path.with_suffix(".part")
    h = hashlib.sha256()
    with requests.get(SW_URL, stream=True, timeout=60, headers=AGENT) as r:
        r.raise_for_status()
        total = int(r.headers.get("content-length", 0)) or 699412152
        got = 0
        shown = -1
        with open(tmp, "wb") as f:
            for block in r.iter_content(1 << 20):
                f.write(block)
                h.update(block)
                got += len(block)
                if got * 100 // total != shown:
                    shown = got * 100 // total
                    say("voice", "run", 0.0, "Downloading the separation model %d%%" % shown)
    if h.hexdigest() != SW_SHA256:
        tmp.unlink()
        raise RuntimeError("The separation model download is damaged, try again")
    tmp.replace(path)
    return path


def load_sw():
    import bs_roformer
    import torch
    import yaml
    from bs_roformer.inference import SafeLoaderWithTuple
    from bs_roformer.utils import get_model_from_config
    from ml_collections import ConfigDict

    ckpt = fetch_sw_model()
    say("voice", "run", 0.0, "Loading the model")
    cfg_path = Path(bs_roformer.__file__).parent / "configs" / "BS-Rofo-SW-Fixed.yaml"
    cfg = ConfigDict(yaml.load(cfg_path.read_text(), Loader=SafeLoaderWithTuple))
    model = get_model_from_config("bs_roformer", cfg)
    state = torch.load(ckpt, map_location="cpu", weights_only=True)
    model.load_state_dict(state.get("state_dict", state))
    return model.eval(), list(cfg.training.instruments)


GPU_BUDGET = 3500  # MB; measured peak 3100


def gpu_model():
    """The network rewritten for the graphics card. Made once, from the downloaded weights."""
    path = cache_dir() / "sw-fp16-v1.onnx"
    if not path.exists():
        import sw_onnx

        model, _ = load_sw()
        say("voice", "run", 0.0, "Preparing the model for the graphics card (once)")
        sw_onnx.export(model, path)
    return path


def separate_gpu(mix, size, fade, folder):
    """Fills `folder` with separated chunks. Whatever is missing afterwards is left to the CPU."""
    import gpu_guard

    budget = GPU_BUDGET * gpu_guard.MB
    room, mem = gpu_guard.gpu_free(), gpu_guard.ram_free()
    if room is None or mem is None or room < budget + gpu_guard.RESERVE or mem < budget + gpu_guard.RAM_RESERVE:
        return "no-room"
    try:
        model = gpu_model()
    except Exception as e:
        print("GPU model: %r" % e, file=sys.stderr)
        return "failed"
    np.save(folder / "mix.npy", mix)
    say("voice", "run", 0.0, "Starting the graphics card")
    cmd = [
        sys.executable,
        str(Path(__file__).with_name("sw_onnx.py")),
        str(model),
        str(folder / "mix.npy"),
        str(folder),
        str(size),
        str(fade),
    ]
    verdict, peak = gpu_guard.run(cmd, budget, 60 + mix.shape[1] / SR * 4)
    print("GPU: %s, peak %d MB" % (verdict, peak // gpu_guard.MB), file=sys.stderr)
    return verdict


def separate_best(mix, folder, gpu=True):
    """BS-RoFormer SW, six stems. Chunks overlap by 1/8 with a linear crossfade."""
    names = ["bass", "drums", "other", "vocals", "guitar", "piano"]
    size = 588800
    fade = size // 8
    n = mix.shape[1]
    out = np.zeros((len(names), 2, n), np.float32)
    ramp = np.linspace(0, 1, fade, dtype=np.float32)
    starts = list(range(0, max(n - fade, 1), size - fade))
    tmp = folder / "chunks"
    shutil.rmtree(tmp, ignore_errors=True)
    tmp.mkdir()
    if gpu:
        separate_gpu(mix, size, fade, tmp)
    model = None
    for k, at in enumerate(starts):
        part = mix[:, at : at + size]
        length = part.shape[1]
        done = tmp / ("%03d.npy" % k)
        if done.exists():
            y = np.load(done)
        else:
            import torch

            if model is None:
                model, order = load_sw()
                assert order == names
            if length < size:
                part = np.pad(part, ((0, 0), (0, size - length)))
            with torch.inference_mode():
                y = model(torch.from_numpy(part.copy()).unsqueeze(0))[0].numpy()[..., :length].copy()
            say("voice", "run", (k + 1) / len(starts), "Taking the voice out (processor)")
        if k > 0:
            f = min(fade, length)
            y[..., :f] *= ramp[:f]
        if k < len(starts) - 1:
            y[..., -fade:] *= ramp[::-1]
        out[..., at : at + length] += y
    shutil.rmtree(tmp, ignore_errors=True)
    return dict(zip(names, out))


def separate_fast(mix, step="voice", msg="Separating the instruments"):
    import torch
    from demucs.apply import apply_model
    from demucs.pretrained import get_model

    say(step, "run", 0.0, "Loading the model")
    model = get_model("htdemucs_6s")
    ref = mix.mean(0)
    mean, std = ref.mean(), ref.std() + 1e-8
    x = torch.from_numpy((mix - mean) / std).unsqueeze(0)
    n = x.shape[-1]
    size = 60 * SR  # one minute at a time keeps memory flat and gives progress
    pad = 2 * SR
    out = np.zeros((len(model.sources), 2, n), np.float32)
    parts = list(range(0, n, size))
    for k, at in enumerate(parts):
        lo, hi = max(at - pad, 0), min(at + size + pad, n)
        with torch.inference_mode():
            y = apply_model(model, x[..., lo:hi], overlap=0.25)[0].numpy()
        keep = min(at + size, n) - at
        out[..., at : at + keep] = y[..., at - lo : at - lo + keep] * std
        say(step, "run", (k + 1) / len(parts), msg)
    return dict(zip(model.sources, out))


# ---------------------------------------------------------------------------
# Song databases: album, year, cover, lyrics
# ---------------------------------------------------------------------------


def lucene(s):
    return '"' + re.sub(r'["\\]', " ", s) + '"'


def find_album(job):
    """MusicBrainz: the earliest studio album with this song. Returns (album, year, group id)."""
    import requests

    title, artist = job.get("title", ""), job.get("artist", "")
    if not title or not artist:
        return None
    q = "recording:%s AND artist:%s" % (lucene(title), lucene(artist))
    for attempt in range(4):  # the public server sheds load with 503s
        r = requests.get(
            "https://musicbrainz.org/ws/2/recording", params={"query": q, "fmt": "json", "limit": 100}, headers=AGENT, timeout=20
        )
        if r.status_code != 503:
            break
        time.sleep(1.5 * (attempt + 1))
    r.raise_for_status()
    want = job.get("album", "").strip().lower()
    best = None
    for rec in r.json().get("recordings", []):
        if rec.get("score", 0) < 80:
            continue
        for rel in rec.get("releases", []):
            g = rel.get("release-group", {})
            year = int((rel.get("date") or "9999")[:4] or 9999)
            name = g.get("title") or rel.get("title", "")
            rank = (
                0 if want and want == name.lower() else 1,
                0 if g.get("primary-type") == "Album" else 1,
                len(g.get("secondary-types", [])),
                year,
            )
            if g.get("id") and (best is None or rank < best[0]):
                best = (rank, name, year if year < 9999 else 0, g["id"])
    return best[1:] if best else None


def fetch_image(url, d):
    import requests

    with requests.get(url, headers=AGENT, timeout=30, stream=True) as r:
        r.raise_for_status()
        data = b""
        for block in r.iter_content(1 << 16):
            data += block
            if len(data) > 25_000_000:
                raise RuntimeError("The cover image is too large")
    raw = d / "cover.raw"
    raw.write_bytes(data)
    return raw


def step_cover(job, d, result):
    import requests

    out = d / "cover.jpg"
    choice = job.get("cover", "").strip()
    raw = None
    try:
        found = find_album(job)
    except Exception:
        found = None
    if found:
        result["album"], result["year"] = found[0], found[1]
    if choice:
        raw = fetch_image(choice, d) if re.match(r"https?://", choice) else Path(choice)
        if not raw.is_file():
            raise RuntimeError("Cover file not found: %s" % choice)
    if raw is None and found:
        try:
            raw = fetch_image("https://coverartarchive.org/release-group/%s/front-500" % found[2], d)
        except Exception:
            raw = None
    if raw is None and job.get("title") and job.get("artist"):
        try:
            q = 'artist:"%s" track:"%s"' % (job["artist"].replace('"', ""), job["title"].replace('"', ""))
            hits = requests.get("https://api.deezer.com/search", params={"q": q}, headers=AGENT, timeout=20).json().get("data", [])
            if hits:
                raw = fetch_image(hits[0]["album"]["cover_xl"], d)
                result.setdefault("album", hits[0]["album"]["title"])
                info = requests.get("https://api.deezer.com/album/%d" % hits[0]["album"]["id"], headers=AGENT, timeout=20).json()
                result.setdefault("year", int((info.get("release_date") or "0")[:4]))
        except Exception:
            raw = None
    if raw is None:
        return None
    run(
        [
            ffmpeg(),
            "-y",
            "-v",
            "error",
            "-i",
            str(raw),
            "-frames:v",
            "1",
            "-vf",
            "crop='min(iw,ih)':'min(iw,ih)',scale=600:600",
            "-q:v",
            "3",
            str(out),
        ]
    )
    (d / "cover.raw").unlink(missing_ok=True)
    return out


def parse_lrc(text):
    lines = []
    for raw in text.splitlines():
        stamps = re.findall(r"\[(\d+):(\d+(?:[.:]\d+)?)\]", raw)
        body = re.sub(r"\[[^\]]*\]|<[^>]*>", "", raw).strip()
        for m, s in stamps:
            lines.append((int(m) * 60 + float(s.replace(":", ".")), body))
    return sorted(lines)


def plain_lines(text):
    out = []
    for l in text.splitlines():
        l = l.strip()
        # Section labels such as [Chorus] or (Verse 2) are not sung
        if l and not re.fullmatch(r"[\[(].*[\])]", l):
            out.append(l)
    return out


def find_lyrics(job, dur):
    import requests

    if not job.get("title") or not job.get("artist"):
        return None
    params = {"track_name": job["title"], "artist_name": job["artist"]}
    r = requests.get("https://lrclib.net/api/search", params=params, headers=AGENT, timeout=30)
    r.raise_for_status()
    hits = [h for h in r.json() if h.get("syncedLyrics") or h.get("plainLyrics")]
    if not hits:
        return None
    hits.sort(key=lambda h: (abs((h.get("duration") or 0) - dur) > 15, not h.get("syncedLyrics"), abs((h.get("duration") or 0) - dur)))
    h = hits[0]
    return h.get("syncedLyrics") or h.get("plainLyrics")


# ---------------------------------------------------------------------------
# Lyrics: forced alignment of every word against the singing
# ---------------------------------------------------------------------------


def split_words(line):
    """Words, or single characters for scripts written without spaces."""
    words = []
    for w in line.split():
        if re.search(r"[\u3040-\u30ff\u3400-\u9fff]", w):
            words += re.findall(r"[A-Za-z0-9']+|[^\sA-Za-z0-9']", w)
        else:
            words.append(w)
    return words


def step_lyrics(text, vocals_path, dur, msg_prefix=""):
    import torch
    import torchaudio.functional as F
    from torchaudio.pipelines import MMS_FA

    timed = [(t, l) for t, l in parse_lrc(text)]
    if timed:
        stops = [t for t, _ in timed] + [timed[-1][0] + 8]
        lines = [(l, t, stops[i + 1]) for i, (t, l) in enumerate(timed) if l]
    else:
        lines = [(l, None, None) for l in plain_lines(text)]
    if not lines:
        return []

    say("lyrics", "run", 0.1, "Loading the speech model")
    model = MMS_FA.get_model(with_star=False)
    model.eval()
    vocab = MMS_FA.get_dict(star=None)
    y = decode(vocals_path, 16000, 1)[0]
    rate = 16000
    size, pad = 20 * rate, 2 * rate
    ems = []
    parts = list(range(0, len(y), size))
    with torch.inference_mode():
        for k, at in enumerate(parts):
            lo, hi = max(at - pad, 0), min(at + size + pad, len(y))
            seg = torch.from_numpy(y[lo:hi].copy())
            seg = (seg - seg.mean()) / (seg.std() + 1e-5) if float(seg.std()) > 1e-4 else seg
            if len(seg) < 1600:
                continue
            em, _ = model(seg.unsqueeze(0))
            em = torch.log_softmax(em[0], -1)
            per = 320
            a = (at - lo) // per
            b = a + (min(at + size, len(y)) - at) // per
            ems.append(em[a:b])
            say("lyrics", "run", 0.1 + 0.75 * (k + 1) / len(parts), "Listening to the singing")
    em = torch.cat(ems)
    sec = 320 / rate
    # A star token soaks up whatever is not in the text: solos, ad-libs, breaths
    star = em.max(-1, keepdim=True).values - 1.5
    em = torch.cat([em, star], 1)
    star_id = em.shape[1] - 1

    import uroman

    roman = uroman.Uroman()

    def tokens(word):
        r = word if word.isascii() else str(roman.romanize_string(word))
        return [vocab[c] for c in r.lower().replace("’", "'") if c in vocab and vocab[c] != 0]

    plan = []  # line -> [(word, tokens)]
    for l, _, _ in lines:
        plan.append([(w, tokens(w)) for w in split_words(l)])

    def align(line_ids, f0, f1):
        seq, owner = [star_id], [None]
        for li in line_ids:
            for wi, (_, tk) in enumerate(plan[li]):
                seq += tk
                owner += [(li, wi)] * len(tk)
            seq.append(star_id)
            owner.append(None)
        part = em[f0:f1]
        if len(seq) >= part.shape[0] or len(seq) <= 2:
            return {}
        try:
            path, scores = F.forced_align(part.unsqueeze(0), torch.tensor([seq]), blank=0)
        except RuntimeError:
            return {}
        spans = F.merge_tokens(path[0], scores[0].exp())
        out = {}
        for sp, own in zip(spans, owner):
            if own is None:
                continue
            a, b, s, c = out.get(own, (1e9, 0, 0.0, 0))
            out[own] = (min(a, sp.start + f0), max(b, sp.end + f0), s + sp.score * (sp.end - sp.start), c + sp.end - sp.start)
        return out

    say("lyrics", "run", 0.88, "Matching the words")
    found = align(range(len(lines)), 0, em.shape[0])
    timed_mode = lines[0][1] is not None
    delta = 0.0
    if timed_mode:
        diffs = []
        for li, (_, t, _) in enumerate(lines):
            if (li, 0) in found:
                diffs.append(found[(li, 0)][0] * sec - t)
        if diffs:
            delta = float(np.median(diffs))
            near = [x for x in diffs if abs(x - delta) < 1.0]
            # The database may time another edition: trust the shift only when lines agree on it
            delta = float(np.median(near)) if len(near) >= max(3, len(diffs) // 3) else 0.0
        found = {}
        for li, (_, t, stop) in enumerate(lines):
            f0 = int(max(t + delta - 0.6, 0) / sec)
            f1 = int(min(stop + delta + 0.4, dur) / sec)
            found.update(align([li], f0, min(f1, em.shape[0])))

    out = []
    scores = []
    for li, (l, t, stop) in enumerate(lines):
        words = plan[li]
        times = []
        for wi, (w, _) in enumerate(words):
            hit = found.get((li, wi))
            if hit:
                scores.append(hit[2] / max(hit[3], 1))
                times.append([hit[0] * sec, hit[1] * sec, w])
            else:
                times.append([None, None, w])
        if all(x[0] is None for x in times):
            if t is None:
                continue
            a, b = t + delta, min(stop + delta, t + delta + 0.35 * len(words))
            times = [[a + (b - a) * i / len(words), a + (b - a) * (i + 1) / len(words), w] for i, w in enumerate(words)]
        known = [i for i, x in enumerate(times) if x[0] is not None]
        for i, x in enumerate(times):  # numbers and symbols the model cannot spell
            if x[0] is None:
                k = min(known, key=lambda j: abs(j - i))
                x[0] = x[1] = times[k][1] if k < i else times[k][0]
        for i in range(len(times) - 1):  # a word rings until the next one, within reason
            times[i][1] = min(max(times[i][1], times[i][0] + 0.08), max(times[i + 1][0], times[i][0] + 0.02))
        times[-1][1] = max(times[-1][1], times[-1][0] + 0.25)
        out.append(
            {
                "text": l,
                "start": times[0][0],
                "end": times[-1][1],
                "words": [{"t": round(a, 3), "d": round(b - a, 3), "text": w} for a, b, w in times],
            }
        )
    out.sort(key=lambda x: x["start"])
    quality = float(np.mean(scores)) if scores else 0.0
    return {"lines": out, "score": quality, "shift": delta}


def step_voice(job, d, full):
    """Lead voice and everything else, as two stems."""
    folder = d / ("voice-%s" % job.get("stems", "best"))
    voice, backing = folder / "vocals.ogg", folder / "backing.ogg"
    if not (folder / "done").exists():
        folder.mkdir(exist_ok=True)
        mix = decode(full)
        if job.get("stems") == "fast":
            parts = separate_fast(mix, "voice", "Taking the voice out")
        else:
            parts = separate_best(mix, folder, job.get("gpu", True))
        v = parts["vocals"][:, : mix.shape[1]]
        encode_ogg(v, voice, 6)
        encode_ogg(mix[:, : v.shape[1]] - v, backing, 6)  # what is left is exactly the rest
        (folder / "done").write_text("")
    return voice, backing


def open_loot(src, d):
    """Parts of a VikingForge pack: full recording, stems, lyrics, cover."""
    out = {}
    with zipfile.ZipFile(src) as z:
        man = json.loads(z.read("manifest.json"))
        chart = json.loads(z.read(man.get("chart") or "chart.vf.json"))
        take = lambda name, to: (d / to).write_bytes(z.read(name)) and d / to
        stems = {s["id"]: s["file"] for s in man.get("stems", [])}
        if "vocals" not in stems:
            raise RuntimeError("This pack has no voice stem. Use the recording instead")
        out["info"] = {k: man.get(k) for k in ("title", "artist", "album", "year")}
        out["stems"] = {k: take(f, "loot-%s.ogg" % k) for k, f in stems.items()}
        if man.get("full"):
            out["full"] = take(man["full"], "full.ogg")
        if man.get("cover"):
            out["cover"] = take(man["cover"], "cover" + Path(man["cover"]).suffix)
    out["lines"] = loot_lines(chart)
    return out


def loot_lines(chart):
    """Lyrics of a chart, from ticks to seconds of the recording."""
    tpb = chart.get("ticks_per_beat", 480)
    tempo = sorted(chart["tempo_map"], key=lambda t: t["tick"])
    offset = chart.get("audio", {}).get("offset_ms", 0) / 1000
    at, sec = [], 0.0
    for i, t in enumerate(tempo):
        if i:
            sec += (t["tick"] - tempo[i - 1]["tick"]) / tpb * 60 / tempo[i - 1]["bpm"]
        at.append((t["tick"], sec, t["bpm"]))

    def when(tick):
        k = max((i for i, a in enumerate(at) if a[0] <= tick), default=0)
        return at[k][1] + (tick - at[k][0]) / tpb * 60 / at[k][2] + offset

    out = []
    for l in chart.get("lyrics", []):
        words = []
        for s in l.get("syllables", []):
            a, b = when(s["tick"]), when(s["tick"] + s["duration_ticks"])
            words.append({"t": a, "d": b - a, "text": s["text"].strip()})
        out.append({"text": l["text"], "start": when(l["start_tick"]), "end": when(l["end_tick"]), "words": words})
    return out


def safe_name(s):
    return re.sub(r'[\\/:*?"<>|\x00-\x1f]', "_", s).strip(" .") or "Song"


def write_pack(job, d, info, full, stems, cover, tune):
    out = Path(job["out_dir"]) / (safe_name(" - ".join(x for x in (info["artist"], info["title"]) if x)) + ".solpak")
    out.parent.mkdir(parents=True, exist_ok=True)
    man = {
        "format": "solpak",
        "version": 1,
        "title": info["title"],
        "artist": info["artist"],
        "album": info.get("album") or "",
        "year": info.get("year") or 0,
        "duration": round(info["duration"], 3),
        "melody": "melody.json",
        "cover": "cover" + cover.suffix if cover else "",
        "full": "audio/full.ogg" if full else "",
        "stems": [{"id": k, "file": "stems/%s.ogg" % k} for k in stems],
    }
    part = out.with_suffix(".part")
    with zipfile.ZipFile(part, "w", zipfile.ZIP_STORED) as z:
        z.writestr("manifest.json", json.dumps(man, indent=2, ensure_ascii=False))
        z.writestr("melody.json", json.dumps(tune, ensure_ascii=False))
        for k, f in stems.items():
            z.write(f, "stems/%s.ogg" % k)
        if full:
            z.write(full, "audio/full.ogg")
        if cover:
            z.write(cover, man["cover"])
    part.replace(out)
    return out


def main():
    d = Path(sys.argv[1])
    job = json.loads((d / "job.json").read_text())
    try:
        os.nice(10)
    except OSError:
        pass
    info = {"title": job.get("title", "").strip(), "artist": job.get("artist", "").strip()}
    step = "audio"
    try:
        say("audio", "run")
        loot = None
        if job["audio"].lower().endswith(".vikingloot"):
            loot = open_loot(job["audio"], d)
            info = {k: info.get(k) or v for k, v in loot["info"].items()}
            full = loot.get("full")
        else:
            full = step_audio(job, d)
            if not info["title"]:
                info["title"] = Path(job["audio"]).stem if not re.match(r"https?://", job["audio"]) else "Untitled"
        say("audio", "done", 1)

        step = "voice"
        say("voice", "run")
        if loot:
            voice = loot["stems"]["vocals"]
            rest = [decode(f) for k, f in loot["stems"].items() if k != "vocals"]
            n = min(x.shape[1] for x in rest)
            backing = d / "backing.ogg"
            encode_ogg(sum(x[:, :n] for x in rest), backing, 6)
        else:
            voice, backing = step_voice(job, d, full)
        info["duration"] = decode(voice, 8000, 1).shape[1] / 8000
        say("voice", "done", 1)

        step = "lyrics"
        lines = loot["lines"] if loot else []
        note = "%d lines" % len(lines) if lines else ""
        if not lines and job.get("lyrics", "auto") != "none":
            say("lyrics", "run", 0, "Searching")
            try:
                text = job.get("lyrics_text", "").strip() or find_lyrics(info, info["duration"]) or ""
                got = step_lyrics(text, voice, info["duration"]) if text else None
                lines = got["lines"] if got else []
                note = "%d lines" % len(lines) if lines else "Not found"
            except Exception as e:
                print("Lyrics: %r" % e, file=sys.stderr)
                note = "Not found"
        say("lyrics", "done" if lines else "skip", 1, note)

        step = "melody"
        say("melody", "run", 0.1, "Listening to the voice")
        tune = melody.transcribe(decode(voice, 16000, 1)[0], decode(backing, 22050, 1)[0], lines)
        if len(tune["notes"]) < 4:
            raise RuntimeError("No singing was found in this recording")
        say("melody", "done", 1, "%d notes, home is %s %s" % (len(tune["notes"]), melody.NAMES[tune["key"]["tonic"]], tune["key"]["mode"]))

        step = "cover"
        cover = loot.get("cover") if loot else None
        if not cover and job.get("lyrics", "auto") != "none":
            say("cover", "run", 0.2, "Searching")
            try:
                extra = {}
                cover = step_cover(info, d, extra)
                info.update({k: v for k, v in extra.items() if not info.get(k)})
            except Exception as e:
                print("Cover: %r" % e, file=sys.stderr)
        say("cover", "done" if cover else "skip", 1, "" if cover else "Not found")

        out = write_pack(job, d, info, full, {"vocals": voice, "backing": backing}, cover, tune)
    except Exception as e:
        import traceback

        traceback.print_exc()
        say(step, "fail", 0, str(e)[:300] or type(e).__name__)
        sys.exit(1)
    say("all", "done", 1, str(out))


if __name__ == "__main__":
    main()
