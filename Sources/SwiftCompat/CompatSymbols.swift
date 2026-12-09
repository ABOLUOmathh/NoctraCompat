import Foundation

// ============================================================================
// Symbols.framework 兼容实现（iOS 17+ -> iOS 16.0+）
//   - Symbols.SymbolEffect (+ .configuration 协议派发)
//   - Symbols.SymbolEffectConfiguration
//   - Symbols.ContentTransitionSymbolEffect
//   - Symbols.DiscreteSymbolEffect
//   - Symbols.ReplaceSymbolEffect / PulseSymbolEffect / BounceSymbolEffect
//   - Symbols.SymbolEffectOptions (.default / .nonRepeating)
// ============================================================================

public struct CompatSymbolEffectConfiguration {
    public init() {}
}

public protocol CompatSymbolEffect {
    var configuration: CompatSymbolEffectConfiguration { get }
}

extension CompatSymbolEffect {
    public var configuration: CompatSymbolEffectConfiguration {
        CompatSymbolEffectConfiguration()
    }
}

public protocol CompatContentTransitionSymbolEffect {}
public protocol CompatDiscreteSymbolEffect {}

public struct CompatReplaceSymbolEffect: CompatContentTransitionSymbolEffect, CompatSymbolEffect {
    public init() {}
}

public struct CompatPulseSymbolEffect: CompatSymbolEffect, CompatDiscreteSymbolEffect {
    public init() {}
}

public struct CompatBounceSymbolEffect: CompatSymbolEffect, CompatDiscreteSymbolEffect {
    public init() {}
}

public struct CompatSymbolEffectOptions {
    public init() {}
    public static var `default`: CompatSymbolEffectOptions { CompatSymbolEffectOptions() }
    public static var nonRepeating: CompatSymbolEffectOptions { CompatSymbolEffectOptions() }
}
