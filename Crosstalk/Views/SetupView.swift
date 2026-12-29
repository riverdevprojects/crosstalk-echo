import SwiftUI

/// Enter everyone's names, or tap a saved party to start with it.
struct SetupView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var themes: ThemeStore
    @EnvironmentObject private var templates: PartyTemplateStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.staticPointers) private var staticPointers

    @State private var newName = ""
    @State private var showingSaveAlert = false
    @State private var partyName = ""
    /// The party that was just saved: it gets the arrow and is scrolled into view.
    @State private var pointedPartyID: UUID?
    /// Why tapping a saved party only loaded it instead of starting.
    @State private var partyNotice: String?
    @FocusState private var nameFieldFocused: Bool

    /// `pointedPartyID` is only for screenshot fixtures; the app starts without one.
    init(pointedPartyID: UUID? = nil) {
        _pointedPartyID = State(initialValue: pointedPartyID)
    }

    private var players: [Player] { app.draftPlayers }
    private var trimmedNewName: String { newName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isDuplicate: Bool {
        players.contains { TextCleaning.key($0.name) == TextCleaning.key(trimmedNewName) }
    }
    private var isFull: Bool { players.count >= GameRules.maxPlayers }
    private var canAdd: Bool { !trimmedNewName.isEmpty && !isDuplicate && !isFull }
    private var canStart: Bool { GameEngine.canStart(playerCount: players.count) }
    /// While the name field is open, the bottom button adds the typed name.
    private var isAdding: Bool { nameFieldFocused && !isFull }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(
                leading: ("Back", { app.screen = .home }),
                leadingArrow: true,
                leadingIdentifier: "screen-back",
                // With the keyboard up this spot closes it; otherwise it saves.
                trailing: nameFieldFocused ? ("Done", { nameFieldFocused = false }) : saveAction,
                trailingIdentifier: nameFieldFocused ? "setup-done" : "setup-save-party"
            )

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: Style.gap) {
                        Text("Players")
                            .font(Style.title)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityAddTraits(.isHeader)

                        addField

                        ForEach(players) { player in
                            PlayerRow(name: player.name) { remove(player) }
                        }

                        if !templates.templates.isEmpty {
                            savedParties
                        }
                    }
                    .padding(.bottom, Style.screenMargin)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: pointedPartyID) { id in
                    guard let id else { return }
                    // Wait a beat so the party's row exists before scrolling to it.
                    DispatchQueue.main.async {
                        if reduceMotion {
                            proxy.scrollTo(id, anchor: .center)
                        } else {
                            withAnimation(Style.push) { proxy.scrollTo(id, anchor: .center) }
                        }
                    }
                }
            }

            VStack(spacing: 8) {
                Text(countText)
                    .font(Style.caption)
                    .foregroundStyle(Style.muted)
                if isAdding {
                    Button("Add", action: add)
                        .buttonStyle(.primaryBox)
                        .disabled(!canAdd)
                        .accessibilityIdentifier("setup-add-button")
                } else {
                    Button("Start Game") {
                        app.startGame(names: players.map(\.name), theme: themes.selected)
                    }
                    .buttonStyle(.primaryBox)
                    .disabled(!canStart)
                    // VoiceOver hears why it is dimmed, as the count above shows.
                    .accessibilityHint(canStart ? "" : countText)
                    .accessibilityIdentifier("setup-start-button")
                }
            }
            .padding(.vertical, Style.gap)
        }
        .screen()
        .onChange(of: nameFieldFocused) { focused in
            // Typing again means the arrow has done its job.
            if focused { pointedPartyID = nil }
        }
        .alert("Save party", isPresented: $showingSaveAlert) {
            TextField("Party name", text: $partyName)
            Button("Save", action: saveParty)
                .disabled(partyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves these \(players.count) names for next time.")
        }
    }

    private var saveAction: (String, () -> Void)? {
        guard !players.isEmpty else { return nil }
        return ("Save party", {
            partyName = ""
            showingSaveAlert = true
        })
    }

    private var countText: String { Self.countText(playerCount: players.count) }

    /// The line above the bottom button: how many more a game needs, or how
    /// many are in.
    static func countText(playerCount n: Int) -> String {
        if n < GameRules.minPlayers {
            let more = GameRules.minPlayers - n
            return "Add \(more) more to start."
        }
        return "\(n) players"
    }

    /// Spoken after Add. Focus stays on the bottom button while the new row
    /// appears elsewhere, so VoiceOver would otherwise hear nothing.
    static func addedAnnouncement(name: String, playerCount: Int) -> String {
        "Added \(name). \(countText(playerCount: playerCount))"
    }

    /// Spoken after a name's remove button; that row (and its button) is gone.
    static func removedAnnouncement(name: String, playerCount: Int) -> String {
        "Removed \(name). \(countText(playerCount: playerCount))"
    }

    /// VoiceOver hint for a saved party: what one tap will really do.
    static func partyHint(for template: PartyTemplate) -> String {
        PartyLoad(template).startsImmediately
            ? "Starts a game with these names."
            : "Only loads these names. A game needs \(GameRules.minPlayers) to \(GameRules.maxPlayers) players."
    }

    private var addField: some View {
        VStack(alignment: .leading, spacing: Style.tightGap) {
            HStack(spacing: Style.gap) {
                TextField("Add a name", text: $newName)
                    .font(Style.body)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    // Return only closes the keyboard. Typed text stays and is
                    // never added by itself.
                    .submitLabel(.done)
                    .focused($nameFieldFocused)
                    .onSubmit { nameFieldFocused = false }
                    .disabled(isFull)
                    .onChange(of: newName) { value in
                        if value.count > GameRules.maxNameLength {
                            newName = String(value.prefix(GameRules.maxNameLength))
                        }
                    }
                    .accessibilityIdentifier("setup-name-field")
            }
            .box()
            // The whole box opens the keyboard, not only the line of text.
            // Focus is only ever set from a tap here or from `add()`.
            .contentShape(RoundedRectangle(cornerRadius: Style.radius, style: .continuous))
            .onTapGesture {
                guard !isFull else { return }
                nameFieldFocused = true
            }

            if isDuplicate && !trimmedNewName.isEmpty {
                Text("\(trimmedNewName) is already playing.")
                    .font(Style.caption)
                    .foregroundStyle(Style.muted)
                    .padding(.horizontal, Style.hairGap)
            } else if isFull {
                Text("\(GameRules.maxPlayers) players max.")
                    .font(Style.caption)
                    .foregroundStyle(Style.muted)
                    .padding(.horizontal, Style.hairGap)
            }
        }
    }

    private var savedParties: some View {
        VStack(alignment: .leading, spacing: Style.gap) {
            Text("Saved parties")
                .font(Style.headline)
                .padding(.top, Style.gap)
            if let partyNotice {
                Text(partyNotice)
                    .font(Style.caption)
                    .foregroundStyle(Style.muted)
            }
            ForEach(templates.templates) { template in
                let isPointedAt = template.id == pointedPartyID
                VStack(spacing: Style.tightGap) {
                    if isPointedAt {
                        SavedPartyPointer(animated: SavedPartyPointer.animates(
                            reduceMotion: reduceMotion, staticPointers: staticPointers))
                    }
                    partyButton(template, isPointedAt: isPointedAt)
                }
                .id(template.id)
            }
        }
    }

    private func partyButton(_ template: PartyTemplate, isPointedAt: Bool) -> some View {
        Button {
            start(with: template)
        } label: {
            VStack(alignment: .leading, spacing: Style.hairGap) {
                Text(template.name).font(Style.headline)
                Text(template.playerNames.joined(separator: ", "))
                    .font(Style.caption)
                    .foregroundStyle(Style.muted)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .box(filled: false)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        // Management actions stay available without a second tap on the party.
        .contextMenu {
            Button { load(template) } label: {
                Label("Load names only", systemImage: "person.2")
            }
            Button(role: .destructive) {
                templates.delete(template)
            } label: {
                Label("Delete party", systemImage: "trash")
            }
        }
        .accessibilityValue(isPointedAt ? "Just saved" : "")
        .accessibilityHint(Self.partyHint(for: template))
        .accessibilityIdentifier("saved-party-\(template.name)")
        // VoiceOver users reach these from the actions rotor.
        .accessibilityAction(named: "Load names only") { load(template) }
        .accessibilityAction(named: "Delete party") { templates.delete(template) }
    }

    /// Adds the typed name, clears the field and keeps the keyboard open for
    /// the next one. Does nothing unless the name passes every check.
    private func add() {
        guard canAdd else { return }
        let name = trimmedNewName
        app.draftPlayers.append(Player(name: name))
        newName = ""
        partyNotice = nil
        // At the player limit the field is disabled, so let go of focus and
        // show Start Game again.
        nameFieldFocused = !isFull
        VoiceOver.announce(Self.addedAnnouncement(name: name, playerCount: players.count))
    }

    private func remove(_ player: Player) {
        app.draftPlayers.removeAll { $0.id == player.id }
        partyNotice = nil
        VoiceOver.announce(Self.removedAnnouncement(name: player.name, playerCount: players.count))
    }

    /// Tapping a saved party: load its names and start with the current theme.
    /// A party that doesn't fit the 4 to 20 rules is only loaded.
    private func start(with template: PartyTemplate) {
        nameFieldFocused = false
        pointedPartyID = nil
        if !app.loadParty(template, theme: themes.selected) {
            partyNotice = Self.notice(for: template)
        } else {
            partyNotice = nil
        }
    }

    private func load(_ template: PartyTemplate) {
        pointedPartyID = nil
        let load = PartyLoad(template)
        app.draftPlayers = load.names.map { Player(name: $0) }
        partyNotice = nil
    }

    private static func notice(for template: PartyTemplate) -> String {
        let load = PartyLoad(template)
        if load.names.count >= GameRules.maxPlayers {
            return "\(template.name) has more than \(GameRules.maxPlayers) names. The first \(GameRules.maxPlayers) are loaded."
        }
        return "\(template.name) has only \(load.names.count) \(load.names.count == 1 ? "name" : "names"). A game needs at least \(GameRules.minPlayers)."
    }

    /// The Save button in the alert. A failed save leaves every name where it was.
    private func saveParty() {
        guard let saved = app.saveDraftAsParty(name: partyName, into: templates) else { return }
        nameFieldFocused = false
        partyNotice = nil
        pointedPartyID = saved.id
        VoiceOver.announce("Saved \(saved.name). Tap it to start a game.")
    }
}

/// A small downward arrow above a saved party. It bobs gently, or stays
/// perfectly still with Reduce Motion (and in UI tests).
struct SavedPartyPointer: View {
    let animated: Bool

    static func animates(reduceMotion: Bool, staticPointers: Bool = false) -> Bool {
        !reduceMotion && !staticPointers
    }

    var body: some View {
        Group {
            if animated {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    let time = context.date.timeIntervalSinceReferenceDate
                    arrow.offset(y: CGFloat(sin(time * 3.5)) * Style.pointerBob)
                }
            } else {
                arrow
            }
        }
        .frame(height: Style.minTouchTarget / 2)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Saved party below")
        .accessibilityValue(animated ? "animated" : "static")
        .accessibilityIdentifier("saved-party-pointer")
    }

    private var arrow: some View {
        Image(systemName: "arrow.down")
            .font(Style.icon)
            .foregroundStyle(Style.ink)
    }
}

private struct PlayerRow: View {
    let name: String
    let onRemove: () -> Void

    var body: some View {
        HStack {
            Text(name).font(Style.body)
            Spacer()
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(Style.smallIcon)
                    .foregroundStyle(Style.muted)
                    .frame(width: Style.minTouchTarget, height: Style.minTouchTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Remove \(name)")
            .padding(.vertical, -12)
            .padding(.trailing, -12)
        }
        .box()
    }
}
