# Unclaimed pieces for the next Loom pull requests

Checked against claims and open pull requests at 08:30 UTC on 2026-12-23. Check again before you start.

## Rolling digits, card flip and transition blur as portable layout and tracks, and LayerTransitionsCA.swift off AppKit

**Issues:** #1276 (closed by the maintainers at 07:36 UTC, see notes)

**Points:** 103 as its own pull request: 50 for a hard LoomUI issue, doubled, plus 3 for the import. It meets the import rule alone. One hard piece paid 50 + 50 in #2092: https://github.com/TelegramMessenger/Loom/pull/2092#issuecomment-7983751345 and https://github.com/TelegramMessenger/Loom/pull/2092#issuecomment-7983759342. The 3 per import: https://github.com/TelegramMessenger/Loom/pull/2080#issuecomment-7983311708

**Work:** File: Loom/Sources/LoomUI/Mac/LayerTransitionsCA.swift (629 lines at main 1613cce9).

Rules to move, about 220 native lines:
- `TextRoll.init` (from line 202): which characters roll, window and baseline, column width from the widest digit, centre, frame and anchor, where each digit sits in its cell, which cells share a picture.
- `TextRoll.play` (from 312): which cells move at all, their values, which animation reports the end.
- `LoomCardFlip.begin` and `finish` (89 to about 173): the two faces and where the card returns to.
- `appearOffset`, `appearBlur`, `exitBlur` (513 to 541): start, end, limit, own duration or curve.
- `LoomCurve.update` (572 to 606): which properties animate after a change.

Target: a new Portable/TextRollLayout.swift beside TextRollModel.swift, and additions to Portable/CardFlipCurve.swift. Numbers go in, values come out.

What keeps the import today:
- Core Text calls (218, 240, 247, 248, 280 to 293). They move to `LoomCoreTextBackend.DigitSource` in Mac/CoreTextBackend.swift, which then returns widths and heights.
- `NSView` in public signatures: the viewport followers (482 to 498) and the protocol `LoomHostedLayer` (from 544). They move unchanged to LoomUI/HostTypes.swift, beside `LoomLayerProvider`.
- One `NSColor` (line 10) and one cast (622).

Done when the file has no Apple import, none is added elsewhere, public signatures are the same and RollTests need no edits.

**Proof:** library/tools/quick-tests for the portable files, with one broken rule per test. Old and new code compared on random digits, widths and scales with the layer stand-ins in library/standins: same frames, anchors, key times and values. `swiftc -parse` for the native files. macOS build through our fork's CI: RollTests (8 tests) and LayerTransitionsTests.

**Risk:** No claim and no open pull request names the file (checked 08:30 UTC). Our own detachments run has it on its list, so tell that run to leave it. farmneft moves Portable/RippleGeometry.swift (08:05), so leave `LoomRippleLayer` alone. CoreTextBackend.swift belongs to the text system the maintainers reserve, so keep that part small.

## Metal glass: what counts as a change behind the glass, and how its picture is clipped

**Issues:** #1277

**Points:** 103 as its own pull request: 50 for the hard issue #1277, doubled, plus 3 for the import. Same rule and payouts as the first idea; #1277 is still open.

**Work:** File: Loom/Sources/LoomUI/MetalGlass.swift.

96 native lines:
- `hashContent` (328 to 348) and `hashBackdrop` (423 to 462)
- `glasses(pressedIn:)` and `place` (580 to 614)

Moves to Portable/MetalGlassChange.swift: the walk over the layers behind a glass. Which layers count (up to the owner, with the skip and clip rule of `LoomCaptureLimit` in Portable/CaptureTree.swift), which of their values count, and when a running animation keeps the glass active. Generic over a small layer protocol.

Moves to Portable/MetalGlassClip.swift: whether the output is clipped by the path, by a rounded rectangle or not at all. It depends on a single member, `look.clip`, `usesField`, a fillable path, and the radius with the press scale.

Stays native: reading CALayer, CGPath and Metal.

Import: commit fc5a99c1 on our detachments branch already takes this file off AppKit. Put it into the same pull request.

Done when two layer trees that counted as equal or different before still do, and a frame makes no new array or closure.

**Proof:** Random layer trees on the stand-ins: old and new code must agree at every step on changed or unchanged, on active, and on the clip. Compare equality, not hash values. Portable tests per rule, each broken once. macOS build in our fork: MetalGlassTests (39 tests).

**Risk:** Start from open #2122 (vedma1337) or after it: it rewrites the glass board in this file, but not these functions. PeterTokmakov released the file at 03:12; markovvii's `plan` and `buildableGroup` and akamevsworld's shared captures are separate. This runs for every glass in every frame, so it needs a measurement.

## Pointer on sliders and charts: one drag rule for macOS and LoomDesktop

**Issues:** #1278 (closed, see notes) and #1280, one commit each

**Points:** 125 as one pull request: 50 for #1278 plus 25 for #1280, plus the largest once more. 150 as two: 100 and 50. Plus 3 per import. A shared LoomDesktop rule for #1278 alone paid 50 + 50 after the issue was closed: https://github.com/TelegramMessenger/Loom/pull/2115#issuecomment-7984515990 and https://github.com/TelegramMessenger/Loom/pull/2115#issuecomment-7984523370. A medium issue alone paid us 25 + 25: https://github.com/TelegramMessenger/Loom/pull/2077#issuecomment-7983198100

**Work:** Files: Loom/Sources/LoomUI/LoomView.swift and Loom/Devkit/desktop/Sources/LoomDesktop/Screen.swift. Both pieces sit in `mouseDown`, `mouseDragged` and `mouseUp`.

1. #1278, horizontal slider and seek bar, about 160 native lines: `SliderScrub` and `sliderPoint` (468 to 482), the press (from 4094), the release (4346 to 4375), `scrub`, `endDisabledScrub`, `sliderLocal`, `scrubValue`, `updateScrubHover`, `slide` (4520 to about 4600), `setSlider`, `sliderStep` (4635 to 4646).
Moves to LoomCore: what a press does for a knob, a live and a non-live seek bar; double click to the origin; the order of the `onScrub` calls start, move, hover and end; the value under the pointer; what a release writes; a slider that is disabled during the drag. LoomDesktop drops its version (Screen.swift, from 1122 and from 1460).

2. #1280, presses on charts, about 90 native lines: preview, chart and legend tracking (from 4140, 4246 and 4320), `applyChartRange` and `applyChartVisible` (6701 to 6726).
Moves to LoomCore: what a press starts, when a release is still a click, and which charts, bindings and actions a new range or series choice reaches, in which order. LoomDesktop drops `toggleSeries`, `choose` and the routing in `zoomChart` (Screen.swift 1379 to 1420).

Differences I read in the code but did not run; keep each platform's behaviour or report them separately:
- LoomDesktop measures seek bars with an 8 pt inset at both ends, macOS does not.
- macOS loses a chart click after any drag event, LoomDesktop only after 4 points.
- macOS writes the chosen series before it updates the neighbours, LoomDesktop after.

**Proof:** Tests in Tests/LoomTests run on Linux. LoomDesktop runs here for real: ScrubTests (8 tests), the slider tests in HostTests and ChartTests. Old and new LoomView code compared on random presses, drags and releases with stand-ins: same calls in the same order. macOS build in our fork: InteractionTests (5 slider and scrub tests) and ChartRendererTests (25 tests).

**Risk:** LoomView.swift keeps AppKit, so an import removal has to come from another file. farmneft released the horizontal slider at 07:04; 4RH1T3CT0R7 has the vertical one, so leave `verticalKnobHit`, `nudgeVertical` and `clickVertical`. kremnyi has StepSlider. Nobody names the chart functions, but open #2145 (farmneft) edits Charts.swift and Screen.swift, and our chart-plot branch edits `updateChartHover` right below.

## Text input: what one pass changes on a hosted field, and how a search field opens and closes

**Issues:** #1279 and #1281 (closed, see notes), one commit each

**Points:** 125 as one pull request: 50 for #1279 plus 25 for #1281, plus the largest once more. 150 as two: 100 and 50. Plus 3 per import. The sum rule in #2107 (https://github.com/TelegramMessenger/Loom/pull/2107#issuecomment-7984217190): 253 for #1277, #1278 at 50 each and #1280 to #1283 at 25 each, minus nothing for order, plus 3.

**Work:** 1. #1279, hosted text fields, about 190 native lines in Loom/Sources/LoomUI/LoomView.swift: the text field part of `syncFields` (2631 to 2731), `showBoundText`, `replaceEditedText` (2737 to 2750), `controlTextDidChange` (3322 to 3341), and `control(_:textView:doCommandBy:)`, `movesFocus`, `takesFieldKey`, `refreshingEditor` (3356 to 3410).
Moves to Portable, beside `LoomHostedField` in HostedViewMoves.swift:
- when a field is kept, replaced or made
- when editing ends first, and whether text and selection come back
- when it is styled again
- when bound text replaces typed text (never during marked text)
- which command goes to `fieldKey`, `onRemove`, the secret submit or `onTap`
- what an edit writes back
Stays native: NSTextField, field editor, fonts, colours, selectors.
Leave out `enforceLimit` and the secret text (our field-focus branch), `nativeChanged` and `applyNative` (akamevsworld), and the `allow` filter (open #2126).

2. #1281, search field, about 100 native lines in Loom/Sources/LoomUI/Search.swift: the slide in `layoutParts` (324 to 348), `editorFocused` and `change(state:animated:)` (350 to 402), `cancelSearch` and `focus` (417 to 428), `editorEditing` and `editorLeaves` (483 to 494).
Moves to Portable/SearchFieldSession.swift:
- when the field may open or close
- the `lock` and `becoming` flags against calls that come back while the focus moves
- a field that is disabled while it opens closes again
- the order of clearing text, `onState`, snapshot and chrome
Leave out `makeLoomPresentation` (akamevsworld, 08:08).

Done when the native functions only read state, ask the rule and apply the answer, in the old order.

**Proof:** State tables as portable tests, each rule broken once. Random event sequences against the old code with stand-in fields that call back synchronously, because re-entrancy is the hard part here. macOS build in our fork: LazyTextFieldTests, MultilineTextFieldTests, KeyRoutingTests and SearchTests (35 tests).

**Risk:** No claim names these functions. Neighbours: idkemty (#2126) and akamevsworld (`makeLoomPresentation`, `nativeChanged`). tmlxrd claimed Search.swift at 22:06 for layout and pointer rules, which are merged. Neither file loses an import. Focus order on macOS can only be confirmed by the CI.

## Drawing steps: vector drawings and flat rows described once, in portable code

**Issues:** #1282 and #1283, one commit each

**Points:** 75 as one pull request: 25 for each issue, plus 25 once more. 100 as two. Plus 3 per import. Mostly useful to fill the two medium issues of a joint pull request. A medium issue alone paid 25 + 25 in our #2077: https://github.com/TelegramMessenger/Loom/pull/2077#issuecomment-7983198100 and https://github.com/TelegramMessenger/Loom/pull/2077#issuecomment-7983205620

**Work:** 1. #1282, vector drawings, about 160 native lines in Loom/Sources/LoomUI/Vector.swift: `Drawer.range` and `shape` (180 to 254) for the bitmap, and `VectorLayerBuilder.walk` and `shape` (337 to 423) for layers. Both walk the same tree by the same rules; LoomDesktop's Vector.swift has a third walk.
Moves to portable code: one walk that yields steps. When a group or a shape needs a layer of its own, which opacity goes to which part, clips, fill and stroke with paint, even-odd, cap, join, miter and dash.
Leave out `LoomVectorRender.path` (kremnyi, open #2143) and the gradient placement, which is already portable.
Done when both drawers are loops over the steps, the layer count is the same, and a stroke that cannot be a layer still falls back to the bitmap.

2. #1283, flat rows, about 150 native lines in Loom/Sources/LoomUI/Flatten.swift: `collect` (225 to 285), `usedWidth` (from 287), the overlay boxes in `FlatLayer.paint` (from 113), `FlatImageKey` (from 372).
Moves to Portable/FlatSteps.swift: which fills, borders, texts, pictures and drawings a row consists of, in which order and place, when a child is drawn translucent as a whole, how wide the picture has to be, the whole-pixel box of an overlay, and which rows may share a picture (never one with a secret text).
Generic over the colour, picture and text types, because those are native.
Leave out `hasFlatStyles` and `orderOverlays` (akamevsworld, 08:08).

**Proof:** Random drawings and element trees: record the steps of the old and the new walk on stand-ins, they must be identical. Portable tests per rule, each broken once. macOS build in our fork: VectorTests (13 tests), IconRasterTests, RendererTests, EffectsTests.

**Risk:** Neither file has an Apple import left, so one has to come from elsewhere. Vector.swift: set-night released it at 05:20, and akamevsworld said at 05:09 that he only has four named pieces of it; start after #2143. Flatten.swift is the likeliest collision of all: akamevsworld works in it now. `collect` runs for every flat row that scrolls in, so no new allocations, and measure it.
