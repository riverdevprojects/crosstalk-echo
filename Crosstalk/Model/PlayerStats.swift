import Foundation

/// What the stats need to know about one finished, real round.
struct CompletedRound: Equatable {
    /// The Echo the phone holder confirmed.
    let echoName: String
    /// Everyone who gave a clue this round, in order, one entry per clue. The
    /// last entry is the active hinter when the Echo got it, and is credited
    /// with the successful hint (even if the Echo is on the other team).
    let clueGiverNames: [String]
}

/// Running totals for one person, across every game. People are identified by
/// their normalized name (`TextCleaning.key`), never by the per-game player id.
struct PlayerRecord: Codable, Equatable, Identifiable {
    /// `TextCleaning.key` of the name.
    let key: String
    /// The first spelling we saw, kept for display.
    let displayName: String
    var echoSuccesses = 0
    var hintSuccesses = 0
    var hintOpportunities = 0

    var id: String { key }

    /// Share of this person's clues that ended the round, 0...100, rounded.
    /// Nil until they have given a clue.
    var hintPercent: Int? {
        guard hintOpportunities > 0 else { return nil }
        return Int((Double(hintSuccesses) * 100 / Double(hintOpportunities)).rounded())
    }
}

/// Aggregate, local-only stats. No per-game history is kept, only totals.
struct StatsBook: Codable, Equatable {
    private(set) var records: [String: PlayerRecord] = [:]
    private(set) var roundsCompleted = 0

    var isEmpty: Bool { roundsCompleted == 0 }

    /// Adds one finished round: the Echo gets a successful guess; every clue
    /// given is an opportunity for its giver; the last clue is a success.
    mutating func record(_ round: CompletedRound) {
        guard !round.clueGiverNames.isEmpty else { return }
        roundsCompleted += 1
        update(round.echoName) { $0.echoSuccesses += 1 }
        for name in round.clueGiverNames {
            update(name) { $0.hintOpportunities += 1 }
        }
        if let winningGiver = round.clueGiverNames.last {
            update(winningGiver) { $0.hintSuccesses += 1 }
        }
    }

    /// Everyone with at least one successful guess, most first. Ties break by
    /// name key so the order never changes between launches.
    var bestEchos: [PlayerRecord] {
        records.values
            .filter { $0.echoSuccesses > 0 }
            .sorted {
                if $0.echoSuccesses != $1.echoSuccesses { return $0.echoSuccesses > $1.echoSuccesses }
                return $0.key < $1.key
            }
    }

    /// Everyone who has given a clue: best rate first, then number of
    /// successful hints, then name key. Compare rates without rounding.
    var hintLeaders: [PlayerRecord] {
        records.values
            .filter { $0.hintOpportunities > 0 }
            .sorted {
                let left = $0.hintSuccesses * $1.hintOpportunities
                let right = $1.hintSuccesses * $0.hintOpportunities
                if left != right { return left > right }
                if $0.hintSuccesses != $1.hintSuccesses { return $0.hintSuccesses > $1.hintSuccesses }
                return $0.key < $1.key
            }
    }

    private mutating func update(_ rawName: String, _ change: (inout PlayerRecord) -> Void) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = TextCleaning.key(name)
        guard !key.isEmpty else { return }
        var record = records[key] ?? PlayerRecord(key: key, displayName: name)
        change(&record)
        records[key] = record
    }
}

/// Keeps the `StatsBook` in `UserDefaults`. There is deliberately no default
/// for `defaults`: every caller (app, tests, screenshot fixtures) has to say
/// which store it means, so a fixture can never write real stats by accident.
final class StatsStore: ObservableObject {
    static let key = "playerStats.v1"
    /// Where unreadable saved data is moved, so a later save can't erase it.
    static let unreadableBackupKey = "playerStats.unreadable"

    @Published private(set) var book = StatsBook()
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        guard let data = defaults.data(forKey: Self.key) else { return }
        do {
            book = try JSONDecoder().decode(StatsBook.self, from: data)
        } catch {
            defaults.set(data, forKey: Self.unreadableBackupKey)
            defaults.removeObject(forKey: Self.key)
        }
    }

    /// Adds a finished round and saves right away.
    func record(_ round: CompletedRound) {
        var updated = book
        updated.record(round)
        guard updated != book else { return }
        book = updated
        if let data = try? JSONEncoder().encode(updated) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
