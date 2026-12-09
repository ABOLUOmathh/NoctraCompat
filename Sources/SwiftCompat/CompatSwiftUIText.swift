import Foundation
import SwiftUI
import CoreGraphics

// ============================================================================
// SwiftUI iOS 18 TextRenderer / TextAttribute / Text.Layout / Text.LayoutKey 兼容实现
// ============================================================================

public protocol CompatTextAttribute: Hashable {}

public protocol CompatTextRenderer: Animatable {
    func draw(layout: CompatTextLayout, in ctx: inout GraphicsContext)
}

@frozen
public struct Compat_TextRendererViewModifier<Renderer: CompatTextRenderer>: ViewModifier {
    public var renderer: Renderer

    public init(renderer: Renderer) {
        self.renderer = renderer
    }

    public func body(content: Content) -> some View {
        content
    }
}

public struct CompatTextLayout: Equatable, RandomAccessCollection {
    public struct DrawingOptions {
        public init() {}
    }

    public struct TypographicBounds: Equatable {
        public var ascent: CGFloat = 0
        public var descent: CGFloat = 0
        public var leading: CGFloat = 0
        public var rect: CGRect = .zero
        public init() {}
    }

    public struct RunSlice: Equatable {
        public var typographicBounds: TypographicBounds { TypographicBounds() }
        public init() {}
    }

    public struct Run: Equatable, RandomAccessCollection {
        public var _slices: [RunSlice] = []
        public init() {}

        public var startIndex: Int { _slices.startIndex }
        public var endIndex: Int { _slices.endIndex }
        public subscript(position: Int) -> RunSlice { _slices[position] }

        public subscript<T: CompatTextAttribute>(_ type: T.Type) -> T? {
            nil
        }
    }

    public struct Line: Equatable, RandomAccessCollection {
        public var _runs: [Run] = []
        public init() {}

        public var startIndex: Int { _runs.startIndex }
        public var endIndex: Int { _runs.endIndex }
        public subscript(position: Int) -> Run { _runs[position] }
    }

    public var _lines: [Line] = []
    public init() {}

    public var startIndex: Int { _lines.startIndex }
    public var endIndex: Int { _lines.endIndex }
    public subscript(position: Int) -> Line { _lines[position] }
}

public struct CompatTextLayoutKey {
    public struct AnchoredLayout {
        public var layout: CompatTextLayout = CompatTextLayout()
        public init() {}
    }
    public init() {}
}

extension Text {
    public func _c_customAttribute<T: CompatTextAttribute>(_ value: T) -> Text {
        self
    }
}

extension GraphicsContext {
    public func _c_draw(
        _ slice: CompatTextLayout.RunSlice,
        options: CompatTextLayout.DrawingOptions = .init()
    ) {}
}
