# resolve_import.py <timeline file> <name>
#     Asks a DaVinci Resolve that is ALREADY OPEN to add one timeline file to the project that is open in it.
# resolve_import.py --build <plan.json>
#     Asks an open Resolve to BUILD a clip's timeline plan (Resolve-Build.ps1, machine round 2): the project (one per recording), a new timeline
#     ("<title> v<N>", the next free N), the pieces on the original recording at their true in and out, each piece's layout as Resolve's own
#     transform values, the sound at the record's level, the tracks, the markers, the subtitles. The same plan Write-ClipTimelineFcpxml writes as a file.
# resolve_import.py --notes <timeline name>
#     Reads the markers of that timeline (Timeline.GetMarkers) so they can become notes in the clip's record. The plan's own markers are left out.
# resolve_import.py --fake-build <plan.json> <out.json>     the tests: the same build against a STAND-IN Resolve that records every call
# resolve_import.py --fake-notes <markers.json> <timeline name>
#
# It never starts Resolve, never closes it, never changes a setting of Resolve itself, never saves or deletes a project, and sends nothing anywhere: it talks only
# to the Resolve on this PC. --build creates ONE project (when the recording has none yet) and ONE new timeline; it never changes a timeline that was there.
# It prints one line of JSON:
#   {"ok": true, "project": "...", "timeline": "..."}
#   {"ok": false, "why": "no-answer" | "no-project" | "refused" | "<what went wrong>"}
# The scripting API has no way to set keyframes in the Inspector, so what the file way carries as VOLUME POINTS (a swear he says) is here a red marker at the
# word's own time ("MUTE") and the clip's level; the live check says so.
# Run by Clip Studio (Resolve-Timeline.ps1, Resolve-Build.ps1) with the Python that comes with Resolve, or any Python 3.6+.
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import resolve_finish  # the house finish, applied inside Resolve (R4)

PLAN_MARK = "clipstudio:plan"


def say(o, code):
    print(json.dumps(o))
    return code


def default_paths(platform=None):
    """Where Resolve's scripting part is when RESOLVE_SCRIPT_API / RESOLVE_SCRIPT_LIB are not set: (api folder, fusionscript library).
    Blackmagic's own paths, from the Scripting README that ships with Resolve (Windows and macOS). The Mac ones are NOT looked up on a Mac."""
    platform = platform or sys.platform
    if platform == "darwin":
        return ("/Library/Application Support/Blackmagic Design/DaVinci Resolve/Developer/Scripting",
                "/Applications/DaVinci Resolve/DaVinci Resolve.app/Contents/Libraries/Fusion/fusionscript.so")
    return (os.path.join(os.environ.get("PROGRAMDATA", r"C:\ProgramData"), "Blackmagic Design", "DaVinci Resolve", "Support", "Developer", "Scripting"),
            r"C:\Program Files\Blackmagic Design\DaVinci Resolve\fusionscript.dll")


def load_api():
    try:
        import DaVinciResolveScript as dvr
        return dvr
    except ImportError:
        pass
    api_default, lib_default = default_paths()
    api = os.environ.get("RESOLVE_SCRIPT_API") or api_default
    os.environ.setdefault("RESOLVE_SCRIPT_API", api)
    os.environ.setdefault("RESOLVE_SCRIPT_LIB", lib_default)
    sys.path.append(os.path.join(api, "Modules"))
    import DaVinciResolveScript as dvr
    return dvr


def open_resolve():
    """The open Resolve, or (None, the answer to print).
    TESTS ONLY: CLIP_RESOLVE_FAKE names a state file; then the stand-in Resolve below answers (every call written to <state>.calls.json) and Resolve's own
    scripting part is never loaded, so a Resolve that is open on the machine is never reached. A named file that is not there is refused, never the real one."""
    fake = os.environ.get("CLIP_RESOLVE_FAKE")
    if fake:
        if not os.path.isfile(fake):
            return None, ({"ok": False, "why": "the stand-in Resolve's state file is not there"}, 3)
        with open(fake, "r", encoding="utf-8-sig") as f:
            state = json.load(f)
        return FakeResolve(state, fake + ".calls.json"), None
    try:
        dvr = load_api()
    except Exception as e:  # the scripting files are missing or do not load
        return None, ({"ok": False, "why": "the part of Resolve that lets another app in could not be loaded (%s)" % e}, 3)
    resolve = dvr.scriptapp("Resolve")
    if not resolve:
        return None, ({"ok": False, "why": "no-answer"}, 3)
    return resolve, None


# ---------------------------------------------------------------- the stand-in Resolve (tests only)
class Recorder(object):
    """Answers every call a build makes and writes each one down: (object, method, arguments)."""

    def __init__(self, calls, kind, state):
        self._calls = calls
        self._kind = kind
        self._state = state

    def __getattr__(self, name):
        if name.startswith("_"):
            raise AttributeError(name)

        def call(*args):
            self._calls.append([self._kind, name, _plain(args)])
            return self._answer(name, args)
        return call

    def _answer(self, name, args):
        st = self._state
        k = self._kind
        if k == "resolve" and name == "GetProjectManager":
            return Recorder(self._calls, "pm", st)
        if k == "pm":
            if name == "GetCurrentProject":
                return Recorder(self._calls, "project", st) if st.get("current") else None
            if name == "GetProjectListInCurrentFolder":
                return list(st.get("projects", []))
            if name in ("CreateProject", "LoadProject"):
                st["current"] = args[0]
                return Recorder(self._calls, "project", st)
        if k == "project":
            if name == "GetName":
                return st.get("current", "")
            if name == "GetTimelineCount":
                return len(st.get("timelines", []))
            if name == "GetTimelineByIndex":
                return Recorder(self._calls, "tl:" + st["timelines"][args[0] - 1], st)
            if name == "GetMediaPool":
                return Recorder(self._calls, "pool", st)
            if name == "SetCurrentTimeline":
                return True
        if k == "pool":
            if name == "GetRootFolder":
                return Recorder(self._calls, "folder", st)
            if name == "ImportMedia":
                out = []
                for ci in args[0]:
                    p = ci["FilePath"] if isinstance(ci, dict) else ci
                    out.append(Recorder(self._calls, "mpi:" + p, st))
                return out
            if name == "CreateEmptyTimeline":
                st.setdefault("timelines", []).append(args[0])
                st["tl"] = {"name": args[0], "tracks": {"video": 1, "audio": 1, "subtitle": 0}, "markers": {}}
                return Recorder(self._calls, "tl:" + args[0], st)
            if name == "AppendToTimeline":
                out = []
                for ci in args[0]:
                    out.append(Recorder(self._calls, "item", st))
                return out
        if k == "folder" and name == "GetClipList":
            return []
        if k.startswith("mpi:"):
            if name == "GetClipProperty":
                return k[4:]
            if name == "GetName":
                return os.path.basename(k[4:])
        if k.startswith("tl:"):
            tl = st.get("tl", {"tracks": {"video": 1, "audio": 1, "subtitle": 0}, "markers": {}})
            if name == "GetName":
                return k[3:]
            if name == "GetStartFrame":
                return int(st.get("startFrame", 0))
            if name == "GetTrackCount":
                return tl["tracks"].get(args[0], 0)
            if name == "AddTrack":
                tl["tracks"][args[0]] = tl["tracks"].get(args[0], 0) + 1
                return True
            if name in ("SetTrackName", "SetSettings", "AddMarker"):
                return True
            if name == "GetSetting":
                return str(st.get("fps", 30))
            if name == "GetMarkers":
                return dict((int(a), b) for a, b in st.get("markers", {}).items())
        if k == "item" and name in ("SetProperties", "SetName"):
            return True
        if k.startswith("tl:") and name == "GetNodeGraph":
            # the timeline's node graph: the finish's own stand-in (resolve_finish.FakeGraph), set up by the state file's "finishSpec"
            if "_finishTl" not in st:
                st["_finishTl"] = resolve_finish.FakeOwner("timeline", st.get("finishSpec") or {}, self._calls)
            return resolve_finish.FakeGraph(st["_finishTl"], self._calls, "timeline")
        return True


class FakeResolve(Recorder):
    """The stand-in Resolve for CLIP_RESOLVE_FAKE: a Recorder that writes its calls down after every one, so the test reads them whatever the helper prints."""

    def __init__(self, state, calls_file):
        Recorder.__init__(self, [], "resolve", state)
        self._file = calls_file
        state.setdefault("projects", [])
        state.setdefault("timelines", [])


def save_fake_calls(resolve):
    if isinstance(resolve, FakeResolve):
        with open(resolve._file, "w", encoding="utf-8") as f:
            json.dump({"calls": resolve._calls, "current": resolve._state.get("current")}, f)


def _plain(o):
    """Arguments as plain JSON (a media pool item becomes its file path)."""
    if isinstance(o, Recorder):
        return o._kind
    if isinstance(o, dict):
        return dict((str(a), _plain(b)) for a, b in o.items())
    if isinstance(o, (list, tuple)):
        return [_plain(x) for x in o]
    return o


# ---------------------------------------------------------------- building a plan
def item_properties(tr):
    """A plan item's transform as TimelineItem.SetProperties values, or None when the layout is not mapped."""
    if not tr or not tr.get("mapped"):
        return None
    return {
        "CroppingEnabled": True, "CropLeft": tr["cropL"], "CropRight": tr["cropR"], "CropTop": tr["cropT"], "CropBottom": tr["cropB"],
        "ZoomGang": True, "ZoomX": tr["zoom"], "ZoomY": tr["zoom"], "Pan": tr["pan"], "Tilt": tr["tilt"],
    }


def track_index(plan, track_id):
    """V3 -> 3 (the index among tracks of its own kind, in the plan's order)."""
    t = [x for x in plan["tracks"] if x["id"] == track_id]
    if not t:
        return 1
    kind = t[0]["kind"]
    same = [x["id"] for x in plan["tracks"] if x["kind"] == kind]
    return same.index(track_id) + 1


def free_timeline_name(project, plan):
    taken = set()
    for i in range(1, int(project.GetTimelineCount() or 0) + 1):
        t = project.GetTimelineByIndex(i)
        if t:
            taken.add(t.GetName())
    v = int(plan.get("version") or 1)
    name = plan["timeline"]
    while name in taken:
        v += 1
        name = "%s v%d" % (plan["title"], v)
    return name


def find_or_import(pool, path):
    root = pool.GetRootFolder()
    for c in (root.GetClipList() or []):
        try:
            if c.GetClipProperty("File Path") == path:
                return c
        except Exception:
            pass
    got = pool.ImportMedia([path]) or []
    return got[0] if got else None


def build_from_plan(resolve, plan):
    pm = resolve.GetProjectManager()
    project = pm.GetCurrentProject()
    if project and project.GetName() != plan["project"]:
        # the guard: he is working in another project. Clip Studio never switches it (that would close his work in front of him): it says so and builds nothing.
        return {"ok": False, "why": "busy", "project": project.GetName(), "said": "Resolve is busy with %s" % project.GetName()}
    if not project:
        if plan["project"] in (pm.GetProjectListInCurrentFolder() or []):
            project = pm.LoadProject(plan["project"])
        else:
            project = pm.CreateProject(plan["project"])
        if not project:
            return {"ok": False, "why": "no-project"}
    name = free_timeline_name(project, plan)
    pool = project.GetMediaPool()
    footage = find_or_import(pool, plan["footage"])
    if not footage:
        return {"ok": False, "why": "Resolve would not take the footage (%s)" % os.path.basename(plan["footage"])}
    tl = pool.CreateEmptyTimeline(name)
    if not tl:
        return {"ok": False, "why": "refused"}
    project.SetCurrentTimeline(tl)
    # this timeline's own settings (not the project's): a tall frame at the recording's rate, scaled to fill with crop
    tl.SetSettings({"useCustomSettings": "1", "timelineResolutionWidth": str(plan["width"]), "timelineResolutionHeight": str(plan["height"]),
                    "timelineFrameRate": str(plan["fps"]), "timelineInputResMismatchBehavior": plan.get("scaling", "scaleToCrop")})
    # tracks, named
    for kind in ("video", "audio", "subtitle"):
        want = [t for t in plan["tracks"] if t["kind"] == kind]
        have = int(tl.GetTrackCount(kind) or 0)
        for _ in range(len(want) - have):
            tl.AddTrack(kind)
        for i, t in enumerate(want):
            tl.SetTrackName(kind, i + 1, t["name"])
    base = int(tl.GetStartFrame() or 0)
    made = {"pieces": 0, "sound": 0, "unmapped": 0, "graphics": 0, "moving": 0}
    for it in plan["items"]:
        ci = {"mediaPoolItem": footage, "startFrame": it["srcIn"], "endFrame": it["srcOut"] - 1, "trackIndex": track_index(plan, it["track"]), "recordFrame": base + it["at"]}
        if it["kind"] == "picture":
            ci["mediaType"] = 1
            got = pool.AppendToTimeline([ci]) or []
            ti = got[0] if got else None
            if not ti:
                return {"ok": False, "why": "refused", "timeline": name}
            ti.SetName(it["name"])
            props = item_properties(it.get("transform"))
            if props is None:
                made["unmapped"] += 1
            else:
                ti.SetProperties(props)
                tr = it.get("transform") or {}
                if tr.get("moving") and len(tr.get("keys") or []) > 1:
                    # the scripting API has no keyframes: the first value is set above, and a marker says where the framing moves (the .fcpxml carries the move)
                    made["moving"] += 1
                    tl.AddMarker(base + it["at"], "Yellow", "Framing moves", "the clip maker's picture moves here (%d key points on this piece); the scripting way sets only the first value, open the .fcpxml for the whole move" % len(tr["keys"]), 1, PLAN_MARK)
            made["pieces"] += 1
        else:
            ci["mediaType"] = 2
            got = pool.AppendToTimeline([ci]) or []
            ti = got[0] if got else None
            if not ti:
                return {"ok": False, "why": "refused", "timeline": name}
            if it.get("gainDb"):
                ti.SetProperties({"AudioVolumeEnabled": True, "AudioVolume": it["gainDb"]})
            made["sound"] += 1
    # graphics: a layer file when the plan has one; the lane is already named. Either way a marker says what goes there.
    for g in plan.get("graphics", []):
        if g.get("file") and os.path.isfile(g["file"]):
            layer = find_or_import(pool, g["file"])
            if layer:
                pool.AppendToTimeline([{"mediaPoolItem": layer, "mediaType": 1, "trackIndex": track_index(plan, g["track"]), "recordFrame": base + g["at"], "startFrame": 0, "endFrame": max(0, g["dur"] - 1)}])
                made["graphics"] += 1
                continue
        tl.AddMarker(base + g["at"], "Cyan", g["name"] + " to come", "%s: %s (lane %s, %d frames)" % (g["kind"], g["text"], g["track"], g["dur"]), 1, PLAN_MARK)
    # the pieces' own notes, the swears and the finish slot as markers (the plan's, so his notes can be told from them)
    for it in plan["items"]:
        if it["kind"] == "picture" and it["track"] == "V1":
            note = it["why"] or it["name"]
            if it.get("cutBefore"):
                note += " | cut before: " + it["cutBefore"]
            tl.AddMarker(base + it["at"], "Blue", it["name"], note, 1, PLAN_MARK)
    for m in plan.get("mutes", []):
        f = int(round(m["a"] * plan["rateNum"] / float(plan["rateDen"])))
        tl.AddMarker(base + f, "Red", "MUTE", "a swear he says (%s): silent for this word, 20 ms either side; set the volume down here by hand (the scripting way cannot set volume points)" % m.get("word", ""), max(1, int(round((m["b"] - m["a"]) * plan["rateNum"] / float(plan["rateDen"])))), PLAN_MARK)
    finish_report = None
    if plan.get("finish"):
        fin = plan["finish"]
        if fin.get("on"):
            # only ever on THIS timeline, which the build has just created (resolve_finish.py also leaves alone any graph that already has a grade)
            try:
                fin = dict(fin, pictureTracks=[track_index(plan, t["id"]) for t in plan["tracks"] if t.get("role") == "picture"] or [1])
                finish_report = resolve_finish.apply_finish(resolve, project, tl, fin)
            except Exception as e:  # a finish that goes wrong never fails the build
                finish_report = {"ok": False, "state": "failed", "said": "the house finish was NOT applied: %s" % e, "problems": ["%s" % e], "targets": [], "notes": []}
            try:
                tl.AddMarker(base, "Purple", fin["name"], "the house finish (%s, from %s): %s" % (finish_report.get("state"), os.path.basename(fin.get("drx") or ""), finish_report.get("said", "")), 1, PLAN_MARK)
            except Exception as e:  # the marker is a convenience: its failure is said in the finish report, never fails the build
                finish_report.setdefault("notes", []).append("the purple finish marker could not be put on the timeline (%s)" % e)
        else:
            tl.AddMarker(base, "Purple", fin["name"], "an empty slot on %s, kept for the house finish (%s)" % (fin["track"], fin.get("why") or "W-0567"), 1, PLAN_MARK)
    # captions: Resolve subtitles, from the .srt; when Resolve will not take them the answer says so and the file is imported by hand
    cap = "none"
    if plan["captions"]["route"] == "subtitle" and plan.get("srt") and os.path.isfile(plan["srt"]):
        cap = "by hand"
        try:
            items = pool.ImportMedia([plan["srt"]]) or []
            if items:
                got = pool.AppendToTimeline([{"mediaPoolItem": items[0], "trackIndex": track_index(plan, "S1"), "recordFrame": base}]) or []
                if got:
                    cap = "imported"
        except Exception:
            cap = "by hand"
    return {"ok": True, "project": project.GetName(), "timeline": name, "pieces": made["pieces"], "sound": made["sound"], "unmapped": made["unmapped"], "moving": made["moving"], "graphics": made["graphics"], "captions": cap, "finish": finish_report}


# ---------------------------------------------------------------- reading his markers back
def read_notes(resolve, timeline_name):
    project = resolve.GetProjectManager().GetCurrentProject()
    if not project:
        return {"ok": False, "why": "no-project"}
    tl = None
    for i in range(1, int(project.GetTimelineCount() or 0) + 1):
        t = project.GetTimelineByIndex(i)
        if t and t.GetName() == timeline_name:
            tl = t
            break
    if tl is None:
        return {"ok": False, "why": "no timeline called %s is in the open project" % timeline_name}
    base = int(tl.GetStartFrame() or 0)
    fps = 0.0
    try:
        fps = float(tl.GetSetting("timelineFrameRate"))
    except Exception:
        try:
            fps = float(project.GetSetting("timelineFrameRate"))
        except Exception:
            fps = 0.0
    out = []
    for fid, m in sorted((tl.GetMarkers() or {}).items(), key=lambda kv: int(kv[0])):
        if str(m.get("customData", "")).startswith(PLAN_MARK):
            continue
        rel = int(fid) - base
        out.append({"frame": rel, "seconds": (rel / fps) if fps else 0.0, "name": m.get("name", ""), "note": m.get("note", ""), "color": m.get("color", "")})
    return {"ok": True, "timeline": timeline_name, "markers": out}


def main(argv):
    if len(argv) < 2:
        return say({"ok": False, "why": "no timeline file was named"}, 2)
    mode = argv[0]
    if mode == "--build":
        if not os.path.isfile(argv[1]):
            return say({"ok": False, "why": "the plan file is not there"}, 2)
        with open(argv[1], "r", encoding="utf-8-sig") as f:
            plan = json.load(f)
        resolve, bad = open_resolve()
        if bad:
            return say(bad[0], bad[1])
        try:
            ans = build_from_plan(resolve, plan)
        except Exception as e:
            ans = {"ok": False, "why": "Resolve stopped the build (%s)" % e}
        save_fake_calls(resolve)
        return say(ans, 0 if ans.get("ok") else 5)
    if mode == "--notes":
        resolve, bad = open_resolve()
        if bad:
            return say(bad[0], bad[1])
        ans = read_notes(resolve, argv[1])
        save_fake_calls(resolve)
        return say(ans, 0 if ans.get("ok") else 4)
    if mode == "--fake-build":
        with open(argv[1], "r", encoding="utf-8-sig") as f:
            plan = json.load(f)
        calls = []
        state = {"current": None, "projects": [], "timelines": []}
        if len(argv) > 3 and os.path.isfile(argv[3]):   # a project that is already there, with timelines already in it
            with open(argv[3], "r", encoding="utf-8-sig") as f:
                state.update(json.load(f))
        ans = build_from_plan(Recorder(calls, "resolve", state), plan)
        with open(argv[2], "w", encoding="utf-8") as f:
            json.dump({"answer": ans, "calls": calls}, f)
        return say(ans, 0)
    if mode == "--fake-notes":
        with open(argv[1], "r", encoding="utf-8-sig") as f:
            state = json.load(f)
        calls = []
        res = Recorder(calls, "resolve", state)
        tlname = argv[2] if len(argv) > 2 else ""
        state["current"] = state.get("project", "p")
        state.setdefault("timelines", [tlname])
        ans = read_notes(res, tlname)
        return say(ans, 0)
    # the first way: a timeline file, added to the open project
    path = argv[0]
    name = argv[1]
    if not os.path.isfile(path):
        return say({"ok": False, "why": "the timeline file is not there"}, 2)
    resolve, bad = open_resolve()
    if bad:
        return say(bad[0], bad[1])
    project = resolve.GetProjectManager().GetCurrentProject()
    if not project:
        return say({"ok": False, "why": "no-project"}, 4)
    # a timeline name must be new in the project
    taken = set()
    for i in range(1, int(project.GetTimelineCount() or 0) + 1):
        t = project.GetTimelineByIndex(i)
        if t:
            taken.add(t.GetName())
    want = name
    n = 1
    while want in taken:
        n += 1
        want = "%s (%d)" % (name, n)
    pool = project.GetMediaPool()
    timeline = pool.ImportTimelineFromFile(path, {"timelineName": want, "importSourceClips": True})
    if not timeline:
        return say({"ok": False, "why": "refused"}, 5)
    return say({"ok": True, "project": project.GetName(), "timeline": timeline.GetName()}, 0)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
