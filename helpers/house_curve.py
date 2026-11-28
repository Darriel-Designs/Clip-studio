# house_curve.py - writes the HOUSE FILM CURVE as a 1D LUT (.cube) for Resolve (R4), from the same formula and numbers as the ffmpeg finisher.
#
# The finisher (finish.ps1, W-0572/W-0583) puts the curve on luma with ffmpeg's lutyuv:
#     x = clip((Y - 16) / 219, 0, 1)
#     Y' = 16.5 + 219 * (LIFT + (TOP - LIFT) * (x - S * sin(2*pi*x) / (2*pi)))
# (the 0.5 there only rounds, because lutyuv keeps the integer part). In Resolve's own 0..1 scale (0 = video black 16, 1 = video white 235) that is
#     y = LIFT + (TOP - LIFT) * (x - S * sin(2*pi*x) / (2*pi))
# with the house numbers CURVE_S 0.20, CURVE_LIFT 0.02, CURVE_TOP 0.97 (finish_settings.env). A .cube applies the curve to red, green and blue alike;
# the finisher applies it to luma only, so saturated colours come out slightly different (see Finish\README.txt).
#
#   python house_curve.py                         writes Finish\house-film-curve.cube beside the app with the house numbers
#   python house_curve.py --settings <env file>   takes CURVE_S, CURVE_LIFT, CURVE_TOP from a finish_settings.env instead
#   python house_curve.py --out <file> --size N   another file, N points (default 1024)
# It prints one line of JSON: {"ok": true, "file": ..., "size": ..., "s": ..., "lift": ..., "top": ...}. Python 3.6+, standard library only.
import json
import math
import os
import sys

HOUSE = {"CURVE_S": 0.20, "CURVE_LIFT": 0.02, "CURVE_TOP": 0.97}


def curve(x, s, lift, top):
    x = min(1.0, max(0.0, x))
    return lift + (top - lift) * (x - s * math.sin(2.0 * math.pi * x) / (2.0 * math.pi))


def read_settings(path):
    got = dict(HOUSE)
    with open(path, "r", encoding="utf-8-sig") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            k = k.strip()
            if k in got:
                got[k] = float(v.split("#", 1)[0].strip())
    return got


def cube_text(size, s, lift, top):
    lines = [
        "# House film curve (Clip Studio R4): the ffmpeg finisher's film curve as a 1D LUT for DaVinci Resolve.",
        "# y = LIFT + (TOP - LIFT) * (x - S * sin(2*pi*x) / (2*pi)), S %s, LIFT %s, TOP %s (finish_settings.env). Made by helpers\\house_curve.py; do not edit by hand." % (repr(s), repr(lift), repr(top)),
        'TITLE "House film curve"',
        "LUT_1D_SIZE %d" % size,
        "DOMAIN_MIN 0.0 0.0 0.0",
        "DOMAIN_MAX 1.0 1.0 1.0",
    ]
    for i in range(size):
        v = "%.8f" % curve(i / float(size - 1), s, lift, top)
        lines.append("%s %s %s" % (v, v, v))
    return "\r\n".join(lines) + "\r\n"


def main(argv):
    here = os.path.dirname(os.path.abspath(__file__))
    out = os.path.join(os.path.dirname(here), "Finish", "house-film-curve.cube")
    size = 1024
    nums = dict(HOUSE)
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--settings" and i + 1 < len(argv):
            nums = read_settings(argv[i + 1]); i += 2
        elif a == "--out" and i + 1 < len(argv):
            out = argv[i + 1]; i += 2
        elif a == "--size" and i + 1 < len(argv):
            size = int(argv[i + 1]); i += 2
        else:
            print(json.dumps({"ok": False, "why": "unknown argument %s" % a}))
            return 2
    if size < 2 or size > 65536:
        print(json.dumps({"ok": False, "why": "the size must be 2 to 65536"}))
        return 2
    d = os.path.dirname(os.path.abspath(out))
    if not os.path.isdir(d):
        os.makedirs(d)
    with open(out, "w", encoding="ascii", newline="") as f:
        f.write(cube_text(size, nums["CURVE_S"], nums["CURVE_LIFT"], nums["CURVE_TOP"]))
    print(json.dumps({"ok": True, "file": out, "size": size, "s": nums["CURVE_S"], "lift": nums["CURVE_LIFT"], "top": nums["CURVE_TOP"]}))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
