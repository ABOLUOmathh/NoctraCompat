// ============================================================================
// Swift.RangeSet / DiscontiguousSlice（iOS 18+ -> iOS 16.0+）
// ============================================================================

public struct CompatRangeSet<Bound: Comparable> {
    /// 升序、互不相交、互不相邻、非空的区间
    public struct Ranges: RandomAccessCollection {
        var storage: ContiguousArray<Range<Bound>> = []
        public var startIndex: Int { 0 }
        public var endIndex: Int { storage.count }
        public subscript(i: Int) -> Range<Bound> { storage[i] }

        public mutating func _c__insert(contentsOf range: Range<Bound>) -> Bool {
            guard !range.isEmpty else { return false }
            var lower = range.lowerBound, upper = range.upperBound
            var first = 0
            while first < storage.count, storage[first].upperBound < lower { first += 1 }
            var last = first
            while last < storage.count, storage[last].lowerBound <= upper { last += 1 }
            if last == first + 1, storage[first].lowerBound <= lower, storage[first].upperBound >= upper {
                return false
            }
            if first < last {
                lower = Swift.min(lower, storage[first].lowerBound)
                upper = Swift.max(upper, storage[last - 1].upperBound)
            }
            storage.replaceSubrange(first..<last, with: CollectionOfOne(lower..<upper))
            return true
        }
    }

    public var _c__ranges: Ranges

    public init() { _c__ranges = Ranges() }

    public init(_ range: Range<Bound>) {
        _c__ranges = Ranges()
        _ = _c__ranges._c__insert(contentsOf: range)
    }

    public init<S: Sequence>(_ ranges: S) where S.Element == Range<Bound> {
        _c__ranges = Ranges()
        for r in ranges { _ = _c__ranges._c__insert(contentsOf: r) }
    }

    public var _c_ranges: Ranges { _c__ranges }

    public mutating func _c_insert<C: Collection>(_ index: Bound, within collection: C) -> Bool where C.Index == Bound {
        _c__ranges._c__insert(contentsOf: index..<collection.index(after: index))
    }

    public func _c_intersection(_ other: CompatRangeSet<Bound>) -> CompatRangeSet<Bound> {
        var out = CompatRangeSet<Bound>()
        let a = _c__ranges.storage, b = other._c__ranges.storage
        var i = 0, j = 0
        while i < a.count, j < b.count {
            let lower = Swift.max(a[i].lowerBound, b[j].lowerBound)
            let upper = Swift.min(a[i].upperBound, b[j].upperBound)
            if lower < upper { out._c__ranges.storage.append(lower..<upper) }
            if a[i].upperBound < b[j].upperBound { i += 1 } else { j += 1 }
        }
        return out
    }

    public func _c_isSubset(of other: CompatRangeSet<Bound>) -> Bool {
        _c__ranges.storage.allSatisfy { r in
            other._c__ranges.storage.contains { $0.lowerBound <= r.lowerBound && r.upperBound <= $0.upperBound }
        }
    }
}

public struct CompatDiscontiguousSlice<Base: Collection>: Collection {
    public struct Index: Comparable {
        var base: Base.Index
        var rangeOffset: Int
        public static func < (l: Index, r: Index) -> Bool { l.base < r.base }
        public static func == (l: Index, r: Index) -> Bool { l.base == r.base }
    }

    var base: Base
    var subranges: CompatRangeSet<Base.Index>.Ranges

    public var startIndex: Index {
        subranges.isEmpty ? endIndex : Index(base: subranges[0].lowerBound, rangeOffset: 0)
    }
    public var endIndex: Index { Index(base: base.endIndex, rangeOffset: subranges.count) }
    public subscript(i: Index) -> Base.Element { base[i.base] }
    public func index(after i: Index) -> Index {
        let next = base.index(after: i.base)
        if next < subranges[i.rangeOffset].upperBound { return Index(base: next, rangeOffset: i.rangeOffset) }
        let o = i.rangeOffset + 1
        return o < subranges.count ? Index(base: subranges[o].lowerBound, rangeOffset: o) : endIndex
    }
}

extension Collection {
    public func _c_removingSubranges(_ subranges: CompatRangeSet<Index>) -> CompatDiscontiguousSlice<Self> {
        var kept = CompatRangeSet<Index>.Ranges()
        var cursor = startIndex
        for r in subranges._c_ranges {
            if cursor < r.lowerBound { _ = kept._c__insert(contentsOf: cursor..<r.lowerBound) }
            if cursor < r.upperBound { cursor = r.upperBound }
        }
        if cursor < endIndex { _ = kept._c__insert(contentsOf: cursor..<endIndex) }
        return CompatDiscontiguousSlice(base: self, subranges: kept)
    }
}
