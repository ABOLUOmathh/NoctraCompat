import Foundation
import AuthenticationServices

// ----------------------------------------------------------------------------
// AuthenticationServices iOS 18：通行密钥 PRF 扩展。
// iOS 16 系统没有 PRF 能力：注册时请求的 PRF 输入被忽略，注册结果里的 prf 恒为 nil，
// 与“设备不支持 PRF”时系统的真实表现一致。只补类型与入口，避免类型元数据为空导致闪退。
// ----------------------------------------------------------------------------

public struct CompatASAuthorizationPublicKeyCredentialPRFAssertionInput {
    public struct InputValues {
        public var saltInput1: Data
        public var saltInput2: Data?
        public init(saltInput1: Data, saltInput2: Data? = nil) {
            self.saltInput1 = saltInput1
            self.saltInput2 = saltInput2
        }
    }
}

public struct CompatASAuthorizationPublicKeyCredentialPRFRegistrationInput {
    var values: CompatASAuthorizationPublicKeyCredentialPRFAssertionInput.InputValues?
    public static var checkForSupport: CompatASAuthorizationPublicKeyCredentialPRFRegistrationInput { .init(values: nil) }
    public static func inputValues(_ v: CompatASAuthorizationPublicKeyCredentialPRFAssertionInput.InputValues) -> CompatASAuthorizationPublicKeyCredentialPRFRegistrationInput {
        .init(values: v)
    }
}

public struct CompatASAuthorizationPublicKeyCredentialPRFRegistrationOutput {
    public var isSupported: Bool { false }
}

extension ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest {
    // prf 属性的 setter：iOS 16 不支持，忽略
    @_silgen_name("$sSo61ASAuthorizationPlatformPublicKeyCredentialRegistrationRequestC22AuthenticationServicesE3prfAC0acdE20PRFRegistrationInputVSgvs")
    public func _compatSetPRF(_ newValue: CompatASAuthorizationPublicKeyCredentialPRFRegistrationInput?) {}
}

extension ASAuthorizationPlatformPublicKeyCredentialRegistration {
    // prf 属性的 getter：iOS 16 无 PRF 结果
    @_silgen_name("$sSo54ASAuthorizationPlatformPublicKeyCredentialRegistrationC22AuthenticationServicesE3prfAC0acdE21PRFRegistrationOutputVSgvg")
    public func _compatGetPRF() -> CompatASAuthorizationPublicKeyCredentialPRFRegistrationOutput? { nil }
}
