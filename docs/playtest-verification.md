# December 23 playtest batch: verification

This batch was written on Linux with file tools only. **Nothing here has been compiled, run in a simulator, or tried on an iPhone.** Every claim below is "written to be checked", not "checked". A macOS reviewer with Xcode 16 or newer needs to run the steps under [What to run](#what-to-run).

## What changed, by area

| Spec item | Where |
|---|---|
| 1 Theme back arrow | `Views/ScreenTitleBar.swift`, `Views/ThemePickerView.swift` |
| 2 Setup keyboard, bottom Add, Return | `Views/SetupView.swift` |
| 3 In-game Back + arrow | `Views/GameView.swift`, `AfterHoursHeader` in `Views/HomeView.swift`, `TopBar` in `Views/ThemePickerView.swift` |
| 4 No hint cap / no Showdown | `Model/GameEngine.swift`, `Views/GameView.swift`, `Views/HomeView.swift` (rules), `Views/PracticeTutorialView.swift`, README, PRODUCT |
| 5 Named Echo picker, results | `Model/GameSession.swift` (`recordWinner(_ player:)`), `Views/GameView.swift` (`WinnerView`, `ResultsView`), `Views/PracticeTutorialView.swift` |
| 6 Settings, Stats | `Model/PlayerStats.swift`, `Views/StatsView.swift`, `CrosstalkApp.swift` (`AppModel`, `RootView`), `Views/HomeView.swift` |
| 7 Save party arrow, one-tap start | `Views/SetupView.swift`, `Model/PartyTemplateStore.swift` (`save` result, `PartyLoad`), `CrosstalkApp.swift` (`saveDraftAsParty`, `loadParty`) |
| UI-test isolation | `Model/LaunchContext.swift` (Debug builds only), `CrosstalkApp.swift` |

## Decisions worth a second look

- **Setup.** The inline Add button is gone everywhere, as specified. Focus is set only from a tap on the field's box or from `add()`; nothing sets focus from `onAppear`, `body` or other render events. At the 20-player limit the field disables itself, so `add()` drops focus and Start Game comes back.
- **Saved parties.** `PartyTemplateStore.save` still accepts any non-empty name with at least one player, as before; a saved party smaller than 4 can be tapped but only loads (with a note). Parties over 20 names load the first 20 and do not start. Long names are cut to 20 characters before duplicates are removed. Because tapping now starts a game, the old "load only" behavior moved to the party's context menu and VoiceOver action as **Load names only**; Delete party is unchanged.
- **Save party** clears the entered player list only. Text typed in the Add a name box but not yet added is left alone, since it was not part of the saved party.
- **Stats identity** is `TextCleaning.key(name)` (trim + case fold). The first spelling seen is kept for display.
- **Hint success ranking:** exact success rate, then the number of successful hints, then name.
- **"Abandoned game"** is read as an unfinished *round*: a round counts the moment an Echo is confirmed, so earlier finished rounds of a game that is later abandoned stay in Stats.
- **Listing captures.** The existing nine fixture names stay unchanged (`08-who-said-it` is the named picker). The native capture script also produces `10-settings` and `11-stats` from isolated sample data. No release workflow was changed.
- **CI.** `.github/workflows/ci.yml` is unchanged. The scheme now also runs `CrosstalkUITests`; see the keyboard note below, because a runner with a hardware keyboard attached will fail the keyboard test on purpose.
- **Project file.** A `CrosstalkUITests` target was added by hand (same deployment target 16.0, same Automatic signing style as the existing test target, bundle id `com.riverdevprojects.crosstalkUITests`). No existing setting was changed. Xcode may re-save the file on first open; check the diff is only formatting.
- **UI-test hooks** (`-crosstalk-ui-test`, `-crosstalk-ui-suite`, `-crosstalk-ui-seed`, `-crosstalk-ui-reset`) are compiled only in Debug. A Release archive ignores them.
- **Looping animation.** The saved-party arrow bobs unless Reduce Motion is on. In UI-test launches it is kept still, because a never-ending animation can stop XCUITest from seeing the app as idle. The animated branch and the system Reduce Motion setting are therefore **not** exercised by an automated test; `testSavedPartyArrowStaysStillWithReduceMotion` checks the decision function, and the UI test checks the static value.

## Tests

### Unit (`CrosstalkTests`)

New, in `PlaytestBatchTests`:

- `testHintsPastTenKeepAlternatingNormallyWithNoForcedWinner`
- `testAnEchoCanStillGetItOnHintTwelveOrLater`
- `testBackToHintsRestoresTheExactStateWithNoSideEffects`
- `testOnlyTheCurrentRoundsTwoEchosCanBeConfirmed`
- `testActiveHinterIsCreditedWhetherTheEchoIsOnTheirTeamOrTheOther`
- `testARoundIsTalliedOnceEvenWithCancelsAndRepeatedConfirms`
- `testPlayAgainKeepsTeamsAndScoreAndCountsEachRoundOnce`
- `testStatsSurviveRelaunchAndNamesNormalizeAcrossGames`
- `testPlayerIdsAreNeverTheStatsKey`
- `testRankingsAreStableAcrossTiesAndRelaunch`
- `testHintPercentRoundsAndIsNilWithoutClues`
- `testUnreadableStatsAreKeptAsideAndNeverOverwritten`
- `testStatsOnlyHoldTotalsNotGameHistory`
- `testPracticeNeverWritesRecords`
- `testAbandonedRoundsAreNotCountedButFinishedOnesStay`
- `testSessionsWithoutAStoreNeverRecord`
- `testSeededLaunchGivesTheSameFirstGame`
- `testLaunchContextOnlyChangesAnythingWithTheTestFlag`
- `testSavingAPartyClearsNamesOnlyWhenTheSaveWorks`
- `testTappingASavedPartyStartsTheNextGameWithTheCurrentTheme`
- `testSavedPartiesCannotBypassPlayerLimitsOrDuplicateChecks`
- `testPartyLoadMatchesWhatTheSetupScreenShows`
- `testSavedPartyArrowStaysStillWithReduceMotion`

Updated: `GameEngineTests.testSessionFlowRevealThenHintThenScore`, `GameEngineTests.testPlayAgainKeepsTeamsAndScoreButResetsRound`, `PracticeTutorialTests.testGuidedRoundUsesRealCardsTurnsAndScore`, `PracticeTutorialTests.testSeparateRunsStartFreshWithTheSameSampleOrder`.
Removed (the behavior no longer exists): `GameEngineTests.testNoWinnerDoesNotScore`, `GameEngineTests.testShowdownStartsAfterHintLimit`.

### Fixtures (skipped unless their env var is set)

- `ScreenSnapshotTests.testRenderScreens`, `testRenderPracticeTutorial`, `testRenderStressScreens` now include Theme (light and dark), Setup, Setup just after Save party (arrow, names cleared), Settings, Stats (empty, populated light and dark, longest names), the hint-12 screen, the named picker, and the named results. Each render gets its own isolated stats store.
- `ListingCaptureTests.testPresentListingScreens` uses an isolated stats store; the picker and results screens show the named flow.

### Native UI (`CrosstalkUITests/CrosstalkUITests.swift`)

- `testSetupKeyboardOpensOnFirstVisitAddsAndReturnOnlyDismisses`: first navigation into Setup, tap the box padding, software keyboard appears, bottom Add instead of Start Game, one Add button only, add four names with the keyboard kept open, duplicate blocked, Return closes the keyboard, typed text stays and is not added, Start Game returns.
- `testSavePartyClearsNamesPointsAtItAndOneTapStartsTheNextGame`: Cancel keeps names; Save clears them, shows the arrow ("static" in test launches), marks the party "Just saved", one tap on the party starts the game; Back asks "End this game?" and Keep playing stays.
- `testCancelThenNamedEchoIsSavedAndSurvivesRelaunch`: Stats empty first; open the named picker, Back to hints keeps the same clue and hinter; choose a named Echo; results credit that name; Stats shows it; terminate, relaunch without reset, the row is still there.

Each test uses its own defaults suite (`CrosstalkUITests-<name>`) and seed 7 and wipes the suite on its first launch. They never touch the app's real defaults.

## What to run

On a Mac with Xcode 16 or newer and an iPhone simulator (iOS 16 or newer; the deployment target is unchanged):

1. In Simulator: **I/O > Keyboard > Connect Hardware Keyboard** off (Shift-Cmd-K toggles). Otherwise `requireKeyboard` fails by design.
2. Unit tests and fixtures:
   ```
   xcodebuild test -project Crosstalk.xcodeproj -scheme Crosstalk \
     -destination 'platform=iOS Simulator,name=iPhone 16' \
     -only-testing:CrosstalkTests CODE_SIGNING_ALLOWED=NO
   ```
3. Snapshot images: add `TEST_RUNNER_SNAPSHOT_DIR=$PWD/snapshots` to the command above and look at `snapshots/`: `02-themes*`, `03-setup*`, `03b-setup-saved-party-arrow*`, `04b-settings*`, `04c-stats-empty*`, `04d-stats*`, `11b-hint-12*`, `12-which-echo-got-it*`, `13-results*`, `27-stress-stats*`, `practice-07-selection*`.
4. UI tests:
   ```
   xcodebuild test -project Crosstalk.xcodeproj -scheme Crosstalk \
     -destination 'platform=iOS Simulator,name=iPhone 16' \
     -only-testing:CrosstalkUITests CODE_SIGNING_ALLOWED=NO
   ```
5. Do by hand, because nothing automates them: the first tap on Add a name on a freshly launched app on a real iPhone and on iPhone 8 size; VoiceOver on the title arrow, in-game Back, the named picker and the saved-party arrow; Reduce Motion on (arrow still, no scroll animation) and off (arrow bobs); Dynamic Type at the largest standard size on the picker and Stats; dark mode.
6. If Xcode rewrites `Crosstalk.xcodeproj/project.pbxproj` on open, check the diff is only formatting and that the `CrosstalkUITests` target still has `TEST_TARGET_NAME = Crosstalk`.
7. Before relying on CI: add a step before "Build and run tests" that turns the hardware keyboard off for the simulator (for example `defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false`), or run only `-only-testing:CrosstalkTests` there. This is not done in this change.

## Known risks (unverified)

- The pbxproj block for the UI target and the scheme entry were written by hand.
- The Setup first-visit keyboard behavior depends on UIKit focus timing that could not be observed here; the UI test is what proves it.
- Layout of the title arrow (negative padding to sit next to the title) and the new Home link row were not seen rendered.
- `docs/impeccable-audit.md` still describes the old Exit and "No one" buttons in a historical finding; it was left as a record.
