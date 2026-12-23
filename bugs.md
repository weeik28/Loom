# Bugs in the portable Loom engine, found by probes

Part one was reproduced a second time by an independent reviewer, part two only once. Every probe is a complete Swift script against LoomCore, LoomCompiler and LoomUI/Portable.

## Confirmed twice

### [controls] Selecting to the end of a KeyEntry with the largest length through accessibility ends the app

**Severity:** ends the app

**Cause:** Sources/LoomCore/KeyEntryModel.swift:42 adds range.location + range.length before it limits the sum to the text, so the addition overflows and traps. It is reached from LoomKeyEntryState.select (Sources/LoomUI/Portable/KeyEntryState.swift:88) and LoomKeyEntryAccessibility.setAccessibilitySelectedTextRange (Sources/LoomUI/TimePicker.swift:222).

**Expected:** The last line should read {end: 4, kind: select, start: 1}, as for length 99: a range that is too long is cut at the end of the text. Tests/LoomTests/KeyEntryModelTests.swift:26 expects that for location 5, length 99, and Sources/LoomCompiler/Docs/controls.md:214 says that VoiceOver sets the selection of a KeyEntry. The sibling LoomEditorAccessibility.string(for:) (Sources/LoomUI/Portable/EditorAccessibility.swift:33) checks the same kind of range without a sum and does not trap. It is rare: start + length has to exceed Int.max, so the start is 1 or more and the length is the largest one or close to it. The native call on macOS was read, not run.

**Actual:**
```
select from 1, length 2: {end: 3, kind: select, start: 1}
select from 1, length 99: {end: 4, kind: select, start: 1}
*** Program crashed: Illegal instruction, LoomKeyEntry.characterRange(_:)
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

setvbuf(stdout, nil, _IONBF, 0)
let runtime = LoomRuntime(document: try LoomCompiler.compile("""
state amount = "12.5"
KeyEntry(text: amount, selection: [0, 0]).frame(width: 100, height: 20)
"""))
var state = LoomKeyEntryState()
_ = state.show(runtime.root.style)
// LoomKeyEntryAccessibility.setAccessibilitySelectedTextRange passes the range of the client to this function
for length in [2, 99, Int.max] {
    print("select from 1, length \(length):", state.select(NSRange(location: 1, length: length), busy: false)?.text ?? "nil")
}

```
</details>

### [controls] The focus ring and rootX/rootY ignore an offset, and Tab scrolls away from a button in a pinned header

**Severity:** wrong result

**Cause:** Sources/LoomCore/FocusTraversal.swift:80: absoluteFrame adds up layout frames and scroll offsets only. It leaves out the pose of a view (offset, scale, rotation) and the shift of a pinned row, which drawnFrameInRoot (Sources/LoomUI/Portable/HitPose.swift:142) includes. reveal (:91) and ring (:110) use it. Through LoomView.absoluteFrame (Sources/LoomUI/Focus.swift:22) so do menuPointArguments, tapPointArguments and menuPoint in Sources/LoomUI/Portable/MenuPoint.swift:12, :23 and :29: in an offset view onTap gets a wrong rootX, rootY and onMenu a wrong x, y. The probe sets pinnedRow as Renderer.stickyPin does (Sources/LoomUI/Renderer.swift:1968).

**Expected:** The ring of Chime belongs at y 79...117. Now it stands around Note while Space picks Chime. onTap should get rootY 98 and onMenu should get y 16, as LoomHostedDocument.click and LoomDesktop give them. Clear is on screen, so its ring belongs at y -2...32 and the list should stay where it is. Written in Sources/LoomCompiler/Docs/input.md:45 and :193 (x, y in the view, rootX, rootY in the document), input.md:338 ("with a focus ring"), input.md:13 ("Each enclosing scroll view reveals a focused button") and layout.md:199 ("Taps, hover, menus, drags ... are where the view is drawn"). LoomDesktop takes the ring from the drawn frame (Devkit/desktop/Sources/LoomDesktop/KeyboardFocus.swift:49) and passes the pointer itself as rootX, rootY (Devkit/desktop/Sources/LoomDesktop/Screen.swift:1359 and :1604).

**Actual:**
```
sound is drawn at y 16...44, its focus ring at y 13...47
Note is drawn at y 50...82, its focus ring at y 13...51
Chime is drawn at y 82...114, its focus ring at y 45...83
a click at 96, 98 on Chime gives x, y, rootX, rootY
  onTap in LoomView         80, 16, 96, 64
  onMenu in LoomView        80, 50, 96, 98
  onTap, LoomHostedDocument 80, 16, 96, 98
Clear in the pinned header is drawn at y 1...29, its focus ring at none
Tab to Clear scrolls the list by -607
```
<details><summary>Probe</summary>

```swift
import Foundation
import LoomGeometry
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class Measurer: TextMeasurer {
    func measureText(_ element: Element, maxWidth: CGFloat) -> CGSize { CGSize(width: min(CGFloat(element.style.text.count) * 7, maxWidth), height: 16) }
    func imageSize(_ element: Element) -> CGSize { .zero }
}
// LoomView's own rules for frames and points. Only the pose of an offset is spelled out, LoomView reads it from the renderer.
final class Host: LoomHitPoseHost, LoomMenuPointHost {
    static func localPose(_ e: Element) -> LoomTransform3D? {
        e.style.offsetX == 0 && e.style.offsetY == 0 ? nil : LoomTransform3D.identity.translatedBy(x: e.style.offsetX, y: e.style.offsetY, z: 0)
    }
    func absoluteFrame(_ e: Element) -> CGRect { LoomFocusTraversal.absoluteFrame(e) }  // as in Sources/LoomUI/Focus.swift:22
    func menuSegments(_ e: Element, at point: CGPoint) -> (x: CGFloat, slots: [CGRect])? { nil }
    func tapModifiers(onPress: Bool) -> Value { .list([]) }
}
let host = Host()
func open(_ source: String, _ size: CGSize) throws -> LoomLayoutSession {
    let session = LoomLayoutSession(document: try LoomCompiler.compile(source, trust: .app), measurer: Measurer(), trust: .app, visibleRowsOnly: true)
    _ = session.layout(in: size)
    session.runtime.root.forEachDescendant { if Host.localPose($0) != nil { Host.notePose($0, true) } }
    return session
}
func y(_ r: CGRect?) -> String { r.map { "y \(Int($0.minY))...\(Int($0.maxY))" } ?? "none" }
func numbers(_ v: [Value]) -> String { v.prefix(4).map { "\(Int($0.asDouble!))" }.joined(separator: ", ") }

// the drop-down of the overlays topic, open
let page = try open("""
state at = []
VStack(spacing: 12, alignment: .leading) {
    ZStack(alignment: .topLeading) {
        Button("Sound: Note") { }.id("sound")
        VStack(spacing: 0, alignment: .leading) {
            for s in ["Note", "Chime", "Pulse"] key s { Text(s).padding(h: 12, v: 8).fillWidth().onTap { at = [x, y, rootX, rootY] }.id(s) }
        }.frame(width: 160).offset(y: 34)
    }.frame(height: 28).zIndex(1)
    Spacer()
}.padding(16)
""", CGSize(width: 400, height: 400))
let document = LoomHostedDocument<Host>(runtime: page.runtime, inHitShape: { _, _ in true })
for id in ["sound", "Note", "Chime"] {
    let e = document.element(id: id)!
    print("\(id) is drawn at \(y(host.drawnFrameInRoot(e))), its focus ring at \(y(LoomFocusTraversal.ring(around: e, in: page.runtime)?.frame))")
}
let drawn = host.drawnFrameInRoot(document.element(id: "Chime")!), click = CGPoint(x: drawn.midX, y: drawn.midY)
let (hit, local) = document.hit(click) { $0.style.onTap != nil }!
print("a click at \(Int(click.x)), \(Int(click.y)) on \(hit.style.id) gives x, y, rootX, rootY")
print("  onTap in LoomView        ", numbers(host.tapPointArguments(hit, local)))
print("  onMenu in LoomView       ", numbers(host.menuPointArguments(hit, at: click)))
_ = document.click(at: click)
print("  onTap, LoomHostedDocument", numbers(page.runtime.value(of: "at")!.asList!))

// a button in a pinned section header, 600 pt down
let size = CGSize(width: 300, height: 200)
let list = try open("""
state rows = map(range(100), i => ["id": i, "header": i % 50 == 0])
ScrollView { List(spacing: 0) { for r in rows key r.id {
    if r.header { HStack { Button("Clear") { }.id("clear-\\(r.id)") }.frame(height: 30).fillWidth().sticky() }
    else { Text("Row \\(r.id)").frame(height: 30).fillWidth() }
} } }
""", size)
let scroll: Element = list.runtime.root, rows = list.runtime.lazyForEaches[0]
scroll.scrollOffset.y = 600
_ = list.layout(in: size)
let (header, top) = rows.stickyHeader(top: 600)!
rows.pinnedRow = (list.runtime.realize(rows, row: header)!, top - rows.rowOffsets[header])  // Renderer.stickyPin
list.engine.layout(scroll, in: size)
var clear: Element!
scroll.forEachDescendant { if $0.style.id == "clear-0" { clear = $0 } }
print("Clear in the pinned header is drawn at \(y(host.drawnFrameInRoot(clear))), its focus ring at \(y(LoomFocusTraversal.ring(around: clear, in: list.runtime)?.frame))")
LoomFocusTraversal.reveal(clear) { _, delta in print("Tab to Clear scrolls the list by \(Int(delta))") }

```
</details>

### [controls] Tab visits the rows of a List out of order after scrolling, after adding a row and after changing one

**Severity:** wrong result

**Cause:** Sources/LoomCore/Runtime.swift:1871: realize appends a new row to the end of the children of the list. reconcileLazyEdit (Runtime.swift:7701; kept is filled at :7733 and :7753, the children at :7768) puts the changed rows behind the unchanged ones. Sources/LoomCore/FocusTraversal.swift:17 walks the children as they are. LoomView creates rows with realize (Sources/LoomUI/LoomView.swift:5817, 5841, 5869) and never sorts them. Only LoomLayoutSession does (Sources/LoomCore/LayoutSession.swift:96, orderRealizedRows at :423). LoomView also creates rows ahead of time in turn below and above the screen (LoomRowSpread), so a list that was scrolled at all is affected: with that code a jump to row 100 gave 98 to 107, 97, 108, 96, 109 and so on.

**Expected:** r2 r3 r4 r5 r6 r7, then r0 r1 r2 r3 r4 for both renames, and r100 r0 r1 r2 r3 r4. Sources/LoomCompiler/Docs/input.md:13 and :338 say that Tab and Shift-Tab go through the controls in document order, and docs/architecture.md:291 says the same of LoomView.focusables(). LoomDesktop gets the right order for the same document. The first report named only scrolling up and inserting; changing the title of one row on screen is enough, without any scrolling.

**Actual:**
```
LoomView
  rows 0 to 4 on screen            r0 r1 r2 r3 r4
  rows 5 to 7, then scrolled up    r5 r6 r7 r4 r3 r2
  the host renamed row 1           r0 r2 r3 r4 r1
  an action renamed row 1          r0 r2 r3 r4 r1
  row 100 was added at the top     r0 r1 r2 r3 r4 r100
LoomLayoutSession, which LoomDesktop uses
  scrolled down and up             r15 r16 r17 r18 r19 r20 r21 r22 r23 r24 r25 r26 r27
  the host renamed row 1           r0 r1 r2 r3 r4 r5 r6 r7
  row 100 was added at the top     r100 r0 r1 r2 r3 r4 r5 r6 r7
```
<details><summary>Probe</summary>

```swift
import Foundation
import LoomGeometry
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class Measurer: TextMeasurer {
    func measureText(_ element: Element, maxWidth: CGFloat) -> CGSize { CGSize(width: 60, height: 16) }
    func imageSize(_ element: Element) -> CGSize { .zero }
}
let source = """
state rows = map(range(100), i => ["id": i, "title": "Row \\(i)"])
on rename(i) { rows[i].title = "Renamed" }
ScrollView { List(spacing: 0) { for r in rows key r.id { Button(r.title) { emit("open", r.id) }.frame(height: 40).id("r\\(r.id)") } } }
"""
let size = CGSize(width: 300, height: 200)
func order(_ r: LoomRuntime) -> String {
    LoomFocusTraversal.order(in: r, keeping: nil) { $0.isInteractive(nativeKinds: []) }.map { $0.style.id }.joined(separator: " ")
}
// LoomView: rows are created with LoomRuntime.realize as they come into view and laid out
func view(_ rows: [Int]) throws -> (LoomRuntime, () -> Void) {
    let r = LoomRuntime(document: try LoomCompiler.compile(source, trust: .app), trust: .app), engine = LayoutEngine(measurer: Measurer())
    func layout() { _ = r.flush(); engine.layout(r.root, in: size) }
    layout()
    for row in rows { r.realize(r.lazyForEaches[0], row: row) }
    layout()
    return (r, layout)
}
func edited(_ r: LoomRuntime, _ edit: (inout [Value]) -> Void) { var rows = r.value(of: "rows")!.asList!; edit(&rows); r.set("rows", .list(rows)) }

print("LoomView")
print("  rows 0 to 4 on screen           ", order(try view(Array(0...4)).0))
print("  rows 5 to 7, then scrolled up   ", order(try view([5, 6, 7, 4, 3, 2]).0))
var (r, layout) = try view(Array(0...4))
edited(r) { $0[1] = ["id": 1, "title": "Renamed"] }; layout()
print("  the host renamed row 1          ", order(r))
(r, layout) = try view(Array(0...4))
_ = r.handle("rename", [.int(1)]); layout()
print("  an action renamed row 1         ", order(r))
(r, layout) = try view(Array(0...4))
edited(r) { $0.insert(["id": 100, "title": "New"], at: 0) }; layout()
r.realize(r.lazyForEaches[0], row: 0); layout()
print("  row 100 was added at the top    ", order(r))

print("LoomLayoutSession, which LoomDesktop uses")
let session = LoomLayoutSession(document: try LoomCompiler.compile(source, trust: .app), measurer: Measurer(), trust: .app, visibleRowsOnly: true)
_ = session.layout(in: size)
session.runtime.root.scrollOffset.y = 800; _ = session.layout(in: size)
session.runtime.root.scrollOffset.y = 720; _ = session.layout(in: size)
print("  scrolled down and up            ", order(session.runtime))
session.runtime.root.scrollOffset.y = 0; _ = session.layout(in: size)
edited(session.runtime) { $0[1] = ["id": 1, "title": "Renamed"] }; _ = session.layout(in: size)
print("  the host renamed row 1          ", order(session.runtime))
edited(session.runtime) { $0.insert(["id": 100, "title": "New"], at: 0) }; _ = session.layout(in: size)
print("  row 100 was added at the top    ", order(session.runtime))

```
</details>

### [controls] Segments with glassSize keep the first title on the left in a right-to-left interface

**Severity:** wrong result

**Cause:** Sources/LoomCore/MetalGlassControls.swift:466: MetalGlassSegmentedLayout places the pills from the left edge in the order of the titles and knows no direction. Both hosts give it the titles as they are: Sources/LoomUI/GlassSegments.swift:326 (configureNative, which returns before line 413 sets elementRightToLeft) and Devkit/desktop/Sources/LoomDesktop/GlassPainter.swift:176-179. #969 mirrored only the standard control of LoomDesktop.

**Expected:** The last line should read "Three Two One" and pick Three, like the standard control. Sources/LoomCompiler/Docs/layout.md:215: in a right-to-left interface Segments "put their first item on the right; the selection, clicks and drags follow". The same document changes its order when glass is switched on or off, because the standard control is drawn without glass (Sources/LoomCompiler/Docs/controls.md:110-111).

**Actual:**
```
left to right
  standard control: One Two Three - a click at the left end picks One
  glassSize "xl":   One Two Three - a click at the left end picks One
right to left
  standard control: Three Two One - a click at the left end picks Three
  glassSize "xl":   One Two Three - a click at the left end picks One
```
<details><summary>Probe</summary>

```swift
import Foundation
import LoomGeometry
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class Measurer: TextMeasurer {
    func measureText(_ element: Element, maxWidth: CGFloat) -> CGSize { .zero }
    func imageSize(_ element: Element) -> CGSize { .zero }
}
var clock = 0.0
func fromTheLeft(_ titles: [String], _ x: [CGFloat]) -> String { zip(titles, x).sorted { $0.1 < $1.1 }.map(\.0).joined(separator: " ") }

for rightToLeft in [false, true] {
    let session = LoomLayoutSession(document: try LoomCompiler.compile("""
    state tab = 1
    VStack { Segments(titles: ["One", "Two", "Three"], binding: $tab, glassSize: "xl") }
    """, trust: .app), measurer: Measurer(), trust: .app)
    session.engine.rightToLeft = rightToLeft
    _ = session.layout(in: CGSize(width: 400, height: 60))
    var found: Element?
    session.runtime.root.forEachDescendant { if $0.kind == .segments { found = $0 } }
    let e = found!, titles = LoomSegmentOption.read(e.style.steps).map(\.title), left = CGPoint(x: 12, y: 18)
    print(e.rightToLeft ? "right to left" : "left to right")

    // the standard control, which draws the same document while glass is off
    var standard = LoomSegmentsState()
    standard.layout.bounds = CGRect(x: 0, y: 0, width: 210, height: 40)
    standard.layout.labelSizes = titles.map { CGSize(width: CGFloat($0.count) * 7, height: 16) }
    standard.layout.elementRightToLeft = e.rightToLeft
    _ = standard.apply(index: 1, position: nil, count: titles.count, resets: false)
    _ = standard.press(at: left)
    let picked = standard.release(at: left).pick!.index
    print("  standard control:", fromTheLeft(titles, standard.slots.map(\.midX)), "- a click at the left end picks", titles[picked])

    // the glass control: both hosts give it the titles in the order of the document and nothing about the direction
    let glass = LoomGlassSegmentedInput(labels: titles, size: MetalGlassSegmentSize(name: e.style.glassSize)!, selected: 1, measure: { labels, size in
        MetalGlassSegmentedLayout(labels: labels, advances: labels.map { Double($0.count) * 7 }, size: size)
    }, replay: { LoomGlassReplayClock(time: clock, frameGrid: nil, platterPressLead: nil, hidStallRepeat: nil) })
    clock += 1
    glass.press(at: left)
    clock += 0.1
    let glassPicked = glass.release(at: left)!
    let drawn = titles.indices.map { GlassProgramSegmented.labelBaseline(glass.model.layout, index: $0).x }
    print("  glassSize \"xl\":  ", fromTheLeft(titles, drawn), "- a click at the left end picks", titles[glassPicked])
}

```
</details>

### [controls] Glass Segments in LoomUI stay on a segment that the document refused, even when they are rendered again

**Severity:** wrong result

**Cause:** Sources/LoomUI/Portable/MetalSegmentedPolicy.swift:77: LoomGlassSegmentedSelection.follow compares the value of the document with the last value that the document gave, not with the segment that the control shows. After a refused pick both are 0, so nothing moves. During a press line 81 records the new value as applied although the control did not move to it. It is the rule that SegmentedGlass.configure in LoomDesktop had before #2074 (now Devkit/desktop/Sources/LoomDesktop/GlassControls.swift:99-100). It runs from Sources/LoomUI/Portable/SegmentedControlInput.swift:44 each time the view is rendered (Sources/LoomUI/GlassSegments.swift:338). Correction to the first report: a refused pick alone does not render the control again (pickSegment, Sources/LoomUI/LoomView.swift:4484), so until something else does, the standard control stays on the refused segment too. A fix in follow alone shows only at the next render.

**Expected:** The glass control should show One from the first render on, as the standard control does, and Two in the second case. Sources/LoomCompiler/Docs/state.md:66: a plain-value control writes nothing, "its action decides what changes, so the host or a validation can refuse a value". LoomDesktop had the same fault. #2074, now merged, fixed it there (fix 9) and tests both cases: Devkit/desktop/Tests/LoomDesktopTests/GlassTests.swift:600 and :604. LoomUI was left out. To weigh against this: Tests/LoomUIPortableTests/MetalSegmentedPolicyTests.swift:71-72 pins today's answer for a value that arrives during a press, so that assertion has to change with a fix.

**Actual:**
```
clicked Three, the document refuses it and disables the control, selected is 0
  render 1: glass control Three, standard control One
  render 2: glass control Three, standard control One
  render 3: glass control Three, standard control One
selected became 1 during a press that was cancelled, rendered 3 more times: glass control One
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

let titles = ["One", "Two", "Three"]
var clock = 0.0
// the glass control of LoomUI. show() is what SegmentsLayer.configureNative does each time the view is rendered
final class Glass {
    let input = LoomGlassSegmentedInput(labels: titles, size: .extraLarge, selected: 0, measure: { labels, size in
        MetalGlassSegmentedLayout(labels: labels, advances: labels.map { Double($0.count) * 7 }, size: size)
    }, replay: { LoomGlassReplayClock(time: clock, frameGrid: nil, platterPressLead: nil, hidStallRepeat: nil) })
    func point(_ i: Int) -> CGPoint { CGPoint(x: input.model.layout.pillFrames[i].midX, y: 18) }
    func press(_ i: Int) { input.press(at: point(i)); clock += 0.1 }
    func release(_ i: Int) -> Int { input.release(at: point(i))! }
    func show(_ selected: Int) { _ = input.configure(labels: titles, size: .extraLarge, selected: selected, dark: false, key: true); clock += 5 }
    var shown: String { titles[input.model.state(at: clock).selected] }
}
var standard = LoomSegmentsState()
standard.layout.bounds = CGRect(x: 0, y: 0, width: 210, height: 40)
standard.layout.labelSizes = titles.map { CGSize(width: CGFloat($0.count) * 7, height: 16) }
_ = standard.apply(index: 0, position: nil, count: 3, resets: false)

let runtime = LoomRuntime(document: try LoomCompiler.compile("""
state tab = 0
state asking = false
Segments(titles: ["One", "Two", "Three"], selected: tab, glassSize: "xl").disabled(asking)
    .onChange { if newValue == 2 { asking = true } else { tab = newValue } }
""", trust: .app), trust: .app)
let segments: Element = runtime.root
func document() -> Int { _ = runtime.flush(); return Int(segments.style.value) }

let glass = Glass()
glass.press(2)
let picked = glass.release(2)
_ = standard.press(at: CGPoint(x: 180, y: 20)); _ = standard.release(at: CGPoint(x: 180, y: 20))
runtime.perform(action: segments.style.onChange!, on: segments, arguments: [.int(picked)])
print("clicked \(titles[picked]), the document refuses it and disables the control, selected is \(document())")
for render in 1...3 {
    glass.show(document())
    _ = standard.apply(index: document(), position: nil, count: 3, resets: false)
    print("  render \(render): glass control \(glass.shown), standard control \(titles[standard.selectedIndex!])")
}

let held = Glass()
held.press(2)
held.show(1)
held.input.cancel()
for _ in 0..<3 { held.show(1) }
print("selected became 1 during a press that was cancelled, rendered 3 more times: glass control", held.shown)

```
</details>

### [controls] Control or Command with Shift and a digit never reaches on key in an add-on view

**Severity:** wrong result

**Cause:** Sources/LoomCore/InputEvents.swift:90: shortcut looks only at the characters of the event and drops everything outside a...z and 0...9 (line 94). It gets the key code, and the table of digit keys is in the same type (line 67), but it does not use it. Called from Sources/LoomUI/KeyRouting.swift:10 for on key (Sources/LoomUI/LoomView.swift:4685) and from LoomView.fieldKeyName (Sources/LoomUI/HostTypes.swift:59) for on fieldKey.

**Expected:** on key("1", [shift, ctrl]) and on key("2", [shift, cmd]). Sources/LoomCompiler/Docs/input.md:301-302: a view with routesShortcutKeys gets "the Control and Command letter and digit shortcuts", "named by the lowercase letter or digit with its modifiers". Letters with Shift work. key("ctrl+shift+1") in a document test does reach on key, and input.md:305 says that key(...) sends a key as the user would, so a test passes where the keyboard does nothing. No key event was produced on a Mac; that Shift stays applied in charactersIgnoringModifiers is from Apple's documentation. The French keyboard case of the first report is left out, because the documentation does not say what Control with the unshifted "&" key should be called.

**Actual:**
```
Control+1                      on key("1", [ctrl])
Control+Shift+L                on key("l", [shift, ctrl])
key("ctrl+shift+1") in a test  on key("1", [shift, ctrl])
Control+Shift+1 on a keyboard  nothing
Command+Shift+2 on a keyboard  nothing
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCore

// LoomView.shortcutKeyName passes the key code, charactersIgnoringModifiers and the modifiers of a key event.
// Apple: "The characters generated by a key event as if no modifier key (except for Shift) applies." So Shift+L is "L" and Shift+1 is "!" on a US keyboard.
// key("ctrl+shift+1") in a document test sends the character "1" (Sources/LoomCore/KeyChord.swift, Sources/LoomUI/Automation.swift:354).
func onKey(_ code: UInt16, _ characters: String, _ modifiers: LoomModifierFlags) -> String {
    LoomKeyNames.shortcut(code, characters: characters, modifiers: modifiers).map { "on key(\"\($0)\", \(modifiers.names.text))" } ?? "nothing"
}
print("Control+1                     ", onKey(18, "1", [.control]))
print("Control+Shift+L               ", onKey(37, "L", [.control, .shift]))
print("key(\"ctrl+shift+1\") in a test ", onKey(18, "1", [.control, .shift]))
print("Control+Shift+1 on a keyboard ", onKey(18, "!", [.control, .shift]))
print("Command+Shift+2 on a keyboard ", onKey(19, "@", [.command, .shift]))

```
</details>

### [animation] A huge `turns` in Text(…).roll ends the app on macOS, even from an untrusted document

**Severity:** ends the app

**Cause:** Lines as on origin/main 1613cce9. Sources/LoomUI/Portable/TextRollModel.swift:18 `turns = max(0, min(5, Int(t)))` checks only `isFinite` and converts before it clamps, so a finite number outside the range of Int traps. TextLayer.configure calls it for every Text with `.roll` (Sources/LoomUI/Layers.swift:1473), without a check of the trust. I ran the portable initialiser on Linux, not the macOS renderer. LoomDesktop does not play `roll`, so only LoomUI hosts end.

**Expected:** 5, as for `turns: 9`, and 0 for a huge negative number. The initialiser clamps to 0…5, and Tests/LoomUIPortableTests/LayerTransitionsTests.swift:15 and 22 expect 9 to become 5. Sources/LoomCompiler/Docs/metrics.md:142 describes `turns` only as a cap: `value + 10 * min(turns, prefix / 10)`. Other decoders clamp before they convert, for example Sources/LoomCore/StoryRing.swift:45 `Int(max(0, min(x, 1_000_000)))`. Merged pull requests #691, #911 and #1378 fixed the same kind of crash elsewhere because documents can be untrusted.

**Actual:**
```
turns: 2
  -> 2
turns: 9
  -> 5
turns: 10000000000000000000
Swift/IntegerTypes.swift:8859: Fatal error: Double value cannot be converted to Int because the result would be greater than Int.max
*** Program crashed: Illegal instruction ***
2 TextRollSpec.init(_:) in probe
probe exit 132

(`pow(10, 30)` and `0 - pow(10, 30)` crash the same way, also after the document was encoded and decoded.)
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

setvbuf(stdout, nil, _IONBF, 0)
for turns in ["2", "9", "10000000000000000000"] {
    let document = try LoomCompiler.compile("Text(\"1,234\").roll(at: 5, turns: \(turns))", trust: .untrusted)
    let runtime = LoomRuntime(document: document, trust: .untrusted)
    _ = runtime.flush()
    print("turns:", turns)
    print("  ->", TextRollSpec(runtime.root.style.roll)!.turns)   // what TextLayer.configure does with .roll
}
```
</details>

### [animation] Counters roll the wrong way for negative amounts when the currency symbol has a letter or a space (-R$ 6,00 to -R$ 5,00 rolls down)

**Severity:** wrong result

**Cause:** Sources/LoomCore/CounterText.swift:122-123 on origin/main 1613cce9 (file unchanged since the engine base): between the minus and the first digit only `isCurrencySymbol` characters are skipped. A letter (R$, kr, CHF, CA$), a space (-₪ 6.00), a dot, a bidi mark or a percent sign hides the minus, and the amount is compared as a positive number. LoomDesktop (Sources/LoomCore/CounterRoll.swift:80) and LoomUI (Sources/LoomUI/Portable/CounterRollPlan.swift:23) both use this comparison. Of the 69 currencies, 55 have letters in the symbol, 13 a symbol and a space, and one a bidi mark. A fix must keep `COVID-19` positive (Tests/LoomTests/CounterRollTests.swift:28).

**Expected:** All of them roll up. Sources/LoomCompiler/Docs/text.md:270: "digits go up when the number grows and down when it shrinks" (also metrics.md:135). `-$6.00` to `-$5.00` already does. #830 fixed the direction for negative numbers, and row 15 of #1872 fixed it for a minus before a currency symbol, but only for one-character symbols that touch the digits. All the texts here come from Loom's own formatters: `format.currency`, `formatCurrency` and `formatPercent`.

**Actual:**
```
format.currency [en] -$6.00 -> -$5.00 (the number grows): LoomDesktop up, LoomUI up
format.currency [en] -R$ 6,00 -> -R$ 5,00 (the number grows): LoomDesktop DOWN, LoomUI DOWN
format.currency [en] -₪ 6.00 -> -₪ 5.00 (the number grows): LoomDesktop DOWN, LoomUI DOWN
format.currency [en] -HK$6.00 -> -HK$5.00 (the number grows): LoomDesktop DOWN, LoomUI DOWN
format.currency [en] -kr 6,00 -> -kr 5,00 (the number grows): LoomDesktop DOWN, LoomUI DOWN
formatCurrency [en] -$6.00 -> -$5.00 (the number grows): LoomDesktop up, LoomUI up
formatCurrency [en] -CHF 6.00 -> -CHF 5.00 (the number grows): LoomDesktop DOWN, LoomUI DOWN
formatCurrency [en] -CA$6.00 -> -CA$5.00 (the number grows): LoomDesktop DOWN, LoomUI DOWN
formatCurrency [pt_BR] -R$ 6,00 -> -R$ 5,00 (the number grows): LoomDesktop DOWN, LoomUI DOWN
formatPercent [tr] -%6 -> -%5 (the number grows): LoomDesktop DOWN, LoomUI DOWN
format.currency: wrong in 69 of 159 currencies
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class App: LoomEnvironment {
    let loomLocale: Locale
    init(_ locale: String) { loomLocale = Locale(identifier: locale) }
    func localized(_ key: String) -> String { key }
}
/// The text of a counter, written by Loom's own formatters.
func text(_ expression: String, _ locale: String) throws -> String {
    let runtime = LoomRuntime(document: try LoomCompiler.compile("import format\nText(\(expression)).counter()"), environment: App(locale), libraries: .standard, trust: .app)
    _ = runtime.flush()
    return runtime.root.style.text
}
/// LoomDesktop: a new digit comes from below (up) when the number grows and from above when it shrinks.
func desktop(_ from: String, _ to: String) -> String {
    func line(_ text: String) -> LoomCounterRoll.Line {
        let segments = LoomCounterText.segments(text, count: text)
        return LoomCounterRoll.Line(segments: segments, edges: (0 ... segments.count).map { Double($0) * 8 }, width: Double(segments.count) * 8, origin: 0)!
    }
    var counter = LoomCounterRoll(line(from))
    counter.change(to: line(to), reversed: false, at: 0)
    return counter.glyphs(at: 0).last { $0.pose != .rest }!.pose.offset > 0 ? "up" : "DOWN"
}
/// LoomUI on macOS
func mac(_ from: String, _ to: String) -> String {
    func glyphs(_ text: String) -> [CounterRollPlan.Glyph] {
        LoomCounterText.segments(text, count: text).enumerated().map { .init(segment: $1, position: CGPoint(x: CGFloat($0) * 8, y: 0)) }
    }
    return CounterRollPlan(from: glyphs(from), leaving: [], to: glyphs(to), animated: true, reversed: false).direction > 0 ? "up" : "DOWN"
}
for (locale, function, six, five) in [("en", "format.currency", "-600, \"USD\"", "-500, \"USD\""), ("en", "format.currency", "-600, \"BRL\"", "-500, \"BRL\""), ("en", "format.currency", "-600, \"ILS\"", "-500, \"ILS\""),
                                      ("en", "format.currency", "-600, \"HKD\"", "-500, \"HKD\""), ("en", "format.currency", "-600, \"NOK\"", "-500, \"NOK\""),
                                      ("en", "formatCurrency", "-6, \"USD\"", "-5, \"USD\""), ("en", "formatCurrency", "-6, \"CHF\"", "-5, \"CHF\""), ("en", "formatCurrency", "-6, \"CAD\"", "-5, \"CAD\""),
                                      ("pt_BR", "formatCurrency", "-6, \"BRL\"", "-5, \"BRL\""), ("tr", "formatPercent", "-0.06", "-0.05")] {
    let a = try text("\(function)(\(six))", locale), b = try text("\(function)(\(five))", locale)
    print("\(function) [\(locale)]", a, "->", b, "(the number grows): LoomDesktop", desktop(a, b) + ", LoomUI", mac(a, b))
}
var wrong = 0, all = 0
for code in Locale.commonISOCurrencyCodes {
    guard case let .string(a) = LoomLibraries.standard.callPure("format.currency", [.int(-60000), .string(code)]),
          case let .string(b) = LoomLibraries.standard.callPure("format.currency", [.int(-50000), .string(code)]) else { continue }
    all += 1
    if desktop(a, b) == "DOWN" { wrong += 1 }
}
print("format.currency: wrong in", wrong, "of", all, "currencies")
```
</details>

### [animation] animation(spring:bounce:) and .spring(response:) ignore `duration` and `springDuration`, also a duration of 0

**Severity:** wrong result

**Cause:** Sources/LoomCore/Motion.swift:152-155 on origin/main 1613cce9: when `spring:` or `response:` is present, `LoomCurve.parse` returns `spring(response:bounce:delay:)` at once and never reads `springDuration` or `duration`. The physical branch (160-166) and the named springs (184-193) do read them. `colorAnimation` uses the same parser.

**Expected:** The second line of each pair plays like the first: 0.2 s, and no animation for a duration of 0.
- Sources/LoomCompiler/Docs/animation.md:43: "Springs take either `spring: response, bounce:` or the physical `stiffness:, damping:, mass:`. `springDuration: s, duration: d` plays `s` seconds of the spring in `d`; a playback duration of 0 disables the animation for that update."
- animation.md:42: a named spring "with `duration: s` … plays in `s` seconds".
- `.spring(bounce: 0.2)` and `.spring(response: 0.5, bounce: 0.2)` are the same spring. Tests/LoomTests/MotionParsingTests.swift:167 and 170 assert that these spellings are equal, yet only the first one takes the duration.

Corrected against the original report: a physical spring also needs both durations, because effect-metrics.md:28 says "Set both durations to control playback". `spring: 0.5, bounce: 0.2, duration: 0` without `springDuration` is therefore not a proof on its own.

**Actual:**
```
animation(stiffness: 157.9, damping: 20.1, mass: 1, springDuration: 0.5, duration: 0.2) -> plays 0.2 s
animation(spring: 0.5, bounce: 0.2, springDuration: 0.5, duration: 0.2) -> plays 0.687 s
animation(stiffness: 157.9, damping: 20.1, mass: 1, springDuration: 0.5, duration: 0) -> plays 0.0 s (no curve: lands at once)
animation(spring: 0.5, bounce: 0.2, springDuration: 0.5, duration: 0) -> plays 0.687 s
animation(.spring(bounce: 0.2), duration: 0.2) -> plays 0.2 s
animation(.spring(response: 0.5, bounce: 0.2), duration: 0.2) -> plays 0.687 s
animation(.spring(bounce: 0.2), duration: 0) -> plays 0.0 s (no curve: lands at once)
animation(.spring(response: 0.5, bounce: 0.2), duration: 0) -> plays 0.687 s

(There is no compiler warning. The physical spring has the same stiffness and damping as response 0.5 with bounce 0.2.)
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomCoreAnimation

for m in ["stiffness: 157.9, damping: 20.1, mass: 1, springDuration: 0.5, duration: 0.2", "spring: 0.5, bounce: 0.2, springDuration: 0.5, duration: 0.2",
          "stiffness: 157.9, damping: 20.1, mass: 1, springDuration: 0.5, duration: 0", "spring: 0.5, bounce: 0.2, springDuration: 0.5, duration: 0",
          ".spring(bounce: 0.2), duration: 0.2", ".spring(response: 0.5, bounce: 0.2), duration: 0.2",
          ".spring(bounce: 0.2), duration: 0", ".spring(response: 0.5, bounce: 0.2), duration: 0"] {
    var warnings: [String] = []
    let document = try LoomCompiler.compile("Rect().animation(\(m))", warnings: { warnings.append($0.message) })
    let runtime = LoomRuntime(document: document, trust: .app)
    _ = runtime.flush()
    let style = runtime.root.style
    print("animation(\(m)) -> plays", (style.animation * 1000).rounded() / 1000, "s" + (style.animationCurve == nil ? " (no curve: lands at once)" : ""), warnings.isEmpty ? "" : "\(warnings)")
}
```
</details>

### [animation] pushNumeric pushes negative numbers the wrong way in Hebrew, Arabic, Persian and Urdu

**Severity:** wrong result

**Cause:** Sources/LoomCore/ContentTransition.swift:71 on origin/main 1613cce9 (file unchanged since the engine base): the sign is found with `text.hasPrefix("-") || text.hasPrefix("\u{2212}")`. In these languages the system writes U+200E, U+200F or U+061C before the minus, and trimming whitespace does not remove those marks. The number is read as positive, and -3 and 3 count as equal. The macOS copy has the same check at Sources/LoomUI/Layers.swift:1821, so both need the fix. I ran only the portable one.

**Expected:** "from the top" everywhere, as in English. Sources/LoomCompiler/Docs/animation.md:139: "`pushNumeric` pushes the full integer label in from the top when the value increases and from the bottom when it decreases." Negative numbers are meant to work: Tests/LoomTests/ContentTransitionTests.swift:22 covers -3 to −4.

Corrected against the original report: `counter()` reads the numbers of these four languages correctly, but not everywhere. In 17 locales (Kashmiri, Luri, Mazanderani and others) a second mark stands after the minus, and `counter()` is wrong there too. That part has the cause of the currency report.

**Actual:**
```
en -5 is written U+2D U+35 ["5 to 6: from the top", "-6 to -5: from the top", "-5 to 1: from the top", "-3 to 3: from the top"]
he -5 is written U+200E U+2D U+35 ["5 to 6: from the top", "-6 to -5: from the BOTTOM", "-5 to 1: from the BOTTOM", "-3 to 3: NO PUSH"]
ar_EG -5 is written U+61C U+2D U+665 ["5 to 6: from the top", "-6 to -5: from the BOTTOM", "-5 to 1: from the BOTTOM", "-3 to 3: NO PUSH"]
fa -5 is written U+200E U+2212 U+6F5 ["5 to 6: from the top", "-6 to -5: from the BOTTOM", "-5 to 1: from the BOTTOM", "-3 to 3: NO PUSH"]
ur -5 is written U+200E U+2D U+35 ["5 to 6: from the top", "-6 to -5: from the BOTTOM", "-5 to 1: from the BOTTOM", "-3 to 3: NO PUSH"]
wrong in 63 of 1034 locales: ["ar", "ckb", "fa", "he", "ks", "lrc", "mzn", "pa", "ps", "sd", "ur", "uz"]
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

final class App: LoomEnvironment {
    let loomLocale: Locale
    init(_ locale: String) { loomLocale = Locale(identifier: locale) }
    func localized(_ key: String) -> String { key }
}
let document = try LoomCompiler.compile("state n = 0\nText(formatNumber(n)).contentTransition(\"pushNumeric\")")
/// Which way the label moves for each change, as LoomDesktop asks for it. LoomUI has the same rule in Layers.swift.
func ways(_ locale: String, _ changes: [(Int, Int)]) -> (label: String, ways: [String]) {
    let runtime = LoomRuntime(document: document, environment: App(locale), trust: .app)
    func label(_ n: Int) -> String { runtime.set("n", .int(n)); _ = runtime.flush(); return runtime.root.style.text }
    return (label(-5), changes.map { from, to in
        let old = label(from), new = label(to)
        let push = LoomContentTransition.text("pushNumeric", from: old, to: new, reducesMotion: false)
        return "\(from) to \(to): " + (push.map { $0.entersFrom < 0 ? "from the top" : "from the BOTTOM" } ?? "NO PUSH")
    })
}
for locale in ["en", "he", "ar_EG", "fa", "ur"] {
    let shown = ways(locale, [(5, 6), (-6, -5), (-5, 1), (-3, 3)])
    print(locale, "-5 is written", shown.label.unicodeScalars.map { "U+" + String($0.value, radix: 16, uppercase: true) }.joined(separator: " "), shown.ways)
}
let wrong = Locale.availableIdentifiers.filter { ways($0, [(-6, -5)]).ways != ["-6 to -5: from the top"] }
print("wrong in", wrong.count, "of", Locale.availableIdentifiers.count, "locales:", Set(wrong.map { $0.split(separator: "_")[0] }).sorted())
```
</details>

### [animation] A counter rolls the wrong way when a number of 1,000 or more has exactly three decimals (1,234.567 to 1,234.6 rolls down)

**Severity:** wrong result

**Cause:** Sources/LoomCore/CounterText.swift:128-137 `decimalPoint` on origin/main 1613cce9 (file unchanged since the engine base). Line 136 rejects the last separator whenever exactly three digits follow it, without looking at an earlier separator of another kind. 1,234.567 is then compared as 1234567 with 1234.6. Line 130 knows only "." and ",", so a space or an apostrophe as grouping separator is not considered at all. #1872 added this rule and handled only numbers without a grouping separator.

**Expected:** Up when the number grows, down when it shrinks (Sources/LoomCompiler/Docs/text.md:270, metrics.md:135).

A single separator before three digits is ambiguous, and Tests/LoomTests/CounterRollTests.swift:32 reads it as grouping ("999" to "1.000"). Here a different grouping separator already stands before it, so it can only be the decimal separator. `9.125` to `9.5` also rolls down, but that is the ambiguous case and not part of this report.

Plain `formatNumber` is enough to see it, because it writes up to three decimals. In 100,000 random changes of amounts between 1,000 and 9,999 with up to four decimals, 8 % rolled the wrong way.

**Actual:**
```
formatNumber [en] 1,234.567 -> 1,234.6 (the number grows): LoomDesktop DOWN, LoomUI DOWN
formatNumber [de] 1.234,567 -> 1.234,6 (the number grows): LoomDesktop DOWN, LoomUI DOWN
formatNumber [ru] 1 234,567 -> 1 234,6 (the number grows): LoomDesktop DOWN, LoomUI DOWN
formatUnits [en] 1,234.567 -> 1,235 (the number grows): LoomDesktop DOWN, LoomUI DOWN
formatUnits [en] 1,234.6 -> 1,234.567 (the number shrinks): LoomDesktop up, LoomUI up
format.currency [en] 1,234.567 -> 1,234.6 (the number grows): LoomDesktop DOWN, LoomUI DOWN
formatUnits [en] 1,234.5678 -> 1,234.6 (the number grows): LoomDesktop up, LoomUI up
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class App: LoomEnvironment {
    let loomLocale: Locale
    init(_ locale: String) { loomLocale = Locale(identifier: locale) }
    func localized(_ key: String) -> String { key }
}
/// The text of a counter, written by Loom's own formatters.
func text(_ expression: String, _ locale: String) throws -> String {
    let runtime = LoomRuntime(document: try LoomCompiler.compile("import format\nText(\(expression)).counter()"), environment: App(locale), libraries: .standard, trust: .app)
    _ = runtime.flush()
    return runtime.root.style.text
}
/// LoomDesktop: a new digit comes from below (up) when the number grows and from above when it shrinks.
func desktop(_ from: String, _ to: String) -> String {
    func line(_ text: String) -> LoomCounterRoll.Line {
        let segments = LoomCounterText.segments(text, count: text)
        return LoomCounterRoll.Line(segments: segments, edges: (0 ... segments.count).map { Double($0) * 8 }, width: Double(segments.count) * 8, origin: 0)!
    }
    var counter = LoomCounterRoll(line(from))
    counter.change(to: line(to), reversed: false, at: 0)
    return counter.glyphs(at: 0).last { $0.pose != .rest }!.pose.offset > 0 ? "up" : "DOWN"
}
/// LoomUI on macOS
func mac(_ from: String, _ to: String) -> String {
    func glyphs(_ text: String) -> [CounterRollPlan.Glyph] {
        LoomCounterText.segments(text, count: text).enumerated().map { .init(segment: $1, position: CGPoint(x: CGFloat($0) * 8, y: 0)) }
    }
    return CounterRollPlan(from: glyphs(from), leaving: [], to: glyphs(to), animated: true, reversed: false).direction > 0 ? "up" : "DOWN"
}
for (locale, old, new, way) in [
    ("en", "formatNumber(1234.567)", "formatNumber(1234.6)", "grows"), ("de", "formatNumber(1234.567)", "formatNumber(1234.6)", "grows"), ("ru", "formatNumber(1234.567)", "formatNumber(1234.6)", "grows"),
    ("en", "formatUnits(1234567000000, 9, 4)", "formatUnits(1235000000000, 9, 4)", "grows"), ("en", "formatUnits(1234600000000, 9, 4)", "formatUnits(1234567000000, 9, 4)", "shrinks"),
    ("en", "format.currency(1234567000000, \"TON\", true)", "format.currency(1234600000000, \"TON\", true)", "grows"),
    ("en", "formatUnits(1234567800000, 9, 4)", "formatUnits(1234600000000, 9, 4)", "grows"),
] {
    let a = try text(old, locale), b = try text(new, locale)
    print(old.prefix { $0 != "(" }, "[\(locale)]", a, "->", b, "(the number \(way)): LoomDesktop", desktop(a, b) + ", LoomUI", mac(a, b))
}
```
</details>

### [animation] An appearing view ignores the duration of its side in .transition("fade/0.5|fade/0.5")

**Severity:** wrong result

**Cause:** Sources/LoomUI/Portable/EntranceTracks.swift:58 on origin/main 1613cce9: without a curve on the side the fade is `curve.map(Motion.curve) ?? .timed(max(0.2, animation), .plain)`. The `duration` that Renderer.appear passes in (Sources/LoomUI/Renderer.swift:3254) already holds the side's own seconds (Sources/LoomCore/SideMotion.swift:8-10), but it is used only when the side also names a curve (lines 56-57). The same line gives `.transition(.fade).animation(0.5)` 0.2 s on the way in and 0.5 s on the way out. The rule is portable, but only the macOS renderer plays entrances today; LoomDesktop has them open in #1339. I ran the portable rule, not macOS.

**Expected:** 0.5 s in every line. Sources/LoomCompiler/Docs/animation.md:63: "Suffixes on a side: `/0.2` its own duration". effect-metrics.md:22: "`/seconds` gives that side its own duration with easeInOut".

Everything around this fade already does so:
- The exit side of the same string fades 0.5 s (Tests/LoomUITests/TransitionSideCurveTests.swift:45-48).
- `grow/0.5` lasts 0.5 s.
- The blur of the same side runs 0.5 s (Renderer.swift:3243).
- A hosted Media with the same transition fades 0.5 s easeInOut (Sources/LoomCore/HostedMotion.swift:76-78), so a view and the Media beside it appear at different speeds.
- Tests/LoomUIPortableTests/SideMotionTests.swift:21-24 expects 0.4 s easeInOut for the enter side of `fade/0.4`.

animation.md:67 also says "A side without a curve keeps today's timing". The exit test above shows that this means its own duration with the default easing. No test records the present entrance: EntranceTracksTests has `fade`, `fade/0.4/linear` and `fade/0.4/spring`, but not `fade/0.4`.

**Actual:**
```
.transition("fade/0.5|fade/0.5") in withAnimation(0.25): the side lasts 0.5 s, the view fades in 0.25 s
.transition("fade/0.5|fade/0.5") in withAnimation(1.0): the side lasts 0.5 s, the view fades in 1.0 s
.transition("fade/0.5/easeInOut|fade/0.5/easeInOut") in withAnimation(0.25): the side lasts 0.5 s, the view fades in 0.5 s
.transition("grow/0.5|shrink/0.5") in withAnimation(0.25): the side lasts 0.5 s, the view fades in 0.5 s
.transition(.fade).animation(0.5) in withAnimation(0.0): the side lasts 0.5 s, the view fades in 0.2 s
.transition(.fade).animation(duration: 0.5) in withAnimation(0.0): the side lasts 0.5 s, the view fades in 0.5 s
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomCoreAnimation
@testable import LoomUI

func show(_ modifiers: String, update: Double) throws {
    let runtime = LoomRuntime(document: try LoomCompiler.compile("Rect()\(modifiers)"), trust: .app)
    _ = runtime.flush()
    let style = runtime.root.style, side = LoomTransition(style.transition).enter
    // the same two calls as Renderer.appear: the duration of the side, then its tracks
    let motion = LoomSideMotion(side, animation: style.animation, curve: style.animationCurve)
    let tracks = LoomEntranceTrack.tracks(side, duration: motion.duration, curve: style.animationCurve, animation: update, outside: 0)
    let seconds: Double
    switch tracks.first(where: { $0.property == .opacity })!.motion {
    case let .timed(s, _): seconds = s
    case let .curve(c): seconds = c.duration
    case let .spring(_, s): seconds = s ?? .nan
    }
    print("\(modifiers) in withAnimation(\(update)): the side lasts \(motion.duration) s, the view fades in \(seconds) s")
}
try show(".transition(\"fade/0.5|fade/0.5\")", update: 0.25)
try show(".transition(\"fade/0.5|fade/0.5\")", update: 1)
try show(".transition(\"fade/0.5/easeInOut|fade/0.5/easeInOut\")", update: 0.25)
try show(".transition(\"grow/0.5|shrink/0.5\")", update: 0.25)
try show(".transition(.fade).animation(0.5)", update: 0)
try show(".transition(.fade).animation(duration: 0.5)", update: 0)
```
</details>

### [animation] animation(duration: 30) ends after 10 seconds in an app document, animation(30) after 30

**Severity:** wrong result

**Cause:** Sources/LoomCore/Motion.swift:173 on origin/main 1613cce9: `durationValue.map { max(0, min(10, $0)) }` cuts every duration given with a label or beside a curve at 10 s, whatever the trust. The plain number (line 198) passes unlimited, and LoomUI limits it later by trust (Sources/LoomUI/Renderer.swift:1834 and 2559). Lines 162-164 cut `springDuration` and `duration` of a physical spring in the same way.

For `colorAnimation(30)` nothing cuts it later: Sources/LoomCore/Style.swift:3029 stores it, and Renderer.swift:1825 and 2562 use it as it is.

One test records the present value, so a fix has to change it: Tests/LoomTests/MotionParsingTests.swift:108-114 expects 10 for a duration of 12. It came with #1645.

**Expected:** 30 s in an app document in every spelling, and at most 10 s in an untrusted one. Sources/LoomCompiler/Docs/animation.md:303: "Untrusted documents: animation and keyframe durations up to 10 s … App and user documents have far higher caps." LoomUI's own limit is 600 s for app and user documents and 10 s for untrusted ones (Sources/LoomUI/Surface.swift:57-58). animation.md:38 lists `animation(seconds)` and `animation(duration: s, …)` as spellings of one thing. A 30 s linear fill, such as a story progress bar, is full after 10 s, without a warning.

**Actual:**
```
app document: animation(30) -> plays 30.0 s
app document: animation(duration: 30) -> plays 10.0 s
app document: animation(duration: 30, curve: .linear) -> plays 10.0 s
app document: animation(.linear(duration: 30)) -> plays 10.0 s
app document: animation(30, curve: .linear) -> plays 10.0 s
app document: keyframes(opacity: [0, 1], duration: 30) -> plays 30.0 s
untrusted document: colorAnimation(30) -> plays 30.0 s
untrusted document: colorAnimation(duration: 30) -> plays 10.0 s
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomCoreAnimation

func style(_ modifier: String, _ trust: LoomTrust) throws -> ElementStyle {
    let runtime = LoomRuntime(document: try LoomCompiler.compile("Rect().\(modifier)", trust: trust), trust: trust)
    _ = runtime.flush()
    return runtime.root.style
}
for m in ["animation(30)", "animation(duration: 30)", "animation(duration: 30, curve: .linear)", "animation(.linear(duration: 30))", "animation(30, curve: .linear)"] {
    print("app document:", m, "-> plays", try style(m, .app).animation, "s")
}
print("app document: keyframes(opacity: [0, 1], duration: 30) -> plays", try style("keyframes(opacity: [0, 1], duration: 30)", .app).keyframes!.duration, "s")
for m in ["colorAnimation(30)", "colorAnimation(duration: 30)"] {
    print("untrusted document:", m, "-> plays", try style(m, .untrusted).colorCurve!.duration, "s")
}
```
</details>

### [colors-svg-shaders] A Path whose arc radius shrinks towards zero ends the app on macOS

**Severity:** ends the app

**Cause:** Sources/LoomCore/PathData.swift:123-146 (addArc), unchanged on origin/main 1613cce9. rx * rx underflows to 0, lambda becomes infinite, the radii are scaled to infinity and delta is NaN; line 146 `Int((abs(delta) / (.pi / 2)).rounded(.up))` traps. The finite check of SVG.swift:1602 is missing. On macOS every Path, path mask, path glass and path keyframe goes through it (Sources/LoomCoreAnimationCA/QuartzRenderer.swift:208 parsePath, called from Sources/LoomUI/Effects.swift:857 and :1000, Glass.swift:502).

**Expected:** No crash. The SVG importer draws a straight line to the end point for the same data: LoomSVG.compile gives verbs [0, 1] and points [0, 0, 10, 10] for 1e-154 and 1e-200. LoomDesktop parses Path data with that importer (Devkit/desktop/Sources/LoomDesktop/Images.swift:133). Sources/LoomCompiler/Docs/views.md:85 says "The data is parsed as SVG parses it", so both parsers must agree, and the importer has the guard for this case (Sources/LoomCompiler/SVG.swift:1602 `guard delta.isFinite else { line(x2, y2); return }`). Do not cite a rule that no document may end the app: docs/unsafe.md:16 leaves availability out of the guarantee. Cite the accepted reports of the same kind instead: #691, #1387, #1786, #1943.

**Actual:**
```
tick 500: M0 0 A2.443949090799684e-150 2.443949090799684e-150 0 0 1 10 10
tick 513: M0 0 A2.983336292480083e-154 2.983336292480083e-154 0 0 1 10 10
*** Program crashed: Illegal instruction ***
0 static LoomPathData.addArc(to:from:radii:rotation:large:sweep:end:) + 4698 in probe
probe exit 132

Other inputs, checked one by one: `A1e-150 1e-150` draws a half circle; `A1e-154 1e-154`, `A1e-200 1e-200` and `A1e-200 5` (only one tiny radius) end the process. Radius 0 draws a line. Run on Linux with the shared parser; that macOS calls it was read in the code, not run.
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

setvbuf(stdout, nil, _IONBF, 0)

final class Sink: LoomPathSink {
    func pathMove(_ point: CGPoint) {}
    func pathLine(_ point: CGPoint) {}
    func pathCurve(_ point: CGPoint, control1: CGPoint, control2: CGPoint) {}
    func pathQuad(_ point: CGPoint, control: CGPoint) {}
    func pathClose() {}
}

let document = try LoomCompiler.compile("""
state r = 8.0
on tick() { r = r / 2 }
Path("M0 0 A\\(r) \\(r) 0 0 1 10 10").border(.accent, 2).frame(width: 20, height: 20)
""", trust: .untrusted)
let runtime = LoomRuntime(document: document, trust: .untrusted)
_ = runtime.flush()
for tick in 0 ... 600 {
    let data = runtime.root.style.pathData
    if tick % 100 == 0 || tick > 512 { print("tick \(tick): \(data)") }
    guard LoomPathData.parse(data, into: Sink()) else { print("refused"); break }
    _ = runtime.handle("tick")
    _ = runtime.flush()
}
print("done")

```
</details>

### [colors-svg-shaders] A gradient with a very large `samples:` ends the app on macOS

**Severity:** ends the app

**Cause:** Sources/LoomUI/Portable/GradientSpace.swift:128 `return max(2, min(maxSamples, Int(n)))`, unchanged on origin/main 1613cce9: the Double is converted to Int before it is limited, and the guard in line 127 only checks isFinite. Limit the Double first.

**Expected:** 64, the limit. Sources/LoomCompiler/Docs/hosting-surfaces.md:163 says the element's `samples` colours are "2 to 64", and Tests/LoomUIPortableTests/GradientSpacePortableTests.swift:76 expects 64 for 500. The merged #691 "Clamp huge numbers from a document before converting them to integers" fixed the same conversion in other places and missed this one. The document needs neither trust nor a gradient space registered by the host: Sources/LoomUI/Effects.swift:783 reads `samples` for every gradient with a `space:` name.

**Actual:**
```
samples: 100 -> 64
samples: 100000000000000000000 -> Swift/IntegerTypes.swift:8859: Fatal error: Double value cannot be converted to Int because the result would be greater than Int.max
*** Program crashed: Illegal instruction ***
2 static LoomGradientSampling.samples(_:) + 849 in probe
probe exit 132

The same happens with a value calculated at run time (`samples: pow(big, 30)`) and with a very negative one. Infinity gives the default of 8.
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

setvbuf(stdout, nil, _IONBF, 0)
for samples in ["100", "100000000000000000000"] {
    let document = try LoomCompiler.compile("Rect().gradient(space: \"chat\", samples: \(samples)).frame(width: 40, height: 40)", trust: .untrusted)
    let runtime = LoomRuntime(document: document, trust: .untrusted)
    guard case let .record(gradient) = runtime.root.style.gradient else { fatalError("no gradient") }
    print("samples: \(samples) ->", terminator: " ")
    print(LoomGradientSampling.samples(gradient))
}

```
</details>

### [colors-svg-shaders] An SVG with a very short repeating gradient ends the app on macOS

**Severity:** ends the app

**Cause:** Sources/LoomUI/Portable/VectorGradientSpread.swift:17-18, unchanged on origin/main 1613cce9. Line 17 `Int(floor(max(-farthestPeriod, reach.from)))` has a lower limit but no upper one, so a start 6e20 periods away does not fit into Int. Line 18 `Int(ceil(min(farthestPeriod, reach.to)))` has an upper limit but no lower one, which traps for a gradient that points the other way (x2 = -1e-18). Both need both limits. macOS calls it from Sources/LoomUI/Vector.swift:276 for every repeating or reflecting gradient, because Sources/LoomUI/Portable/VectorLayerPolicy.swift:13 sends those to the bitmap path.

**Expected:** One period, as for x2 = 0.001. Tests/LoomUIPortableTests/VectorGradientSpreadTests.swift (testAnAreaPastTheLastPeriodStillGetsOne, testVeryShortGradientsStopAfter256PeriodsOnEachSide) shows that very short gradients are meant to be limited, not to trap. Sources/LoomCompiler/Docs/metrics.md:175 lists spreadMethod as drawn, and the SVG passes the compiler's limits for untrusted documents. The conversion is the same kind of trap as in the merged #691.

**Actual:**
```
x2 = 10: 20 stops from x 600.0 to 700.0
x2 = 0.001: 2 stops from x 599.9990284984233 to 600.0000284984708
x2 = 1e-18:
*** Program crashed: Illegal instruction ***
0 VectorGradientSpread.init(_:covering:) in probe
probe exit 132

With the argument -1e-18 it ends in the same way. The drawing also passes the checks of the decoder (Document(data: document.encoded())). Run on Linux with the portable code; the macOS call was read, not run.
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI
import LoomGeometry

setvbuf(stdout, nil, _IONBF, 0)
func stripes(end: String) throws {
    let svg = """
    <svg viewBox='0 0 1024 1024'>
      <linearGradient id='g' gradientUnits='userSpaceOnUse' x1='0' x2='\(end)' spreadMethod='repeat'>
        <stop offset='0' stop-color='red'/><stop offset='1' stop-color='white'/>
      </linearGradient>
      <rect x='600' width='100' height='100' fill='url(#g)'/>
    </svg>
    """
    let document = try LoomCompiler.compile("Svg(\"\"\"\(svg)\"\"\")", trust: .untrusted)
    print("x2 = \(end):", terminator: " ")
    let spread = VectorGradientSpread(document.vectors[0].content.gradients[0], covering: CGRect(x: 600, y: 0, width: 100, height: 100))
    print(spread.map { "\($0.offsets.count) stops from x \($0.start.x) to \($0.end.x)" } ?? "nil")
}
try stripes(end: "10")
try stripes(end: "0.001")
try stripes(end: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "1e-18")

```
</details>

### [colors-svg-shaders] `.border(.red)` draws nothing: the documented default width of 1 is missing

**Severity:** wrong result

**Cause:** Sources/LoomCompiler/Codegen.swift:2450-2452 on origin/main 1613cce9 (the lines moved from 2431-2433 with #2034): the width 1 is added only `if m.args.isEmpty`. With a colour, an opacity or a dash and neither a width nor a side, no borderWidth property is written and the style keeps 0. For the fix: `.borderWidth(2).border(.red)` has width 2 today and should keep it, and per-side borders such as `.border(.red, leading: 4)` need no default.

**Expected:** Width 1 in the last three lines. The reference (Sources/LoomCompiler/DocCatalog.swift:808) gives `.border(color?: ColorToken, width?: number, dash?: [number])` with an optional width whose defaultValue is "1"; the docs print it as `width: number = 1` (Sources/LoomCompiler/DocIndexSources.swift:134). Sources/LoomCompiler/Docs/surface.md:37 says `border()` alone is 1 px. Both hosts draw a border only when borderWidth > 0 (Sources/LoomUI/Effects.swift:883, Devkit/desktop/Sources/LoomDesktop/Painter.swift), so nothing is shown.

**Actual:**
```
.border(): color separator, width 1.0, warnings 0
.border(.red, 1): color red, width 1.0, warnings 0
.border(.red): color red, width 0.0, warnings 0
.border(.red, opacity: 0.5): color red@0.5, width 0.0, warnings 0
.border(.red, dash: [4, 2]): color red, width 0.0, warnings 0

`.border(color: .red)`, `.border(light:, dark:)`, `.border(dash:)` and a Path with `.border(.red)` have width 0 too.
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

let theme = LoomThemeVocabulary(colors: ["red", "separator"], fonts: ["body"])
for modifier in [".border()", ".border(.red, 1)", ".border(.red)", ".border(.red, opacity: 0.5)", ".border(.red, dash: [4, 2])"] {
    var warnings = 0
    let document = try LoomCompiler.compile("Rect()\(modifier).frame(width: 40, height: 40)", trust: .app, theme: theme) { _ in warnings += 1 }
    let style = LoomRuntime(document: document, trust: .app).root.style
    print("\(modifier): color \(style.borderColor?.string ?? "nil"), width \(style.borderWidth), warnings \(warnings)")
}

```
</details>

### [colors-svg-shaders] `loomc check` reports the colours that a document defines in `meta tokens` as unknown

**Severity:** wrong result

**Cause:** Sources/LoomCompiler/ThemeLint.swift:69-70 (colorProblem), unchanged on origin/main 1613cce9, looks a name up only in themeVocabulary.colors. Codegen.swift:198 sets that to the list of the engine's theme (Sources/LoomTools/Developer/DeveloperTools.swift:275-279, also used by Sources/LoomCommandLine/LoomCommandLine.swift:271). The keys of the file's own `meta tokens`, and of the initial record behind `meta tokensState`, are never added.

**Expected:** No message in the first case. Sources/LoomCompiler/Docs/theme.md:34 introduces exactly this line as a feature: `meta tokens = ["listGray": "secondary", "highlight": "background@0.25"]` "sets theme tokens for this document only; its colours, prelude components and the host's native controls read them". Tests/LoomUITests/DocumentTokensTests.swift:9-13 fills views with `.listGray` and `.highlight` that way. A strict message is an error in `loomc check` (theme.md:32, Sources/LoomTools/Developer/Command.swift:586), so standalone loomc, without a host profile, fails a correct document; Docs/start.md:37 asks for 0 errors.

**Actual:**
```
    meta tokens = ["listGray": "secondary", "highlight": "background@0.25"]
    Text("Archive").color(.listGray).background(.highlight)
-> strict 2:23 unknown colour token .listGray; the 
-> strict 2:45 unknown colour token .highlight; the
-> tokens the view gets: ["highlight = background@0.25", "listGray = secondary"]
    meta tokens = ["card": "accent"]
    Text("Archive").background(.card)
-> no message
-> tokens the view gets: ["card = accent"]

The probe uses the token table of theme.md as the vocabulary; `loomc check` itself needs macOS and was not run. The initial record behind `meta tokensState` gives the same message.
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

let theme = LoomThemeVocabulary(
    colors: ["text", "secondary", "muted", "accent", "accentText", "background", "groupedBackground", "card", "surface", "separator", "track", "overlay",
             "red", "green", "orange", "blue", "yellow", "purple", "pink", "gray", "teal", "indigo", "white", "black", "clear",
             "systemBlue", "systemTeal", "systemOrange", "systemYellow"],
    fonts: ["body"])
func check(_ source: String) throws {
    print(source.split(separator: "\n").map { "    " + $0 }.joined(separator: "\n"))
    var messages = 0
    let document = try LoomCompiler.compile(source, trust: .app, theme: theme) { warning in
        messages += 1
        print("-> \(warning.strict ? "strict" : "warning") \(warning.line):\(warning.column) \(warning.message.prefix(36))")
    }
    if messages == 0 { print("-> no message") }
    print("-> tokens the view gets:", ColorRef.tokenOverrides(in: [document.meta["tokens"]]).map { "\($0.token) = \($0.color.string)" }.sorted())
}
try check("""
meta tokens = ["listGray": "secondary", "highlight": "background@0.25"]
Text("Archive").color(.listGray).background(.highlight)
""")
try check("""
meta tokens = ["card": "accent"]
Text("Archive").background(.card)
""")

```
</details>

### [colors-svg-shaders] A shader that reads its arguments in a loop cannot be called: "reads 0 arguments"

**Severity:** wrong result

**Cause:** Sources/LoomCore/ShaderCode.swift:241-266, unchanged on origin/main 1613cce9: parseArgsSubscript, matchLoomArg and matchLoomColor accept only digits as the index (scanDigits), so a read with a variable is not counted. Sources/LoomCompiler/Shaders.swift:49, and :121 for passes, turn the missing count into an error. An index that is not a literal should count as all 8 arguments. The colours read in such a loop also have to be known as possible colours, or line 57 will refuse the hex literals with "argument 1 is a number".

**Expected:** All five compile. Sources/LoomCompiler/Docs/shaders.md:73 forbids only a call that "passes no more arguments than the body reads (`u.args[i]`, `loom_arg(u, i, …)`)", and these bodies read every argument they get. Nothing in the docs asks for a literal index, and the header declares the index as a run-time value: `loom_arg(constant LoomUniforms &u, int i, float fallback)` (Sources/LoomCore/ShaderCode.swift:394). The engine's own meshGradient reads its colours in such a loop (Sources/LoomUI/Shaders/LoomShaders.metal:125-131).

**Actual:**
```
numbers, one by one: compiles
numbers, in a loop: 8:1: shader fill reads 0 arguments but gets 3
colours, one by one: compiles
colours, in a loop: 8:1: shader fill reads 0 arguments but gets 2
numbers of a pass, in a loop: 8:19: shader fill reads 0 arguments but gets 3

The same for `.colorEffect`, for tokens instead of hex colours, and for a first read with a literal index followed by a loop ("reads 1 argument but gets 3").
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler

func compile(_ name: String, _ body: String, _ call: String) {
    let source = "shader fill \"\"\"\nLOOM_FILL(fill) {\n\(body)\n}\n\"\"\"\n\(call)"
    do {
        _ = try LoomCompiler.compile(source, trust: .app)
        print("\(name): compiles")
    } catch { print("\(name): \(error)") }
}
compile("numbers, one by one", "    return half4(loom_arg(u, 0, 0) + loom_arg(u, 1, 0) + loom_arg(u, 2, 0));", "MetalView(\"fill\", 0.1, 0.2, 0.3)")
compile("numbers, in a loop", "    float sum = 0;\n    for (int i = 0; i < 3; i++) sum += loom_arg(u, i, 0);\n    return half4(sum);", "MetalView(\"fill\", 0.1, 0.2, 0.3)")
compile("colours, one by one", "    return 0.5h * (loom_color(u.args[0]) + loom_color(u.args[1]));", "MetalView(\"fill\", \"#ff0000\", \"#0000ff\")")
compile("colours, in a loop", "    half4 sum = half4(0);\n    for (int i = 0; i < 2; i++) sum += 0.5h * loom_color(u.args[i]);\n    return sum;", "MetalView(\"fill\", \"#ff0000\", \"#0000ff\")")
compile("numbers of a pass, in a loop", "    float sum = 0;\n    for (int i = 0; i < 3; i++) sum += loom_arg(u, i, 0);\n    return half4(sum);", "MetalView(\"fill\", passes: [[\"shader\": \"fill\", \"args\": [0.1, 0.2, 0.3]]])")

```
</details>

### [colors-svg-shaders] `theme.components(.clear)` is nil although `clear` is a token of the theme

**Severity:** wrong result

**Cause:** Sources/LoomCore/ThemeListeners.swift:32 (LoomThemeComponents, used by Sources/LoomUI/ThemeReader.swift:9) and the copy in LoomDesktop, Devkit/desktop/Sources/LoomDesktop/ThemeReader.swift:36, both unchanged on origin/main 1613cce9. They use ColorRef(color), which returns nil for "clear" by design, instead of ColorRef.operand(color) (Sources/LoomCore/Style.swift:139), which gives the transparent colour. operand reads "none" as transparent as well; the docs do not list `none` as a token, so the fix has to decide about it.

**Expected:** [0, 0, 0, 0] for `.clear`, as for `color(.clear)`. Sources/LoomCompiler/Docs/theme.md:66 says only "a colour the theme doesn't know is `nil`" (the same in Sources/LoomCore/LoomStandardLibrary.swift:193). `clear` is in the token table, "fully transparent" (theme.md:29), and in the themes of both hosts (Sources/LoomUI/Theme.swift:243 and :251, Devkit/desktop/Sources/LoomDesktop/Theme.swift:131). #1547 and #1548 were the same reading of `clear` in color(), mixColors, .color and .border, fixed by #1553.

**Actual:**
```
theme.components(.accent) = [0, 0.5, 1, 1]
theme.components(.clear) = nil
theme.components(color(.clear)) = [0, 0, 0, 0]
theme.components("#00000000") = [0, 0, 0, 0]
theme.components(.nosuchtoken) = nil
theme.components([.accent, .clear]) = [[0, 0.5, 1, 1], ]  (one entry is nil)
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

final class Host: LoomRuntimeDelegate, LoomThemeReader {
    let theme: [String: [Double]] = ["accent": [0, 0.5, 1, 1], "clear": [0, 0, 0, 0]]
    func loomRuntime(_ runtime: LoomRuntime, emitted name: String, args: [Value]) {}
    func loomRuntimeNeedsFlush(_ runtime: LoomRuntime) {}
    func loomRuntimeWillScheduleActions(_ runtime: LoomRuntime) {}
    var loomThemeKey: Value { .int(1) }
    var loomBackingScale: Value { .double(2) }
    func loomObserveTheme(_ changed: @escaping () -> Void) -> () -> Void { {} }
    func loomColorComponents(_ color: Value) -> Value {
        LoomThemeComponents.value(of: color) { ref in
            switch ref {
            case let .token(name): return self.theme[name]
            case let .rgba(value): return ColorRef.components(value)
            default: return nil
            }
        }
    }
}
let host = Host()
for color in [".accent", ".clear", "color(.clear)", "\"#00000000\"", ".nosuchtoken", "[.accent, .clear]"] {
    let document = try LoomCompiler.compile("import theme\nstate ink = \"unset\" from theme.components(\(color))\nText(\"\")", trust: .app)
    let runtime = LoomRuntime(document: document, libraries: .standard, trust: .app)
    runtime.delegate = host
    runtime.activateSources()
    let ink = runtime.value(of: "ink")
    print("theme.components(\(color)) = \(ink == .null ? "nil" : ink?.text ?? "nil")\(ink?.asList?.contains(.null) == true ? "  (one entry is nil)" : "")")
}

```
</details>

### [colors-svg-shaders] darker() after lighter() hardly darkens a theme colour, and lighter() of a mix of theme colours is too dark

**Severity:** wrong result

**Cause:** Sources/LoomCore/Style.swift:151 on origin/main 1613cce9, `case let .shade(base, existing): return shaded(base, existing * k)`, multiplies the two factors, so the cap between them is lost (1.1 * 0.9 = 0.99). Lines 157-165 push the factor into both halves of a mix, where a white half is capped on its own before mixing. Literals are calculated one step at a time and keep the cap. The colour string has only one factor per token (`card*0.99`) and none for a whole mix, so a fix has to extend that format and its parser (Style.swift:95-128).

**Expected:** The colours of the literals: #e6e6e6 and #9a9a9a. The reference (Sources/LoomCompiler/DocCatalog.swift:1060-1061) says lighter scales the HSB brightness of a colour value by 1 + amount "(capped at full brightness)" and darker by 1 - amount. A white card is still white after lighter(.card, 0.1), so 10 % darker is #e6e6e6. A lightened mix of black text and white background has to become lighter; now it does not change at all. Sources/LoomCompiler/Docs/theme.md:51 says the functions derive colours "from tokens or literals", so both must give the same colour. No test expects the current values: Tests/LoomTests/StandardLibraryTests.swift:112 pins only darker(darker(.accent, 0.5), 0.5) = "accent*0.25", which stays right because no cap lies between two darker calls.

**Actual:**
```
darker(.card, 0.1) = card*0.9, drawn #e6e6e6ff, with the same colours as literals #e6e6e6ff
lighter(.card, 0.1) = card*1.1, drawn #ffffffff, with the same colours as literals #ffffffff
darker(lighter(.card, 0.1), 0.1) = card*0.99, drawn #fcfcfcff, with the same colours as literals #e6e6e6ff  <- differs
mix(.text, .background, 0.5) = text+background~0.5, drawn #808080ff, with the same colours as literals #808080ff
lighter(mix(.text, .background, 0.5), 0.2) = text*1.2+background*1.2~0.5, drawn #808080ff, with the same colours as literals #9a9a9aff  <- differs
darker(mix(.text, .background, 0.5), 0.2) = text*0.8+background*0.8~0.5, drawn #666666ff, with the same colours as literals #666666ff

The probe resolves the strings as LoomDesktop does (Devkit/desktop/Sources/LoomDesktop/Theme.swift:48-49 and :162-164). LoomUI multiplies the same factor into the HSB brightness of an NSColor (Sources/LoomUI/VisualEffect.swift:528), so `card*0.99` is wrong there too. For the lightened mix the colour on macOS was not checked, because NSColor may keep a brightness above 1.
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

let theme: [String: UInt32] = ["card": 0xffffffff, "text": 0x000000ff, "background": 0xffffffff]

func resolve(_ ref: ColorRef) -> [Double] {
    switch ref {
    case let .token(name): return ColorRef.components(theme[name]!)
    case let .rgba(value): return ColorRef.components(value)
    case let .shade(base, factor): return ColorRef.scaledBrightness(resolve(base), factor)
    case let .mix(a, b, amount): return ColorRef.mixedComponents(resolve(a), resolve(b), amount)
    default: fatalError("\(ref)")
    }
}
func value(_ expression: String) throws -> (text: String, drawn: String) {
    let document = try LoomCompiler.compile("state result = nil\non go() { result = \(expression) }\nText(\"\")", trust: .app)
    let runtime = LoomRuntime(document: document, trust: .app)
    _ = runtime.handle("go")
    let text = runtime.value(of: "result")?.asString ?? "nil"
    return (text, ColorRef(string: text).map { ColorRef.hex(ColorRef.packed(resolve($0))) } ?? "nil")
}
for expression in ["darker(.card, 0.1)", "lighter(.card, 0.1)", "darker(lighter(.card, 0.1), 0.1)", "mix(.text, .background, 0.5)", "lighter(mix(.text, .background, 0.5), 0.2)", "darker(mix(.text, .background, 0.5), 0.2)"] {
    let literal = theme.reduce(expression) { $0.replacingOccurrences(of: "." + $1.key, with: "\"" + ColorRef.hex($1.value) + "\"") }
    let tokens = try value(expression), literals = try value(literal)
    print("\(expression) = \(tokens.text), drawn \(tokens.drawn), with the same colours as literals \(literals.drawn)\(tokens.drawn == literals.drawn ? "" : "  <- differs")")
}

```
</details>

## Found once, check before fixing

### [formats] A locale such as "hi-IN-u-nu-deva" or "en-US-u-nu-latn" ends the app on Linux

**Severity:** ends the app

**Cause:** Sources/LoomCore/FormatBuiltins.swift:102-106 on origin/main (d839511f): LoomLocaleFormatters.locale(_:fallback:) checks only the length and the characters and passes everything on to Locale(identifier:). Foundation off Apple unwraps the native formatter it creates, and that is nil when ICU does not know the `numbers` value. It also happens for real digit systems when the subtag names the language's own script (latn for en, deva for hi, thai for th), probably because it is dropped as a default script and only a bare `nu` is left. Affected calls: percent (228), shortTime (178), formatTemplate, formatPattern, and LoomFormatters.formatDate in StandardLibrary.swift. A host whose loomLocale has such an identifier would hit the same unwrap in formatNumber and the other calls that read the environment. Not covered by #2105, which is about time zones.

**Expected:** The formatted text (these are valid BCP 47 identifiers), or nil where the digit system does not exist. Sources/LoomCompiler/Docs/stdlib.md:125-126: a trailing `locale` argument overrides the locale for one call, and "Every function returns `nil` for a bad argument." A document, including an untrusted one, must not be able to end the app with a string.

**Actual:**
```
formatPercent(0.5, 0, "hi_IN") => string("50%")
formatPercent(0.5, 0, "not a locale") => null
formatPercent(0.5, 0, "en-US-u-nu-thai") => string("๕๐%")
formatPercent(0.5, 0, "hi-IN-u-nu-deva") => 
*** Program crashed: Illegal instruction *** (exit 132)
0 NumberFormatter.State.formatter() in libFoundation.so, 1 NumberFormatter.string(from:), 2 LoomLocaleFormatters.percent(_:maxFractionDigits:locale:)

The same crash, each checked in its own process:
- formatDate(1700000000, "medium", "en-US-u-nu-latn") and shortTime(13, 5, "th-TH-u-nu-thai"), both in DateFormatter.State.formatter()
- formatDatePattern with "en@numbers=xxxx"
- formatPercent with "en-US-u-nu-latn", "en-GB-u-nu-latn", "fr-FR-u-nu-latn", "ar-SA-u-nu-arab", "bn-BD-u-nu-beng", "mr-IN-u-nu-deva", "ja-JP-u-nu-jpan", "de-DE-u-co-phonebk-nu-latn", "en-US-u-hc-h23-nu-latn", "ar@numbers=latin", "en@numbers=xxxx"

The same locale in the other spelling, "hi_IN@numbers=deva", works.
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

setvbuf(stdout, nil, _IONBF, 0)

func value(_ expression: String) -> String {
    do {
        let document = try LoomCompiler.compile("state result = nil\non go() { result = \(expression) }\nText(\"\")")
        let runtime = LoomRuntime(document: document)
        _ = runtime.handle("go")
        return runtime.value(of: "result").map { "\($0)" } ?? "missing"
    } catch { return "error: \(error)" }
}

// The last line ends the process. Pass other expressions as arguments to try them one at a time.
let given = Array(CommandLine.arguments.dropFirst())
let expressions = given.isEmpty ? [
    #"formatPercent(0.5, 0, "hi_IN")"#,
    #"formatPercent(0.5, 0, "not a locale")"#,
    #"formatPercent(0.5, 0, "en-US-u-nu-thai")"#,
    #"formatPercent(0.5, 0, "hi-IN-u-nu-deva")"#,
] : given
for expression in expressions {
    print(expression, "=> ", terminator: "")
    print(value(expression))
}

```
</details>

### [formats] dateFormat and formatDate end the app on Linux for a time zone of 15 hours or more, such as "GMT+15"

**Severity:** ends the app

**Cause:** Sources/LoomCore/DataParsing.swift:216-220 on origin/main (d839511f): LoomDate.zone accepts every name that TimeZone(identifier:) accepts, which includes GMT offsets up to 18 hours. Foundation's DateFormatter and ISO8601DateFormatter on Linux crash on a zone of 15 hours or more. The merged #2105 does not fix this: for a name without a file, FormatBuiltins.swift:118 uses TimeZone(secondsFromGMT:), and that zone has the same offset. I ran DateFormatter and ISO8601DateFormatter with this exact fallback: GMT+15, GMT-15, GMT+18 and GMT-18 still crash, while the names #2105 is about (NST, Asia/Calcutta) work. The Windows branch (line 116) builds the same fixed offset zone; I could not run it.

**Expected:** nil, as for "No/SuchZone", or a formatted date. Sources/LoomCompiler/Docs/stdlib.md:126: the `zone` argument is "an IANA name" and "Every function returns `nil` for a bad argument"; stdlib.md:177-178: dateFormat and dateDayRange accept IANA zones. dateParts already answers for the same zone, so two paths disagree as well.

**Actual:**
```
fallback zone of GMT+15 on main: GMT+1500
dateFormat(dateParse("2026-11-24T12:00:00Z"), "No/SuchZone") => null
dateFormat(dateParse("2026-11-24T12:00:00Z"), "GMT+14") => string("2026-11-25T02:00:00+14:00")
dateParts(1795521600, "GMT+15")?.hour => int(3)
dateFormat(dateParse("2026-11-24T12:00:00Z"), "GMT+15") => 
*** Program crashed: Illegal instruction *** (exit 132)
0 ISO8601DateFormatter._cfObject.getter in libFoundation.so, 1 ISO8601DateFormatter.string(from:), 2 LoomFormatters.formatISO8601(_:in:fractionalSeconds:), 3 LoomDate.format(_:in:)

formatDate(0, "short", "en", "GMT-18") crashes the same way in DateFormatter.State._setFormatterAttributes. Every tested name from GMT±15:00 to GMT±18:00 crashes; GMT±14:59 works.
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

setvbuf(stdout, nil, _IONBF, 0)

func value(_ expression: String) -> String {
    do {
        let document = try LoomCompiler.compile("state result = nil\non go() { result = \(expression) }\nText(\"\")")
        let runtime = LoomRuntime(document: document)
        _ = runtime.handle("go")
        return runtime.value(of: "result").map { "\($0)" } ?? "missing"
    } catch { return "error: \(error)" }
}

// The zone that main hands to the formatter since #2105 for a name without a file: the offset at that date.
func fallback(_ name: String) -> String {
    TimeZone(identifier: name).flatMap { TimeZone(secondsFromGMT: $0.secondsFromGMT()) }.map { $0.identifier } ?? "nil"
}

print("fallback zone of GMT+15 on main:", fallback("GMT+15"))
// The last line ends the process. Pass other expressions as arguments to try them one at a time.
let given = Array(CommandLine.arguments.dropFirst())
let expressions = given.isEmpty ? [
    #"dateFormat(dateParse("2026-11-24T12:00:00Z"), "No/SuchZone")"#,
    #"dateFormat(dateParse("2026-11-24T12:00:00Z"), "GMT+14")"#,
    #"dateParts(1795521600, "GMT+15")?.hour"#,
    #"dateFormat(dateParse("2026-11-24T12:00:00Z"), "GMT+15")"#,
] : given
for expression in expressions {
    print(expression, "=> ", terminator: "")
    print(value(expression))
}

```
</details>

### [formats] Large numbers, prices and percentages are grouped 1,234,567 instead of 12,34,567 in Hindi, English (India) and 58 other locales on Linux

**Severity:** wrong result

**Cause:** Sources/LoomCore/StandardLibrary.swift:751-768 (formatNumber, used by formatNumber and formatCurrency), Sources/LoomCore/FormatBuiltins.swift:228-236 (percent) and Sources/LoomCore/LoomStandardLibrary.swift:295-300 (grouping, used by format.number) on origin/main create a NumberFormatter and set only the locale and the style. Off Apple this formatter has groupingSize 3 and secondaryGroupingSize 0 in every locale instead of the locale's own pattern. Setting secondaryGroupingSize = 2 on it gives 1,23,45,678 on Linux, so the formatter can do it once it is told.

**Expected:** formatNumber 29,32,897, formatCurrency ₹12,34,567.50, formatPercent 12,34,568%, format.number 29,32,897. Sources/LoomCompiler/Docs/stdlib.md:125: a host that sets the environment's locale "gets the app's formatting". Sources/LoomCore/LoomStandardLibrary.swift:7: format.number is "an integer grouped the way the current locale writes it". Only formatUnits is documented to group in threes (stdlib.md:140). In the same document formatDuration already groups the same number correctly.

**Actual:**
```
en_IN writes 2932897 as 29,32,897
  formatNumber(2932897)            2,932,897
  formatCurrency(1234567.5, "INR") ₹1,234,567.50
  formatPercent(12345.678)         1,234,568%
  formatDuration(2932897 days)     29,32,897d
hi_IN writes 2932897 as 29,32,897
  formatNumber(2932897)            2,932,897
  formatCurrency(1234567.5, "INR") ₹1,234,567.50
  formatPercent(12345.678)         1,234,568%
  formatDuration(2932897 days)     29,32,897 दिन
(bn_BD and ta_IN are grouped the same way)
format.number(2932897) with LOOM_LOCALE=hi_IN 2,932,897
locales that write 12,34,567 and get 1,234,567: 60 as bn brx ccp dz en gu hi kn kok kxv ml mr ne or pa sa ta te ur xnr
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

final class Host: LoomEnvironment {
    let loomLocale: Locale
    let loomTimeZone = TimeZone(identifier: "Asia/Kolkata")!
    init(_ locale: String) { loomLocale = Locale(identifier: locale) }
    func localized(_ key: String) -> String { key }
}

func value(_ expression: String, _ locale: String) -> String {
    do {
        let document = try LoomCompiler.compile("state result = nil\non go() { result = \(expression) }\nText(\"\")")
        let runtime = LoomRuntime(document: document, environment: Host(locale))
        _ = runtime.handle("go")
        return runtime.value(of: "result")?.text ?? "missing"
    } catch { return "error: \(error)" }
}

setenv("LOOM_LOCALE", "hi_IN", 1)
for locale in ["en_IN", "hi_IN", "bn_BD", "ta_IN"] {
    let written = 2932897.formatted(.number.locale(Locale(identifier: locale)))
    print(locale, "writes 2932897 as", written)
    print("  formatNumber(2932897)           ", value("formatNumber(2932897)", locale))
    print("  formatCurrency(1234567.5, \"INR\")", value("formatCurrency(1234567.5, \"INR\")", locale))
    print("  formatPercent(12345.678)        ", value("formatPercent(12345.678)", locale))
    print("  formatDuration(2932897 days)    ", value("formatDuration(253402300799)", locale))
}
print("format.number(2932897) with LOOM_LOCALE=hi_IN", LoomLibraries.standard.callPure("format.number", [.int(2932897)]).text)

func groups(_ text: String) -> [Int] { text.split { !$0.isNumber }.map(\.count) }
let document = try! LoomCompiler.compile("state result = nil\non go() { result = formatNumber(1234567) }\nText(\"\")")
var affected: [String] = []
for id in Locale.availableIdentifiers {
    let runtime = LoomRuntime(document: document, environment: Host(id))
    _ = runtime.handle("go")
    let expected = groups(1234567.formatted(.number.locale(Locale(identifier: id))))
    if expected == [2, 2, 3], groups(runtime.value(of: "result")?.text ?? "") == [1, 3, 3] { affected.append(id) }
}
print("locales that write 12,34,567 and get 1,234,567:", affected.count, Set(affected.map { $0.prefix { $0 != "_" } }).sorted().joined(separator: " "))

```
</details>

### [formats] format.dateTime calls today's messages "Yesterday" in Greenland and tomorrow's "Today" in Cairo, Beirut, Havana, Santiago and the Azores when the clock change skips midnight (Linux and Windows)

**Severity:** wrong result

**Cause:** Sources/LoomCore/LoomStandardLibrary.swift:446-449 on origin/main (d839511f), namingNearDay, new with #2074. It measures the distance between two starts of day. In Cairo the day of the change starts at 01:00, so the next start of day is less than a full day later and dateComponents([.day]) gives 0. In Greenland the day starts at the instant of the change, and AnchoredRelativeFormatStyle names that instant "yesterday" even with distance 0. Comparing the calendar dates and formatting in UTC avoids both; formatRelativeDate in StandardLibrary.swift already formats that way. The prebuilt engine predates this code, so the probe contains the function; I compared it with main and it is identical. Its test covers only America/New_York in autumn.

**Expected:** Today, Tomorrow and Yesterday in all rows, as in the Berlin row. Sources/LoomCore/LoomStandardLibrary.swift:9 documents format.dateTime as "a relative medium date and a short time in the system locale and time zone": "Today at 3:00 PM".

**Actual:**
```
America/Nuuk, now 2026-3-29 18:00:  today 15:00 => Yesterday at 3:00 PM | tomorrow 15:00 => Tomorrow at 3:00 PM | a day later, yesterday 15:00 => Mar 29, 2026 at 3:00 PM
Africa/Cairo, now 2026-4-24 18:00:  today 15:00 => Today at 3:00 PM | tomorrow 15:00 => Today at 3:00 PM | a day later, yesterday 15:00 => Yesterday at 3:00 PM
Asia/Beirut, now 2026-3-29 18:00:  today 15:00 => Today at 3:00 PM | tomorrow 15:00 => Today at 3:00 PM | a day later, yesterday 15:00 => Yesterday at 3:00 PM
America/Havana, now 2026-3-8 18:00:  today 15:00 => Today at 3:00 PM | tomorrow 15:00 => Today at 3:00 PM | a day later, yesterday 15:00 => Yesterday at 3:00 PM
America/Santiago, now 2026-9-6 18:00:  today 15:00 => Today at 3:00 PM | tomorrow 15:00 => Today at 3:00 PM | a day later, yesterday 15:00 => Yesterday at 3:00 PM
Atlantic/Azores, now 2026-3-29 18:00:  today 15:00 => Today at 3:00 PM | tomorrow 15:00 => Today at 3:00 PM | a day later, yesterday 15:00 => Yesterday at 3:00 PM
Europe/Berlin, now 2026-3-29 18:00:  today 15:00 => Today at 3:00 PM | tomorrow 15:00 => Tomorrow at 3:00 PM | a day later, yesterday 15:00 => Yesterday at 3:00 PM

Over all 443 zones and the clock changes of 2025-2029, 8 zone names are wrong: Africa/Cairo, America/Godthab, America/Havana, America/Nuuk, America/Santiago, America/Scoresbysund, Asia/Beirut, Atlantic/Azores.
```
<details><summary>Probe</summary>

```swift
import Foundation

// Copied without changes from origin/main, Sources/LoomCore/LoomStandardLibrary.swift, because the prebuilt engine is older.
func namingNearDay(_ date: Date, writtenAs day: @autoclosure () -> String, in text: String, now: Date = Date(), locale: Locale, timeZone: TimeZone) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let today = calendar.startOfDay(for: now)
    guard let distance = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day, (-2...2).contains(distance),
          let near = calendar.date(byAdding: .day, value: distance, to: today) else { return text }
    let name = Date.AnchoredRelativeFormatStyle(anchor: near, allowedFields: [.day], presentation: .named, unitsStyle: .wide, locale: locale, calendar: calendar, capitalizationContext: .beginningOfSentence).format(today)
    let countsDays = name.unicodeScalars.contains { $0.properties.generalCategory == .decimalNumber }
    guard !countsDays, let range = text.range(of: day()) else { return text }
    return text.replacingCharacters(in: range, with: name)
}

// What format.dateTime returns for `date` when the clock shows `now`.
func dateTime(_ date: Date, now: Date, in zone: TimeZone) -> String {
    func formatter(_ time: DateFormatter.Style) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = zone
        f.dateStyle = .medium
        f.timeStyle = time
        return f
    }
    return namingNearDay(date, writtenAs: formatter(.none).string(from: date), in: formatter(.short).string(from: date), now: now, locale: Locale(identifier: "en_US"), timeZone: zone)
}

for (name, month, day) in [("America/Nuuk", 3, 29), ("Africa/Cairo", 4, 24), ("Asia/Beirut", 3, 29), ("America/Havana", 3, 8), ("America/Santiago", 9, 6), ("Atlantic/Azores", 3, 29), ("Europe/Berlin", 3, 29)] {
    let zone = TimeZone(identifier: name)!
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    func at(_ offset: Int, _ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: month, day: day + offset, hour: hour))! }
    print("\(name), now 2026-\(month)-\(day) 18:00:  today 15:00 => \(dateTime(at(0, 15), now: at(0, 18), in: zone)) | tomorrow 15:00 => \(dateTime(at(1, 15), now: at(0, 18), in: zone)) | a day later, yesterday 15:00 => \(dateTime(at(0, 15), now: at(1, 18), in: zone))")
}

```
</details>

### [formats] datePattern("MdY") returns the week-based year, so a date written with it shows 2027 from December 27, 2026

**Severity:** wrong result

**Cause:** Sources/LoomCore/FormatBuiltins.swift:138-145 on origin/main (d839511f): templatePattern passes the template unchanged to DateFormatter.dateFormat(fromTemplate:), which keeps a capital Y as the week-based year. formatTemplate (line 156) does the same. FormatBuiltinTests.swift:138-140 compares only with DateFormatter's own result and with the prefix M/d, so it does not notice. Reproduced on Linux; whether macOS returns the documented letter needs a Mac.

**Expected:** M/d/y in en_US (Sources/LoomCompiler/Docs/stdlib.md:133-134) and dd.MM.y in ru (hover text in Sources/LoomCompiler/DocCatalog.swift:1048). The hover text of formatDatePattern recommends formatting with a pattern from datePattern, so the year has to be the calendar year that dateParts gives.

**Actual:**
```
datePattern("MdY", "en_US") => M/d/Y (documented: M/d/y)
datePattern("MdY", "ru")    => dd.MM.Y (documented: dd.MM.y)
2026-12-26 => 12/26/2026 | dateParts year 2026
2026-12-27 => 12/27/2027 | dateParts year 2026
2026-12-31 => 12/31/2027 | dateParts year 2026
2027-01-01 => 1/1/2027 | dateParts year 2027

Of the 3,000 days from January 1, 2024, 28 days get the next year. formatDate(1735516800, "MdY") also writes 12/30/2025 for December 30, 2024.
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

func value(_ expression: String) -> String {
    do {
        let document = try LoomCompiler.compile("state result = nil\non go() { result = \(expression) }\nText(\"\")")
        let runtime = LoomRuntime(document: document)
        _ = runtime.handle("go")
        return runtime.value(of: "result")?.text ?? "missing"
    } catch { return "error: \(error)" }
}

print("datePattern(\"MdY\", \"en_US\") =>", value("datePattern(\"MdY\", \"en_US\")"), "(documented: M/d/y)")
print("datePattern(\"MdY\", \"ru\")    =>", value("datePattern(\"MdY\", \"ru\")"), "(documented: dd.MM.y)")
for (day, seconds) in [("2026-12-26", 1798243200), ("2026-12-27", 1798329600), ("2026-12-31", 1798675200), ("2027-01-01", 1798761600)] {
    print(day, "=>", value("formatDatePattern(\(seconds), datePattern(\"MdY\", \"en_US\") ?? \"\", \"en_US\", \"UTC\")"),
          "| dateParts year", value("dateParts(\(seconds), \"UTC\")?.year"))
}

```
</details>

### [formats] A state keeps the old text when the new text spells an accent differently, so text marks and hashes no longer fit

**Severity:** wrong result

**Cause:** Sources/LoomCore/Runtime.swift:3023 on origin/main (d839511f): set(slot:_:) skips the change with `guard slots[slot] != value`, and Swift's String comparison treats é and e + U+0301 as equal. Records (changedKeys, line 3593, through LazyEdit.same) and lists (line 3020, `old != new`) compare the same way. Earlier fixes for this kind of equality covered field editors, text caches and link targets (#588, #770, #1127, #1290, #1292); #1290 says that runtime bindings keep their existing comparison. This one is outside the formatting area; I met it while testing Unicode values across two updates.

**Expected:** The third line should equal the first: the same handler with the same arguments has to give the same result whatever text was there before. Sources/LoomCompiler/Docs/stdlib.md:35: utf16 is the length in UTF-16 units "as a host counts a length limit"; stdlib.md:41: textRuns takes UTF-16 ranges "as a host counts message entities"; stdlib.md:157: percentEncode escapes as Foundation's addingPercentEncoding.

**Actual:**
```
e + accent in a new runtime:     6  Cafe%CC%81%21  c5703fc55274590c6f86  Café !=bold
composed é:                      5  Caf%C3%A9%21  f46b488c5b261aec44ec  Café !=bold
e + accent after the composed é: 5  Caf%C3%A9%21  f46b488c5b261aec44ec  Café!
scalars kept in the state:       43 61 66 e9 21

The bold mark is lost because its offset belongs to the new text. runtime.set("name", …) and a string field of a record state behave the same.
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

func texts(_ e: Element) -> [String] { (e.kind == .text ? [e.style.text] : []) + e.children.flatMap(texts) }

let source = """
state name = ""
state marks = []
on receive(text, list) { name = text; marks = list }
VStack {
    Text(str(utf16(name)))
    Text(percentEncode(name, "unreserved") ?? "nil")
    Text(sha256(name) ?? "nil")
    Text(join(map(textRuns(name, marks), r => r.text + (r.weight == "bold" ? "=bold" : "")), " "))
}
"""
let document = try LoomCompiler.compile(source, trust: .app)
func bold(_ offset: Int) -> Value { .list([.record(["offset": .int(offset), "length": .int(1), "weight": .string("bold")])]) }
let composed: [Value] = [.string("Caf\u{E9}!"), bold(4)]
let decomposed: [Value] = [.string("Cafe\u{301}!"), bold(5)]
func shown(_ runtime: LoomRuntime) -> String { _ = runtime.flush(); return texts(runtime.root).map { String($0.prefix(20)) }.joined(separator: "  ") }

let fresh = LoomRuntime(document: document, trust: .app)
_ = fresh.handle("receive", decomposed)
print("e + accent in a new runtime:    ", shown(fresh))
let runtime = LoomRuntime(document: document, trust: .app)
_ = runtime.handle("receive", composed)
print("composed é:                     ", shown(runtime))
_ = runtime.handle("receive", decomposed)
print("e + accent after the composed é:", shown(runtime))
print("scalars kept in the state:      ", runtime.value(of: "name")!.text.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: " "))

```
</details>

### [markdown-text] contains() ends the app when the searched text ends in a NUL character, and misses letters that indexOf() finds

**Severity:** ends the app

**Cause:** Sources/LoomCore/TextBuiltins.swift:233, `return text.contains(part)`. With Foundation imported this becomes NSString.range(of:) without options. On Linux that search returns {0, 2} for "й\0" in the one-unit string "й", and Swift traps when it converts the range. The same search misses a decomposed letter that directly follows its own base letter (и + й). The trap needs a part that contains a letter with several spellings (й, é, CJK, emoji) and ends in NUL, at the end of the text. The same call in Sources/LoomCore/CounterText.swift:74 traps too: `LoomCounterText.segments("5 й", count: "й\0")`, which is `.counter(count:)`. text.find already avoids it on Linux and Windows with firstRange(of:) (LoomStandardLibrary.swift). Seen on Linux; macOS not checked.

**Expected:** contains(text, part) and indexOf(text, part) must agree. Sources/LoomCompiler/Docs/stdlib.md:43 describes both as looking for the same part, so the second line should be true and the last one false. A document must not end the process: it runs here with .untrusted, and docs/security.md:47 says the runtime limits bound what a document can make the process do.

**Actual:**
```
indexOf(name, й)  = 3
contains(name, й) = false
indexOf(й, й NUL)  = -1
Swift/StringUTF16View.swift:147: Fatal error: String index is out of bounds
probe exit 132
```
<details><summary>Probe</summary>

```swift
import Foundation
import LoomCompiler
import LoomCore

setvbuf(stdout, nil, _IONBF, 0)

func value(_ expression: String) throws -> String {
    let source = "state result = nil\non go() { result = \(expression) }\nText(\"\")"
    let runtime = LoomRuntime(document: try LoomCompiler.compile(source, trust: .untrusted), trust: .untrusted)
    _ = runtime.handle("go")
    return runtime.value(of: "result")?.text ?? "nil"
}

// "Юрий" as macOS writes file names: и followed by U+0306
let name = "fromCodepoints([1070, 1088, 1080, 1080, 774])"
print("indexOf(name, й)  =", try value("indexOf(\(name), \"й\")"))
print("contains(name, й) =", try value("contains(\(name), \"й\")"))

let query = #"jsonParse("\"й\\u0000\"")"#
print("indexOf(й, й NUL)  =", try value("indexOf(\"й\", \(query))"))
print("contains(й, й NUL) =", try value("contains(\"й\", \(query))"))
```
</details>

### [markdown-text] A very large `turns` in Text(…).roll ends the app

**Severity:** ends the app

**Cause:** Sources/LoomUI/Portable/TextRollModel.swift:18: `turns = max(0, min(5, Int(t)))` converts the number to Int before it is clamped. Only isFinite is checked. The macOS renderer builds this from the document at Sources/LoomUI/Layers.swift:1473. Clamping the Double first fixes it.

**Expected:** 5, as for every other large value. The code clamps turns to 0…5, and LayerTransitionsTests.testTextRollSpecClampsAndSanitizesFields checks this with 9. `roll(pending:, at:, duration:, delay:, turns:)` is documented in Sources/LoomCompiler/Docs/text.md:274, and any document may use it, here with .untrusted. `pow(10.0, 19)` and a value below Int.min trap in the same way.

**Actual:**
```
Text("57").roll(pending: true, at: 0, turns: 2)
    turns 2
Text("57").roll(pending: true, at: 0, turns: 9000000000000000000.0)
    turns 5
Text("57").roll(pending: true, at: 0, turns: 10000000000000000000)
Swift/IntegerTypes.swift:8859: Fatal error: Double value cannot be converted to Int because the result would be greater than Int.max
probe exit 132
```
<details><summary>Probe</summary>

```swift
import Foundation
import LoomCompiler
import LoomCore
import LoomUI

setvbuf(stdout, nil, _IONBF, 0)

for turns in ["2", "9000000000000000000.0", "10000000000000000000"] {
    let source = "Text(\"57\").roll(pending: true, at: 0, turns: \(turns))"
    let runtime = LoomRuntime(document: try LoomCompiler.compile(source, trust: .untrusted), trust: .untrusted)
    _ = runtime.flush()
    print(source)
    print("    turns", TextRollSpec(runtime.root.style.roll)?.turns ?? -1)
}
```
</details>

### [markdown-text] glyphRange with the smallest integer ends the app

**Severity:** ends the app

**Cause:** Sources/LoomUI/Portable/TextPieceLayout.swift:25: `abs(from) <= Self.limit, abs(to) <= Self.limit`. abs(Int.min) overflows and traps before the comparison. The macOS renderer reads the document's value at Sources/LoomUI/Layers.swift:1435. The input is contrived, but a document can produce it. Comparing with -limit...limit fixes it.

**Expected:** "ignored", as for -9223372036854775807. A range outside ±2^20 is meant to be ignored, so the text draws whole. glyphRange(from, to) is documented in Sources/LoomCompiler/Docs/text.md:240 and is open to any document, here with .untrusted.

**Actual:**
```
Text("address").glyphRange(1, 3)
    draws 1..<3
Text("address").glyphRange(-9223372036854775807, 3)
    ignored
Text("address").glyphRange(shiftLeft(1, 63), 3)
probe exit 132   (illegal instruction in TextPieceRange.init(_:))
```
<details><summary>Probe</summary>

```swift
import Foundation
import LoomCompiler
import LoomCore
@testable import LoomUI

setvbuf(stdout, nil, _IONBF, 0)

for from in ["1", "-9223372036854775807", "shiftLeft(1, 63)"] {
    let source = "Text(\"address\").glyphRange(\(from), 3)"
    let runtime = LoomRuntime(document: try LoomCompiler.compile(source, trust: .untrusted), trust: .untrusted)
    _ = runtime.flush()
    print(source)
    print("   ", TextPieceRange(runtime.root.style.glyphRange).map { "draws \($0.from)..<\($0.to)" } ?? "ignored")
}
```
</details>

### [markdown-text] Text that a field must refuse gets in when an input method replaces part of what is being composed

**Severity:** wrong result

**Cause:** Sources/LoomCore/LoomTextEdit.swift:244: after replace(_:with:) has changed a part of the marked text, `if marked != nil { finish() }` commits the rest of the draft as it is. unmark (line 324) first drops a draft that the filter forbids and trims one over the limit; this path does neither. mark(_:with:selected:) (line 248) leaves an old draft behind unchecked in the same way when it moves to another range: "12", allow [0-9], mark "ab", mark(0..<0, "7"), replace "7" commits "712ab". LoomDesktop calls both with the input method's range (Devkit/desktop/Sources/LoomDesktop/Screen.swift, `edit(_:session:range:text:selected:)`). I did not try a real input method.

**Expected:** The committed text keeps the limit and the filter on both paths. `.limit(n)` is "a hard character limit" (Sources/LoomCompiler/Docs/controls.md:154, text.md:291), and `.allow("[0-9.,]")` "rejects any typed or pasted text that doesn't match the pattern" (controls.md:162). The two edit models serve the same fields, so they must agree.

**Actual:**
```
limit(3), "12", draft "abcd", its first letter replaced by "x"
    LoomTextEdit    12bcd
    LoomFieldEditor 12x
allow("[0-9]"), empty, draft "ab", its first letter replaced by "1"
    LoomTextEdit    1b
    LoomFieldEditor 1
allow("[0-9]"), empty, draft "ab", an empty edit at its end
    LoomTextEdit    "ab"
    LoomFieldEditor ""
```
<details><summary>Probe</summary>

```swift
import LoomCore

// LoomDesktop passes the range an input method names straight to LoomTextEdit (Screen.edit);
// the Android path goes through LoomFieldEditor.
func desktop(_ text: String, limit: Int = 0, allow: String = "", draft: String, _ range: Range<Int>, _ insert: String) -> String {
    var edit = LoomTextEdit(text, limit: limit)
    edit.allow = allow
    edit.mark(with: draft)
    edit.replace(range, with: insert)
    edit.unmark()
    return edit.text
}

func android(_ text: String, limit: Int = 0, allow: String = "", draft: String, _ range: Range<Int>, _ insert: String) -> String {
    var field = LoomFieldEditor(text: text, limit: limit)
    field.edit.allow = allow
    field.setComposingText(draft, newCursorPosition: 1)
    field.replaceText(utf16Start: range.lowerBound, utf16End: range.upperBound, text: insert, newCursorPosition: 1)
    field.finishComposingText()
    return field.text
}

print("limit(3), \"12\", draft \"abcd\", its first letter replaced by \"x\"")
print("    LoomTextEdit   ", desktop("12", limit: 3, draft: "abcd", 2..<3, "x"))
print("    LoomFieldEditor", android("12", limit: 3, draft: "abcd", 2..<3, "x"))

print("allow(\"[0-9]\"), empty, draft \"ab\", its first letter replaced by \"1\"")
print("    LoomTextEdit   ", desktop("", allow: "[0-9]", draft: "ab", 0..<1, "1"))
print("    LoomFieldEditor", android("", allow: "[0-9]", draft: "ab", 0..<1, "1"))

print("allow(\"[0-9]\"), empty, draft \"ab\", an empty edit at its end")
print("    LoomTextEdit   ", desktop("", allow: "[0-9]", draft: "ab", 2..<2, "").debugDescription)
print("    LoomFieldEditor", android("", allow: "[0-9]", draft: "ab", 2..<2, "").debugDescription)
```
</details>

### [markdown-text] A link after an escaped backtick is shown as raw Markdown

**Severity:** wrong result

**Cause:** Sources/LoomCore/Markdown.swift:139-154, codeInteriors(in:): line 146 lets every backtick open a code span, also an escaped one. links(in:ignoringCode:) then takes everything up to the next backtick for code and skips the brackets in it. The main loop in Sources/LoomCore/Spans.swift:804 does skip the escaped backtick, so the two disagree. An escaped backtick inside a label breaks its link too: [a \` b](u) `y`. An escaped backtick must not open a span there; it may still close one.

**Expected:** The second text shows "Close it with ` first, see docs or help" with one link. Sources/LoomCompiler/Docs/text.md:78 says of markdown(.rich) that "`\` escapes a marker". The parser follows that for the backtick itself, which it draws as text, but not when it looks for links. The third text shows that the link works as soon as no other backtick follows.

**Actual:**
```
Close it with ' first, see [docs](https://example.com) or `help`
    shows Close it with ' first, see docs or help
    links ["https://example.com"], code 1
Close it with \` first, see [docs](https://example.com) or `help`
    shows Close it with ` first, see [docs](https://example.com) or help
    links [], code 1
Close it with \` first, see [docs](https://example.com)
    shows Close it with ` first, see docs
    links ["https://example.com"], code 0
```
<details><summary>Probe</summary>

```swift
import LoomCompiler
import LoomCore

let document = try LoomCompiler.compile("state note = \"\"\nText(note).markdown(.rich)")
func show(_ note: String) {
    let runtime = LoomRuntime(document: document, initialState: ["note": .string(note)])
    _ = runtime.flush()
    let rich = runtime.root.textRuns.rich
    print(note)
    print("    shows \(rich.string)")
    print("    links \(rich.links.map(\.target)), code \(rich.runs.filter(\.code).count)")
}

show(#"Close it with ' first, see [docs](https://example.com) or `help`"#)
show(#"Close it with \` first, see [docs](https://example.com) or `help`"#)
show(#"Close it with \` first, see [docs](https://example.com)"#)
```
</details>

### [markdown-text] A counter rolls its digits down when a count grows from 999 to 1K

**Severity:** wrong result

**Cause:** Sources/LoomCore/CounterText.swift:91-126: isNondecreasing compares number(_:), which reads only the digits and the decimal point and ignores K, M, B and other units, so 1K counts as 1 and 1M as 1. CounterRollTests already covers 1.25K → 2K, but not a change of unit. LoomCore/CounterRoll.swift:80 and LoomUI/Portable/CounterRollPlan.swift:23 both use this, so macOS and LoomDesktop are affected.

**Expected:** Sources/LoomCompiler/Docs/text.md:270: "digits go up when the number grows and down when it shrinks". So the third and fourth lines should say up and the last one down. The labels come from the engine's own formatCompactNumber (stdlib.md:138, "as Telegram counters do"). compact(9999) → compact(10000) goes down as well: 9999 → 10.0K.

**Actual:**
```
998 → 999:  998 → 999  digits go up
1000 → 1100:  1K → 1.1K  digits go up
999 → 1000:  999 → 1K  digits go down
999900 → 1000000:  999.9K → 1M  digits go down
1000 → 999:  1K → 999  digits go up
```
<details><summary>Probe</summary>

```swift
import LoomCompiler
import LoomCore

let document = try LoomCompiler.compile("state n = 0\nText(formatCompactNumber(n, \"en\") ?? \"\").counter()")
func label(_ n: Int) -> String {
    let runtime = LoomRuntime(document: document, initialState: ["n": .int(n)])
    _ = runtime.flush()
    return runtime.root.style.text
}
func line(_ text: String) -> LoomCounterRoll.Line {
    let segments = LoomCounterText.segments(text, count: text)
    return LoomCounterRoll.Line(segments: segments, edges: (0...segments.count).map { Double($0) * 10 }, width: Double(segments.count) * 10, origin: 0)!
}
func rolls(_ old: String, _ new: String) -> String {
    var roll = LoomCounterRoll(line(old))
    roll.change(to: line(new), reversed: false, at: 0)
    let entering = roll.glyphs(at: 0).last { $0.pose != .rest }!
    return entering.pose.offset > 0 ? "up" : "down"
}

for (old, new) in [(998, 999), (1_000, 1_100), (999, 1_000), (999_900, 1_000_000), (1_000, 999)] {
    print("\(old) → \(new):  \(label(old)) → \(label(new))  digits go \(rolls(label(old), label(new)))")
}
```
</details>

### [markdown-text] The caret jumps to the end when a field writes a Turkish ı or a Greek ς as a capital letter

**Severity:** wrong result

**Cause:** Sources/LoomCore/FieldCaret.swift:22: content(of:) compares the letters by lowercased() only. upper("ı") is I, whose lower case is i, and upper("ς") is Σ, whose lower case is σ, so the two texts count as different and the caret goes to the end. Of 2,989 one-character case changes this fails for 22, among them ı, ς, µ and ſ. Everybody who types Turkish into an upper-casing field hits it on every ı. LoomDesktop (Field.swift:96) and macOS (LoomUI/LoomView.swift) share this function.

**Expected:** KI|TAP and ΟΣ|ΦΙΑ in all four cases. Sources/LoomCompiler/Docs/controls.md:150: "When the old and new text have the same letters and digits, in either case, the caret stays after the same one". I is the capital of ı and Σ the capital of ς, so these are the same letters in another case.

**Actual:**
```
i  typed after K in KTAP: KI|TAP
ı  typed after K in KTAP: KITAP|
σ  typed after Ο in ΟΦΙΑ: ΟΣ|ΦΙΑ
ς  typed after Ο in ΟΦΙΑ: ΟΣΦΙΑ|
```
<details><summary>Probe</summary>

```swift
import LoomCompiler
import LoomCore

// A field that writes capitals: TextField("Code", text: $code).onChange { code = upper(newValue) }
let document = try LoomCompiler.compile("""
state code = ""
VStack { TextField("Code", text: $code).onChange { code = upper(newValue) }.id("code") }
""")

func type(_ key: String, into text: String, at offset: Int) -> String {
    let runtime = LoomRuntime(document: document, initialState: ["code": .string(text)])
    _ = runtime.flush()
    var field = LoomFieldEditor(text: text)
    field.setSelection(utf16Start: offset, utf16End: offset)
    field.commitText(key, newCursorPosition: 1)
    let element = runtime.root.children[0]
    runtime.perform(action: element.style.onChange!, on: element, arguments: [.string(field.text)])
    let shown = runtime.value(of: "code")!.text
    let caret = LoomFieldCaret.location(after: shown, replacing: field.text, caret: field.edit.selection)
    return String(shown.prefix(caret)) + "|" + String(shown.dropFirst(caret))
}

print("i  typed after K in KTAP:", type("i", into: "KTAP", at: 1))
print("ı  typed after K in KTAP:", type("ı", into: "KTAP", at: 1))
print("σ  typed after Ο in ΟΦΙΑ:", type("σ", into: "ΟΦΙΑ", at: 1))
print("ς  typed after Ο in ΟΦΙΑ:", type("ς", into: "ΟΦΙΑ", at: 1))
```
</details>

### [markdown-text] Right-to-left and left-to-right marks are ignored when a line is laid out on Linux and Windows

**Severity:** wrong result

**Cause:** Sources/LoomCore/ClusterLine.swift:504-522, kind(_:isRightToLeft:): U+200E, U+200F, U+061C and the isolates U+2066-2069 are neither letters nor numbers, so they become .neutral. They decide neither the paragraph direction (line 299) nor the order of the text next to them. In LoomDesktop the visible effect is textAlign(.natural), which reads flowsRightToLeft (TextFlow.swift:144), so such dates and prices stay on the left; its renderer orders the glyphs itself. Other portable hosts of LoomClusterLine also get the wrong order.

**Expected:** The line follows the marks: 2023/11/14 and ++C, both aligned right, and -5 <5D0>. ICU 74 (ubidi_getVisualMap) gives exactly these orders for the three texts. The engine contradicts itself here: text.rightToLeft (Sources/LoomCompiler/Docs/text.md:181, LoomCore/TextDirection.swift:15) honours U+200F and says right to left, while the line of the same text runs left to right. The first text is the engine's own formatDate(…, "short", "ar"). The accepted report #1599 names the Unicode bidirectional algorithm and Core Text as the standard for this code.

**Actual:**
```
14<200F>/11<200F>/2023
    text.rightToLeft true
    line aligns right false  from left to right: 14/11/2023
<200F>C++
    text.rightToLeft true
    line aligns right false  from left to right: C++
<5D0> <200E>-5
    text.rightToLeft true
    line aligns right true  from left to right: 5- <5D0>
```
<details><summary>Probe</summary>

```swift
import Foundation
import LoomCompiler
import LoomCore

// One cluster per character; letters of right-to-left scripts are reported as such, as a real shaper does.
final class Shaper: LoomTextShaper {
    func clusters(of text: String, style: LoomClusterStyle) -> [LoomGlyphCluster] {
        var location = 0
        return text.map { character in
            defer { location += character.utf16.count }
            return LoomGlyphCluster(range: NSRange(location: location, length: character.utf16.count), advance: 10,
                                    rightToLeft: character.unicodeScalars.contains { (0x05D0...0x064A).contains($0.value) })
        }
    }
}

let document = try LoomCompiler.compile("""
import text
state sample = ""
state date = ""
state direction = false
on format() { date = formatDate(1700000000, "short", "ar") }
on ask() { direction = text.rightToLeft(sample) }
Text("")
""")
let runtime = LoomRuntime(document: document, libraries: .standard)
_ = runtime.handle("format")
let font = LoomFont(name: "Fixed", size: 13, ascender: 12, descender: -3, capHeight: 9)

for sample in [runtime.value(of: "date")!.text, "\u{200F}C++", "\u{5D0} \u{200E}-5"] {
    runtime.set("sample", .string(sample))
    _ = runtime.handle("ask")
    let line = LoomClusterText([.init(sample, style: LoomClusterStyle(font: font))], shaper: Shaper()).breaker().rest(at: 0)
    let shown = line.glyphs.map { (sample as NSString).substring(with: $0.range) }.filter { !["\u{200E}", "\u{200F}"].contains($0) }
    print(sample.unicodeScalars.map { $0.value < 0x80 ? String($0) : "<\(String($0.value, radix: 16, uppercase: true))>" }.joined())
    print("    text.rightToLeft", runtime.value(of: "direction")!.text)
    print("    line aligns right", line.flowsRightToLeft, " from left to right:", shown.map { $0 == "\u{5D0}" ? "<5D0>" : $0 }.joined())
}
```
</details>

### [strings-lists] A one-line document can end the app with emojiWithSkinTone

**Severity:** ends the app

**Cause:** Sources/LoomCore/UnicodeBuiltins.swift:26 and 51-65. withSkinTone appends the whole modifier before every zero width joiner, and VM.string checks the 1 MiB limit only after the string is finished. The text and the modifier may each be 1 MiB, and the step cost (58,000 of 100,000 here) counts only the inputs. text.replacing in LoomStandardLibrary.swift has the same flaw; that one was reported in the closed pull request #453.

**Expected:** nil without the memory, as padStart, replace and join do. Sources/LoomCompiler/Docs/stdlib.md:85-86: "string results are limited to 1 MiB". docs/security.md:53: "1 MiB per string", and docs/security.md:84 promises bounded interpreter work for documents from outside.

**Actual:**
```
100 zero width joiners, a modifier of 1,000,000 bytes
  shows "nil", exceeded nothing, peak memory 150 MB
500 zero width joiners, a modifier of 1,000,000 bytes
  shows "nil", exceeded nothing, peak memory 516 MB
300000 zero width joiners, a modifier of 1,000,000 bytes
Fatal error: failed to allocate 1025507264 bytes of memory with alignment 8
  process ended by signal 6

Memory grows by one modifier per joiner. The document is a single Text at the lowest trust. The call has constant arguments, so the process already ends while the document is compiled; with arguments from state it ends at run time, and the backtrace then shows LoomUnicode.withSkinTone.
```
<details><summary>Probe</summary>

```swift
import Foundation
import Glibc
@testable import LoomCompiler
@testable import LoomCore

// Each size runs in a child process whose address space is capped at 1.2 GB, so the probe cannot harm the machine.
// Without the cap the last size asks for 300 GB (300,000 joiners x 1 MB).
if CommandLine.arguments.count > 1, let joiners = Int(CommandLine.arguments[1]) {
    var cap = rlimit(rlim_cur: 1200 << 20, rlim_max: 1200 << 20)
    setrlimit(__rlimit_resource_t(RLIMIT_AS.rawValue), &cap)
    let source = "Text(emojiWithSkinTone(padStart(\"\", \(joiners), \"\u{200D}\"), padStart(\"\", 1000000, \"a\")) ?? \"nil\")"
    let document = try LoomCompiler.compile(source, trust: .untrusted)
    let runtime = LoomRuntime(document: document, trust: .untrusted)
    var usage = rusage()
    getrusage(__rusage_who_t(RUSAGE_SELF.rawValue), &usage)
    print("  shows \"\((runtime.root.style.text ?? "").prefix(20))\", exceeded \(runtime.exceeded ?? "nothing"), peak memory \(usage.ru_maxrss / 1024) MB")
    exit(0)
}
for joiners in [100, 500, 300_000] {
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/proc/self/exe").resolvingSymlinksInPath()
    child.arguments = [String(joiners)]
    child.environment = ProcessInfo.processInfo.environment.merging(["SWIFT_BACKTRACE": "enable=no"]) { $1 }
    print("\(joiners) zero width joiners, a modifier of 1,000,000 bytes"); fflush(stdout)
    try child.run()
    child.waitUntilExit()
    if child.terminationReason == .uncaughtSignal { print("  process ended by signal \(child.terminationStatus)") }
}
```
</details>

### [strings-lists] A misspelled locale or a time zone such as GMT+15 ends the app on Linux

**Severity:** ends the app

**Cause:** Sources/LoomCore/FormatBuiltins.swift:102-107: locale(_:fallback:) checks only the characters and passes any name on. For an unknown numbering system Foundation on Linux cannot create the formatter and traps (backtrace: DateFormatter.State.formatter(), called from LoomLocaleFormatters.shortTime). This also hits formatDate (StandardLibrary.swift:583) and formatPercent. Zones: DataParsing.swift:216-220 accepts GMT±15 to ±18, and FormatBuiltins.swift:114-118 replaces a zone without a file by the same fixed offset. The "main" line of the probe shows that this still traps after #2105; the prebuilt engine is older than #2105, the locale code is unchanged on main. Seen on Linux only. I did not trace the "h B" segmentation fault further.

**Expected:** nil. Sources/LoomCompiler/Docs/stdlib.md:125-126 describes the trailing locale ("an identifier such as \"ru\"") and zone ("an IANA name") and ends with "Every function returns nil for a bad argument."

**Actual:**
```
shortTime(13, 5, "xx")
  result: 13:05
shortTime(13, 5, "ar-u-nu-latn")
  result: 1:05 م
shortTime(13, 5, "ar-u-nu-latin")
  process ended by signal 4
formatDate(0, "short", "en@numbers=arabic")
  process ended by signal 4
formatPercent(0.5, 0, "en@numbers=arabic")
  process ended by signal 4
formatDatePattern(0, "h B", "abcdefghijkl")
  process ended by signal 11
dateFormat(dateParse("2026-11-24T12:00:00Z"), "GMT+14")
  result: 2026-11-25T02:00:00+14:00
dateFormat(dateParse("2026-11-24T12:00:00Z"), "GMT+15")
  process ended by signal 4
main
  process ended by signal 4

The document runs at the lowest trust.
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

func run(_ expression: String) {
    if expression == "main" {
        // formatterZone in FormatBuiltins.swift on main hands DateFormatter this zone for "GMT+15", which has no file in /usr/share/zoneinfo
        let f = DateFormatter()
        f.timeZone = TimeZone(secondsFromGMT: TimeZone(identifier: "GMT+15")!.secondsFromGMT())
        f.dateFormat = "HH:mm"
        print("  result:", f.string(from: Date(timeIntervalSince1970: 0)))
        return
    }
    do {
        let document = try LoomCompiler.compile("state on = 1\nstate result = nil\non go() { if on > 0 { result = \(expression) } }\nText(\"\")", trust: .untrusted)
        let runtime = LoomRuntime(document: document, trust: .untrusted)
        _ = runtime.handle("go")
        let value = runtime.value(of: "result") ?? .null
        print("  result:", value.isNull ? "nil" : value.text)
    } catch { print("  error:", error) }
}
// Every call runs in a child process, because a call that fails ends its process.
if CommandLine.arguments.count > 1 { run(CommandLine.arguments[1]); exit(0) }
for expression in [
    #"shortTime(13, 5, "xx")"#,
    #"shortTime(13, 5, "ar-u-nu-latn")"#,
    #"shortTime(13, 5, "ar-u-nu-latin")"#,
    #"formatDate(0, "short", "en@numbers=arabic")"#,
    #"formatPercent(0.5, 0, "en@numbers=arabic")"#,
    #"formatDatePattern(0, "h B", "abcdefghijkl")"#,
    #"dateFormat(dateParse("2026-11-24T12:00:00Z"), "GMT+14")"#,
    #"dateFormat(dateParse("2026-11-24T12:00:00Z"), "GMT+15")"#,
    "main",
] {
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/proc/self/exe").resolvingSymlinksInPath()
    child.arguments = [expression]
    child.environment = ProcessInfo.processInfo.environment.merging(["SWIFT_BACKTRACE": "enable=no"]) { $1 }
    print(expression); fflush(stdout)
    try child.run()
    child.waitUntilExit()
    if child.terminationReason == .uncaughtSignal { print("  process ended by signal \(child.terminationStatus)") }
}
```
</details>

### [strings-lists] A text that changes only from e + accent to é is not stored, and a handler gives another result from its 17th run on

**Severity:** wrong result

**Cause:** Swift's == treats é and e + U+0301 as equal, and the engine uses it to decide that nothing changed. Sources/LoomCore/Runtime.swift:3005-3028 (set(slot:)) then drops the assignment and keeps the old text; LazyEdit.swift:41-42 (same) does this for fields and rows. The compiled path compares each element: KernelLoop.swift:400 (elementSet), 203, 259, 310 and 343. The interpreter compares the whole list and stores all of it once one element differs, so the results part when the expression becomes compiled.

**Expected:** The assigned text is stored, and the first and the fortieth run of a handler give the same result. stdlib.md:35 defines utf16(text) as the length "as a host counts a length limit", and stdlib.md:37 says that codepoints lists the scalar values and fromCodepoints builds the string back. Text fields already treat such a change as a change (#588, #1290); #1290 notes that runtime bindings keep the old comparison.

**Actual:**
```
name = composed(name): utf16(name) is 5, expected 4
the host sets the short form: the slot has 5 units, expected 4
tidyFiles, from run 1: lengths [4, 5, 6]
tidyFiles, from run 17: lengths [5, 5, 6]
expected in every run: [4, 5, 6]
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

let long = "cafe\u{301}", short = "caf\u{E9}"   // é as e + U+0301 (5 UTF-16 units) and as U+00E9 (4 units)
let document = try LoomCompiler.compile("""
state name = ""
state files = []
state length = 0
state lengths = []
func composed(text) = replace(replace(text, fromCodepoints([101, 769]), fromCodepoints([233])), " ", "-")
on open(text) { name = text }
on tidyName() { name = composed(name); length = utf16(name) }
on tidyFiles(list) {
    files = list
    files = map(files, f => composed(f))
    lengths = map(files, f => utf16(f))
}
Text("")
""", trust: .app)
let runtime = LoomRuntime(document: document, trust: .app)

_ = runtime.handle("open", [.string(long)])
_ = runtime.handle("tidyName")
print("name = composed(name): utf16(name) is \(runtime.value(of: "length")!.text), expected \(short.utf16.count)")
runtime.set("name", .string(short))
print("the host sets the short form: the slot has \(runtime.value(of: "name")!.text.utf16.count) units, expected \(short.utf16.count)")

var last = ""
for run in 1 ... 40 {
    _ = runtime.handle("tidyFiles", [.list([.string(long), "tea 2", .string(long + " 3")])])
    let lengths = runtime.value(of: "lengths")!.text
    if lengths != last { print("tidyFiles, from run \(run): lengths \(lengths)") }
    last = lengths
}
print("expected in every run: \([short, "tea-2", short + "-3"].map { $0.utf16.count })")
```
</details>

### [strings-lists] The documented date template MdY writes next year's number in the last days of December

**Severity:** wrong result

**Cause:** Sources/LoomCore/FormatBuiltins.swift:143 (templatePattern) and 156 (formatTemplate) pass the template unchanged to DateFormatter.dateFormat(fromTemplate:). It keeps a requested capital Y, which is the week-based year, and 30 December 2024 is in week 1 of 2025. FormatBuiltinTests checks only that the pattern starts with M/d. Seen on Linux; I could not run macOS.

**Expected:** Sources/LoomCompiler/Docs/stdlib.md:133-134: "datePattern(\"MdY\") is M/d/y in en_US". Sources/LoomCompiler/DocCatalog.swift:1048 gives MdY as the example of a template and promises "M/d/y" in en_US and "dd.MM.y" in ru. With y the date reads 12/30/2024.

**Actual:**
```
datePattern("MdY"): M/d/Y  documented M/d/y
datePattern("MdY", "ru"): dd.MM.Y  documented dd.MM.y
dateParts: 2024 12 30
formatDate(day, "MdY"): 12/30/2025  expected 12/30/2024
formatDatePattern(day, datePattern("MdY")): 12/30/2025  expected 12/30/2024
formatDate(day, "yMd"): 12/30/2024
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

setenv("LOOM_LOCALE", "en_US", 1)
setenv("LOOM_TIMEZONE", "UTC", 1)
func value(_ expression: String) -> String {
    let document = try! LoomCompiler.compile("state result = nil\non go() { result = \(expression) }\nText(\"\")", trust: .untrusted)
    let runtime = LoomRuntime(document: document, trust: .untrusted)
    _ = runtime.handle("go")
    return (runtime.value(of: "result") ?? .null).text
}
print("datePattern(\"MdY\"):", value("datePattern(\"MdY\")"), " documented M/d/y")
print("datePattern(\"MdY\", \"ru\"):", value("datePattern(\"MdY\", \"ru\")"), " documented dd.MM.y")
let day = 1735560000   // 30 December 2024, 12:00 UTC
print("dateParts:", value("dateParts(\(day)).year"), value("dateParts(\(day)).month"), value("dateParts(\(day)).day"))
print("formatDate(day, \"MdY\"):", value("formatDate(\(day), \"MdY\")"), " expected 12/30/2024")
print("formatDatePattern(day, datePattern(\"MdY\")):", value("formatDatePattern(\(day), datePattern(\"MdY\"))"), " expected 12/30/2024")
print("formatDate(day, \"yMd\"):", value("formatDate(\(day), \"yMd\")"))
```
</details>

### [strings-lists] formatNumber, formatCurrency and formatPercent ignore the Indian digit grouping on Linux

**Severity:** wrong result

**Cause:** Sources/LoomCore/StandardLibrary.swift:751-767 (formatNumber, also used for currencies), FormatBuiltins.swift:228-236 (percent) and LoomStandardLibrary.swift:295-300 (grouping) create a NumberFormatter and set only its style. On Linux this formatter groups every three digits and drops the second group size of the locale. ta_IN, ne_NP and ur_PK showed the same. Windows uses the same Foundation, but I did not run it there.

**Expected:** 1,23,45,678 and ₹25,00,000.00 in the Indian locales, which is what the locale data of the same system gives. Sources/LoomCore/LoomStandardLibrary.swift:7: "An integer grouped the way the current locale writes it". DocCatalog.swift:1034-1035: "Locale-aware" number and currency formatting. stdlib.md:136: formatPercent uses "the locale's percent style". Only formatUnits is documented to group in threes.

**Actual:**
```
en_US  Loom: 12,345,678  ₹2,500,000.00  1,234,567%  locale data of this system: 12,345,678  ₹2,500,000.00  1,234,567%
en_IN  Loom: 12,345,678  ₹2,500,000.00  1,234,567%  locale data of this system: 1,23,45,678  ₹25,00,000.00  12,34,567%
hi_IN  Loom: 12,345,678  ₹2,500,000.00  1,234,567%  locale data of this system: 1,23,45,678  ₹25,00,000.00  12,34,567%
bn_BD  Loom: 12,345,678  2,500,000.00₹  1,234,567%  locale data of this system: 1,23,45,678  25,00,000.00₹  12,34,567%
format.number(12345678) in en_IN: 12,345,678
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

final class Environment: LoomEnvironment {
    let loomLocale: Locale, loomTimeZone = TimeZone(secondsFromGMT: 0)!
    init(_ name: String) { loomLocale = Locale(identifier: name) }
    func localized(_ key: String) -> String { key }
}
let document = try LoomCompiler.compile("""
state result = []
on go() { result = [formatNumber(12345678), formatCurrency(2500000, "INR"), formatPercent(12345.67, 0)] }
Text("")
""", trust: .untrusted)
for name in ["en_US", "en_IN", "hi_IN", "bn_BD"] {
    let runtime = LoomRuntime(document: document, environment: Environment(name), trust: .untrusted)
    _ = runtime.handle("go")
    let locale = Locale(identifier: name)
    let system = [12345678.formatted(.number.locale(locale)), 2500000.formatted(.currency(code: "INR").locale(locale)), 12345.67.formatted(.percent.precision(.fractionLength(0)).locale(locale))]
    print(name, " Loom:", runtime.value(of: "result")!.asList!.map(\.text).joined(separator: "  "), " locale data of this system:", system.joined(separator: "  "))
}
setenv("LOOM_LOCALE", "en_IN", 1)
print("format.number(12345678) in en_IN:", LoomLibraries.standard.callPure("format.number", [.int(12345678)]).text)
```
</details>

### [strings-lists] Whole numbers from 1,000,000,000,000,000 up print with .0 or an exponent

**Severity:** wrong result

**Cause:** Sources/LoomCore/Value.swift:94-96. A whole double is written through Int only below 1e15. Above that, String(d) adds .0, and from 1e16 it switches to an exponent, although doubles stay exact up to 2^53 and fit an Int up to 9.2e18. The same text goes into interpolation, str, join, format and l10n.

**Expected:** The digits without a fraction. Sources/LoomCompiler/Docs/language.md:151: "whole results print without a fraction (40.0 prints as 40)". Issue #1767 was accepted with the same sentence for number literals; results of a calculation are still affected.

**Actual:**
```
40.0 * 1000000000 shows 40000000000, expected 40000000000; parseInt(str(x)) is 40000000000
1500.5 * 1000000000 shows 1500500000000, expected 1500500000000; parseInt(str(x)) is 1500500000000
999999.5 * 1000000000 shows 999999500000000, expected 999999500000000; parseInt(str(x)) is 999999500000000
1000000.5 * 1000000000 shows 1000000500000000.0, expected 1000000500000000; parseInt(str(x)) is nil
1500000.5 * 1000000000 shows 1500000500000000.0, expected 1500000500000000; parseInt(str(x)) is nil
12000000.5 * 1000000000 shows 1.20000005e+16, expected 12000000500000000; parseInt(str(x)) is nil
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

let document = try LoomCompiler.compile("""
state tons = 0
VStack {
    Text("\\(tons * 1000000000)").id("nano")
    Text(str(parseInt(str(tons * 1000000000)) ?? "nil")).id("back")
}
""", trust: .untrusted)
let runtime = LoomRuntime(document: document, trust: .untrusted)
for tons in [40.0, 1500.5, 999_999.5, 1_000_000.5, 1_500_000.5, 12_000_000.5] {
    runtime.set("tons", .double(tons))
    _ = runtime.flush()
    let texts = runtime.root.children.map { $0.style.text ?? "" }
    print("\(tons) * 1000000000 shows \(texts[0]), expected \(Int(tons * 1_000_000_000)); parseInt(str(x)) is \(texts[1])")
}
```
</details>

### [strings-lists] The keys of a record take the spelling that another document used first

**Severity:** wrong result

**Cause:** Sources/LoomCore/Record.swift:44 and 63-76. LoomShape.of(sorted:) looks the key list up in a table shared by the whole process (lines 68 and 69). [String] equality treats é and e + U+0301 as equal, so a record gets the key list that was stored first. The shortcut through the most recent key lists (LoomShape.recent, line 88) compares in the same way.

**Expected:** %C3%A9.pdf, whatever other documents did before. stdlib.md:54: groupBy returns "a record of lists keyed by the scalar key's string value", and jsonParse returns the data of the text. A key used as a file name, a URL or an id now points to something else, and the result depends on what ran earlier in the same process.

**Actual:**
```
key é.txt, short form: %C3%A9.txt
another document reads é.pdf in the long form: e%CC%81.pdf
key é.pdf, short form: e%CC%81.pdf  expected %C3%A9.pdf
groupBy é.pdf, short form: e%CC%81.pdf  expected %C3%A9.pdf
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

func value(_ expression: String) -> String {
    let document = try! LoomCompiler.compile("state result = nil\non go() { result = \(expression) }\nText(\"\")", trust: .user)
    let runtime = LoomRuntime(document: document, trust: .user)
    _ = runtime.handle("go")
    return (runtime.value(of: "result") ?? .null).text
}
func jsonKey(_ e: String, _ ending: String) -> String { "percentEncode(keys(jsonParse(\"{\\\"\" + fromCodepoints(\(e)) + \"\(ending)\\\": 1}\"))[0])" }
func groupKey(_ e: String, _ ending: String) -> String { "percentEncode(keys(groupBy([fromCodepoints(\(e)) + \"\(ending)\"], x => x))[0])" }
let short = "[233]", long = "[101, 769]"   // é as U+00E9, and as e + U+0301

print("key é.txt, short form:", value(jsonKey(short, ".txt")))
print("another document reads é.pdf in the long form:", value(jsonKey(long, ".pdf")))
print("key é.pdf, short form:", value(jsonKey(short, ".pdf")), " expected %C3%A9.pdf")
print("groupBy é.pdf, short form:", value(groupKey(short, ".pdf")), " expected %C3%A9.pdf")
```
</details>

### [strings-lists] In a loom test, count(items, "done") counts every item and first(items, "done") returns the first one

**Severity:** wrong result

**Cause:** Sources/LoomCompiler/DeveloperSyntax.swift:153-158. Only names without a plain built-in version are refused (Builtin.named(name) == nil). count, len and first have one, so they run as .call(.count, 2) or .call(.first, 2), and VM.call ignores the second argument. The document compiler routes the same call to the lambda form (Codegen.swift:3089-3096, readsField). The test runner uses this evaluator in LoomTools/Developer/DeveloperTools.swift (338 and 464 when I looked).

**Expected:** Either the value the document computes (language.md: a string instead of a lambda reads that field), or the error that filter gives. Sources/LoomCompiler/Docs/testing.md:90-91 lists the lambda functions "also with a field name" as not allowed and says they are "reported at its line and column". Now a correct expectation fails without a hint, and a wrong one passes.

**Actual:**
```
count(items, "done"):    document 2  test 3
first(items, "done").id: document 2  test 1
expect(count(items, "done") == 2): false
filter(items, "done") in a test: error: 1:19: filter takes a lambda (x => …), which a test expression cannot hold; count matching records with count(w…
```
<details><summary>Probe</summary>

```swift
import Foundation
@testable import LoomCompiler
@testable import LoomCore

let document = try LoomCompiler.compile("""
state items = [["id": 1, "done": false], ["id": 2, "done": true], ["id": 3, "done": true]]
state result = nil
on countDone() { result = count(items, "done") }
on firstDone() { result = first(items, "done").id }
Text("")
""", trust: .app)
let runtime = LoomRuntime(document: document, trust: .app)
func inDocument(_ handler: String) -> String { _ = runtime.handle(handler); return runtime.value(of: "result")!.text }
func inTest(_ expression: String) -> String {
    do {
        let step = try LoomFixtureBlock.parse("test \"t\" { expect(\(expression)) }", keyword: "test")[0].steps[0]
        return try step.arguments[0].expression.evaluate { name, arguments in
            guard name == "state", let slot = arguments.first?.asString else { throw LoomFixtureError("unknown \(name)") }
            return runtime.value(of: slot) ?? .null
        }.text
    } catch { return "error: " + "\(error)".prefix(110) + "…" }
}
print("count(items, \"done\"):    document", inDocument("countDone"), " test", inTest("count(items, \"done\")"))
print("first(items, \"done\").id: document", inDocument("firstDone"), " test", inTest("first(items, \"done\").id"))
print("expect(count(items, \"done\") == 2):", inTest("count(items, \"done\") == 2"))
print("filter(items, \"done\") in a test:", inTest("filter(items, \"done\")"))
```
</details>
