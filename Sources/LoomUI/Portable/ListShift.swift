import Foundation
import LoomCore

enum LoomListShift: Equatable {
    case content(CGFloat)
    case rows(CGFloat)

    init?(of scroll: Element, from before: CGFloat, held: Bool, edge: Bool, populated: Bool) {
        let distance = scroll.scrollOffset.y - before
        guard distance != 0 else { return nil }
        self = !held && edge && scroll.anchorsBottom && populated ? .content(distance) : .rows(distance)
    }
}

extension Element {
    func touchRows(of lists: [Element]) {
        func touch(_ element: Element) {
            element.touched = true
            guard element.renderObject == nil else { return }
            for child in element.children { touch(child) }
        }
        for rows in lists where rows.verticalListTop?.scroll === self {
            for row in rows.children { touch(row) }
            var ancestor: Element? = rows
            while let element = ancestor, element !== self {
                element.touched = true
                ancestor = element.parent
            }
        }
    }
}
