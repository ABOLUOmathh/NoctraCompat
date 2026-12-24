import Foundation
import SwiftUI
import Charts

// iOS 17/18 Swift Charts 新接口在 iOS 16 上的兼容实现。
//
// 1. BuilderTuple：iOS 18 的图表构建器把多个元素打成 BuilderTuple<each T>（参数包）。
//    iOS 16 的 Swift 运行时不认识参数包，打包时把应用里该类型名中的参数包改写成元组（tools/pack_typeref.py），
//    于是由这里只有一个泛型参数的 CompatBuilderTuple<T> 接住；它与原类型一样只有一个字段 elements，内存布局一致。
//    显示时把元组里的各元素依次用 iOS 16 已有的 BuilderPair 串起来交给系统图表。
// 2. SectorMark（饼图扇区）：iOS 16 图表没有极坐标，退化为横向堆叠条形，数据和颜色、图例都还在。
// 3. annotation(overflowResolution:)、zIndex：转给 iOS 16 已有的 annotation / 原样返回。
// 4. ChartProxy 的 plotSize / plotFrame 转给 iOS 16 的 plotAreaSize / plotAreaFrame；角度相关接口返回零值 / nil。

// MARK: - BuilderTuple

@frozen
public struct CompatBuilderTuple<T> {
    public var elements: T
    @inlinable public init(elements: T) { self.elements = elements }
}

/// 把元组（或单个值）拆成元素数组。
@usableFromInline
internal func compatChartTupleElements(_ value: Any) -> [Any] {
    let m = Mirror(reflecting: value)
    if m.displayStyle == .tuple {
        return m.children.map { $0.value }
    }
    return [value]
}

private var compatChartTupleWarned = Set<String>()

private func compatChartNote(_ what: String, _ value: Any) {
    let key = what + String(describing: type(of: value))
    if compatChartTupleWarned.insert(key).inserted {
        NSLog("[iOS16Compat] 图表元组里有不是 %@ 的元素，已跳过: %@", what, String(describing: type(of: value)))
    }
}

extension CompatBuilderTuple: ChartContent {
    public var body: AnyChartContent {
        var acc: AnyChartContent? = nil
        for e in compatChartTupleElements(elements) {
            guard let c = e as? any ChartContent else { compatChartNote("ChartContent", e); continue }
            let next = AnyChartContent(c)
            if let a = acc {
                acc = AnyChartContent(erasing: ChartContentBuilder.buildPartialBlock(accumulated: a, next: next))
            } else {
                acc = next
            }
        }
        return acc ?? AnyChartContent(erasing: ChartContentBuilder.buildBlock())
    }
}

extension CompatBuilderTuple: AxisContent {
    private var compatAxisContent: AnyAxisContent {
        var acc: AnyAxisContent? = nil
        for e in compatChartTupleElements(elements) {
            guard let c = e as? any AxisContent else { compatChartNote("AxisContent", e); continue }
            let next = AnyAxisContent(c)
            if let a = acc {
                acc = AnyAxisContent(erasing: AxisContentBuilder.buildPartialBlock(accumulated: a, next: next))
            } else {
                acc = next
            }
        }
        return acc ?? AnyAxisContent(erasing: AxisContentBuilder.buildBlock())
    }

    public static func _makeAxisContent(_ content: CompatBuilderTuple<T>, _ inputs: _AxisContentInputs) -> _AxisContentOutputs {
        AnyAxisContent._makeAxisContent(content.compatAxisContent, inputs)
    }
}

extension CompatBuilderTuple: AxisMark {
    private var compatAxisMark: AnyAxisMark {
        var acc: AnyAxisMark? = nil
        for e in compatChartTupleElements(elements) {
            guard let c = e as? any AxisMark else { compatChartNote("AxisMark", e); continue }
            let next = AnyAxisMark(c)
            if let a = acc {
                acc = AnyAxisMark(erasing: AxisMarkBuilder.buildPartialBlock(accumulated: a, next: next))
            } else {
                acc = next
            }
        }
        return acc ?? AnyAxisMark(erasing: AxisMarkBuilder.buildBlock())
    }

    public static func _layoutAxisMark(_ content: CompatBuilderTuple<T>, _ inputs: _AxisMarkLayoutInputs) {
        AnyAxisMark._layoutAxisMark(content.compatAxisMark, inputs)
    }

    public static func _renderAxisMark(_ content: CompatBuilderTuple<T>, _ inputs: _AxisMarkRenderInputs) -> _AxisMarkRenderOutputs {
        AnyAxisMark._renderAxisMark(content.compatAxisMark, inputs)
    }
}

// MARK: - SectorMark

public struct CompatSectorMark {
    let bar: BarMark

    public init<A: Plottable>(angle: PlottableValue<A>, innerRadius: MarkDimension, outerRadius: MarkDimension, angularInset: CGFloat?) {
        bar = BarMark(x: angle, stacking: .standard)
    }
}

extension CompatSectorMark: ChartContent {
    public var body: BarMark { bar }
}

// MARK: - AnnotationOverflowResolution

public struct CompatAnnotationOverflowResolution {
    public struct Boundary {
        let raw: Int
        public static var automatic: Boundary { Boundary(raw: 0) }
        public static var plot: Boundary { Boundary(raw: 1) }
        public static var chart: Boundary { Boundary(raw: 2) }
    }

    public struct Strategy {
        let raw: Int
        let boundary: Boundary?
        public static var automatic: Strategy { Strategy(raw: 0, boundary: nil) }
        public static var disabled: Strategy { Strategy(raw: 1, boundary: nil) }
        public static var padScale: Strategy { Strategy(raw: 2, boundary: nil) }
        public static func fit(to boundary: Boundary) -> Strategy { Strategy(raw: 3, boundary: boundary) }
    }

    let x: Strategy
    let y: Strategy

    public init(x: Strategy, y: Strategy) {
        self.x = x
        self.y = y
    }
}

extension ChartContent {
    /// iOS 17 的带溢出处理的标注：iOS 16 没有溢出处理，直接用同样的位置/对齐/间距显示。
    public func _c_annotation<C: View>(position: AnnotationPosition, alignment: Alignment, spacing: CGFloat?, overflowResolution: CompatAnnotationOverflowResolution, @ViewBuilder content: () -> C) -> some ChartContent {
        annotation(position: position, alignment: alignment, spacing: spacing, content: content)
    }

    /// iOS 17 的绘制层级：iOS 16 按书写顺序绘制，原样返回。
    public func _c_zIndex(_ value: Double) -> some ChartContent {
        self
    }
}

// MARK: - ChartProxy

extension ChartProxy {
    public var _c_plotSize: CGSize { plotAreaSize }

    public var _c_plotFrame: Anchor<CGRect>? { plotAreaFrame }

    /// 饼图在 iOS 16 上已退化为条形，没有角度可言。
    public func _c_angle(at location: CGPoint) -> Angle { .zero }

    public func _c_value<P: Plottable>(atAngle angle: Angle, as type: P.Type) -> P? { nil }
}
