#!/usr/bin/env python
"""
Clip Studio's helper for understanding a recording. Understand-Recording.ps1 is the only caller.

It does the two things Windows PowerShell cannot do by itself, and only with what is ALREADY on the PC.
Nothing is ever downloaded or installed from here: a speech model that is not on the disk is reported
as missing, never fetched.

    python understand.py check --out result.json
        What this PC has: which ears, which speech models, whether a song can be named by its sound.
        Imports nothing heavy, so it answers in well under a second.

    python understand.py words --wav sound.wav --out words.json [--ear auto|parakeet|whisper] [--model small.en]
        Every word heard in sound.wav (16 kHz, one channel, made by the caller with ffmpeg), each with
        its start and end in seconds from the start of the file.
        Ears, best first:
          parakeet  the Parakeet ear inside the HyperFrames kit, run with node from npm's own cache.
                    Only used when it is already there.
          whisper   faster-whisper, with a model already in the Hugging Face cache on this PC.
        No hint words are ever given to either ear: a hint comes back as if it had been said.

    python understand.py identify --job job.json --out names.json
        Names songs by their sound, the way a phone app does. job.json is
        {"songs": [{"id": 1, "wavs": ["a.wav", "b.wav"]}]}: short pieces of one song (44.1 kHz, one channel).
        Each piece is sent to Shazam's recognition service until one is recognised. THIS IS THE ONLY
        THING THAT LEAVES THE PC, and only when the caller asks for it. A song that is not recognised
        gets no name: a name is never guessed.

Needs: Python 3.9 or newer. See requirements.txt beside this file for the optional packages.
Where this came from: the hearing and naming parts of our own reaction clipper (words.py, identify.py),
brought into the app's folder so a PC without that clipper can still run them.
Plain ASCII source.
"""
import argparse
import importlib.util
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import wave

WHISPER_MODELS = ("small.en", "medium.en", "base.en", "small", "base", "large-v3")   # tried in this order
PART_S, OVERLAP_S = 300.0, 4.0     # Parakeet hears five minutes at a time
THREADS = max(2, (os.cpu_count() or 4) // 2)      # half the PC: this runs beside the creator's own work
TIMEOUT_S = 900


def _has(module):
    try:
        return importlib.util.find_spec(module) is not None
    except (ImportError, ValueError):
        return False


def _run(cmd, timeout):
    """Run a program to its end, or end it and everything it started when the time is up.
    -> (exit code or None for timed out, stdout, stderr)."""
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, encoding="utf-8", errors="replace")
    try:
        out, err = proc.communicate(timeout=timeout)
        return proc.returncode, out, err
    except subprocess.TimeoutExpired:
        if os.name == "nt":
            subprocess.run(["taskkill", "/F", "/T", "/PID", str(proc.pid)], capture_output=True)
        else:
            proc.kill()
        try:
            proc.communicate(timeout=10)
        except subprocess.TimeoutExpired:
            pass
        return None, "", ""


# ---------- which speech models are already on this PC ----------
def whisper_models_here():
    """Names of the faster-whisper models already in the Hugging Face cache (nothing is fetched)."""
    roots = []
    if os.environ.get("HF_HUB_CACHE"):
        roots.append(pathlib.Path(os.environ["HF_HUB_CACHE"]))
    if os.environ.get("HF_HOME"):
        roots.append(pathlib.Path(os.environ["HF_HOME"]) / "hub")
    roots.append(pathlib.Path.home() / ".cache" / "huggingface" / "hub")
    found = []
    for root in roots:
        for name in WHISPER_MODELS:
            snaps = root / ("models--Systran--faster-whisper-" + name) / "snapshots"
            try:
                ok = any((s / "model.bin").is_file() for s in snaps.iterdir())
            except OSError:
                ok = False
            if ok and name not in found:
                found.append(name)
    return found


def parakeet(ask=True):
    """[node, HyperFrames' program file, "transcribe"], or [] when it is not on this PC or does not answer.
    The program is looked for where npm keeps what npx has run (and where a global install would be),
    newest version first. Nothing is fetched and nobody asks the registry."""
    node = shutil.which("node")
    if not node:
        return []
    roots = [pathlib.Path(os.environ.get("LOCALAPPDATA", "")) / "npm-cache" / "_npx",
             pathlib.Path(os.environ.get("APPDATA", "")) / "npm", pathlib.Path.home() / ".npm" / "_npx"]
    found = []
    for root in roots:
        try:
            pkgs = list(root.glob("*/node_modules/hyperframes/package.json")) + list(root.glob("node_modules/hyperframes/package.json"))
        except OSError:
            continue
        for pkg in pkgs:
            try:
                meta = json.loads(pkg.read_text(encoding="utf-8"))
                rel = meta["bin"]["hyperframes"] if isinstance(meta.get("bin"), dict) else meta["bin"]
                version = tuple(int(x) for x in re.findall(r"\d+", str(meta.get("version", "0")))[:3])
                if (pkg.parent / rel).is_file():
                    found.append((version, pkg.parent / rel))
            except (OSError, ValueError, KeyError, TypeError):
                continue
    for _, program in sorted(found, reverse=True):
        if not ask:
            return [node, str(program), "transcribe"]
        code, _, _ = _run([node, str(program), "--version"], 60)
        if code == 0:
            return [node, str(program), "transcribe"]
    return []


def do_check(args):
    models = whisper_models_here() if _has("faster_whisper") else []
    out = {
        "python": "%d.%d.%d" % sys.version_info[:3],
        "whisper": bool(models),
        "whisperPackage": _has("faster_whisper"),
        "whisperModels": models,
        "parakeet": bool(parakeet(ask=False)),
        "songBySound": _has("shazamio"),
    }
    return out


# ---------- words ----------
def _wav_len(path):
    with wave.open(str(path), "rb") as w:
        return w.getnframes() / float(w.getframerate())


def _wav_part(src, a, b, out):
    """Seconds a to b of a wav file, written as its own wav (no other program needed)."""
    with wave.open(str(src), "rb") as w:
        rate = w.getframerate()
        w.setpos(max(0, min(w.getnframes(), int(a * rate))))
        frames = w.readframes(max(0, int((b - a) * rate)))
        with wave.open(str(out), "wb") as o:
            o.setnchannels(w.getnchannels()); o.setsampwidth(w.getsampwidth()); o.setframerate(rate)
            o.writeframes(frames)


def _join(out, new, at):
    """Put the next part's words after what is kept. The two hearings of the four seconds they share do
    not time a word alike, so a fixed instant would say a word twice or lose it: the join is put in the
    longest pause the earlier part heard there, and a first word that is the last kept word heard again
    is dropped."""
    shared = [w for w in out if w["start"] >= at]
    edges = [at] + [t for w in shared for t in (w["start"], w["end"])] + [at + OVERLAP_S]
    gaps = [(edges[i + 1] - edges[i], (edges[i] + edges[i + 1]) / 2) for i in range(0, len(edges) - 1, 2)]
    boundary = max(gaps)[1] if gaps else at + OVERLAP_S / 2
    kept = [w for w in out if (w["start"] + w["end"]) / 2 < boundary]
    later = [w for w in new if (w["start"] + w["end"]) / 2 >= boundary]
    norm = lambda t: re.sub(r"[^a-z0-9']", "", t.lower())
    if kept and later and norm(later[0]["text"]) == norm(kept[-1]["text"]) and later[0]["start"] < kept[-1]["end"] + 0.15:
        later = later[1:]
    return kept + later


def hear_parakeet(cmd, wav, total):
    """Every word in the file. Long files are heard in parts of five minutes that overlap by four seconds."""
    out, at = [], 0.0
    while at < total - 0.5:
        end = min(total, at + PART_S)
        with tempfile.TemporaryDirectory(prefix="words_", ignore_cleanup_errors=True) as td:
            part = pathlib.Path(td) / "a.wav"
            _wav_part(wav, at, end, part)
            code, stdout, _ = _run(cmd + [str(part), "--engine", "parakeet", "--json", "-d", td], TIMEOUT_S)
            tr = pathlib.Path(td) / "transcript.json"
            if code != 0 or not tr.is_file():
                why = "no answer in %d s" % TIMEOUT_S if code is None else ""
                for line in reversed(stdout.splitlines()):
                    try:
                        why = why or str(json.loads(line).get("error") or "")
                    except (ValueError, AttributeError):
                        pass
                raise RuntimeError("Parakeet did not answer for %d to %d s: %s" % (at, end, why or "it gave no reason"))
            got = json.loads(tr.read_text(encoding="utf-8"))
        new = [{"start": round(at + float(w["start"]), 3), "end": round(max(at + float(w["end"]), at + float(w["start"]) + 0.02), 3),
                "text": str(w["text"]).strip()} for w in got if str(w.get("text", "")).strip()]
        new.sort(key=lambda w: w["start"])
        out = _join(out, new, at) if at > 0 else new
        if end >= total:
            break
        at = end - OVERLAP_S
    return out


def hear_whisper(wav, name):
    """The same from faster-whisper, with a model that is already on this PC (local_files_only: never fetched)."""
    from faster_whisper import WhisperModel
    model = WhisperModel(name, device="cpu", compute_type="int8", cpu_threads=THREADS, local_files_only=True)
    lang = "en" if name.endswith(".en") else None
    segments, _ = model.transcribe(str(wav), language=lang, word_timestamps=True, vad_filter=True,
                                   vad_parameters=dict(min_silence_duration_ms=500), condition_on_previous_text=False)
    return [{"start": round(w.start, 3), "end": round(w.end, 3), "text": w.word.strip()}
            for s in segments for w in (s.words or []) if w.word.strip()]


def do_words(args):
    wav = pathlib.Path(args.wav)
    total = _wav_len(wav)
    tried = []
    if args.ear in ("auto", "parakeet"):
        cmd = parakeet()
        if cmd:
            try:
                return {"ear": "parakeet", "words": hear_parakeet(cmd, wav, total), "seconds": round(total, 2), "tried": tried}
            except (RuntimeError, OSError, ValueError) as e:
                tried.append("parakeet: %s" % e)
        else:
            tried.append("parakeet: not on this PC")
        if args.ear == "parakeet":
            return {"ear": "", "words": [], "seconds": round(total, 2), "tried": tried, "error": "; ".join(tried)}
    if not _has("faster_whisper"):
        tried.append("whisper: the faster-whisper package is not installed")
        return {"ear": "", "words": [], "seconds": round(total, 2), "tried": tried, "error": "; ".join(tried)}
    here = whisper_models_here()
    name = args.model if args.model in here else (here[0] if here else "")
    if not name:
        tried.append("whisper: no speech model is on this PC (none is fetched from here)")
        return {"ear": "", "words": [], "seconds": round(total, 2), "tried": tried, "error": "; ".join(tried)}
    return {"ear": "whisper " + name, "words": hear_whisper(wav, name), "seconds": round(total, 2), "tried": tried}


# ---------- naming a song by its sound ----------
def do_identify(args):
    job = json.loads(pathlib.Path(args.job).read_text(encoding="utf-8-sig"))
    if not _has("shazamio"):
        return {"songs": [], "error": "the shazamio package is not installed"}
    import asyncio
    from shazamio import Shazam

    async def one(shazam, wav):
        out = await shazam.recognize(str(wav))
        track = (out or {}).get("track") or {}
        if not track:
            return None
        return {"title": track.get("title"), "artist": track.get("subtitle"), "url": track.get("url")}

    async def all_of_them():
        shazam = Shazam()
        results = []
        for song in job.get("songs", []):
            found, why, asked = None, "", 0
            for wav in song.get("wavs", []):
                asked += 1
                try:
                    found = await asyncio.wait_for(one(shazam, wav), timeout=45)
                except Exception as e:      # no network, the service is down, a piece it cannot read
                    why = "%s: %s" % (type(e).__name__, str(e)[:160])
                    found = None
                if found:
                    break
            results.append({"id": song.get("id"), "found": found, "asked": asked, "problem": why if not found else ""})
        return results

    return {"songs": asyncio.run(all_of_them())}


def main():
    ap = argparse.ArgumentParser(description="Clip Studio: understanding helper")
    sub = ap.add_subparsers(dest="what", required=True)
    c = sub.add_parser("check"); c.add_argument("--out", required=True)
    w = sub.add_parser("words"); w.add_argument("--wav", required=True); w.add_argument("--out", required=True)
    w.add_argument("--ear", choices=("auto", "parakeet", "whisper"), default="auto"); w.add_argument("--model", default="small.en")
    i = sub.add_parser("identify"); i.add_argument("--job", required=True); i.add_argument("--out", required=True)
    args = ap.parse_args()
    try:
        result = {"check": do_check, "words": do_words, "identify": do_identify}[args.what](args)
    except Exception as e:     # the caller reads the reason from the file, in plain words
        result = {"error": "%s: %s" % (type(e).__name__, str(e)[:400])}
    pathlib.Path(args.out).write_text(json.dumps(result, ensure_ascii=True), encoding="ascii")
    return 0 if not result.get("error") else 2


if __name__ == "__main__":
    sys.exit(main())
