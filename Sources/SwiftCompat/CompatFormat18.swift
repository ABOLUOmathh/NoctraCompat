import Foundation

// iOS 18 Foundation 日期格式在 iOS 16 上的兼容实现。
// 1. Date.AnchoredRelativeFormatStyle：相对“锚点时间”的描述（如“5 分钟前”），用 RelativeDateTimeFormatter 实现。
// 2. Date.FormatStyle.attributedStyle：带属性的日期文字，转给 iOS 15 起就有的 Date.FormatStyle.attributed。

public struct CompatAnchoredRelativeFormatStyle: FormatStyle, Codable, Hashable {
    public var anchor: Date
    var presentation: Date.RelativeFormatStyle.Presentation
    var unitsStyle: Date.RelativeFormatStyle.UnitsStyle
    var locale: Locale
    var calendar: Calendar
    var capitalizationContext: FormatStyleCapitalizationContext

    public init(anchor: Date, presentation: Date.RelativeFormatStyle.Presentation, unitsStyle: Date.RelativeFormatStyle.UnitsStyle, locale: Locale, calendar: Calendar, capitalizationContext: FormatStyleCapitalizationContext) {
        self.anchor = anchor
        self.presentation = presentation
        self.unitsStyle = unitsStyle
        self.locale = locale
        self.calendar = calendar
        self.capitalizationContext = capitalizationContext
    }

    public func format(_ input: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = locale
        f.calendar = calendar
        f.dateTimeStyle = presentation == .named ? .named : .numeric
        switch unitsStyle {
        case .abbreviated: f.unitsStyle = .abbreviated
        case .narrow: f.unitsStyle = .short
        case .spellOut: f.unitsStyle = .spellOut
        default: f.unitsStyle = .full
        }
        switch capitalizationContext {
        case .beginningOfSentence: f.formattingContext = .beginningOfSentence
        case .middleOfSentence: f.formattingContext = .middleOfSentence
        case .standalone: f.formattingContext = .standalone
        case .listItem: f.formattingContext = .listItem
        default: f.formattingContext = .unknown
        }
        return f.localizedString(for: input, relativeTo: anchor)
    }

    public func locale(_ locale: Locale) -> CompatAnchoredRelativeFormatStyle {
        var s = self
        s.locale = locale
        return s
    }
}

public struct CompatDateFormatStyleAttributed: FormatStyle, Codable, Hashable {
    var base: Date.FormatStyle

    init(base: Date.FormatStyle) { self.base = base }

    public func format(_ value: Date) -> AttributedString {
        base.attributed.format(value)
    }

    public func locale(_ locale: Locale) -> CompatDateFormatStyleAttributed {
        CompatDateFormatStyleAttributed(base: base.locale(locale))
    }
}

extension Date.FormatStyle {
    public var _c_attributedStyle: CompatDateFormatStyleAttributed {
        CompatDateFormatStyleAttributed(base: self)
    }
}
