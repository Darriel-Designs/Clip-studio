#!/usr/bin/env python
"""
Clip Studio's helper for WHO IS SPEAKING WHEN, and for following a face so a close-up keeps it in frame.
Understand-Recording.ps1 and Reaction-Picture.ps1 are the only callers.

It uses only what is ALREADY on the PC. Nothing is ever downloaded or installed from here, and nothing is
sent anywhere: a piece that is missing is reported as missing, and what could not be told is left untold.

    python speakers.py check --out result.json [--model voice.onnx]
        What this PC has for the job: numpy, the face finder (OpenCV's own cascade files), the runner for
        a voice model (onnxruntime) and the voice model file itself.

    python speakers.py who --job job.json --out result.json
        Who speaks when in a recording with two people on camera and one mixed sound track.
        job.json: {"recording", "ffmpeg", "width", "height", "seats": [{"x","y","w","h"} in pixels, left
        to right], "spans": [[a, b] ...] (every stretch of talk with no song under it), "music": [[a, b]
        ...] (every stretch where a song plays), "words": [[s, e] ...], "model": the voice model file,
        "audio": which sound track to listen to (0 = the first; 1 = the microphone's own, when there is one)}
        -> told, why, how each seat's voice was learned and how far it is trusted, "words" (for each word:
        seat 1 or 2 or 0 for not told, how it is known, how sure), "turns" (stretches of one person talking).

    python speakers.py track --job job.json --out result.json
        Where each face is through a clip, several times a second, smoothed for a camera move.
        job.json: {"video", "ffmpeg", "width", "height", "from", "to", "fps", "seats": [...]}
        -> for each seat: t[], cx[], cy[], h[] (pixels of the video; the face finder's own box: its middle and
        its height), "seen" (the share of looks with a face found), and what was used.

HOW IT TELLS WHO SPEAKS (the method of our own reaction clipper's talkers.py, brought into the app):
  THE VOICE decides, moment by moment. Stretches of talk a second and a half long are turned into voice
  prints by a small speaker model that is already on the PC. Two people's voices are far apart; a mouth is
  not: a hand at the chin and a shared laugh both move a mouth.
  THE MOUTHS only TEACH, once, from all the talk in the recording: the stretches where one mouth is plainly
  the busy one are mostly that person talking, and their voice prints average to that person's voice. The
  line between the two averages then names every other stretch by voice alone.
  It is trusted only when, on stretches it did not learn from, the voice names the person with the busier
  mouth far more often than chance does, with chance MEASURED on this recording (the same mouths set
  against the wrong stretches of sound), and when each mouth is busier with its own voice than with the
  other. Otherwise nobody is named by voice.
  What is not a voice is set aside first: sound while a song plays, sound far louder than talk, and prints
  that sit far from BOTH voices.
  When the voices cannot be trusted (or there is no voice model on the PC), a stretch is given to a person
  only when that person's mouth clearly moved, the other's did not, and no song was playing; that is marked
  as known from the mouth alone. Everything else stays "not told". Nobody is guessed.

Needs: Python 3.9 or newer with numpy. Faces: opencv-python. Voices: onnxruntime and a voice model file
(NeMo TitaNet small, about 38 MB, as an .onnx file). See requirements.txt beside this file.
Plain ASCII source.
"""
import argparse
import importlib.util
import json
import math
import pathlib
import subprocess
import sys

FPS = 8                          # looks a second for the mouths
LOOK_W = 640                     # the part of the picture with the people is scaled to this width
FIND_EVERY = 4                   # the face finder runs on every fourth look (twice a second)
CHUNK_S = 60.0
RATE = 16000
WIN_S, HOP_S = 1.5, 0.5          # a voice print needs about a second and a half of talk
SLOT_S = 0.5                     # who speaks is worked out for every half second
CLEAR = 0.08                     # blind sort: how much nearer one voice a stretch must be (cosine) to count
CLEAR_SCORE = 0.7                # taught line: how far from the middle (in spreads) a stretch must sit to be named
STRONG_SCORE = 1.1               # ... and how far for the voice to stand against a mouth that says otherwise
FAR = 0.40                       # a print whose cosine to the NEARER voice is under this is not a voice
MOUTH_BUSY = 0.45                # mouth alone: the busy mouth is at least this share of its own lively level,
MOUTH_RATIO = 1.8                # ... and at least this many times as busy as the other
MIN_TURN = 1.0                   # a turn shorter than this is not reported
BRIDGE = 1.5                     # an unclear moment this short between two stretches of one voice is that voice's


def _has(module):
    try:
        return importlib.util.find_spec(module) is not None
    except (ImportError, ValueError):
        return False


def _cascades():
    """The two face cascade files that come with OpenCV, or None when OpenCV or a file is missing."""
    if not _has("cv2"):
        return None
    import cv2
    data = pathlib.Path(cv2.data.haarcascades)
    front, side = data / "haarcascade_frontalface_default.xml", data / "haarcascade_profileface.xml"
    if not front.is_file() or not side.is_file():
        return None
    return str(front), str(side)


def do_check(args):
    model = pathlib.Path(args.model) if args.model else None
    return {
        "python": "%d.%d.%d" % sys.version_info[:3],
        "numpy": _has("numpy"),
        "faces": bool(_cascades()),
        "voiceRunner": _has("onnxruntime"),
        "voiceModel": bool(model and model.is_file()),
    }


# ---------------------------------------------------------------- the picture: where the faces are

def _zone(seats, width, height):
    """The part of the picture the people are in: around all the seats, with room to lean. x, y, w, h (even)."""
    x0 = min(s["x"] - 1.6 * s["w"] for s in seats)
    x1 = max(s["x"] + s["w"] + 1.6 * s["w"] for s in seats)
    y0 = min(s["y"] - 1.0 * s["h"] for s in seats)
    y1 = max(s["y"] + s["h"] + 1.0 * s["h"] for s in seats)
    x0, y0 = max(0, int(x0) // 2 * 2), max(0, int(y0) // 2 * 2)
    x1, y1 = min(width, int(x1) // 2 * 2), min(height, int(y1) // 2 * 2)
    return x0, y0, max(16, x1 - x0), max(16, y1 - y0)


def _frames(ffmpeg, source, a, b, zone, fps, look_w):
    """Grey looks at the zone between a and b seconds, in parts of a minute: yields (first look's time, array)."""
    import numpy as np
    zx, zy, zw, zh = zone
    w = min(look_w, zw) // 2 * 2
    h = max(2, int(round(w * zh / float(zw) / 2)) * 2)
    vf = "crop=%d:%d:%d:%d,fps=%s,scale=%d:%d,format=gray" % (zw, zh, zx, zy, fps, w, h)
    proc = subprocess.Popen([ffmpeg, "-v", "error", "-hwaccel", "auto", "-ss", "%.3f" % a, "-t", "%.3f" % (b - a), "-i", str(source),
                             "-an", "-vf", vf, "-f", "rawvideo", "-pix_fmt", "gray", "-"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    per = int(CHUNK_S * fps)
    n = 0
    try:
        while True:
            buf = proc.stdout.read(w * h * per)
            got = len(buf) // (w * h)
            if got < 1:
                break
            yield a + n / float(fps), np.frombuffer(buf[: got * w * h], dtype=np.uint8).reshape(got, h, w)
            n += got
            if got < per:
                break
    finally:
        proc.stdout.close()
        proc.wait()


class _Finder:
    """Finds the face at each seat in one grey look. A head turned to the other person is a profile, which the
    frontal finder lets go, so a seat with no face is looked at again for a profile, both ways round."""
    def __init__(self, seats, zone, w, h):
        import cv2
        front, side = _cascades()
        self.front, self.side = cv2.CascadeClassifier(front), cv2.CascadeClassifier(side)
        self.k = w / float(zone[2])                       # look pixels per picture pixel
        self.cx = [(s["x"] + s["w"] / 2.0 - zone[0]) * self.k for s in seats]
        self.cy = [(s["y"] + s["h"] / 2.0 - zone[1]) * self.k for s in seats]
        self.reach = [2.2 * s["w"] * self.k for s in seats]
        self.min_face = max(12, int(0.55 * min(s["h"] for s in seats) * self.k))
        self.max_face = int(2.6 * max(s["h"] for s in seats) * self.k)

    def _seat(self, box):
        bx, by = box[0] + box[2] / 2.0, box[1] + box[3] / 2.0
        d = [math.hypot(bx - self.cx[i], by - self.cy[i]) for i in range(len(self.cx))]
        i = min(range(len(d)), key=lambda j: d[j])
        return i if d[i] <= self.reach[i] else -1

    def find(self, frame):
        """-> for each seat a box (x, y, w, h in look pixels) or None."""
        ms = (self.min_face, self.min_face)
        got = [[] for _ in self.cx]
        for b in self.front.detectMultiScale(frame, 1.1, 5, minSize=ms):
            i = self._seat(b)
            if i >= 0 and b[3] <= self.max_face:
                got[i].append(tuple(int(v) for v in b))
        if any(not g for g in got):
            w = frame.shape[1]
            extra = [tuple(int(v) for v in b) for b in self.side.detectMultiScale(frame, 1.1, 5, minSize=ms)]
            extra += [(w - int(b[0]) - int(b[2]), int(b[1]), int(b[2]), int(b[3])) for b in self.side.detectMultiScale(frame[:, ::-1].copy(), 1.1, 5, minSize=ms)]
            for b in extra:
                i = self._seat(b)
                if i >= 0 and not got[i] and b[3] <= self.max_face:
                    got[i].append(b)
        return [max(g, key=lambda b: b[2] * b[3]) if g else None for g in got]      # a collar or a headrest is always smaller


def clean_track(t, finds, usual_h=None):
    """Looks at one seat (a box's middle and height, or None) as a track with no holes: cx, cy, h for every look,
    and which looks were real. A false find is treated as not found: under 0.6 of the usual face height, or more
    than a face away sideways from the looks around it. Holes are filled from the looks either side."""
    import numpy as np
    t = np.asarray(t, dtype=float)
    v = np.array([f if f else [np.nan] * 3 for f in finds], dtype=float).reshape(len(t), 3)
    seen = ~np.isnan(v[:, 0])
    if seen.sum() >= 5:
        usual = float(np.median(v[seen, 2]))
        idx = np.nonzero(seen)[0]
        bad = np.zeros(len(t), dtype=bool)
        for j, i in enumerate(idx):
            around = float(np.median(v[idx[max(0, j - 2): j + 3], 0]))
            bad[i] = v[i, 2] < 0.6 * usual or v[i, 2] > 2.4 * usual or abs(v[i, 0] - around) > usual      # a face that leans in grows; a collar does not
        seen = seen & ~bad
    cols = []
    for i in range(3):
        col = v[:, i].copy()
        if seen.any():
            col[~seen] = np.interp(t[~seen], t[seen], col[seen])
        else:
            col[:] = np.nan
        cols.append(col)
    return cols[0], cols[1], cols[2], seen


def smooth_track(t, x, seen, sigma_s, hold):
    """A track made calm enough to steer a close-up by: each value is the weighted middle of the real looks around
    it (a bell sigma_s seconds wide), and then it only moves when it has drifted more than `hold` from where it
    was resting, so a head that is merely alive does not make the picture swim."""
    import numpy as np
    t, x = np.asarray(t, dtype=float), np.asarray(x, dtype=float)
    w_seen = np.where(np.asarray(seen, dtype=bool), 1.0, 0.25)
    out = np.empty(len(t))
    for i in range(len(t)):
        w = np.exp(-0.5 * ((t - t[i]) / sigma_s) ** 2) * w_seen
        out[i] = float((w * x).sum() / w.sum())
    if hold > 0 and len(out):
        rest = out[0]
        held = np.empty(len(out))
        for i in range(len(out)):
            if abs(out[i] - rest) > hold:
                rest = out[i] - math.copysign(hold, out[i] - rest)
            held[i] = rest
        out = held
        for i in range(len(t)):                           # the steps the hold makes are eased, not jumped
            w = np.exp(-0.5 * ((t - t[i]) / (sigma_s * 0.6)) ** 2)
            held[i] = float((w * out).sum() / w.sum())
        out = held
    return out


def look_at(ffmpeg, source, spans, seats, width, height, fps=FPS, find_every=FIND_EVERY, mouths=True, look_w=LOOK_W):
    """One pass over the stretches: where each face is, and (mouths) how busy each mouth is.
    -> {"zone", "k", "t" (finder looks), "finds" (per seat: box middle and height in PICTURE pixels, or None),
        "mt" (mouth looks), "act" (per seat), "faces" (True when the face finder was used)}.
    Without OpenCV the faces are taken to stay where the seats are (and that is said)."""
    import numpy as np
    zone = _zone(seats, width, height)
    use_finder = bool(_cascades())
    out = {"zone": zone, "t": [], "finds": [[] for _ in seats], "mt": [], "act": [[] for _ in seats], "faces": use_finder}
    for a, b in spans:
        finder = None
        carry = [None for _ in seats]                    # the last cleaned place of each face
        for t0, frames in _frames(ffmpeg, source, a, b, zone, fps, look_w):
            n, h, w = frames.shape
            k = w / float(zone[2])
            ft = t0 + np.arange(n) / float(fps)
            idx = list(range(0, n, find_every))
            ct = ft[idx]
            tracks = []
            if use_finder:
                if finder is None:
                    finder = _Finder(seats, zone, w, h)
                boxes = [finder.find(frames[i]) for i in idx]
            for s, seat in enumerate(seats):
                if use_finder:
                    finds = [[bx[s][0] + bx[s][2] / 2.0, bx[s][1] + bx[s][3] / 2.0, float(bx[s][3])] if bx[s] else None for bx in boxes]
                else:
                    finds = [None] * len(idx)
                for f, tt in zip(finds, ct):
                    out["finds"][s].append([round(zone[0] + f[0] / k, 1), round(zone[1] + f[1] / k, 1), round(f[2] / k, 1)] if f else None)
                cx, cy, fh, seen = clean_track(ct, finds)
                if not seen.any():
                    # nobody found in this minute: where the face was last, else where the seat is (the seat's box is
                    # the tighter box of the face finder built into Windows: a face is about 1.25 of it high)
                    if carry[s] is not None:
                        cx[:], cy[:], fh[:] = carry[s]
                    else:
                        cx[:] = (seat["x"] + seat["w"] / 2.0 - zone[0]) * k
                        cy[:] = (seat["y"] + seat["h"] / 2.0 - zone[1]) * k
                        fh[:] = 1.25 * seat["h"] * k
                else:
                    carry[s] = (float(cx[-1]), float(cy[-1]), float(fh[-1]))
                tracks.append((cx, cy, fh))
            out["t"].extend(float(v) for v in ct)
            if mouths and n >= 3:
                fr = frames.astype(np.int16)
                for s in range(len(seats)):
                    cx, cy, fh = (np.interp(ft, ct, col) for col in tracks[s])
                    mouth = _box_motion(fr, cx, cy + 0.30 * fh, np.maximum(6, 0.50 * fh), np.maximum(4, 0.26 * fh))
                    upper = _box_motion(fr, cx, cy - 0.18 * fh, np.maximum(6, 0.60 * fh), np.maximum(4, 0.26 * fh))
                    out["act"][s].append(np.maximum(0.0, mouth - upper))
                out["mt"].append(ft[1:])
    if mouths:
        import numpy as np
        kk = max(1, int(fps * 0.5))
        out["mt"] = np.concatenate(out["mt"]) if out["mt"] else np.zeros(0)
        out["act"] = [np.convolve(np.concatenate(v), np.ones(kk) / kk, mode="same") if v else np.zeros(0) for v in out["act"]]
    return out


def _box_motion(frames, x, y, bw, bh):
    """Mean change between consecutive looks inside a box that moves with the head."""
    import numpy as np
    n, h, w = frames.shape
    out = np.zeros(max(0, n - 1))
    for i in range(1, n):
        x0 = int(min(max(0, x[i] - bw[i] / 2), max(0, w - bw[i])))
        y0 = int(min(max(0, y[i] - bh[i] / 2), max(0, h - bh[i])))
        a = frames[i - 1, y0:y0 + int(bh[i]), x0:x0 + int(bw[i])]
        b = frames[i, y0:y0 + int(bh[i]), x0:x0 + int(bw[i])]
        out[i - 1] = np.abs(b - a).mean() if a.size else 0.0
    return out


# ---------------------------------------------------------------- the sound: voice prints

def _hz_to_mel(f):
    import numpy as np
    f = np.asarray(f, dtype=np.float64)
    return np.where(f >= 1000.0, 15.0 + np.log(np.maximum(f, 1e-9) / 1000.0) / (np.log(6.4) / 27.0), f / (200.0 / 3))


def _mel_to_hz(m):
    import numpy as np
    m = np.asarray(m, dtype=np.float64)
    return np.where(m >= 15.0, 1000.0 * np.exp((np.log(6.4) / 27.0) * (m - 15.0)), m * (200.0 / 3))


def mel_bank(n_mels=80, n_fft=512, rate=RATE):
    import numpy as np
    freqs = np.linspace(0, rate / 2.0, n_fft // 2 + 1)
    pts = _mel_to_hz(np.linspace(_hz_to_mel(0.0), _hz_to_mel(rate / 2.0), n_mels + 2))
    fb = np.zeros((n_mels, len(freqs)))
    for i in range(n_mels):
        lo, ce, hi = pts[i], pts[i + 1], pts[i + 2]
        fb[i] = np.maximum(0, np.minimum((freqs - lo) / (ce - lo), (hi - freqs) / (hi - ce))) * (2.0 / (hi - lo))
    return fb


def voice_features(x, bank):
    """What the speaker model listens to: 80 mel bands every hundredth of a second (25 ms windows), each band
    brought to the same level over the stretch. x: samples between -1 and 1. -> (80, frames), float32."""
    import numpy as np
    x = np.asarray(x, dtype=np.float64)
    n = 1 + (len(x) - 400) // 160
    fr = x[np.arange(400)[None, :] + 160 * np.arange(n)[:, None]]
    fr = np.concatenate([fr[:, :1] * 0.03, fr[:, 1:] - 0.97 * fr[:, :-1]], axis=1)
    win = 0.5 - 0.5 * np.cos(2 * np.pi * np.arange(400) / 399.0)
    spec = np.abs(np.fft.rfft(fr * win, n=512, axis=1)) ** 2
    mel = np.log(spec @ bank.T + 2.0 ** -24)
    mel = (mel - mel.mean(axis=0)) / (mel.std(axis=0, ddof=1) + 1e-5)
    return mel.T.astype(np.float32)


def _pcm(ffmpeg, source, a, b, audio=0):
    import numpy as np
    out = subprocess.run([ffmpeg, "-v", "error", "-ss", "%.3f" % a, "-t", "%.3f" % (b - a), "-i", str(source), "-vn", "-map", "0:a:%d" % audio,
                          "-ac", "1", "-ar", str(RATE), "-f", "s16le", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(out, dtype=np.int16)


def _overlap(a, b, spans):
    return sum(max(0.0, min(e, b) - max(s, a)) for s, e in spans)


def voice_prints(ffmpeg, source, spans, music, model_path, embed=None, audio=0):
    """{"t0", "t1", "loud", "music", "e"}: one voice print for each stretch of WIN_S seconds, every HOP_S, that
    has talk in it. "Has talk in it" is judged against ONE level for the whole recording. `music` is the share
    of each print's stretch during which a song plays. `embed` stands in for the model in the tests."""
    import numpy as np
    read = []
    for a, b in spans:
        pcm = _pcm(ffmpeg, source, a, b, audio)
        if len(pcm) < RATE * WIN_S:
            continue
        x = pcm.astype(np.float64)
        frame = int(RATE * 0.1)
        rms = np.sqrt(np.add.reduceat(x * x, np.arange(0, len(x) - frame + 1, frame)) / frame)
        read.append((a, pcm, rms))
    empty = {"t0": [], "t1": [], "loud": np.zeros(0), "music": np.zeros(0), "e": np.zeros((0, 192))}
    if not read:
        return empty
    usual = float(np.median([np.percentile(rms, 90) for _, _, rms in read])) or 1.0
    every = np.concatenate([rms for _, _, rms in read])
    gate = 0.1 * float(np.percentile(every[every <= 4.0 * usual], 90))
    wins = []
    for a, pcm, rms in read:
        n = int((len(pcm) / float(RATE) - WIN_S) / HOP_S) + 1
        for i in range(n):
            s = i * HOP_S
            part = rms[int(round(s / 0.1)): int(round((s + WIN_S) / 0.1))]
            if len(part) and float(np.mean(part > gate)) >= 0.5:           # talk for at least half of it
                wins.append((a + s, pcm[int(s * RATE): int((s + WIN_S) * RATE)], float(np.sqrt(np.mean(part ** 2)))))
    if not wins:
        return empty
    if embed is None:
        embed = _model_embed(model_path)
    es, keep = [], []
    for i, (t0, chunk, loud) in enumerate(wins):
        if len(chunk) < RATE:
            continue
        e = np.asarray(embed(chunk.astype(np.float64) / 32768.0), dtype=np.float64)
        norm = float(np.linalg.norm(e))
        if norm > 0:
            es.append(e / norm)
            keep.append(i)
    return {"t0": [wins[i][0] for i in keep], "t1": [wins[i][0] + WIN_S for i in keep], "loud": np.array([wins[i][2] for i in keep]),
            "music": np.array([_overlap(wins[i][0], wins[i][0] + WIN_S, music) / WIN_S for i in keep]), "e": np.array(es).reshape(len(keep), -1)}


def _model_embed(model_path):
    import numpy as np
    import onnxruntime as ort
    so = ort.SessionOptions()
    so.intra_op_num_threads = 2
    so.log_severity_level = 3
    sess = ort.InferenceSession(str(model_path), so, providers=["CPUExecutionProvider"])
    bank = mel_bank()
    names = [o.name for o in sess.get_outputs()]
    want = "embs" if "embs" in names else names[-1]

    def embed(x):
        f = voice_features(x, bank)[None]
        return sess.run([want], {"audio_signal": f, "length": np.array([f.shape[2]], dtype=np.int64)})[0][0]
    return embed


def _music(prints):
    """Which prints are music rather than talk: a song plays for half or more of the stretch, or the sound is far
    louder than talk (four times the talk level, provided such prints are a real group, 3% or more, and far
    louder as a group, six times). A shout can land there too; it is then simply not named."""
    import numpy as np
    loud = np.asarray(prints["loud"], dtype=float)
    n = len(loud)
    out = np.zeros(n, dtype=bool)
    if n >= 40:
        talk_level = float(np.median(loud[loud <= np.percentile(loud, 70)])) or 1.0
        hi = loud > 4.0 * talk_level
        if hi.mean() >= 0.03 and np.median(loud[hi]) > 6.0 * talk_level:
            out |= hi
    out |= np.asarray(prints["music"], dtype=float) >= 0.5
    return out


# ---------------------------------------------------------------- a blind sort (a filter, never the proof)

def two_voices(e, tries=12):
    """Sort voice prints into two groups (k-means on the sphere, the best of several starts)."""
    import numpy as np
    if len(e) < 8:
        return {"which": np.zeros(len(e), dtype=int), "lead": np.zeros(len(e)), "apart": 1.0}
    rng = np.random.default_rng(7)
    best = None
    for _ in range(tries):
        c = e[rng.choice(len(e), 2, replace=False)].copy()
        for _ in range(40):
            sim = e @ c.T
            which = sim.argmax(axis=1)
            new = np.array([e[which == k].mean(axis=0) if (which == k).any() else c[k] for k in (0, 1)])
            new /= np.linalg.norm(new, axis=1, keepdims=True) + 1e-9
            if np.allclose(new, c, atol=1e-6):
                break
            c = new
        sim = e @ c.T
        score = float(sim.max(axis=1).sum())
        if best is None or score > best[0]:
            best = (score, c, sim)
    _, c, sim = best
    return {"which": sim.argmax(axis=1), "lead": np.abs(sim[:, 0] - sim[:, 1]), "apart": float(c[0] @ c[1])}


# ---------------------------------------------------------------- the mouths teach the voices

def _mouths_per_print(prints, t, act):
    """For each voice print, each mouth's activity while it sounds, against that mouth's own lively level; NaN
    where the picture was not looked at."""
    import numpy as np
    t = np.asarray(t, dtype=float)
    order = np.argsort(t)
    t = t[order]
    a0, a1 = np.asarray(act[0], dtype=float)[order], np.asarray(act[1], dtype=float)[order]
    scale = [float(np.percentile(a, 95)) or 1.0 if len(a) else 1.0 for a in (a0, a1)]
    n = len(prints["t0"])
    L, R = np.full(n, np.nan), np.full(n, np.nan)
    for i in range(n):
        j0, j1 = np.searchsorted(t, prints["t0"][i]), np.searchsorted(t, prints["t1"][i])
        if j1 - j0 >= 4:
            L[i], R[i] = float(np.mean(a0[j0:j1])) / scale[0], float(np.mean(a1[j0:j1])) / scale[1]
    return L, R


def _direction(e, lean, use):
    """From the stretches where one mouth is plainly the busy one (the outer quarters of `lean` among `use`):
    each person's average voice print, and the line between them."""
    import numpy as np
    idx = np.nonzero(use & ~np.isnan(lean))[0]
    if len(idx) < 40:
        return None
    lo, hi = np.percentile(lean[idx], [25, 75])
    first, second = idx[lean[idx] >= hi], idx[lean[idx] <= lo]
    if len(first) < 8 or len(second) < 8:
        return None
    c0, c1 = e[first].mean(axis=0), e[second].mean(axis=0)
    return (c0 + c1) / 2, c0 - c1


def _held_out(e, lean, talk, block):
    """Learn the line from the even blocks of time and name the odd ones, and the other way round. -> (how many
    clear stretches the voice named the person with the busier mouth, out of how many)."""
    import numpy as np
    hits = total = 0
    for part in (0, 1):
        d = _direction(e, lean, talk & (block % 2 == part))
        test = np.nonzero(talk & (block % 2 != part) & ~np.isnan(lean))[0]
        if d is None or len(test) < 20:
            continue
        mid, line = d
        score = (e[test] - mid) @ line
        off = np.abs(lean[test] - np.median(lean[test]))
        clear = off >= np.percentile(off, 50)
        hits += int(np.sum((score[clear] > 0) == (lean[test][clear] > np.median(lean[test]))))
        total += int(clear.sum())
    return hits, total


def learn_voices(prints, t, act, need=100):
    """Whose voice is whose, for a whole recording. -> a model {"mid", "line", "spread", "first", "second" (each
    voice's centre), "agree", "chance", "chance_sd", "bar", "sure", "why"}. "first" is seat 1.

    The test that carries the trust: learned on every other block of time, the voice names the person with the
    busier mouth on the blocks between in `agree` of clear stretches. What chance gives is MEASURED: the same
    test with the mouths of each block set against the sound of another block (the mouths then teach nothing).
    The bar is three spreads of chance above chance, and never under 60%. Each mouth must also, by itself, be
    busier with its own voice than with the other. A block is a minute, or twenty seconds when there is less
    than ten minutes of talk."""
    import numpy as np
    e = np.asarray(prints["e"], dtype=np.float64)
    n = len(e)
    if n < 40:
        return {"sure": False, "agree": 0.0, "n": 0, "why": "too little talk to learn the voices from (%d stretches of a second and a half)" % n}
    music = _music(prints)
    L, R = _mouths_per_print(prints, t, act)
    lean = L - R
    talk = ~music
    t0 = np.asarray(prints["t0"], dtype=float)
    size = 60.0 if talk.sum() * HOP_S >= 600.0 else 20.0
    order = {b: i for i, b in enumerate(sorted(set((t0[talk] // size).astype(int).tolist())))}      # blocks with talk, in order
    block = np.array([order.get(int(v // size), -1) for v in t0])
    d = _direction(e, lean, talk)
    if d is None:
        return {"sure": False, "agree": 0.0, "n": 0, "why": "too little talk with the faces in view to learn the voices from"}
    hits, total = _held_out(e, lean, talk, block)
    agree = hits / float(total) if total else 0.0
    # chance: every block takes another block's mouths
    blocks = sorted(order.values())
    by_block = {b: np.nonzero(block == b)[0] for b in blocks}
    rolled = []
    for k in range(1, min(40, len(blocks) - 1) + 1):
        fake = np.full(len(lean), np.nan)
        for j, b in enumerate(blocks):
            src, dst = by_block[blocks[(j + k) % len(blocks)]], by_block[b]
            if len(src) and len(dst):
                fake[dst] = lean[src][np.round(np.linspace(0, len(src) - 1, len(dst))).astype(int)]
        h, m = _held_out(e, fake, talk, block)
        if m:
            rolled.append(h / float(m))
    chance = float(np.mean(rolled)) if rolled else 0.5
    chance_sd = float(np.std(rolled)) if len(rolled) >= 8 else 0.06
    bar = max(0.60, chance + 3.0 * chance_sd)
    mid, line = d
    score = (e - mid) @ line
    spread = float(np.std(score[talk])) or 1.0
    is0, is1 = talk & (score > CLEAR_SCORE * spread), talk & (score < -CLEAR_SCORE * spread)
    seen = ~np.isnan(lean)
    enough = bool((is0 & seen).sum() >= 10 and (is1 & seen).sum() >= 10)
    own0 = bool(enough and np.mean(L[is0 & seen]) > np.mean(L[is1 & seen]))
    own1 = bool(enough and np.mean(R[is1 & seen]) > np.mean(R[is0 & seen]))

    def centre(m):
        if not m.any():
            return None
        c = e[m].mean(axis=0)
        return (c / (np.linalg.norm(c) + 1e-9)).tolist()
    sure = bool(total >= need and agree >= bar and own0 and own1)
    why = ("on stretches it did not learn from, the voice named the person with the busier mouth %d%% of the time (%d stretches); "
           "chance on this recording is %d%% give or take %d%% (the bar is %d%%); each mouth is %s with its own voice; "
           "%d%% of the sound was set aside as music"
           % (round(agree * 100), total, round(chance * 100), round(chance_sd * 100), round(bar * 100),
              "busier" if own0 and own1 else "NOT busier", round(float(music.mean()) * 100)))
    if total < need:
        why += "; that is too few stretches to trust (%d are needed)" % need
    return {"mid": mid.tolist(), "line": line.tolist(), "spread": spread, "first": centre(is0), "second": centre(is1),
            "agree": round(agree, 3), "n": total, "chance": round(chance, 3), "chance_sd": round(chance_sd, 3), "bar": round(bar, 3),
            "own0": own0, "own1": own1, "sure": sure, "why": why}


def name_prints(prints, model):
    """Each voice print: which = 0 (seat 1) or 1 (seat 2), and lead = how clearly (0 = not to be named: music,
    or a sound that is far from BOTH voices and so is not a voice at all)."""
    import numpy as np
    e = np.asarray(prints["e"], dtype=np.float64)
    music = _music(prints)
    score = (e - np.asarray(model["mid"])) @ np.asarray(model["line"]) / model["spread"]
    lead = np.abs(score)
    lead[music] = 0.0
    other = np.zeros(len(e), dtype=bool)
    if model.get("first") and model.get("second"):
        near = np.maximum(e @ np.asarray(model["first"]), e @ np.asarray(model["second"]))
        other = near < FAR
        lead[other] = 0.0
    return {"which": np.where(score > 0, 0, 1), "lead": lead, "music": music, "other": other}


def blind_filter(prints, taught):
    """A second sort of the same prints with no mouths at all. Where it puts a clear stretch with the other
    voice's group, that stretch is left unnamed. It is a filter on single stretches, never the reason to trust."""
    import numpy as np
    lead = taught["lead"].copy()
    keep = np.nonzero(~taught["music"])[0]
    if len(keep) < 60:
        return lead
    v = two_voices(np.asarray(prints["e"], dtype=np.float64)[keep])
    which, clear = np.full(len(lead), -1), np.zeros(len(lead), dtype=bool)
    which[keep], clear[keep] = v["which"], v["lead"] >= CLEAR
    ok = clear & (lead >= CLEAR_SCORE)
    if ok.sum() < 60:
        return lead
    same = float(np.mean((which[ok] == 0) == (taught["which"][ok] == 0)))
    blind_first = which == (0 if same >= 0.5 else 1)
    lead[clear & (blind_first != (taught["which"] == 0))] = 0.0
    return lead


# ---------------------------------------------------------------- every half second: who

def slot_votes(prints, which, lead, a, b, clear=CLEAR_SCORE):
    """For the stretch a..b: for every half second, 0 or 1 (the seat the voice names), or -1, and how strongly."""
    import numpy as np
    n = int(math.ceil((b - a) / SLOT_S)) + 1
    slots = int(round(WIN_S / SLOT_S))
    votes, top = np.zeros((n, 2)), np.zeros(n)
    for i in range(len(prints["t0"])):
        if prints["t1"][i] <= a or prints["t0"][i] >= b or lead[i] < clear:
            continue
        j0 = int(round((prints["t0"][i] - a) / SLOT_S))
        lo, hi = max(0, j0), min(n, j0 + slots)
        if hi > lo:
            votes[lo:hi, int(which[i])] += lead[i]
            top[lo:hi] = np.maximum(top[lo:hi], lead[i])
    label = np.full(n, -1)
    for j in range(n):
        tot = votes[j].sum()
        if tot > 0 and abs(votes[j, 0] - votes[j, 1]) >= 0.25 * tot:
            label[j] = int(votes[j].argmax())
    return label, top


def slot_mouths(mt, act, a, b):
    """For the stretch a..b: for every half second, the seat whose mouth is clearly the busy one, or -1."""
    import numpy as np
    n = int(math.ceil((b - a) / SLOT_S)) + 1
    label = np.full(n, -1)
    mt = np.asarray(mt, dtype=float)
    if len(mt) < 4 or len(act) != 2:
        return label
    scale = [float(np.percentile(x, 95)) or 1.0 if len(x) else 1.0 for x in act]
    for j in range(n):
        j0, j1 = np.searchsorted(mt, a + j * SLOT_S - 0.25), np.searchsorted(mt, a + (j + 1) * SLOT_S + 0.25)
        if j1 - j0 < 3:
            continue
        m = [float(np.mean(act[s][j0:j1])) / scale[s] for s in (0, 1)]
        best = 0 if m[0] >= m[1] else 1
        if m[best] >= MOUTH_BUSY and m[best] >= MOUTH_RATIO * m[1 - best]:
            label[j] = best
    return label


def decide_slots(voice, top, mouth, in_music, voices_known=False):
    """One half second at a time: who, how it is known and how sure.
      the voice and the mouth say the same person            'voice and mouth'
      the voice names someone and the mouth is not clear     'voice'
      the voice is strong and the mouth says the other       'voice' (a mouth is right about two times in three)
      the voice is not strong and the mouth says the other   not told
      the voices could NOT be learned for this recording, a clear mouth, no song playing     'mouth'
      anything else                                          not told
    When the voices were learned, a half second the voice cannot name stays untold whatever the mouths do: on the
    trial recording the one line named wrongly was named by a mouth alone (a laugh, while the other person talked).
    How sure is a rough figure: the further a voice print sits from the middle between the two voices, the surer."""
    who, how, sure = [], [], []
    for j in range(len(voice)):
        v, m = int(voice[j]), int(mouth[j])
        p, h, c = -1, "", 0.0
        if v >= 0:
            c = min(0.95, 0.5 + 0.2 * float(top[j]))
            if m == v:
                p, h, c = v, "voice and mouth", min(0.98, c + 0.08)
            elif m < 0:
                p, h = v, "voice"
            elif float(top[j]) >= STRONG_SCORE:
                p, h, c = v, "voice", max(0.5, c - 0.12)
        elif m >= 0 and not in_music[j] and not voices_known:
            p, h, c = m, "mouth", 0.6
        who.append(p)
        how.append(h)
        sure.append(round(c, 2) if p >= 0 else 0.0)
    return who, how, sure


def turns_from(a, who, how, sure):
    """Stretches of one person talking, from the half seconds. An unclear moment, or a short word from the
    other person, between two stretches of one voice is that voice's (the shortest first, and only when the
    stretches around it are together longer than it is). -> [{"start", "end", "seat", "how", "sure"}]."""
    runs = []
    for j, p in enumerate(who):
        if runs and runs[-1][2] == p:
            runs[-1][1] = j + 1
        else:
            runs.append([j, j + 1, p])
    limit = int(round(BRIDGE / SLOT_S))
    while True:
        best = None
        for k in range(1, len(runs) - 1):
            mid, before, after = runs[k], runs[k - 1], runs[k + 1]
            size = mid[1] - mid[0]
            if (before[2] >= 0 and before[2] == after[2] and mid[2] != before[2] and size <= limit
                    and (before[1] - before[0]) + (after[1] - after[0]) > size and (best is None or size < best[1])):
                best = (k, size)
        if best is None:
            break
        k = best[0]
        runs[k - 1:k + 2] = [[runs[k - 1][0], runs[k + 1][1], runs[k - 1][2]]]
    out = []
    for j0, j1, p in runs:
        if p < 0 or (j1 - j0) * SLOT_S < MIN_TURN:
            continue
        mine = [j for j in range(j0, j1) if who[j] == p]
        hows = set(how[j] for j in mine)
        h = "voice and mouth" if "voice and mouth" in hows else ("voice" if "voice" in hows else "mouth")
        c = sum(sure[j] for j in mine) / float(len(mine)) if mine else 0.0
        out.append({"start": round(a + j0 * SLOT_S, 2), "end": round(a + j1 * SLOT_S, 2), "seat": p + 1, "how": h, "sure": round(c, 2)})
    return out


def name_word(s, e, a, who, how, sure):
    """One word (s..e seconds) from the half seconds of the stretch that starts at a. A word that lies across two
    people's half seconds is not told."""
    j0 = max(0, int(math.floor((s - a) / SLOT_S)))
    j1 = min(len(who), max(j0 + 1, int(math.ceil((e - a) / SLOT_S))))
    got = [j for j in range(j0, j1) if who[j] >= 0]
    if not got or len(set(who[j] for j in got)) > 1:
        return 0, "", 0.0
    hows = set(how[j] for j in got)
    h = "voice and mouth" if "voice and mouth" in hows else ("voice" if "voice" in hows else "mouth")
    return who[got[0]] + 1, h, round(sum(sure[j] for j in got) / len(got), 2)


def do_who(args, embed=None):
    job = json.loads(pathlib.Path(args.job).read_text(encoding="utf-8-sig"))
    seats = [dict((k, float(s[k])) for k in ("x", "y", "w", "h")) for s in job.get("seats", [])]
    seats.sort(key=lambda s: s["x"])
    spans = [(float(a), float(b)) for a, b in job.get("spans", []) if float(b) - float(a) >= 1.0]
    music = [(float(a), float(b)) for a, b in job.get("music", [])]
    words = [(float(w[0]), float(w[1])) for w in job.get("words", [])]
    res = {"told": False, "why": "", "voice": None, "words": [], "turns": [], "used": {}}
    if len(seats) != 2:
        res["why"] = "who speaks is worked out for two people on camera, and %d were found" % len(seats)
        return res
    if not spans:
        res["why"] = "no stretch of talk without a song under it was found to learn the voices from"
        return res
    if not _has("numpy"):
        res["why"] = "the Python on this PC has no numpy, which the working out needs"
        return res
    import numpy as np
    ffmpeg, source = job["ffmpeg"], job["recording"]
    width, height = int(job["width"]), int(job["height"])
    looked = look_at(ffmpeg, source, spans, seats, width, height)
    res["used"]["faces"] = ("the face finder that comes with OpenCV, twice a second, so the mouth is measured where the head is"
                            if looked["faces"] else "OpenCV is not on this PC, so each mouth was measured where the person usually sits")
    model_path = pathlib.Path(str(job.get("model") or ""))
    can_voice = embed is not None or (_has("onnxruntime") and model_path.is_file())
    model, prints, lead, taught = {"sure": False, "why": ""}, None, None, None
    if can_voice:
        prints = voice_prints(ffmpeg, source, spans, music, model_path, embed, int(job.get("audio", 0)))
        model = learn_voices(prints, looked["mt"], looked["act"], int(job.get("need", 100)))
        res["used"]["voice"] = "a speaker model already on this PC (%s), run here: %d voice prints" % (model_path.name or "given", len(prints["t0"]))
        if model.get("sure"):
            taught = name_prints(prints, model)
            lead = blind_filter(prints, taught)
    else:
        why = "the onnxruntime package is not installed" if not _has("onnxruntime") else "no voice model file was found on this PC"
        res["used"]["voice"] = "voices were not compared: " + why
        model["why"] = why
    res["voice"] = dict((k, model.get(k)) for k in ("sure", "agree", "n", "chance", "chance_sd", "bar", "own0", "own1", "why"))
    word_out = [[0, "", 0.0] for _ in words]
    turns, told_slots, all_slots = [], 0, 0
    for a, b in spans:
        n = int(math.ceil((b - a) / SLOT_S)) + 1
        if lead is not None:
            voice, top = slot_votes(prints, taught["which"], lead, a, b)
        else:
            voice, top = np.full(n, -1), np.zeros(n)
        mouth = slot_mouths(looked["mt"], looked["act"], a, b)
        in_music = [_overlap(a + j * SLOT_S, a + (j + 1) * SLOT_S, music) > 0.1 for j in range(n)]
        who, how, sure = decide_slots(voice, top, mouth, in_music, lead is not None)
        turns += turns_from(a, who, how, sure)
        told_slots += sum(1 for p in who if p >= 0)
        all_slots += n
        for i, (s, e) in enumerate(words):
            if s >= a - 0.05 and e <= b + 0.3 and (s + e) / 2.0 < b:
                word_out[i] = list(name_word(s, e, a, who, how, sure))
    res["words"] = word_out
    res["turns"] = turns
    named = sum(1 for w in word_out if w[0])
    in_talk = sum(1 for (s, e) in words if any(s >= a - 0.05 and (s + e) / 2.0 < b for a, b in spans))
    by_voice = sum(1 for w in word_out if w[0] and w[1] != "mouth")
    res["told"] = bool(named)
    res["counts"] = {"words": len(words), "wordsInTalk": in_talk, "named": named, "byVoice": by_voice, "byMouth": named - by_voice,
                     "halfSeconds": all_slots, "halfSecondsTold": told_slots, "turns": len(turns)}
    res["method"] = ("voice" if model.get("sure") else "mouth") if named else ""
    if model.get("sure"):
        res["why"] = ("The two voices were learned from this recording and told apart by a speaker model on this PC: " + model["why"]
                      + ". %d of %d words said with no song playing are given to a person (%d by voice, %d by the mouth alone); the rest are not told."
                      % (named, in_talk, by_voice, named - by_voice))
    else:
        res["why"] = ("The voices could not be trusted to tell the two people apart (" + (model.get("why") or "not worked out")
                      + "), so a word is given to a person only where that person's mouth clearly moved and the other's did not: "
                      "%d of %d words said with no song playing; the rest are not told." % (named, in_talk))
    return res


# ---------------------------------------------------------------- following a face through a clip

def do_track(args):
    job = json.loads(pathlib.Path(args.job).read_text(encoding="utf-8-sig"))
    seats = [dict((k, float(s[k])) for k in ("x", "y", "w", "h")) for s in job.get("seats", [])]
    res = {"ok": False, "why": "", "seats": []}
    if not seats:
        res["why"] = "nobody to follow"
        return res
    if not _has("numpy") or not _cascades():
        res["why"] = "the face finder (OpenCV for Python) is not on this PC"
        return res
    import numpy as np
    a, b = float(job.get("from", 0.0)), float(job["to"])
    fps = float(job.get("fps", 5))
    looked = look_at(job["ffmpeg"], job["video"], [(a, b)], seats, int(job["width"]), int(job["height"]), fps=fps, find_every=1, mouths=False)
    t = np.asarray(looked["t"], dtype=float)
    if len(t) < 3:
        res["why"] = "the clip could not be looked at"
        return res
    for s, seat in enumerate(seats):
        cx, cy, fh, seen = clean_track(t, looked["finds"][s])
        share = float(seen.mean())
        if seen.sum() < 3:
            res["seats"].append({"seen": round(share, 3), "t": [], "cx": [], "cy": [], "h": []})
            continue
        usual = float(np.median(fh[seen]))
        sx = smooth_track(t, cx, seen, 0.45, 0.06 * usual)
        sy = smooth_track(t, cy, seen, 0.45, 0.06 * usual)
        sh = smooth_track(t, fh, seen, 1.5, 0.0)
        res["seats"].append({"seen": round(share, 3), "t": [round(float(v) - a, 3) for v in t], "cx": [round(float(v), 1) for v in sx],
                             "cy": [round(float(v), 1) for v in sy], "h": [round(float(v), 1) for v in sh],
                             "raw": [f for f in looked["finds"][s]]})
    res["ok"] = any(s["t"] for s in res["seats"])
    res["by"] = "the face finder that comes with OpenCV, %g times a second, smoothed" % fps
    if not res["ok"]:
        res["why"] = "no face was found in the clip"
    return res


# ---------------------------------------------------------------- checks of the working out, on made-up numbers

def do_selftest(args):
    """Made-up voices and mouths with a known answer, so the rules can be checked with no recording, no model and
    no ffmpeg. -> {"checks": {name: True / False}}. The app's own tests read it."""
    import numpy as np
    rng = np.random.default_rng(11)
    out = {}

    def recording(n, related=True, shout=0):
        """n voice prints, two people taking turns of two to nine seconds; mouths that mostly go with the voice."""
        a, b = rng.normal(size=32), rng.normal(size=32)
        t0 = np.arange(n) * HOP_S
        ends = np.cumsum(rng.uniform(2.0, 9.0, size=n))            # when each turn ends

        def talker(t):
            return np.searchsorted(ends, t) % 2
        who = talker(t0)
        e = np.array([(a if w == 0 else b) + 0.6 * rng.normal(size=32) for w in who])
        e /= np.linalg.norm(e, axis=1, keepdims=True)
        mt = np.arange(int(n * HOP_S * FPS) + 16) / float(FPS)
        said = talker(mt) if related else (np.searchsorted(np.cumsum(rng.uniform(2.0, 9.0, size=n)), mt) % 2)
        right = rng.random(len(mt)) < 0.75                      # a mouth is right about three times in four here
        busy = np.where(right, said, 1 - said)
        act = [np.where(busy == s, 1.0, 0.15) + 0.05 * rng.random(len(mt)) for s in (0, 1)]
        loud = np.full(n, 400.0)
        if shout:
            loud[:shout] = 5000.0
        return {"t0": t0.tolist(), "t1": (t0 + WIN_S).tolist(), "loud": loud, "music": np.zeros(n), "e": e}, mt, act, who

    prints, mt, act, who = recording(400)
    model = learn_voices(prints, mt, act)
    out["voices that go with the mouths are learned and trusted"] = bool(model["sure"] and model["agree"] >= model["bar"])
    named = name_prints(prints, model)
    clear = named["lead"] >= CLEAR_SCORE
    out["and then nearly every clear stretch is given to the right person"] = bool(clear.sum() > 200 and np.mean(named["which"][clear] == who[clear]) >= 0.95)
    prints2, mt2, act2, _ = recording(400, related=False)
    out["mouths that say nothing about the voices are NOT trusted"] = not learn_voices(prints2, mt2, act2)["sure"]
    prints3, mt3, act3, _ = recording(30)
    out["too little talk is NOT trusted"] = not learn_voices(prints3, mt3, act3)["sure"]
    prints4, mt4, act4, _ = recording(400)
    prints4["music"][:] = 0.0
    prints4["music"][100:200] = 1.0
    out["a stretch where a song plays is never named by voice"] = bool(name_prints(prints4, learn_voices(prints4, mt4, act4))["lead"][100:200].max() == 0.0)
    # one half second at a time
    v, m = [0, 0, 0, -1, -1, 0, 1], [0, -1, 1, 1, 1, 1, -1]
    top = [1.0, 1.0, 0.8, 0.0, 0.0, 1.5, 0.9]
    music = [False, False, False, False, True, False, False]
    w1, h1, c1 = decide_slots(v, top, m, music, voices_known=True)
    out["voice and mouth agree, voice alone, a weak voice against a mouth, a strong voice against a mouth"] = (
        w1[0] == 0 and h1[0] == "voice and mouth" and w1[1] == 0 and h1[1] == "voice" and w1[2] == -1 and w1[5] == 0 and h1[5] == "voice" and w1[6] == 1)
    out["with the voices learned, a mouth alone names nobody"] = w1[3] == -1 and w1[4] == -1
    w2, h2, c2 = decide_slots(v, top, m, music, voices_known=False)
    out["with no voices, a clear mouth names the person, but never while a song plays"] = w2[3] == 1 and h2[3] == "mouth" and w2[4] == -1
    out["how sure is between a half and one, and nothing for not told"] = all(0.5 <= c <= 1.0 for c, p in zip(c1, w1) if p >= 0) and all(c == 0.0 for c, p in zip(c1, w1) if p < 0)
    who3, how3, sure3 = [0, 0, 1, 1, -1, -1], ["voice"] * 6, [0.7] * 6
    out["a word that lies across two people is not told; a word inside one person's time is theirs"] = (
        name_word(0.8, 1.2, 0.0, who3, how3, sure3)[0] == 0 and name_word(0.1, 0.4, 0.0, who3, how3, sure3)[0] == 1 and name_word(1.1, 1.4, 0.0, who3, how3, sure3)[0] == 2 and name_word(2.1, 2.4, 0.0, who3, how3, sure3)[0] == 0)
    t4 = turns_from(10.0, [0] * 6 + [-1] + [0] * 5 + [1] + [-1] * 4 + [1] * 5, ["voice"] * 22, [0.7] * 22)
    out["turns: a short unclear moment inside one voice is that voice's, and a single half second is no turn"] = (
        len(t4) == 2 and t4[0]["seat"] == 1 and t4[0]["start"] == 10.0 and t4[0]["end"] == 16.0 and t4[1]["seat"] == 2 and t4[1]["start"] == 18.5)
    # following a face
    tt = np.arange(60) / 5.0
    finds = [[500.0 + (0 if i < 30 else 120.0), 400.0, 300.0] for i in range(60)]
    finds[10] = [900.0, 400.0, 120.0]            # a collar taken for a face
    finds[20] = None
    cx, cy, fh, seen = clean_track(tt, finds)
    out["a false find is dropped and a hole is filled from the looks either side"] = bool(not seen[10] and not seen[20] and abs(cx[10] - 500.0) < 1 and abs(cx[20] - 500.0) < 1)
    jit = np.array([f[0] if f else 500.0 for f in finds]) + rng.normal(0, 3.0, 60)
    jit[10] = 500.0
    sm = smooth_track(tt, jit, seen, 0.45, 18.0)
    out["a head that is merely alive does not move the picture; a lean does, without a jump"] = bool(
        np.ptp(sm[:22]) < 1.0 and sm[-1] - sm[0] > 80.0 and np.abs(np.diff(sm)).max() < 30.0)
    f = voice_features(rng.normal(size=RATE * 2) * 0.1, mel_bank())
    out["what the speaker model listens to is 80 bands, every hundredth of a second, with no bad number in it"] = bool(f.shape[0] == 80 and 190 <= f.shape[1] <= 200 and np.isfinite(f).all())
    return {"checks": out}


def main():
    ap = argparse.ArgumentParser(description="Clip Studio: who is speaking, and following a face")
    sub = ap.add_subparsers(dest="what", required=True)
    c = sub.add_parser("check"); c.add_argument("--out", required=True); c.add_argument("--model", default="")
    w = sub.add_parser("who"); w.add_argument("--job", required=True); w.add_argument("--out", required=True)
    t = sub.add_parser("track"); t.add_argument("--job", required=True); t.add_argument("--out", required=True)
    s = sub.add_parser("selftest"); s.add_argument("--out", required=True)
    args = ap.parse_args()
    try:
        result = {"check": do_check, "who": do_who, "track": do_track, "selftest": do_selftest}[args.what](args)
    except Exception as e:     # the caller reads the reason from the file, in plain words
        result = {"error": "%s: %s" % (type(e).__name__, str(e)[:400])}
    pathlib.Path(args.out).write_text(json.dumps(result, ensure_ascii=True), encoding="ascii")
    return 0 if not result.get("error") else 2


if __name__ == "__main__":
    sys.exit(main())
