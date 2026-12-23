import Foundation

/// A saved list of names for a group that plays together often.
/// Teams are never saved; they're split fresh every game.
struct PartyTemplate: Identifiable, Hashable, Codable {
    var id = UUID()
    var name: String
    var playerNames: [String]
}

final class PartyTemplateStore: ObservableObject {
    private static let key = "partyTemplates"
    /// Where unreadable saved data is moved, so a later save can't erase it.
    static let unreadableBackupKey = "partyTemplates.unreadable"

    @Published private(set) var templates: [PartyTemplate] = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        guard let data = defaults.data(forKey: Self.key) else { return }
        do {
            templates = try JSONDecoder().decode([PartyTemplate].self, from: data)
        } catch {
            // Don't let the next save overwrite parties we couldn't read (for
            // example after a format change). Keep the raw bytes aside.
            defaults.set(data, forKey: Self.unreadableBackupKey)
            defaults.removeObject(forKey: Self.key)
        }
    }

    /// Saves names under `name`. Saving with an existing party name replaces it.
    /// Returns the saved party, or nil (and changes nothing) when the name or
    /// the list of names is empty or the party couldn't be stored.
    @discardableResult
    func save(name rawName: String, playerNames: [String]) -> PartyTemplate? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = GameEngine.cleanNames(playerNames)
        guard !name.isEmpty, !names.isEmpty else { return nil }
        let before = templates
        let saved: PartyTemplate
        if let i = templates.firstIndex(where: { TextCleaning.key($0.name) == TextCleaning.key(name) }) {
            templates[i].name = name
            templates[i].playerNames = names
            saved = templates[i]
        } else {
            saved = PartyTemplate(name: name, playerNames: names)
            templates.append(saved)
        }
        guard persist() else {
            templates = before
            return nil
        }
        return saved
    }

    func delete(_ template: PartyTemplate) {
        templates.removeAll { $0.id == template.id }
        persist()
    }

    @discardableResult
    private func persist() -> Bool {
        guard let data = try? JSONEncoder().encode(templates) else { return false }
        defaults.set(data, forKey: Self.key)
        return true
    }
}

/// What tapping a saved party does on the setup screen.
struct PartyLoad: Equatable {
    /// The names to put in the player list: cut to the name limit, then
    /// de-duplicated by the one shared rule, and no more than the player limit.
    let names: [String]
    /// True only when the saved list, as cleaned, already fits the 4 to 20
    /// player rules, so it is safe to start the game straight away. Older or
    /// hand-edited parties that are too small or too big are only loaded.
    let startsImmediately: Bool

    init(_ template: PartyTemplate) {
        // Trim to the name limit before de-duplicating, so two long names
        // can't collapse into the same short one.
        let cleaned = GameEngine.cleanNames(template.playerNames.map { String($0.prefix(GameRules.maxNameLength)) })
        names = Array(cleaned.prefix(GameRules.maxPlayers))
        startsImmediately = GameEngine.canStart(playerCount: cleaned.count)
    }
}
