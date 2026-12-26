import Foundation
import _StringProcessing

// ============================================================================
// RegexBuilder（iOS 17+ 的内联代码 -> iOS 16.0+）
//
// 用 iOS 17 SDK 编译的 RegexBuilder 代码会直接调用 _StringProcessing._RegexFactory。
// iOS 16 系统库已经提供了其中大部分（accumulate、capture、oneOrMore 等），只缺
// ignoreCapturesInTypedOutput（ChatGPT 打开某些对话时崩在这里）。
//
// iOS 17 用专门的树节点把子正则的捕获组从类型化输出里隐藏；iOS 16 自带的 RegexBuilder
// 对同样的写法是把子正则原样拼接进去。这里沿用 iOS 16 的做法：原样返回子正则，只把输出
// 类型标成 Substring（Regex 的输出类型只是类型参数，内存布局与之无关）。整体输出为
// Substring 时，iOS 16 直接返回整段匹配，不读取捕获组。
// ============================================================================

@available(iOS 17.0, *)
extension _RegexFactory {
    @_silgen_name("$s17_StringProcessing13_RegexFactoryV27ignoreCapturesInTypedOutputyAA0C0VySsGxAA0C9ComponentRzlF")
    public func _compatIgnoreCapturesInTypedOutput<R: RegexComponent>(_ child: R) -> Regex<Substring> {
        unsafeBitCast(child.regex, to: Regex<Substring>.self)
    }
}
