import Foundation

/// Where the app keeps its data and where its randomness comes from.
///
/// A normal launch uses the standard defaults and the system random number
/// generator. UI tests launch a Debug build with `-crosstalk-ui-test` so the
/// app uses its own defaults suite (never the real one) and a fixed seed.
/// Release builds ignore these arguments completely.
struct LaunchContext: Equatable {
    static let flag = "-crosstalk-ui-test"
    static let suiteFlag = "-crosstalk-ui-suite"
    static let seedFlag = "-crosstalk-ui-seed"
    static let resetFlag = "-crosstalk-ui-reset"
    static let defaultSuite = "CrosstalkUITests"

    /// Nil means the standard defaults.
    var suiteName: String?
    /// Nil means the system random number generator.
    var seed: UInt64?
    /// Erase the suite before use (the first launch of a test).
    var resetsData = false
    /// Skip looping animations, which keep a UI test from ever seeing the app idle.
    var staticPointers = false

    static let production = LaunchContext()

    /// Parses launch arguments. Without `-crosstalk-ui-test` this is `production`.
    static func parse(_ arguments: [String]) -> LaunchContext {
        guard arguments.contains(flag) else { return .production }
        func value(after name: String) -> String? {
            guard let i = arguments.firstIndex(of: name), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        var suite = value(after: suiteFlag) ?? defaultSuite
        // Never let a test run point at the real defaults.
        if suite.isEmpty || suite == Bundle.main.bundleIdentifier { suite = defaultSuite }
        return LaunchContext(
            suiteName: suite,
            seed: value(after: seedFlag).flatMap { UInt64($0) },
            resetsData: arguments.contains(resetFlag),
            staticPointers: true
        )
    }

    /// The context for this process.
    static var current: LaunchContext {
        #if DEBUG
        return parse(ProcessInfo.processInfo.arguments)
        #else
        return .production
        #endif
    }

    /// The defaults every store in the app should use.
    func makeDefaults() -> UserDefaults {
        guard let suiteName else { return .standard }
        // A test launch must never fall back to the real defaults.
        guard let suite = UserDefaults(suiteName: suiteName) else {
            preconditionFailure("Cannot open the isolated UI test defaults suite.")
        }
        if resetsData { suite.removePersistentDomain(forName: suiteName) }
        return suite
    }
}
