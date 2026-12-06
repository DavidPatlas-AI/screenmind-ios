# Handoff for Claude

Branch `claude-handoff/v3-continue`. Parent is `origin/claude/v3-fixes` at `da09d16`. The first continuation commit is `093e5c6`. Do not push to `claude/v3-fixes`.

```
git fetch && git checkout claude-handoff/v3-continue
```

The pull request for this branch targets `claude/v3-fixes`.

## What was already green

`da09d16` passed Swift checks, the iPhone 12 simulator suite, and the personal IPA (workflow dispatch runs 47627991375, 47627999066, 47627995195). Those runs cover the favorite toggle and relaunch (`testFavoriteSurvivesRelaunch`: `הוסף למועדפים` becomes `הסר ממועדפים` and stays after relaunch). This Linux checkout cannot launch the simulator. Verification is the three workflows on this branch.

## What Claude left, and what this commit changes

- `ScreenMind/NeuralGraph.swift` — Drag-to-rotate and double-tap reset were missing, and pinch/tap ran during UI tests (that previously blocked XCUITest snapshots). Gestures now run only when motion is allowed. A drag rotates both lobes, a pinch zooms, a tap focuses, a double tap resets yaw, zoom, and focus. A search with no match dims the map and shows `אין התאמה במפה` instead of lighting every node. Fewer than four nodes use smaller lobes. Per-node shadows are gone and the drift is 20fps, so the single canvas stays lighter on an iPhone 12.
- `ScreenMind/GalleryViews.swift` — The home masonry never showed the star or a way to see only favorites. A lime star sits on a favorite tile (`accessibilityHidden`, so the tile label stays the title). A `מועדפים` chip appears once any item is starred and filters the grid. VoiceOver gets the value `מועדף`. `-UITestBrainQuery` fills the ask field without sending, so the map stays lit. `-UITestBrainFocus` opens the focus sheet on the first connected node, because the map ignores taps during UI tests.
- `ScreenMind/UITestLaunch.swift` and `ScreenMindUITests/ScreenMindUITests.swift` — The favorite test returns home, taps `מועדפים`, and snaps `05b-favorites-home`. A new test snaps `37-brain-search-highlight` and `38-brain-focus` (`למה זה מחובר`).
- `.github/workflows/ios-simulator.yml`, `ios-personal.yml`, `screenmind-swift-check.yml` — Push to `claude-handoff/v3-continue` starts the three workflows, and the simulator job uses iPhone 12.

## Phase 1 — audit bugs

Commit message starts with `Phase 1:`. Do not redo these.

- Double-tap resets the map and does not open the focus sheet. A single tap waits a third of a second, so the second tap can cancel it. `NeuralTap.resolve` is the pure rule (a tap count of 2 is always reset).
- Reduce Motion and Low Power keep a still map, and drag, pinch and tap still work. UI tests stay non-interactive so XCUITest can go idle.
- `אחר כך` is on every insight and is stored in UserDefaults `screenmind.hiddenInsights.v1` (`InsightDismissal`).
- `צור רשימה` builds and saves a shopping list (`ShoppingListBuilder`, key `screenmind.shoppingList.v1`) and shows it. `פתח` opens the capture the card points at.
- `NeuralProduct` rejects app names, weekdays and words like Screenshot, Settings, Apple, Total. A product needs a digit or a CamelCase name. One product node per capture.
- `NeuralGraph.build` caches by a fingerprint of the library, so keystrokes do not rebuild the graph. The ask field waits 180ms before relighting the map. Links are the strongest shared-capture pairs, capped at 18, and duplicate capture ids do not crash.
- Unit tests: `ScreenMindTests/NeuralGraphTests.swift`.

Phase 1 CI on `dd66e12` was green: Swift checks, simulator, and personal IPA run 47636244404, SHA-256 `7c733c3be4fb2b42186bf8bda595cd54caaf5f9d73fb268193098bfeaf11adf9`.

## Phase 2 — opt-in AI

Commit message starts with `Phase 2:`. Do not redo this.

- Settings section `בינה מלאכותית` (`settings.ai`). Default is Off. Grok uses `https://api.x.ai/v1/chat/completions` (`grok-3`). Gemini uses the Generative Language API (`gemini-2.0-flash`) with the key in the `x-goog-api-key` header, not the URL.
- The key is saved only through `AIKeychainStore` (`app.screenmind.next.ai`). It is not written to UserDefaults, the repo, or logs. `AIPreferences` stores only `off` / `grok` / `gemini`.
- Questions retrieve the top local matches and send their OCR text and summary, not the image and not the rest of the library. A failed or offline call falls back to `MemoryAsk`. Answers and readings are cached in memory. `נתח את הצילומים` writes `whySaved` and `cloudInsight` onto the capture via the existing `AIAnalysis` fields (optional, so old vaults still decode).
- Tests use `ScriptedAITransport` and `MemorySecretStore`. UI tests pass `-UITestAIMock`; every other `-UITest` launch forces the provider off. Snaps: `39-ai-settings`, `40-ai-answer`.

Phase 2 head after the answer fix is `805aa08`. Swift checks, the iPhone 12 simulator suite, and personal IPA run 47639946354 are green. SHA-256 `307c7b02d4934c4b720fcf57122550478f8ff3f3f9166c26a36f492ec726f06c`.

## Phase 3 — actions from a screenshot

Commit message starts with `Phase 3:`. Do not redo this.

- `פעולות מהצילום` on the detail screen (`capture.actions`) opens a sheet. `צור תזכורת` and `צור אירוע` use EventKit and ask for full access the first time. The title, date and time come from the on-device reading (`ScreenshotActions.draft`).
- The sheet also opens an http(s) link, starts a call, copies the phone number, and copies the OCR text. Hebrew usage strings are `NSRemindersFullAccessUsageDescription` and `NSCalendarsFullAccessUsageDescription`.
- Unit tests cover the prefill. The UI test snaps `41-action-sheet` and does not tap through the system permission dialog.
- `a236d0c` did not compile: `dateToken` lives on `MemoryText`, not `FactExtractor`. `eae5cce` calls `MemoryText.dateToken` and keeps the stored capture title. `1fb0aef` trims the newline the phone pattern was swallowing.

Phase 3 head is `1fb0aef`. iPhone 12 simulator run 47644208165 is green (97 unit tests, 20 UI tests, snap `41-action-sheet`). Swift checks run 47644208163 and pull request run 47644213500 are green. Personal IPA run 47644208102 is green. SHA-256 `f9e362af63a9f66bdbbf368ccd66866d8235d28e595dc5a83e214ea402a46aa3`.

## Phase 4 — Siri and Share

Commit message starts with `Phase 4:`. Do not redo this.

- App Intents live in the main app only (`ScreenMind/RembloomIntents.swift`): `Ask Rembloom`, `Save last screenshot`, `What's due today`. `RembloomAppShortcuts` registers the three phrases. There is no Intents extension.
- Ask and due-today read the vault on device (`MemoryAsk`, `TodayBoard`, tasks due today). Save last screenshot asks for Photos and writes the newest screenshot through `Vault`.
- The existing Share extension also accepts an http(s) URL or plain text that contains one. It draws a still card, stores it in the App Group vault, and skips the Photos-delete step when there is no photo. `Shared/ShareIntake.swift` is the pure part the unit tests call.

## Left after phase 4

Phases 5–6: keep Share plus the widget/Live Activity extension and embed both in the unsigned personal IPA (no third extension), batched screenshot import with a growing gem, and a 5,000-item graph performance test. Frame rate on a device is still unmeasured. Sideloadly: a free Apple ID allows few App IDs a week, so the personal build must stay at the main app plus at most the Share and Widget extensions.
