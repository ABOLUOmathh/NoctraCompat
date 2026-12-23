import Foundation

// ----------------------------------------------------------------------------
// Foundation.URL 的 xxx(percentEncoded:) 系列在 iOS 16.0–16.3 的实现遇到部分网址会触发断点闪退。
// 打包器把 App 对它们的调用固定改指到这里，用 iOS 16 上稳定的 URLComponents 取值，结果语义一致。
// ----------------------------------------------------------------------------
@inline(never)
private func _compatComponents(_ url: URL) -> URLComponents? {
    URLComponents(url: url, resolvingAgainstBaseURL: true)
}

extension URL {
    @_silgen_name("$s10Foundation3URLV4host14percentEncodedSSSgSb_tF")
    public func _compatHost(percentEncoded: Bool) -> String? {
        guard let c = _compatComponents(self) else { return percentEncoded ? nil : host }
        return percentEncoded ? c.percentEncodedHost : c.host
    }

    @_silgen_name("$s10Foundation3URLV4user14percentEncodedSSSgSb_tF")
    public func _compatUser(percentEncoded: Bool) -> String? {
        guard let c = _compatComponents(self) else { return percentEncoded ? nil : user }
        return percentEncoded ? c.percentEncodedUser : c.user
    }

    @_silgen_name("$s10Foundation3URLV8password14percentEncodedSSSgSb_tF")
    public func _compatPassword(percentEncoded: Bool) -> String? {
        guard let c = _compatComponents(self) else { return percentEncoded ? nil : password }
        return percentEncoded ? c.percentEncodedPassword : c.password
    }

    @_silgen_name("$s10Foundation3URLV5query14percentEncodedSSSgSb_tF")
    public func _compatQuery(percentEncoded: Bool) -> String? {
        guard let c = _compatComponents(self) else { return percentEncoded ? query : query?.removingPercentEncoding }
        return percentEncoded ? c.percentEncodedQuery : c.query
    }

    @_silgen_name("$s10Foundation3URLV8fragment14percentEncodedSSSgSb_tF")
    public func _compatFragment(percentEncoded: Bool) -> String? {
        guard let c = _compatComponents(self) else { return percentEncoded ? fragment : fragment?.removingPercentEncoding }
        return percentEncoded ? c.percentEncodedFragment : c.fragment
    }

    @_silgen_name("$s10Foundation3URLV4path14percentEncodedSSSb_tF")
    public func _compatPath(percentEncoded: Bool) -> String {
        guard let c = _compatComponents(self) else { return path }
        return percentEncoded ? c.percentEncodedPath : c.path
    }
}
