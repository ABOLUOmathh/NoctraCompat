import Foundation

// ============================================================================
// Symbols.framework 兼容实现（iOS 17+ -> iOS 16.0+，共 5 个符号）
//   - Symbols.SymbolEffect
//   - Symbols.ContentTransitionSymbolEffect
//   - Symbols.ReplaceSymbolEffect (init, Ma, conformance to SymbolEffect)
//   - Symbols.SymbolEffectOptions (default, Ma)
// ============================================================================

public protocol CompatSymbolEffect {}
public protocol CompatContentTransitionSymbolEffect: CompatSymbolEffect {}

public struct CompatReplaceSymbolEffect: CompatContentTransitionSymbolEffect, CompatSymbolEffect {
    public init() {}
}

public struct CompatSymbolEffectOptions {
    public init() {}
    public static var `default`: CompatSymbolEffectOptions { CompatSymbolEffectOptions() }
}
