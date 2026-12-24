// iOS 18 标签栏写法（Tab / TabContent）与“搜索无结果”占位页
//
// iOS 16 的 SwiftUI 里已有一个同名但结构不同的内部类型 SwiftUI.Tab，
// 因此补丁脚本须把 Tab 的类型符号强制指向本库（ALWAYS_COMPAT）。
import SwiftUI

// MARK: TabContent

public protocol CompatTabContent<TabValue> {
    associatedtype TabValue: Hashable
    associatedtype _IdentifiedView: View
    var _identifiedView: _IdentifiedView { get }
}

public struct CompatDefaultTabLabel: View {
    let title: String
    let systemImage: String
    public var body: some View { Label(title, systemImage: systemImage) }
}

public struct CompatTab<Value, Content, Label> {
    let value: Value
    let content: Content
    let label: Label
}

extension CompatTab: CompatTabContent where Value: Hashable, Content: View, Label: View {
    public typealias TabValue = Value
    public var _identifiedView: some View {
        content.tabItem { label }.tag(value)
    }
}

extension CompatTab where Value: Hashable, Content: View, Label: View {
    @_silgen_name("$s7SwiftUI3TabVAASHRzAA4ViewR_AaDR0_rlE5value7contentACyxq_AA05EmptyD0VGx_q_yXEtcAHRs0_rlufC")
    public static func _compatInit(value: __owned Value, content: () -> Content) -> CompatTab<Value, Content, EmptyView>
    where Label == EmptyView {
        CompatTab<Value, Content, EmptyView>(value: value, content: content(), label: EmptyView())
    }

    @_silgen_name("$s7SwiftUI3TabVAASHRzAA4ViewR_AaDR0_rlE_11systemImage5value7contentACyxq_AA07DefaultC5LabelVGqd___SSxq_yXEtcAIRs0_SyRd__lufC")
    public static func _compatInit<S: StringProtocol>(_ title: __owned S, systemImage: __owned String, value: __owned Value,
                                                      content: () -> Content) -> CompatTab<Value, Content, CompatDefaultTabLabel>
    where Label == CompatDefaultTabLabel {
        CompatTab<Value, Content, CompatDefaultTabLabel>(
            value: value, content: content(), label: CompatDefaultTabLabel(title: String(title), systemImage: systemImage))
    }
}

// MARK: 组合

private func compatErase<C: CompatTabContent>(_ c: C) -> AnyView { AnyView(c._identifiedView) }

public struct Compat_TupleTabContent<TabValue: Hashable, T>: CompatTabContent {
    let value: T
    public init(_ value: T) { self.value = value }

    public var _identifiedView: some View {
        let parts = Mirror(reflecting: value).children.compactMap { child -> AnyView? in
            guard let item = child.value as? any CompatTabContent else { return nil }
            return compatErase(item)
        }
        return ForEach(0..<parts.count, id: \.self) { parts[$0] }
    }
}

extension ForEach: CompatTabContent where Content: CompatTabContent {
    public typealias TabValue = Content.TabValue
    public var _identifiedView: some View {
        let items = data.map { content($0) }
        return ForEach<Range<Int>, Int, Content._IdentifiedView>(0..<items.count, id: \.self) { items[$0]._identifiedView }
    }
}

public struct CompatTabContentBuilder<TabValue: Hashable> {
    // 不能写 where TabValue == C.TabValue：那样编译器会把 TabValue: Hashable 当作多余要求删掉，
    // 关键泛型参数从 4 个变成 3 个（改走寄存器传参），而应用按 iOS 18 的 4 个参数（指针数组）调用 → 闪退（资料库页）。
    public struct Content<C: CompatTabContent>: View {
        let content: C
        public var body: some View { content._identifiedView }
    }
}

extension TabView {
    @_silgen_name("$s7SwiftUI7TabViewV9selection7contentACyxAA0C14ContentBuilderV0G0Vyx_qd__GGAA7BindingVyxG_qd__yXEtcAJRs_AA0cG0Rd__lufC")
    public static func _compatInit<C: CompatTabContent>(selection: __owned Binding<SelectionValue>, content: () -> C)
        -> TabView<SelectionValue, CompatTabContentBuilder<SelectionValue>.Content<C>>
    where Content == CompatTabContentBuilder<SelectionValue>.Content<C>, C.TabValue == SelectionValue {
        let page = CompatTabContentBuilder<SelectionValue>.Content<C>(content: content())
        let optional: Binding<SelectionValue>? = selection
        return TabView<SelectionValue, CompatTabContentBuilder<SelectionValue>.Content<C>>(selection: optional, content: { page })
    }
}

// MARK: 搜索无结果

private let compatChinese = Locale.preferredLanguages.first?.hasPrefix("zh") ?? false

public struct CompatSearchUnavailableContent {
    public struct Label: View {
        let text: String
        public var body: some View {
            VStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 44)).foregroundColor(.secondary)
                if text.isEmpty {
                    Text(verbatim: compatChinese ? "无结果" : "No Results")
                } else {
                    Text(verbatim: compatChinese ? "没有“\(text)”的搜索结果" : "No Results for “\(text)”")
                }
            }
        }
    }

    public struct Description: View {
        public var body: some View {
            Text(verbatim: compatChinese ? "请检查拼写或尝试新的搜索。" : "Check the spelling or try a new search.")
        }
    }

    public struct Actions: View {
        public var body: some View { EmptyView() }
    }
}

extension CompatContentUnavailableView where Label == CompatSearchUnavailableContent.Label,
    Description == CompatSearchUnavailableContent.Description, Actions == CompatSearchUnavailableContent.Actions {
    @_silgen_name("$s7SwiftUI22ContentUnavailableViewVA2A06SearchdC0V5LabelVRszAE11DescriptionVRs_AE7ActionsVRs0_rlE6search4textACyAgiKGSS_tFZ")
    public static func _compatSearch(text: String) -> CompatContentUnavailableView<
        CompatSearchUnavailableContent.Label, CompatSearchUnavailableContent.Description, CompatSearchUnavailableContent.Actions> {
        CompatContentUnavailableView(label: { CompatSearchUnavailableContent.Label(text: text) },
                                     description: { CompatSearchUnavailableContent.Description() },
                                     actions: { CompatSearchUnavailableContent.Actions() })
    }
}

// MARK: 关键帧构造器的条件分支

extension CompatKeyframeTrackContentBuilder {
    public struct Conditional<ConditionalValue, First: CompatKeyframeTrackContent, Second: CompatKeyframeTrackContent>:
        CompatKeyframeTrackContent where ConditionalValue == First.Value, First.Value == Second.Value {
        public typealias Value = ConditionalValue
        let first: First?
        let second: Second?
    }

    public static func buildEither<First: CompatKeyframeTrackContent, Second: CompatKeyframeTrackContent>(
        first component: First) -> Conditional<Value, First, Second> where Value == First.Value, First.Value == Second.Value {
        .init(first: component, second: nil)
    }

    public static func buildEither<First: CompatKeyframeTrackContent, Second: CompatKeyframeTrackContent>(
        second component: Second) -> Conditional<Value, First, Second> where Value == First.Value, First.Value == Second.Value {
        .init(first: nil, second: component)
    }
}

extension CompatKeyframesBuilder {
    public static func buildEither<First: CompatKeyframeTrackContent, Second: CompatKeyframeTrackContent>(
        first component: First) -> CompatKeyframeTrackContentBuilder<Value>.Conditional<Value, First, Second>
    where Value == First.Value, First.Value == Second.Value {
        .init(first: component, second: nil)
    }

    public static func buildEither<First: CompatKeyframeTrackContent, Second: CompatKeyframeTrackContent>(
        second component: Second) -> CompatKeyframeTrackContentBuilder<Value>.Conditional<Value, First, Second>
    where Value == First.Value, First.Value == Second.Value {
        .init(first: nil, second: component)
    }
}
