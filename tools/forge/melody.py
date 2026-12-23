"""From a separated voice to a melody: notes, key and tuning.

Pitch comes from FCPE (torchfcpe, MIT), a small network trained on singing. Notes come from a
hidden Markov model over semitones: a note is where the voice keeps coming back to, so vibrato and
slides do not break it apart.
"""

import numpy as np

NAMES = ["C", "D♭", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]
FPS = 100
MAJOR = np.array([6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88])  # Krumhansl & Kessler 1982
MINOR = np.array([6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17])


def pitch(y):
    """MIDI pitch every 10 ms (nan = no voice) and loudness in dB, from 16 kHz mono."""
    import torch
    from torchfcpe import spawn_bundled_infer_model

    model = spawn_bundled_infer_model(device="cpu")
    hop = 16000 // FPS
    n = len(y) // hop
    f0 = np.zeros(n)
    size, pad = 30 * 16000, 16000
    for at in range(0, len(y), size):
        lo, hi = max(at - pad, 0), min(at + size + pad, len(y))
        seg = torch.from_numpy(y[lo:hi].copy()).float()[None, :, None]
        if seg.shape[1] < 2 * hop:
            continue
        with torch.inference_mode():
            out = model.infer(seg, sr=16000, decoder_mode="local_argmax", threshold=0.02, f0_min=65, f0_max=1100, interp_uv=False)
        out = out.squeeze().numpy()
        a, b = at // hop, min((at + size) // hop, n)
        part = out[(at - lo) // hop :][: b - a]
        f0[a : a + len(part)] = part
    frames = y[: n * hop].reshape(n, hop)
    rms = np.sqrt(np.convolve((frames**2).mean(1), np.ones(5) / 5, "same"))
    db = 20 * np.log10(rms + 1e-7)
    loud = np.percentile(db[f0 > 0], 90) if (f0 > 0).any() else 0
    f0[db < loud - 32] = 0  # what other stems left behind
    with np.errstate(divide="ignore"):
        midi = np.where(f0 > 0, 69 + 12 * np.log2(np.maximum(f0, 1) / 440), np.nan)
    return midi, db


def tuning(midi):
    """Cents between the singer's grid and A = 440. Circular mean over held notes."""
    ok = np.isfinite(midi)
    # Averaged over one swing of a vibrato
    box = np.ones(19)
    filled = np.convolve(ok.astype(float), box, "same")
    smooth = np.convolve(np.where(ok, midi, 0), box, "same") / np.maximum(filled, 1)
    whole = ok & (filled > 18)
    v = smooth[whole & (np.abs(np.gradient(smooth)) < 0.04)]
    if len(v) < 50:
        v = midi[ok]
    z = np.exp(2j * np.pi * v).mean() if len(v) else 1
    return float(np.angle(z) / (2 * np.pi) * 100)


def notes_of(midi, starts=()):
    """Viterbi over semitones. `starts` are times (s) where a word begins: a repeated note may
    split there. Returns [first frame, frame after, midi]."""
    ok = np.isfinite(midi)
    if not ok.any():
        return []
    lo, hi = int(np.nanmin(midi)) - 1, int(np.nanmax(midi)) + 2
    states = np.arange(lo, hi + 1)
    k = len(states)
    move = 7.0 + 0.25 * np.abs(states[:, None] - states[None, :])  # price of changing note
    np.fill_diagonal(move, 0)
    n = len(midi)
    cost = np.zeros(k)
    back = np.zeros((n, k), np.int16)
    for i in range(n):
        if ok[i]:
            tot = cost[:, None] + move
            arg = tot.argmin(0)
            cost = tot[arg, np.arange(k)]
            back[i] = arg
            # Linear beyond a semitone: one wild frame must not end a note
            e = np.abs(midi[i] - states)
            cost = cost + np.where(e < 0.5, e * e, np.minimum(e - 0.25, 1.6))
            cost -= cost.min()
        else:
            back[i] = np.arange(k)
            cost = cost * 0.8  # breath: anything may follow
    path = np.zeros(n, int)
    s = int(cost.argmin())
    for i in range(n - 1, -1, -1):
        path[i] = s
        s = back[i][s]
    word = np.zeros(n + 1, bool)
    for t in starts:
        word[int(np.clip(round(t * FPS), 0, n))] = True
    out = []
    i = 0
    while i < n:
        if not ok[i]:
            i += 1
            continue
        j, last = i + 1, i
        while j < n and path[j] == path[i] and j - last <= 6:
            if ok[j]:
                if word[max(j - 3, 0) : j + 1].any() and j - i > 14:
                    break
                last = j
            j += 1
        out.append([i, last + 1, int(states[path[i]])])
        i = max(last + 1, i + 1)
    # Scoops and falls: a very short note next to a longer neighbour belongs to it
    kept = []
    for a, b, m in out:
        if kept and a - kept[-1][1] <= 4 and m == kept[-1][2] and not word[max(a - 3, 0) : a + 4].any():
            kept[-1][1] = b
        else:
            kept.append([a, b, m])
    done = []
    for i, (a, b, m) in enumerate(kept):
        if b - a >= 9:
            done.append([a, b, m])
        elif i + 1 < len(kept) and kept[i + 1][0] - b <= 3 and abs(kept[i + 1][2] - m) <= 2:
            kept[i + 1][0] = a
        elif done and a - done[-1][1] <= 3:
            done[-1][1] = b
    return done


def find_key(notes, backing, cents):
    """Home of the song: the voice and the accompaniment vote together."""
    import librosa

    voice = np.zeros(12)
    for a, b, m in notes:
        voice[m % 12] += b - a
    chroma = librosa.feature.chroma_cqt(y=backing, sr=22050, hop_length=2048, tuning=cents / 100).mean(1)
    # Songs end at home: the last stretch says more than the middle
    tail = librosa.feature.chroma_cqt(y=backing[-22050 * 15 :], sr=22050, hop_length=2048, tuning=cents / 100).mean(1)
    unit = lambda v: (v - v.mean()) / (v.std() + 1e-9)
    mix = unit(voice) + unit(chroma) + 0.4 * unit(tail)
    score = {}
    for t in range(12):
        for mode, shape in (("major", MAJOR), ("minor", MINOR)):
            score[(t, mode)] = float(np.corrcoef(mix, np.roll(shape, t))[0, 1])
    ranked = sorted(score, key=score.get, reverse=True)
    best = ranked[0]
    return {"tonic": best[0], "mode": best[1], "confidence": round(min((score[best] - score[ranked[1]]) / 0.15, 1), 2)}


def lines_from(notes):
    """Phrases for songs without lyrics: a breath ends one."""
    lines = []
    for a, b, _ in notes:
        if lines and a / FPS - lines[-1]["end"] < 0.45 and b / FPS - lines[-1]["start"] < 9:
            lines[-1]["end"] = b / FPS
        else:
            lines.append({"start": a / FPS, "end": b / FPS, "text": "", "words": []})
    return lines


def transcribe(voice, backing, lines):
    midi, _ = pitch(voice)
    cents = tuning(midi)
    words = [w for l in lines for w in l["words"]]
    notes = notes_of(midi - cents / 100, [w["t"] for w in words])
    key = find_key(notes, backing, cents)
    if not lines:
        lines = lines_from(notes)
    starts = np.array([l["start"] for l in lines])
    out, used = [], set()
    for a, b, m in notes:
        t, e = a / FPS, b / FPS
        mid = (t + e) / 2
        # The line it lies in, or the nearest one
        li = int(np.clip(np.searchsorted(starts, mid + 0.15, "right") - 1, 0, len(lines) - 1))
        lyric = ""
        best = 0.0
        for wi, w in enumerate(lines[li]["words"]):
            over = min(e, w["t"] + max(w["d"], 0.1)) - max(t, w["t"] - 0.08)
            if over > best:
                best, lyric, hit = over, w["text"], (li, wi)
        if lyric:
            if hit in used:
                lyric = "–"  # one word over several notes
            used.add(hit)
        out.append({"t": round(t, 3), "d": round(e - t, 3), "midi": m, "lyric": lyric, "line": li})
    return {
        "version": 1,
        "key": key,
        "tuning_cents": round(cents, 1),
        "notes": out,
        "lines": [{"start": round(l["start"], 3), "end": round(l["end"], 3), "text": l["text"]} for l in lines],
    }
