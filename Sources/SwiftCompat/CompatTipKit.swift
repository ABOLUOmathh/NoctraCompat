import Foundation
import SwiftUI
import UIKit

// ============================================================================
// TipKit.framework 兼容实现（iOS 17+ -> iOS 16.0+，覆盖全部 40 个 TipKit 符号）
//   - 在 iOS 16 上安全静默运行，shouldDisplayUpdates 立即结束不阻塞，不影响核心播放功能
// ============================================================================

public protocol CompatTipOption {}

public enum CompatTips {
    public struct Rule {
        public init() {}
    }

    public struct Action {
        public init() {}
    }

    public enum InvalidationReason {
        case actionPerformed
        case tipClosed
        case displayCountExceeded
    }

    public enum Status {
        case pending
        case available
        case invalidated(InvalidationReason)
    }

    public struct MaxDisplayCount: CompatTipOption {
        public let count: Int
        public init(_ count: Int) {
            self.count = count
        }
    }

    public struct IgnoresDisplayFrequency: CompatTipOption {
        public let ignore: Bool
        public init(_ ignore: Bool) {
            self.ignore = ignore
        }
    }

    public struct ConfigurationOption {
        public struct DisplayFrequency {
            public init() {}
            public static var daily: DisplayFrequency { DisplayFrequency() }
        }

        public init() {}
        public static func displayFrequency(_ frequency: DisplayFrequency) -> ConfigurationOption {
            ConfigurationOption()
        }
    }

    public struct _CompatEmptyTipOption: CompatTipOption {
        public init() {}
    }

    @resultBuilder
    public struct OptionsBuilder {
        public static func buildExpression(_ options: [(any CompatTipOption)?]) -> some CompatTipOption {
            _CompatEmptyTipOption()
        }

        public static func buildPartialBlock<T: CompatTipOption>(first: T) -> some CompatTipOption {
            first
        }

        public static func buildPartialBlock<A: CompatTipOption, B: CompatTipOption>(
            accumulated: A,
            next: B
        ) -> some CompatTipOption {
            _CompatEmptyTipOption()
        }

        public static func buildFinalResult<T: CompatTipOption>(_ component: T) -> [any CompatTipOption] {
            [component]
        }
    }

    public static func configure(_ configuration: [ConfigurationOption] = []) throws {}
}

public protocol CompatTip: Identifiable {
    var id: String { get }
    var title: Text { get }
    var message: Text? { get }
    var image: Image? { get }
    var actions: [CompatTips.Action] { get }
    var rules: [CompatTips.Rule] { get }
    var options: [any CompatTipOption] { get }
}

extension CompatTip {
    public var id: String { String(reflecting: Self.self) }
    public var message: Text? { nil }
    public var image: Image? { nil }
    public var actions: [CompatTips.Action] { [] }
    public var rules: [CompatTips.Rule] { [] }
    public var options: [any CompatTipOption] { [] }

    public func invalidate(reason: CompatTips.InvalidationReason) {}

    public var shouldDisplayUpdates: AsyncMapSequence<AsyncStream<CompatTips.Status>, Bool> {
        let stream = AsyncStream<CompatTips.Status> { continuation in
            continuation.finish()
        }
        return stream.map { _ in false }
    }
}

@objc public protocol CompatUIPopoverPresentationControllerSourceItem {}

public class CompatTipUIPopoverViewController: UIViewController {
    public init<T: CompatTip>(
        _ tip: T,
        sourceItem: any CompatUIPopoverPresentationControllerSourceItem,
        actionHandler: @escaping (CompatTips.Action) -> Void = { _ in }
    ) {
        super.init(nibName: nil, bundle: nil)
        self.modalPresentationStyle = .popover
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        super.init(coder: coder)
    }
}
