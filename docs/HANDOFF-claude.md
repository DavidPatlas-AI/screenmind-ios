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

## Left after phase 1

Phases 2–6 of the owner round (opt-in AI, EventKit actions, App Intents and Share, widgets and Live Activity in the personal IPA, batched import and a 5,000-item performance test). Frame rate on a device is still unmeasured. The map is still one Canvas.
