import LoomCore
@testable import LoomUI
import XCTest

final class GlassMemberMotionTests: XCTestCase {
    private let old = CGRect(x: 0, y: 0, width: 40, height: 40), new = CGRect(x: 100, y: 0, width: 60, height: 40), shown = CGRect(x: 30, y: 0, width: 45, height: 40)

    private func next(from held: CGRect?, initialFrame: CGRect = .zero, start: Double, shown: CGRect? = nil) -> LoomGlassMemberStep {
        LoomGlassMemberStep.next(to: new, from: held, initialFrame: initialFrame, start: start, now: 10, visible: { shown })
    }

    private func change(to frame: CGRect, placed: CGRect, held: CGRect? = nil, redraws: Bool = false) -> LoomGlassMemberChange {
        LoomGlassMemberChange.next(to: frame, placed: placed, held: held, redraws: redraws)
    }

    func testAMovedMemberStartsFromWhereItIsHeld() {
        XCTAssertEqual(change(to: new, placed: .null), .move(from: nil))
        XCTAssertEqual(change(to: new, placed: old), .move(from: old))
        XCTAssertEqual(change(to: new, placed: old, held: shown), .move(from: shown))
        XCTAssertEqual(change(to: new, placed: old, held: shown, redraws: true), .move(from: shown))
    }

    func testAMemberInPlaceIsDrawnAgainOnlyForANewGlass() {
        XCTAssertEqual(change(to: new, placed: new), .keep)
        XCTAssertEqual(change(to: new, placed: new, held: old), .keep)
        XCTAssertEqual(change(to: new, placed: new, redraws: true), .redraw(new))
        XCTAssertEqual(change(to: new, placed: new, held: old, redraws: true), .redraw(old))
    }

    func testANewMemberStartsWhereItsViewIs() {
        XCTAssertEqual(next(from: nil, initialFrame: new, start: 12), .settle(new))
        XCTAssertEqual(next(from: nil, initialFrame: old, start: 9), .follow(from: old))
        XCTAssertEqual(next(from: nil, initialFrame: old, start: 10), .follow(from: old))
        XCTAssertEqual(next(from: nil, initialFrame: old, start: 12, shown: shown), .wait(at: old, moves: true))
    }

    func testAMemberWaitsWhereItIsUntilItsViewMoves() {
        XCTAssertEqual(next(from: old, start: 10, shown: shown), .follow(from: nil))
        XCTAssertEqual(next(from: old, start: 12), .wait(at: old, moves: false))
        XCTAssertEqual(next(from: old, start: 12, shown: shown), .wait(at: shown, moves: true))
    }

    private final class Layer: LoomGlassNeighbor {
        let superlayer: Layer?, origin: CGPoint, bounds: CGRect, press: CGFloat
        let sublayers: [Layer]? = nil, isHidden = false, opacity: Float = 1, masksToBounds = false, borderWidth: CGFloat = 0, shadowOpacity: Float = 0
        let isLoomLayer = true, hasGlassMask = false, hasGlassContents = false, glassBackgroundAlpha: CGFloat = 0, onlyShiftsGlass = true, animatesGlass = false

        init(_ origin: CGPoint, _ bounds: CGRect, press: CGFloat = 1, in superlayer: Layer? = nil) {
            (self.superlayer, self.origin, self.bounds, self.press) = (superlayer, origin, bounds, press)
        }

        var shift: CGPoint { CGPoint(x: origin.x - bounds.minX, y: origin.y - bounds.minY) }

        func convert(_ rect: CGRect, to layer: Layer?) -> CGRect {
            guard self !== layer, let superlayer else { return rect }
            let center = CGPoint(x: origin.x + bounds.width / 2, y: origin.y + bounds.height / 2)
            return superlayer.convert(LoomGlassMemberPress.scaled(rect.offsetBy(dx: shift.x, dy: shift.y), by: press, around: center), to: layer)
        }
    }

    func testAMemberSitsWhereItIsWithoutAnyPress() {
        let rest = CGRect(x: 60, y: 60, width: 32, height: 16)
        for pressed in 0..<8 {
            func press(_ index: Int) -> CGFloat { pressed & (1 << index) == 0 ? 1 : 0.5 }
            let group = Layer(CGPoint(x: 7, y: 9), CGRect(x: 0, y: 0, width: 400, height: 300))
            let outer = Layer(CGPoint(x: 40, y: 24), CGRect(x: 8, y: 0, width: 256, height: 128), press: press(0), in: group)
            let inner = Layer(CGPoint(x: 16, y: 32), CGRect(x: 0, y: 4, width: 128, height: 64), press: press(1), in: outer)
            let glass = Layer(CGPoint(x: 12, y: 8), CGRect(x: 2, y: 0, width: 32, height: 16), press: press(2), in: inner)
            XCTAssertEqual(LoomGlassMemberPress.unpressedFrame(of: glass, in: group) { $0.press == 1 ? nil : $0.shift }, rest)
            XCTAssertEqual(glass.convert(glass.bounds, to: group) == rest, pressed == 0)
        }
    }

    func testAPressedGlassWithoutAParentStaysWhereItIs() {
        let bounds = CGRect(x: 2, y: 0, width: 32, height: 16), glass = Layer(CGPoint(x: 12, y: 8), bounds, press: 0.5)
        XCTAssertEqual(LoomGlassMemberPress.unpressedFrame(of: glass, in: Layer(.zero, bounds)) { $0.shift }, bounds)
    }

    func testAPressScalesEveryMemberAroundThePressedView() {
        let anchor = CGPoint(x: 100, y: 50), frame = CGRect(x: 110, y: 40, width: 30, height: 60)
        let scaled = LoomGlassMemberPress.scaled(frame, by: 1.5, around: anchor)
        XCTAssertEqual(scaled, CGRect(x: 115, y: 35, width: 45, height: 90))
        XCTAssertEqual(LoomGlassMemberPress.scaled(frame, by: 1, around: anchor), frame)
        let offset = LoomGlassMemberPress.offset(of: frame, around: anchor, scaleX: 1.5, scaleY: 1.5)
        XCTAssertEqual(CGPoint(x: frame.midX + offset.x, y: frame.midY + offset.y), CGPoint(x: scaled.midX, y: scaled.midY))
        XCTAssertEqual(LoomGlassMemberPress.offset(of: frame, around: anchor, scaleX: 2, scaleY: 1), CGPoint(x: 25, y: 0))
    }

    func testHeldAnchorsFollowEveryLayerAbove() throws {
        final class Layer {
            let model: LoomGlassPlacementFrame, held: LoomGlassPlacementFrame
            init(_ model: (CGFloat, CGFloat, CGRect), _ held: (CGFloat, CGFloat, CGRect), anchor: CGPoint) {
                self.model = LoomGlassPlacementFrame(position: CGPoint(x: model.0, y: model.1), bounds: model.2, anchor: anchor)
                self.held = LoomGlassPlacementFrame(position: CGPoint(x: held.0, y: held.1), bounds: held.2, anchor: anchor)
            }
        }
        let middle = CGPoint(x: 0.5, y: 0.5)
        let outer = Layer((100, 80, CGRect(x: 0, y: 0, width: 200, height: 100)), (130, 60, CGRect(x: 5, y: 8, width: 160, height: 120)), anchor: middle)
        let inner = Layer((40, 30, CGRect(x: 0, y: 0, width: 80, height: 40)), (44, 35, CGRect(x: 0, y: 3, width: 100, height: 40)), anchor: .zero)
        let member = Layer((20, 10, CGRect(x: 0, y: 0, width: 10, height: 10)), (26, 12, CGRect(x: 0, y: 0, width: 30, height: 10)), anchor: middle)
        func anchor(of layer: Layer, in layers: [Layer], _ frame: (Layer) -> LoomGlassPlacementFrame) -> CGPoint {
            var point = frame(layer).position
            for above in layers {
                let f = frame(above)
                point = CGPoint(x: point.x + f.origin.x - f.bounds.minX, y: point.y + f.origin.y - f.bounds.minY)
            }
            return point
        }
        let above: [ObjectIdentifier: [Layer]] = [ObjectIdentifier(member): [inner, outer], ObjectIdentifier(inner): [outer], ObjectIdentifier(outer): []]
        let path = [member, inner, outer].map { (layer: $0, shift: LoomGlassMemberPress.Shift(from: $0.model, to: $0.held)) }
        let anchors = LoomGlassMemberPress.anchors(path) { layer in (ObjectIdentifier(layer), anchor(of: layer, in: above[ObjectIdentifier(layer)] ?? [], { $0.model })) }
        XCTAssertEqual(anchors.count, 3)
        for layer in [member, inner, outer] {
            XCTAssertEqual(anchors[ObjectIdentifier(layer)], anchor(of: layer, in: try XCTUnwrap(above[ObjectIdentifier(layer)])) { $0.held })
        }
        let pressable = LoomGlassMemberPress.anchors(path) { layer in layer === inner ? (ObjectIdentifier(layer), .zero) : nil }
        XCTAssertEqual(Array(pressable.keys), [ObjectIdentifier(inner)])
    }
}
