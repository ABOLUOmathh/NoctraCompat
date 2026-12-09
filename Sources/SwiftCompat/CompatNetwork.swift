import Foundation
import CFNetwork
import Network

// ============================================================================
// Network.ProxyConfiguration & URLSessionConfiguration.proxyConfigurations (iOS 17+)
// 覆盖全部 6 个符号，并桥接到 iOS 16 原生 URLSessionConfiguration.connectionProxyDictionary
// ============================================================================

public struct CompatProxyConfiguration {
    public var host: String
    public var port: UInt16
    public var isTLS: Bool
    public var username: String?
    public var password: String?
    public var allowFailover: Bool = false

    public init(httpCONNECTProxy endpoint: NWEndpoint, tlsOptions: NWProtocolTLS.Options? = nil) {
        self.isTLS = (tlsOptions != nil)
        switch endpoint {
        case .hostPort(let h, let p):
            switch h {
            case .name(let name, _):
                self.host = name
            case .ipv4(let v4):
                self.host = "\(v4)"
            case .ipv6(let v6):
                self.host = "\(v6)"
            @unknown default:
                self.host = ""
            }
            self.port = p.rawValue
        default:
            self.host = ""
            self.port = 0
        }
    }

    public mutating func applyCredential(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

extension URLSessionConfiguration {
    public var _c_proxyConfigurations: [CompatProxyConfiguration] {
        get { [] }
        set {
            guard let first = newValue.first, !first.host.isEmpty, first.port > 0 else {
                self.connectionProxyDictionary = nil
                return
            }
            var dict: [AnyHashable: Any] = [
                "HTTPEnable": true,
                "HTTPProxy": first.host,
                "HTTPPort": Int(first.port),
                "HTTPSEnable": true,
                "HTTPSProxy": first.host,
                "HTTPSPort": Int(first.port),
            ]
            if let user = first.username {
                dict[kCFProxyUsernameKey as String] = user
            }
            if let pass = first.password {
                dict[kCFProxyPasswordKey as String] = pass
            }
            self.connectionProxyDictionary = dict
        }
    }
}
