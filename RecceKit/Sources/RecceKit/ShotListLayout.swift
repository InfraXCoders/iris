import Foundation

/// Page layout for the PDF shot list: pictures fitted inside cards, and cards kept whole on a page (as on Android).
public enum ShotListLayout {
    public struct Size: Equatable, Sendable {
        public var width: Double, height: Double
    }

    /// The largest size of `aspect` (width / height) that fits inside `maxWidth` × `maxHeight`.
    public static func fit(aspect: Double, maxWidth: Double, maxHeight: Double) -> Size {
        guard aspect > 0, !aspect.isNaN, maxWidth > 0, maxHeight > 0 else { return Size(width: maxWidth, height: maxHeight) }
        let w = min(maxWidth, maxHeight * aspect)
        return Size(width: w, height: w / aspect)
    }

    /// Cards (of `heights`) into pages, in order: the first page has `firstPage` of space, the others `otherPages`.
    /// A card is never split: it moves to the next page when it doesn't fit; a card taller than a whole page gets a
    /// page of its own. Returns the card indices of each page (at least one page, possibly empty).
    public static func paginate(_ heights: [Double], firstPage: Double, otherPages: Double) -> [[Int]] {
        var pages: [[Int]] = [[]]
        var free = firstPage
        for (i, h) in heights.enumerated() {
            let page = pages[pages.count - 1]
            if (h > free && !page.isEmpty) || (h > free && pages.count == 1 && firstPage < otherPages && h <= otherPages) {
                pages.append([])
                free = otherPages
            }
            pages[pages.count - 1].append(i)
            free -= max(h, 0)
        }
        return pages
    }
}
