// DeclaredAgeRange 替身模块（iOS 26 才有的系统框架 → iOS 16.0+）
// Muse 21.0.0 弱引用 DeclaredAgeRange；iOS 16 上该框架不存在，这些符号全部为空，
// 一旦走到“请求共享年龄范围”就会跳到空地址闪退。这里以同名模块提供同签名的类型，
// 表现为“此设备不支持”：isEligibleForAgeFeatures 为 false，requestAgeRange 抛 .notAvailable。
// 必须以 -module-name DeclaredAgeRange -enable-library-evolution 编译，符号名才与系统一致。
import UIKit

public struct AgeRangeService: Sendable {
    private var _reserved: UInt64 = 0
    private init() {}

    public static let shared = AgeRangeService()

    public var isEligibleForAgeFeatures: Bool {
        get async throws { false }
    }

    public func requestAgeRange(ageGates threshold1: Int, _ threshold2: Int? = nil, _ threshold3: Int? = nil,
                                in viewController: UIViewController) async throws -> AgeRangeService.Response {
        throw AgeRangeService.Error.notAvailable
    }

    public enum Response: Sendable {
        case declinedSharing
        case sharing(range: AgeRangeService.AgeRange)
    }

    public struct AgeRange: Sendable {
        public var lowerBound: Int?
        public var upperBound: Int?
        public var ageRangeDeclaration: AgeRangeService.AgeRangeDeclaration?
        public var activeParentalControls: AgeRangeService.ParentalControls
    }

    public enum AgeRangeDeclaration: Int, Sendable, Hashable {
        case selfDeclared
        case guardianDeclared
        case checkedByOtherMethod
        case guardianCheckedByOtherMethod
        case governmentIDChecked
        case guardianGovernmentIDChecked
        case paymentChecked
        case guardianPaymentChecked
        case confirmed
    }

    public struct ParentalControls: OptionSet, Sendable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let communicationLimits = ParentalControls(rawValue: 1 << 0)
    }

    public enum Error: Swift.Error, Sendable, Hashable {
        case notAvailable
        case invalidRequest
    }
}
