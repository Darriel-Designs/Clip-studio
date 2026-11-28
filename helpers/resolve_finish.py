# resolve_finish.py - the HOUSE FINISH, applied INSIDE DaVinci Resolve (R4).
#
# The finish is built ONCE, by hand, in Resolve as a node tree (one labelled node per ingredient), grabbed as a still and exported as a .drx.
# Clip Studio keeps that .drx in Finish\ and, when it builds a clip's NEW timeline (resolve_import.py --build), applies it with
# Graph.ApplyGradeFromDRX, then switches each labelled node on or off as the clip's settings say. Resolve's scripting notes (README.md,
# DaVinciResolveScript.pyi) have NO call that adds a node or puts an OFX on a node, so the node tree cannot be made by script; it can only be loaded.
#
#   apply_finish(resolve, project, timeline, finish) -> report (a plain dict, every failure in words)
#   resolve_finish.py --fake-apply <plan.json> <spec.json> <out.json>   the tests: the same against a STAND-IN Resolve that writes down every call
#
# SAFETY: ApplyGradeFromDRX REPLACES the graph it is given (README "Graph information"). So the finish is applied only from the build, to the timeline
# that build has just created, and even there every graph is read first: a graph that already has a grade (more than one node, a label, a LUT, or any
# tool moved off its default, as GetToolsInNode says) is LEFT ALONE and the report says so. That matters for a picture clip in a project with remote
# grades, where the new clip shares the grade of the recording he may have graded by hand. A graph that cannot be read is also left alone.
# There is no way here to apply the finish to a timeline that was already there (no --apply): a rebuild is a new timeline.
#
# Calls used (all in the scripting notes): Project.RefreshLUTList, Timeline.GetNodeGraph, TimelineItem.GetNodeGraph, Timeline.GetItemListInTrack,
# Graph.ApplyGradeFromDRX(path, gradeMode), Graph.GetNumNodes, GetNodeLabel, GetToolsInNode, SetNodeEnabled, GetNodeEnabled, GetLUT, SetLUT,
# SetNodeCacheMode. README "Graph information": after ApplyGradeFromDRX the Graph object it was called on is no longer valid, so GetNodeGraph() is
# called again and nothing more is asked of the old one.
# Nothing is deleted, reset, saved, rendered or exported. Python 3.6+.
import hashlib
import json
import os
import sys


def file_sha1(path):
    h = hashlib.sha1()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def _tool(obj, name, *a):
    """One call into Resolve: (answer, None) or (None, the words for what went wrong). A missing method is a crash in words too, never an exception."""
    try:
        return getattr(obj, name)(*a), None
    except Exception as e:
        return None, "%s" % e


def _err(err):
    return (" (%s)" % err) if err else ""


def _has_grade(g):
    """(True, why) when the graph already has a grade or cannot be read; (False, '') when it is plain (one untouched node, or none)."""
    n, err = _tool(g, "GetNumNodes")
    if n is None:
        return True, "its nodes could not be counted%s" % _err(err)
    try:
        n = int(n)
    except Exception:
        return True, "its node count could not be read (%r)" % (n,)
    if n > 1:
        return True, "it already has %d nodes" % n
    if n == 0:
        return False, ""
    lab, err = _tool(g, "GetNodeLabel", 1)
    if lab is None and err:
        return True, "its node could not be read%s" % _err(err)
    if lab:
        return True, "its node is labelled \"%s\"" % lab
    tools, err = _tool(g, "GetToolsInNode", 1)
    if tools is None:
        return True, "what its node does could not be read%s" % _err(err)
    try:
        tools = [str(t) for t in tools]
    except Exception:
        return True, "what its node does could not be read"
    if tools:
        return True, "its node already has %s" % ", ".join(tools)
    lut, err = _tool(g, "GetLUT", 1)
    if lut:
        return True, "its node already has the LUT %s" % lut
    return False, ""


def _apply_one(resolve, where, owner, finish, drx):
    """Applies the .drx to one graph and sets the nodes. Returns the per-target result."""
    res = {"target": where, "applied": False, "graded": False, "nodes": [], "problems": [], "lut": ""}
    g, err = _tool(owner, "GetNodeGraph")
    if not g:
        res["problems"].append("Resolve gave no node graph for %s%s" % (where, _err(err)))
        return res
    graded, why = _has_grade(g)
    if graded:
        res["graded"] = True
        res["problems"].append("%s was left alone: %s, and the house finish would replace that grade. Nothing was changed there." % (where, why))
        return res
    ok, err = _tool(g, "ApplyGradeFromDRX", drx, int(finish.get("gradeMode", 0)))
    if not ok:
        res["problems"].append("Resolve refused the .drx on %s%s" % (where, _err(err)))
        return res
    res["applied"] = True
    # the graph that took the grade is gone (README): ask for the new one, and never touch the old one again
    g, err = _tool(owner, "GetNodeGraph")
    if not g:
        res["problems"].append("the grade was applied on %s but the new node graph could not be read back%s, so no node was switched" % (where, _err(err)))
        return res
    n, err = _tool(g, "GetNumNodes")
    try:
        n = int(n or 0)
    except Exception:
        n = 0
    if n < 1:
        res["problems"].append("%s has no nodes after the .drx was applied%s" % (where, _err(err)))
        return res
    labels = {}
    for i in range(1, n + 1):
        lab, _ = _tool(g, "GetNodeLabel", i)
        if lab:
            labels.setdefault(str(lab), i)
    for nd in finish.get("nodes", []):
        row = {"label": nd["label"], "setting": nd.get("setting", ""), "wanted": bool(nd["on"]), "index": 0, "found": False, "set": False, "now": None, "cache": ""}
        idx = labels.get(nd["label"])
        if not idx:
            res["problems"].append("no node on %s is labelled \"%s\" (the nodes there: %s). Label the node in the saved look and export the .drx again."
                                   % (where, nd["label"], ", ".join('"%s"' % k for k in sorted(labels, key=labels.get)) or "none labelled"))
            res["nodes"].append(row)
            continue
        row["index"] = idx
        row["found"] = True
        onoff = "on" if nd["on"] else "off"
        ok, err = _tool(g, "SetNodeEnabled", idx, bool(nd["on"]))
        if not ok:
            res["problems"].append("Resolve refused to switch node %d \"%s\" %s on %s%s" % (idx, nd["label"], onoff, where, _err(err)))
        else:
            now, err = _tool(g, "GetNodeEnabled", idx)
            if now is None:
                res["problems"].append("node %d \"%s\" was switched %s on %s but Resolve would not say whether it is on%s, so it is not counted as set" % (idx, nd["label"], onoff, where, _err(err)))
            else:
                row["now"] = bool(now)
                if bool(now) == bool(nd["on"]):
                    row["set"] = True
                else:
                    res["problems"].append("node %d \"%s\" was told to go %s on %s but Resolve says it is %s" % (idx, nd["label"], onoff, where, "on" if now else "off"))
        want_cache = nd.get("cache")
        if want_cache and nd["on"]:
            const = getattr(resolve, "CACHE_" + str(want_cache).upper(), None)
            if const is None or callable(const):
                res["problems"].append("the cache mode \"%s\" for node \"%s\" is not one Resolve names (CACHE_ENABLED, CACHE_DISABLED, CACHE_AUTO_ENABLED)" % (want_cache, nd["label"]))
            else:
                ok, err = _tool(g, "SetNodeCacheMode", idx, const)
                if ok:
                    row["cache"] = str(want_cache)
                else:
                    res["problems"].append("Resolve refused cache mode \"%s\" on node \"%s\"%s" % (want_cache, nd["label"], _err(err)))
        res["nodes"].append(row)
        # the film-curve node: the .drx names its LUT; when the node came without it, put the house LUT on it (the full path, then the name alone,
        # which is how Resolve names a LUT it found in its own LUT folder)
        if nd.get("lutFor") and finish.get("lut"):
            have, _ = _tool(g, "GetLUT", idx)
            if have:
                res["lut"] = str(have)
            else:
                ok, err = _tool(g, "SetLUT", idx, finish["lut"])
                if not ok:
                    ok, err2 = _tool(g, "SetLUT", idx, os.path.basename(finish["lut"]))
                    err = err or err2
                if ok:
                    res["lut"] = finish["lut"]
                else:
                    res["problems"].append("node %d \"%s\" has no LUT and Resolve would not take %s%s; copy the .cube into Resolve's LUT folder and press Update Lists"
                                           % (idx, nd["label"], os.path.basename(finish["lut"]), _err(err)))
    return res


def apply_finish(resolve, project, timeline, finish):
    """finish: the plan's finish (Resolve-Finish.ps1, ConvertTo-ClipFinishDoc). timeline: the one the build has JUST created.
    Returns {ok, state, scope, said, targets: [...], problems: [...], notes: [...]}. state: applied | partly | failed | off."""
    out = {"ok": False, "state": "", "scope": "", "said": "", "targets": [], "problems": [], "notes": [], "drx": "", "drxSha1": ""}
    if not finish or not finish.get("on"):
        out["ok"] = True
        out["state"] = "off"
        out["said"] = (finish or {}).get("why") or "the house finish is off for this clip, so nothing was applied"
        return out
    drx = finish.get("drx") or ""
    if not drx or not os.path.isfile(drx):
        out["state"] = "failed"
        out["problems"].append("the finish file is not there (%s), so nothing was applied" % (drx or "no file named"))
        out["said"] = "the house finish was NOT applied: " + out["problems"][0]
        return out
    out["drx"] = drx
    out["drxSha1"] = file_sha1(drx)
    if finish.get("drxSha1") and finish["drxSha1"].lower() != out["drxSha1"]:
        out["state"] = "failed"
        out["problems"].append("the finish file changed after the plan was made (it was %s, it is %s), so it was not applied; build again" % (finish["drxSha1"][:10], out["drxSha1"][:10]))
        out["said"] = "the house finish was NOT applied: " + out["problems"][0]
        return out
    if finish.get("lut") and not os.path.isfile(finish["lut"]):
        out["notes"].append("the LUT file is not there (%s); the .drx is applied with whatever LUT it carries" % finish["lut"])
        finish = dict(finish, lut="")
    if project is not None and finish.get("lut"):
        ok, err = _tool(project, "RefreshLUTList")   # so a LUT dropped into Resolve's folder is found (notes: SetLUT works for LUTs Resolve has discovered)
        if not ok:
            out["notes"].append("Resolve did not refresh its LUT list%s" % _err(err))
    scope = finish.get("scope") or "timeline"
    targets = []
    if scope == "timeline":
        r = _apply_one(resolve, "the timeline", timeline, finish, drx)
        if r["applied"] or r["graded"]:
            targets.append(r)     # a timeline grade that was there is never worked round by grading each clip instead
        else:
            out["notes"].extend(r["problems"])
            out["notes"].append("falling back to a grade on each picture clip")
            scope = "items"
    if scope == "items":
        n_items = 0
        for tr in finish.get("pictureTracks", [1]):
            items, err = _tool(timeline, "GetItemListInTrack", "video", int(tr))
            try:
                items = list(items or [])
            except Exception:
                out["notes"].append("Resolve did not give the picture clips of V%d as a list%s" % (int(tr), _err(err)))
                items = []
            for k, it in enumerate(items):
                n_items += 1
                targets.append(_apply_one(resolve, "picture clip %d on V%d" % (k + 1, int(tr)), it, finish, drx))
        if not n_items:
            out["problems"].append("there is no picture clip to put the finish on")
    out["scope"] = scope
    out["targets"] = targets
    for t in targets:
        out["problems"].extend(t["problems"])
    done = [t for t in targets if t["applied"]]
    out["ok"] = bool(done) and not out["problems"]
    out["state"] = "applied" if out["ok"] else ("partly" if done else "failed")
    if done:
        on = [n["label"] for n in done[0]["nodes"] if n["set"] and n["wanted"]]
        off = [n["label"] for n in done[0]["nodes"] if n["set"] and not n["wanted"]]
        out["said"] = "the house finish was applied on %s (%d place(s)); on: %s; off: %s" % ("the timeline" if scope == "timeline" else "each picture clip", len(done), ", ".join(on) or "none", ", ".join(off) or "none")
        if out["problems"]:
            out["said"] += ". Not done: " + "; ".join(out["problems"])
    else:
        out["said"] = "the house finish was NOT applied: " + ("; ".join(out["problems"] + out["notes"]) or "nothing to apply it to")
    if out["notes"] and done:
        out["said"] += ". Notes: " + "; ".join(out["notes"])
    return out


# ---------------------------------------------------------------- the stand-in Resolve (tests only)
class FakeGraph(object):
    """A node graph that behaves as the notes say: after ApplyGradeFromDRX this object is dead (calls give None) except ApplyGradeFromDRX itself."""

    def __init__(self, owner, calls, name):
        self.owner = owner
        self.calls = calls
        self.name = name
        self.dead = False

    def _log(self, m, *a):
        self.calls.append([self.name, m, list(a)])

    def _refuse(self, m):
        return ("%s:%s" % (self.name, m)) in self.owner.spec.get("refuse", []) or m in self.owner.spec.get("refuseAll", [])

    def ApplyGradeFromDRX(self, path, mode, *rest):
        self._log("ApplyGradeFromDRX", os.path.basename(path), mode)
        if self._refuse("ApplyGradeFromDRX") or not os.path.isfile(path):
            return False
        self.owner.nodes = [{"label": l, "enabled": True, "lut": lut, "tools": []} for l, lut in self.owner.spec.get("drxNodes", [])]
        self.dead = True       # README: the Graph it was called on no longer refers to a valid graph
        self.owner.generation += 1
        return True

    def _live(self, m, *a):
        self._log(m, *a)
        return not self.dead and not self._refuse(m)

    def GetNumNodes(self):
        return len(self.owner.nodes) if self._live("GetNumNodes") else None

    def GetNodeLabel(self, i):
        return self.owner.nodes[i - 1]["label"] if self._live("GetNodeLabel", i) else None

    def GetToolsInNode(self, i):
        return list(self.owner.nodes[i - 1].get("tools", [])) if self._live("GetToolsInNode", i) else None

    def SetNodeEnabled(self, i, on):
        if not self._live("SetNodeEnabled", i, on):
            return False
        self.owner.nodes[i - 1]["enabled"] = bool(on)
        return True

    def GetNodeEnabled(self, i):
        return self.owner.nodes[i - 1]["enabled"] if self._live("GetNodeEnabled", i) else None

    def GetLUT(self, i):
        return self.owner.nodes[i - 1]["lut"] if self._live("GetLUT", i) else None

    def SetLUT(self, i, path):
        if not self._live("SetLUT", i, os.path.basename(path)):
            return False
        self.owner.nodes[i - 1]["lut"] = os.path.basename(path)
        return True

    def SetNodeCacheMode(self, i, mode):
        return bool(self._live("SetNodeCacheMode", i, mode))


class FakeOwner(object):
    """A timeline or an item: holds the node list a graph reads and writes. spec 'graded': names of owners that already carry a grade of his."""

    def __init__(self, name, spec, calls):
        self.name = name
        self.spec = spec
        self.calls = calls
        if name in spec.get("graded", []):
            self.nodes = [{"label": "", "enabled": True, "lut": "", "tools": ["Primary Balance"]}]
        else:
            self.nodes = [{"label": "", "enabled": True, "lut": "", "tools": []} for _ in range(int(spec.get("startNodes", 1)))]
        self.generation = 0
        self.graph = None

    def GetNodeGraph(self, *a):
        self.calls.append([self.name, "GetNodeGraph", []])
        if ("%s:GetNodeGraph" % self.name) in self.spec.get("refuse", []):
            return None
        self.graph = FakeGraph(self, self.calls, self.name)
        return self.graph


class FakeTimeline(FakeOwner):
    def __init__(self, spec, calls):
        FakeOwner.__init__(self, "timeline", spec, calls)
        self.items = {"1": [FakeOwner("item%d" % (i + 1), spec, calls) for i in range(int(spec.get("pictureItems", 2)))]}

    def GetItemListInTrack(self, kind, idx):
        self.calls.append(["timeline", "GetItemListInTrack", [kind, idx]])
        return self.items.get(str(idx), [])


class FakeProject(object):
    def __init__(self, calls):
        self.calls = calls

    def RefreshLUTList(self):
        self.calls.append(["project", "RefreshLUTList", []])
        return True


class FakeResolve(object):
    CACHE_AUTO_ENABLED = 0
    CACHE_DISABLED = 1
    CACHE_ENABLED = 2


def fake_apply(plan, spec):
    calls = []
    tl = FakeTimeline(spec, calls)
    rep = apply_finish(FakeResolve(), FakeProject(calls), tl, plan.get("finish"))
    return {"report": rep, "calls": calls}


def main(argv):
    def say(o, code):
        print(json.dumps(o))
        return code
    if len(argv) < 4 or argv[0] != "--fake-apply":
        return say({"ok": False, "why": "the only way to run this file is --fake-apply <plan.json> <spec.json> <out.json> (the tests); "
                    "the real finish is applied by resolve_import.py --build, to the timeline it has just made"}, 2)
    with open(argv[1], "r", encoding="utf-8-sig") as f:
        plan = json.load(f)
    with open(argv[2], "r", encoding="utf-8-sig") as f:
        spec = json.load(f)
    ans = fake_apply(plan, spec)
    with open(argv[3], "w", encoding="utf-8") as f:
        json.dump(ans, f)
    return say(ans["report"], 0)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
