THE HOUSE FINISH IN RESOLVE ("beautify")

What this folder is
  Clip Studio puts the house finish on each clip's Resolve timeline with Resolve's own tools (his word, W-0626:
  "we want beautify thats the reason clip studio partners with resolve is for its cache and effects").
  It goes on every clip by default. Each clip can be switched off, and so can each node. settings.json
  "resolveFinish": "off" switches it off for all clips; "clips" puts it only on clips that are turned on.

  house-film-curve.cube   the house film curve, made from the ffmpeg finisher's own formula and numbers
                          (S 0.20, lift 0.02, top 0.97). Remade by: python helpers\house_curve.py
  house-finish.json       says which file is the look and what each node is called. Ready; leave it as it is.
  house-finish.drx        THE LOOK ITSELF. NOT HERE YET. Until it is, nothing is applied and every new
                          timeline says "House finish (to come)" with the reason.

What you do ONCE in DaVinci Resolve (Clip Studio cannot do this part: Resolve does not let a script add nodes)
  1. Copy house-film-curve.cube into Resolve's LUT folder:
       C:\ProgramData\Blackmagic Design\DaVinci Resolve\Support\LUT
     Then in Resolve: Project Settings > Color Management > Lookup Tables > Update Lists.
  2. Open any clip on the Color page. Make three nodes in a row (serial), in this order, and give each
     this exact label (right-click the node > Node Label):
       node 1  House curve       right-click the node > LUT > house-film-curve
       node 2  House edge fade   a circle Power Window, inverted, with a wide soft edge, a little darker
                                 (or Resolve's Vignette effect on the node)
       node 3  House grain       Resolve's Film Grain effect on the node (keep grain the last node)
     The labels must be exactly these, with the capital letters and spaces. Clip Studio finds the
     nodes by their labels to switch them on and off.
  3. Match it by eye to the finisher: make the same frame with Finish video.cmd and look at both side
     by side, mainly the edge fade and the grain (the curve is already the same numbers).
  4. Right-click the picture in the viewer > Grab Still. In the Gallery, right-click the still > Export,
     choose the file type .drx and save it as:  house-finish.drx
  5. Put house-finish.drx in this folder (Finish, beside Clip Studio's files).
That is all. The next timeline Clip Studio builds in an open Resolve gets the finish. To change the look
later: change it in Resolve, export the still again as house-finish.drx, and put it here over the old one.

What Clip Studio does then, on each NEW timeline it builds (never on one that was there)
  It loads house-finish.drx onto the timeline's grade, then switches each of the three nodes on or off
  as that clip's settings say, and reads each one back. If a grade is already there, it leaves it
  alone and says so. Anything that went wrong is said in words and written on the clip's record.
  A finish that goes wrong never stops the timeline being built.

Good to know
  - A .cube changes red, green and blue alike. The ffmpeg finisher changes only the brightness (luma)
    and leaves the colour alone, so strong colours can look a little different from the finisher's.
  - Resolve's grain and edge fade have their own controls, not the finisher's numbers (grain 5.5,
    edge 0.093 / corners 0.174), so those two are matched by eye in step 3.
  - Nothing is rendered by Clip Studio. Finals are rendered from Resolve after you approve them.
