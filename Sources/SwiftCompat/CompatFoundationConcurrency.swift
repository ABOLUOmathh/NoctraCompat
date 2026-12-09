import Foundation
import CoreTransferable

// ============================================================================
// 1. Foundation.URL.init(string:encodingInvalidCharacters:) (iOS 17+)
//    目标符号: _$s10Foundation3URLV6string25encodingInvalidCharactersACSgSSh_SbtcfC
// ============================================================================
extension URL {
    public init?(_c_string string: String, encodingInvalidCharacters: Bool) {
        if let direct = URL(string: string) {
            self = direct
            return
        }
        guard encodingInvalidCharacters else {
            return nil
        }
        // 对包含未编码字符（如空格、中文、方括号之外的非法字符）进行兼容百分号编码
        var allowed = CharacterSet.urlQueryAllowed
        allowed.insert(charactersIn: "#/:@!$&'()*+,;=%[]")
        if let encoded = string.addingPercentEncoding(withAllowedCharacters: allowed),
           let url = URL(string: encoded) {
            self = url
            return
        }
        return nil
    }
}

// ============================================================================
// 2. AsyncThrowingStream.makeStream(of:throwing:bufferingPolicy:) (iOS 17+)
//    目标符号: _$sScs10makeStream2of8throwing15bufferingPolicyScsyxs5Error_pG6stream_Scs12ContinuationVyxsAE_p_G12continuationtxm_sAE_pmAI09BufferingF0OyxsAE_p__GtsAE_pRs_rlFZ
// ============================================================================
extension AsyncThrowingStream {
    public static func _c_makeStream(
        of elementType: Element.Type = Element.self,
        throwing failureType: Failure.Type = Failure.self,
        bufferingPolicy limit: AsyncThrowingStream<Element, Failure>.Continuation.BufferingPolicy = .unbounded
    ) -> (stream: AsyncThrowingStream<Element, Failure>, continuation: AsyncThrowingStream<Element, Failure>.Continuation) where Failure == any Error {
        var captured: AsyncThrowingStream<Element, Failure>.Continuation!
        let stream = AsyncThrowingStream<Element, Failure>(bufferingPolicy: limit) { continuation in
            captured = continuation
        }
        return (stream, captured)
    }
}

// ============================================================================
// 3. CoreTransferable.TransferRepresentation.suggestedFileName(_:) (iOS 17+)
//    目标符号:
//      _$s16CoreTransferable22TransferRepresentationPAAE17suggestedFileNameyQrSSSg4ItemQzYbcF
//      _$s16CoreTransferable22TransferRepresentationPAAE17suggestedFileNameyQrSSSg4ItemQzYbcFQOMQ
// ============================================================================
extension TransferRepresentation {
    public func _c_suggestedFileName(
        _ fileName: @escaping @Sendable (Item) -> String?
    ) -> some TransferRepresentation {
        self
    }
}
