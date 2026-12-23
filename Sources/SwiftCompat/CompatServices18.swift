// 系统服务类接口：FinanceKit、StoreKit、AppIntents、Spotlight
// 原则：iOS 16 没有的服务一律如实回答“不可用 / 没有数据”，不伪造结果。
import Foundation
import StoreKit
import AppIntents
import CoreSpotlight
import UniformTypeIdentifiers

// MARK: FinanceKit（iOS 17.4 起，且仅限部分地区）

public enum CompatFinanceAuthorizationStatus: Hashable, Sendable {
    case notDetermined
    case denied
    case authorized
}

public final class CompatFinanceStore: @unchecked Sendable {
    public enum DataType: Hashable, Sendable {
        case financialData
        case orders
    }

    public static let shared = CompatFinanceStore()
    public static func isDataAvailable(_ type: DataType) -> Bool { false }
    public func authorizationStatus() async throws -> CompatFinanceAuthorizationStatus { .denied }
    public func requestAuthorization() async throws -> CompatFinanceAuthorizationStatus { .denied }
}

// MARK: StoreKit

/// App Store 推广购买意图（iOS 16.4 起）；iOS 16.0~16.3 不会产生，序列立即结束
public struct CompatPurchaseIntent: Equatable, Sendable {
    public let product: Product
    public let offer: Product.SubscriptionOffer?
    public var id: String { product.id }

    public struct PurchaseIntents: AsyncSequence {
        public typealias Element = CompatPurchaseIntent
        public struct AsyncIterator: AsyncIteratorProtocol {
            public mutating func next() async -> CompatPurchaseIntent? { nil }
        }
        public func makeAsyncIterator() -> AsyncIterator { AsyncIterator() }
    }

    public static var intents: PurchaseIntents { PurchaseIntents() }
    public static func == (a: CompatPurchaseIntent, b: CompatPurchaseIntent) -> Bool { a.product == b.product }
}

public struct CompatTransactionReason: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static var purchase: CompatTransactionReason { .init(rawValue: "PURCHASE") }
    public static var renewal: CompatTransactionReason { .init(rawValue: "RENEWAL") }
}

extension StoreKit.Transaction {
    private var _compatJSON: [String: Any] {
        (try? JSONSerialization.jsonObject(with: jsonRepresentation)) as? [String: Any] ?? [:]
    }

    @_silgen_name("$s8StoreKit11TransactionV6reasonAC6ReasonVvg")
    public func _compatReason() -> CompatTransactionReason { originalID == id ? .purchase : .renewal }

    /// 交易原文里的价格单位是千分之一
    @_silgen_name("$s8StoreKit11TransactionV5priceSo9NSDecimalaSgvg")
    public func _compatPrice() -> Decimal? {
        (_compatJSON["price"] as? NSNumber).map { $0.decimalValue / 1000 }
    }

    @_silgen_name("$s8StoreKit11TransactionV8currency10Foundation6LocaleV8CurrencyVSgvg")
    public func _compatCurrency() -> Locale.Currency? {
        (_compatJSON["currency"] as? String).map { Locale.Currency($0) }
    }
}

extension StoreKit.Message.Reason {
    @_silgen_name("$s8StoreKit7MessageV6ReasonV12billingIssueAEvgZ")
    public static func _compatBilling() -> StoreKit.Message.Reason { .init(rawValue: 2) }
    @_silgen_name("$s8StoreKit7MessageV6ReasonV12winBackOfferAEvgZ")
    public static func _compatWinBack() -> StoreKit.Message.Reason { .init(rawValue: 3) }
}

extension Product.SubscriptionInfo.Status {
    @_silgen_name("$s8StoreKit7ProductV16SubscriptionInfoV6StatusV3allScSySS7groupID_SayAGG8statusestGvgZ")
    public static func _compatAll() -> AsyncStream<(groupID: String, statuses: [Product.SubscriptionInfo.Status])> {
        AsyncStream { $0.finish() }
    }
}

/// 订阅周期没有公开的构造方法：按“单位 + 数量”两种可能的内存排列填写，读回一致才采用
private func compatPeriod(_ unit: Product.SubscriptionPeriod.Unit, _ value: Int) -> Product.SubscriptionPeriod {
    let size = MemoryLayout<Product.SubscriptionPeriod>.stride
    let raw = UnsafeMutableRawPointer.allocate(byteCount: max(size, 16), alignment: 16)
    defer { raw.deallocate() }
    for unitFirst in [true, false] {
        memset(raw, 0, max(size, 16))
        raw.storeBytes(of: unit, toByteOffset: unitFirst ? 0 : 8, as: Product.SubscriptionPeriod.Unit.self)
        raw.storeBytes(of: value, toByteOffset: unitFirst ? 8 : 0, as: Int.self)
        let period = raw.load(as: Product.SubscriptionPeriod.self)
        if period.value == value && period.unit == unit { return period }
    }
    fatalError("[iOS16Compat] unexpected SubscriptionPeriod layout")
}

extension Product.SubscriptionPeriod {
    @_silgen_name("$s8StoreKit7ProductV18SubscriptionPeriodV7monthlyAEvgZ")
    public static func _compatMonthly() -> Product.SubscriptionPeriod { compatPeriod(.month, 1) }
    @_silgen_name("$s8StoreKit7ProductV18SubscriptionPeriodV6yearlyAEvgZ")
    public static func _compatYearly() -> Product.SubscriptionPeriod { compatPeriod(.year, 1) }
    @_silgen_name("$s8StoreKit7ProductV18SubscriptionPeriodV14everyTwoMonthsAEvgZ")
    public static func _compatTwo() -> Product.SubscriptionPeriod { compatPeriod(.month, 2) }
    @_silgen_name("$s8StoreKit7ProductV18SubscriptionPeriodV16everyThreeMonthsAEvgZ")
    public static func _compatThree() -> Product.SubscriptionPeriod { compatPeriod(.month, 3) }
    @_silgen_name("$s8StoreKit7ProductV18SubscriptionPeriodV14everySixMonthsAEvgZ")
    public static func _compatSix() -> Product.SubscriptionPeriod { compatPeriod(.month, 6) }
}

// MARK: AppIntents 协议（iOS 17/18 新增，系统不会查询，仅让应用内的类型声明有效）

public protocol CompatIndexedEntity: AppEntity {
    var attributeSet: CSSearchableItemAttributeSet { get }
}
extension CompatIndexedEntity {
    public var defaultAttributeSet: CSSearchableItemAttributeSet { CSSearchableItemAttributeSet(contentType: .item) }
}

public protocol CompatAssistantIntent: AppIntent {}
public protocol CompatAssistantEntity: AppEntity {}
public protocol CompatAssistantEnum: AppEnum {}

public protocol CompatAssistantSchemaIntent: CompatAssistantIntent {
    static var isAssistantOnly: Bool { get }
}
public protocol CompatAssistantSchemaEntity: CompatAssistantEntity {
    static var isAssistantOnly: Bool { get }
}
public protocol CompatAssistantSchemaEnum: CompatAssistantEnum {
    static var isAssistantOnly: Bool { get }
}
extension CompatAssistantSchemaIntent { public static var isAssistantOnly: Bool { false } }
extension CompatAssistantSchemaEntity {
    public static var isAssistantOnly: Bool { false }
    public static var typeDisplayRepresentation: TypeDisplayRepresentation { compatTypeName(Self.self) }
}
extension CompatAssistantSchemaEnum {
    public static var isAssistantOnly: Bool { false }
    public static var typeDisplayRepresentation: TypeDisplayRepresentation { compatTypeName(Self.self) }
}

private func compatTypeName(_ type: Any.Type) -> TypeDisplayRepresentation {
    TypeDisplayRepresentation(name: LocalizedStringResource(stringLiteral: String(describing: type)))
}

public protocol CompatAudioRecordingIntent: SystemIntent {}
public protocol CompatLiveActivityIntent: SystemIntent {}
public protocol CompatControlConfigurationIntent: AppIntent {
    associatedtype NeverResult = Never
}
public protocol CompatForegroundContinuableIntent: AppIntent {}

extension CompatForegroundContinuableIntent {
    @_silgen_name("$s10AppIntents27ForegroundContinuableIntentPAAE019requestToContinueInC0_12continuationqd__AA0E6DialogVSg_qd__yYaKScMYcXEtYaKs8SendableRd__lF")
    public func _compatContinue<T: Sendable>(_ dialog: IntentDialog?, continuation: @MainActor () async throws -> T) async throws -> T {
        try await continuation()
    }
}

extension AppShortcutsBuilder {
    @_silgen_name("$s10AppIntents0A16ShortcutsBuilderO10buildBlockySayAA0A8ShortcutVGAGd_tFZ")
    public static func _compatBlock(_ parts: [AppShortcut]...) -> [AppShortcut] { parts.flatMap { $0 } }
    @_silgen_name("$s10AppIntents0A16ShortcutsBuilderO15buildExpressionySayAA0A8ShortcutVGAFFZ")
    public static func _compatExpression(_ item: AppShortcut) -> [AppShortcut] { [item] }
}

extension AppShortcut {
    @_silgen_name("$s10AppIntents0A8ShortcutV6intent7phrases10shortTitle15systemImageNameACx_SayAA0aC6PhraseVyxGG10Foundation23LocalizedStringResourceVSSYttcAA0A6IntentRzlufC")
    public static func _compatInit<I: AppIntent>(intent: __owned I, phrases: __owned [AppShortcutPhrase<I>],
                                                 shortTitle: __owned LocalizedStringResource,
                                                 systemImageName: __owned String) -> AppShortcut {
        AppShortcut(intent: intent, phrases: phrases)
    }
}

extension DisplayRepresentation {
    @_silgen_name("$s10AppIntents21DisplayRepresentationV5title8subtitle5image8synonymsAC10Foundation23LocalizedStringResourceV_AJSgAC5ImageVSgSayAJGtcfC")
    public static func _compatInit(title: __owned LocalizedStringResource, subtitle: __owned LocalizedStringResource?,
                                   image: __owned DisplayRepresentation.Image?,
                                   synonyms: __owned [LocalizedStringResource]) -> DisplayRepresentation {
        DisplayRepresentation(title: title, subtitle: subtitle, image: image)
    }
}

// MARK: Spotlight 登记应用实体（iOS 18 起；iOS 16 系统无法使用这些实体，忽略）

extension CSSearchableIndex {
    @_silgen_name("$sSo17CSSearchableIndexC10AppIntentsE05indexC8Entities_8priorityySayxG_SitYaKAC13IndexedEntityRzlF")
    public final func _compatIndex<T: CompatIndexedEntity>(_ entities: [T], priority: Int) async throws {}
    @_silgen_name("$sSo17CSSearchableIndexC10AppIntentsE06deleteC8Entities6ofTypeyxm_tYaKAC13IndexedEntityRzlF")
    public final func _compatDelete<T: CompatIndexedEntity>(ofType type: T.Type) async throws {}
}

// MARK: 快捷指令参数的新构造方法 → iOS 16 系统里的对应方法

extension IntentParameter where Value.ValueType: AppEntity {
    @_silgen_name("$s10AppIntents15IntentParameterCA2A0A6Entity9ValueTypeRpzrlE5title11description07requestF6Dialog0j14DisambiguationK023inputConnectionBehavior15optionsProviderACyxG10Foundation23LocalizedStringResourceV_APSgAA0cK0VSgAtA05InputnO0OYtqd__tcAA014DynamicOptionsQ0Rd__07DefaultF0_AEQYd__AFRSlufC")
    static func _sysInit<P: DynamicOptionsProvider>(
        title: __owned LocalizedStringResource, description: __owned LocalizedStringResource?, requestValueDialog: __owned IntentDialog?,
        requestDisambiguationDialog: __owned IntentDialog?, inputConnectionBehavior: __owned InputConnectionBehavior,
        optionsProvider: __owned P) -> IntentParameter<Value> where P.DefaultValue.ValueType == Value.ValueType

    /// iOS 16 的这个构造方法没有默认值参数，默认值忽略
    @_silgen_name("$s10AppIntents15IntentParameterCA2A0A6Entity9ValueTypeRpzrlE5title11description7default07requestF6Dialog0k14DisambiguationL023inputConnectionBehavior15optionsProviderACyxG10Foundation23LocalizedStringResourceV_AQSg09UnwrappedG0QzSgAA0cL0VSgAxA05InputoP0OYtqd__tcAA014DynamicOptionsR0Rd__07DefaultF0_AEQYd__AFRSlufC")
    public static func _compatInit<P: DynamicOptionsProvider>(
        title: __owned LocalizedStringResource, description: __owned LocalizedStringResource?, default value: __owned Value.UnwrappedType?,
        requestValueDialog: __owned IntentDialog?, requestDisambiguationDialog: __owned IntentDialog?,
        inputConnectionBehavior: __owned InputConnectionBehavior, optionsProvider: __owned P) -> IntentParameter<Value>
    where P.DefaultValue.ValueType == Value.ValueType {
        _sysInit(title: title, description: description, requestValueDialog: requestValueDialog,
                 requestDisambiguationDialog: requestDisambiguationDialog,
                 inputConnectionBehavior: inputConnectionBehavior, optionsProvider: optionsProvider)
    }
}

extension IntentParameter where Value.ValueType: AppEnum {
    @_silgen_name("$s10AppIntents15IntentParameterCA2A0A4Enum9ValueTypeRpzrlE5title11description7default07requestF6Dialog0k14DisambiguationL023inputConnectionBehavior15supportedValuesACyxG10Foundation23LocalizedStringResourceV_AQSg09UnwrappedG0QzSgYtAA0cL0VSgAxA05InputoP0OYtSayAFGtcfC")
    static func _sysInit(
        title: __owned LocalizedStringResource, description: __owned LocalizedStringResource?, default value: __owned Value.UnwrappedType?,
        requestValueDialog: __owned IntentDialog?, requestDisambiguationDialog: __owned IntentDialog?,
        inputConnectionBehavior: __owned InputConnectionBehavior, supportedValues: __owned [Value.ValueType]) -> IntentParameter<Value>

    @_silgen_name("$s10AppIntents15IntentParameterCA2A0A4Enum9ValueTypeRpzrlE11description7default07requestF6Dialog0j14DisambiguationK023inputConnectionBehavior15supportedValuesACyxG10Foundation23LocalizedStringResourceVSg_09UnwrappedG0QzSgYtAA0cK0VSgAwA05InputnO0OYtSayAFGtcfC")
    public static func _compatInit(
        description: __owned LocalizedStringResource?, default value: __owned Value.UnwrappedType?,
        requestValueDialog: __owned IntentDialog?, requestDisambiguationDialog: __owned IntentDialog?,
        inputConnectionBehavior: __owned InputConnectionBehavior, supportedValues: __owned [Value.ValueType]) -> IntentParameter<Value> {
        _sysInit(title: description ?? "", description: description, default: value, requestValueDialog: requestValueDialog,
                 requestDisambiguationDialog: requestDisambiguationDialog,
                 inputConnectionBehavior: inputConnectionBehavior, supportedValues: supportedValues)
    }
}

extension IntentParameter where Value.ValueType == IntentFile {
    @_silgen_name("$s10AppIntents15IntentParameterCA2A0C4FileV9ValueTypeRtzrlE5title11description7default09supportedG11Identifiers07requestF6Dialog23inputConnectionBehaviorACyxG10Foundation23LocalizedStringResourceV_AQSg09UnwrappedG0QzSgYtSaySSGYtAA0cN0VSgAA05InputpQ0OYttcfC")
    static func _sysInit(
        title: __owned LocalizedStringResource, description: __owned LocalizedStringResource?, default value: __owned Value.UnwrappedType?,
        supportedTypeIdentifiers: __owned [String], requestValueDialog: __owned IntentDialog?,
        inputConnectionBehavior: __owned InputConnectionBehavior) -> IntentParameter<Value>

    @_silgen_name("$s10AppIntents15IntentParameterCA2A0C4FileV9ValueTypeRtzrlE5title11description7default21supportedContentTypes07requestF6Dialog23inputConnectionBehaviorACyxG10Foundation23LocalizedStringResourceV_AQSg09UnwrappedG0QzSgSay07UniformG11Identifiers6UTTypeVGAA0cO0VSgAA05InputqR0OYttcfC")
    public static func _compatInit(
        title: __owned LocalizedStringResource, description: __owned LocalizedStringResource?, default value: __owned Value.UnwrappedType?,
        supportedContentTypes: __owned [UTType], requestValueDialog: __owned IntentDialog?,
        inputConnectionBehavior: __owned InputConnectionBehavior) -> IntentParameter<Value> {
        _sysInit(title: title, description: description, default: value,
                 supportedTypeIdentifiers: supportedContentTypes.map(\.identifier),
                 requestValueDialog: requestValueDialog, inputConnectionBehavior: inputConnectionBehavior)
    }
}

extension EntityProperty where Value.ValueType == IntentPerson {
    @_silgen_name("$s10AppIntents14EntityPropertyCA2A12IntentPersonV9ValueTypeRtzrlE5titleACyxG10Foundation23LocalizedStringResourceV_tcfC")
    static func _sysInit(title: __owned LocalizedStringResource) -> EntityProperty<Value>
    @_silgen_name("$s10AppIntents14EntityPropertyCA2A12IntentPersonV9ValueTypeRtzrlEACyxGycfC")
    public static func _compatInit() -> EntityProperty<Value> { _sysInit(title: "") }
}

// MARK: 快捷指令参数之间的依赖（iOS 17 起；iOS 16 系统不会填充，读取时为空）

public final class CompatIntentProjection<Intent: AppIntent>: @unchecked Sendable {
    let intent: Intent
    init(intent: Intent) { self.intent = intent }

    @_silgen_name("$s10AppIntents16IntentProjectionC13dynamicMember13UnwrappedTypeQyd__s7KeyPathCyxqd__G_tcAA01_C5ValueRd__luig")
    public func _compatMember<V: _IntentValue>(_ path: KeyPath<Intent, V>) -> V.UnwrappedType {
        if let value = intent[keyPath: path] as? V.UnwrappedType { return value }
        fatalError("[iOS16Compat] intent projection has no value")
    }
}

public final class CompatIntentParameterDependency<Intent: AppIntent>: @unchecked Sendable {
    init(_empty: Void) {}

    @_silgen_name("$s10AppIntents25IntentParameterDependencyCyACyxGs7KeyPathCyxqd_0_GcAA01_C5ValueRd__s8SendableRd__AA0cD0Cyqd__GRbd_0_r0_lufC")
    public static func _compatInit<V: _IntentValue & Sendable, P: IntentParameter<V>>(_ path: __owned KeyPath<Intent, P>)
        -> CompatIntentParameterDependency<Intent> { CompatIntentParameterDependency(_empty: ()) }

    @_silgen_name("$s10AppIntents25IntentParameterDependencyC12wrappedValueAA0C10ProjectionCyxGSgvg")
    public func _compatValue() -> CompatIntentProjection<Intent>? { nil }
}

public protocol Compat_IntentValueRepresentable: _IntentValue {
    var asIntentValue: any _IntentValue { get }
    static var allIntentValueTypes: [any _IntentValue.Type] { get }
}

extension IntentFile {
    @_silgen_name("$s10AppIntents10IntentFileV21availableContentTypesSay22UniformTypeIdentifiers6UTTypeVGvg")
    public func _compatTypes() -> [UTType] { type.map { [$0] } ?? [] }

    /// iOS 16 的文件参数只提供数据：写成临时文件后交给处理函数
    @_silgen_name("$s10AppIntents10IntentFileV04withD011contentType16allowOpenInPlace11fileHandlerx07UniformG11Identifiers6UTTypeV_Sbx10Foundation3URLV_SbtYaKctYaKlF")
    public func _compatWithFile<T>(contentType: UTType, allowOpenInPlace: Bool,
                                   fileHandler: (URL, Bool) async throws -> T) async throws -> T {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent((filename as NSString).lastPathComponent)
        try data.write(to: url)
        return try await fileHandler(url, false)
    }
}
