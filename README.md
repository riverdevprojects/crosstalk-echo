# Crosstalk

A party game on one iPhone.

## The Game

- 2 teams, at least 2 players each. Both teams get the same word.
- One player per team is the Echo. They don't know the word. The app picks them randomly.
- Everyone else gives hints to get their Echo to say the word before the other team's Echo does.

## How a Round Flows

- Hints alternate between teams, one at a time, cycling through the non-Echo teammates.
- A hint can't be too close to the actual word.
- After a team gives a hint, the OTHER team's Echo gets first shot at guessing. If they pass, the hinting team's Echo guesses.
- Each Echo gets 2 guesses.
- First Echo to say the word wins.

## App Flow

1. Home page: Start Game and Change Theme, plus How to play and Settings. Settings holds Stats.
2. Start Game - enter everyone's names, or tap a saved party to start with it right away.
   - Tap the Add a name box to open the keyboard. While it is open, the bottom button reads Add (instead of Start Game) and adds the name, then keeps the keyboard open for the next one. Return only closes the keyboard: whatever is typed stays, and nothing is added by itself.
   - Save party saves the names you entered. When it works, the entered names are cleared (saved parties and Stats are untouched), the keyboard closes and a small arrow points down at the new saved party. With Reduce Motion the arrow stays still.
   - Tapping a saved party loads its names and starts the next game with the current theme, no second Start Game tap. A saved party that doesn't fit 4 to 20 players (after the usual trimming and duplicate removal) is only loaded, with a note. Press and hold a party for Load names only and Delete party.
3. App sorts everyone into two teams. Team 1 goes first.
4. Team 1 passes the phone around. Each player taps their name to reveal their card. Everyone sees "Your word is Apple" - except the Echo, whose card says "You are the Echo" (plus the theme, unless theme is None). Hide only works once the card has turned over, so a stray tap can't close it before its owner has seen it.
5. Once Team 1 is done, the screen auto-switches to Team 2. Same thing.
6. Then a screen shows who gives the first hint. One person holds the phone and calls it out.
7. After each verbal hint, the phone holder taps Next hint (moves to the next hinter, on the other team) or Echo got it. Exit (with a small arrow, top left) goes straight Home with no confirmation. The unfinished round and the running score are dropped; finished rounds stay in Stats.
8. Echo got it opens "Which Echo got it?" with the two Echos' names as the choices (team colors only orient). Back to hints returns to the exact clue and hinter with nothing recorded; Exit at the top leaves the game. Choosing an Echo is final: that Echo's team scores a point and the result is saved to Stats immediately. There is no "No one" choice.

## Themes

- Change Theme sets the word pool. Pirate theme = parrot, cannon, ship, etc.
- Launch themes: None, Pirate, Animals, Food & Drink, Sports, Movies & TV, Travel.
- None = fully random word. Hard mode, because the Echo doesn't even get a theme.

## UI

- Extremely minimal.
- Rounded-corner boxes everywhere.
- Baskerville font.
- Design reference: [Impeccable](https://impeccable.style/) - a design vocabulary for guiding UI work.

## Specs

- Backwards compatible with basically every iPhone, within reason - must run on iPhone 8 and newer (iOS 16+).
- One phone, passed around. No accounts, no internet required to play.

## House Rules

- Hints are spoken, so the players decide what counts as "too close" to the word.
- Each Echo gets up to 2 guesses per hint. Once both Echos have passed or used their guesses, the next hint is given and the guesses reset. The app doesn't count guesses; the phone holder just taps Next hint or Echo got it.
- There is no hint limit and no special phase: hint 11, 12 and beyond work exactly like hint 1, with the same alternating hinters and two guesses per Echo. No one is declared the winner by the app.
- An odd number of players is fine. The bigger team cycles through more hinters.
- After Echo got it, the app asks which of the two Echos said the word, credits that Echo (the results title reads "<name> got it") and adds a point to their team's running score. "Play again with the same teams" picks a new word and new Echos.

## Stats

Home > Settings > Stats. Everything stays on the phone (UserDefaults): no network, no accounts, no telemetry, no dependencies.

- People are identified by their name, normalized like everywhere else in the app (trimmed, case-insensitive): "Ana", " ana " and "ANA" are one person across games. Per-game player ids are never used as a key. The first spelling seen is the one shown.
- Best Echo ranks by successful guesses (the count is shown). Ties are ordered by name so the order never changes.
- Hint success: when an Echo is confirmed, the hinter giving the current clue is credited with the successful hint, even if that Echo is on the other team. Every clue played in a completed round counts once as an opportunity for whoever gave it, the winning clue included. Shown as "successes of opportunities · percent", ordered by rate, then successful hints, then name.
- Only completed real rounds count, saved the moment the Echo is confirmed. Opening the picker and going Back to hints changes nothing. Practice never counts, and neither does a round that is abandoned before an Echo is confirmed.
- Saved parties are just lists of names. Teams are split fresh every game.
- 4 to 20 players.

## Development

Open `Crosstalk.xcodeproj` in Xcode 16 or newer, set your signing team on the Crosstalk target, and run. No dependencies.

```
Crosstalk/
  CrosstalkApp.swift        App entry and top-level screen switching
  Model/                    Game rules and state (no UI code)
    GameEngine.swift        Teams, Echo picks, word picks, hint order
    GameSession.swift       One sitting: phases, score, play again, saves finished rounds
    PlayerStats.swift       Local aggregate stats (Foundation only) and their store
    ThemeStore.swift        Loads word lists, remembers the selected theme
    PartyTemplateStore.swift Saved name lists
    LaunchContext.swift     Debug-only UI-test launch arguments (own defaults suite, fixed seed)
  Style/Style.swift         Every font, color, radius and spacing value
  Views/                    One file per screen
  Resources/Themes/         Word lists (Theme-*.json)
CrosstalkTests/             Unit tests for the model, plus screenshot fixtures
CrosstalkUITests/           Native UI tests (real keyboard, relaunch, full rounds, largest text)
```

The project uses folder-synchronized groups, so a new `.swift` file inside `Crosstalk/`, `CrosstalkTests/` or `CrosstalkUITests/` joins its target without editing the project file.

**Restyling.** All visual values live in `Style/Style.swift`. Views use `Style.title`, `.box()`, `.primaryBox` and so on rather than raw values, so changing the look is mostly a one-file job.

**Adding a theme.** Add a file named `Theme-Whatever.json` to `Crosstalk/Resources/Themes/`. It appears in Change Theme automatically; no code changes.

```json
{
  "id": "space",
  "name": "Space",
  "order": 2,
  "showsNameToEcho": true,
  "words": ["rocket", "planet", "comet"]
}
```

`order` sets its position in the list. `showsNameToEcho: false` hides the theme name from the Echo; that's how None works.

After editing a word list, run `powershell -File tools/check-themes.ps1` (Windows) or `pwsh tools/check-themes.ps1` (Mac). It prints each theme's word count and flags duplicates. Add `-Fix` to remove duplicates and lowercase everything automatically. The unit tests check the same rules.

Launch themes and word counts:

| Theme | Words |
|---|---|
| None | 1,134 |
| Food & Drink | 371 |
| Animals | 266 |
| Sports | 265 |
| Travel | 247 |
| Movies & TV | 230 |
| Pirate | 156 |

Every theme aims for about 1,000 words but stops where it would need obscure words. Only None reaches 1,000.

**App icon.** `tools/make-icon.ps1` draws the placeholder icon (one speech bubble on a neutral background). Replace `Crosstalk/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png` with any 1024×1024 PNG without transparency; Xcode generates every other size.

**Tests.** Product > Test in Xcode, or:

```
xcodebuild test -project Crosstalk.xcodeproj -scheme Crosstalk -destination 'platform=iOS Simulator,name=iPhone 16'
```

CI runs the same tests on every pull request. The scheme also runs `CrosstalkUITests` (tutorial, setup and navigation, full rounds, double taps, largest text). One of them checks the on-screen keyboard, so turn off I/O > Keyboard > Connect Hardware Keyboard in Simulator; CI turns it off before testing. The UI tests never sleep for a fixed time: they wait for what the screen shows. Details and what to run by hand: [docs/final-pass-verification.md](docs/final-pass-verification.md) and [docs/playtest-verification.md](docs/playtest-verification.md).

Every store takes its `UserDefaults` from the caller. `StatsStore` has no default at all, so tests, screenshot fixtures and listing captures always pass an isolated suite and cannot touch real stats.
