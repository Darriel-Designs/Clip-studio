# resolve_import.py <timeline file> <name>
# Asks a DaVinci Resolve that is ALREADY OPEN to add one timeline file to the project that is open in it.
# It never starts Resolve, never closes it, never changes a setting, never opens or saves a project, and sends
# nothing anywhere: it talks only to the Resolve on this PC. It prints one line of JSON:
#   {"ok": true, "project": "...", "timeline": "..."}
#   {"ok": false, "why": "no-answer" | "no-project" | "refused" | "<what went wrong>"}
# Run by Clip Studio (Resolve-Timeline.ps1) with the Python that comes with Resolve, or any Python 3.6+.
import json
import os
import sys


def say(o, code):
    print(json.dumps(o))
    return code


def load_api():
    try:
        import DaVinciResolveScript as dvr
        return dvr
    except ImportError:
        pass
    api = os.environ.get("RESOLVE_SCRIPT_API") or os.path.join(
        os.environ.get("PROGRAMDATA", r"C:\ProgramData"), "Blackmagic Design", "DaVinci Resolve", "Support", "Developer", "Scripting")
    os.environ.setdefault("RESOLVE_SCRIPT_API", api)
    os.environ.setdefault("RESOLVE_SCRIPT_LIB", r"C:\Program Files\Blackmagic Design\DaVinci Resolve\fusionscript.dll")
    sys.path.append(os.path.join(api, "Modules"))
    import DaVinciResolveScript as dvr
    return dvr


def main(argv):
    if len(argv) < 2:
        return say({"ok": False, "why": "no timeline file was named"}, 2)
    path = argv[0]
    name = argv[1]
    if not os.path.isfile(path):
        return say({"ok": False, "why": "the timeline file is not there"}, 2)
    try:
        dvr = load_api()
    except Exception as e:  # the scripting files are missing or do not load
        return say({"ok": False, "why": "the part of Resolve that lets another app in could not be loaded (%s)" % e}, 3)
    resolve = dvr.scriptapp("Resolve")
    if not resolve:
        return say({"ok": False, "why": "no-answer"}, 3)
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
