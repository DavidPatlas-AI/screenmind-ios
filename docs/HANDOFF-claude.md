# Handoff for Claude

Branch `claude-handoff/v3-continue`. Parent is `origin/claude/v3-fixes` at `da09d16`. The continuation commit is `093e5c6`. Do not push to `claude/v3-fixes`.

```
git fetch && git checkout claude-handoff/v3-continue
```

The pull request for this branch targets `claude/v3-fixes`.

## What was already green

`da09d16` passed Swift checks, the iPhone 12 simulator suite, and the personal IPA (workflow dispatch runs 47627991375, 47627999066, 47627995195). Those runs cover the favorite toggle and relaunch (`testFavoriteSurvivesRelaunch`: `הוסף למועדפים` becomes `הסר ממועדפים` and stays after relaunch). This Linux checkout cannot launch the simulator; the new commit is verified by the same three workflows.

## What Claude left, and what this commit changes

- `ScreenMind/NeuralGraph.swift` — Drag-to-rotate and double-tap reset were missing, and pinch/tap ran during UI tests (that previously blocked XCUITest snapshots). Gestures now run only when motion is allowed. A drag rotates both lobes, a pinch zooms, a tap focuses, a double tap resets yaw, zoom, and focus. A search with no match dims the map and shows `אין התאמה במפה` instead of lighting every node. Fewer than four nodes use smaller lobes. Per-node shadows are gone and the drift is 20fps, so the single canvas stays lighter on an iPhone 12.
- `ScreenMind/GalleryViews.swift` — The home masonry never showed the star or a way to see only favorites. A lime star sits on a favorite tile (`accessibilityHidden`, so the tile label stays the title). A `מועדפים` chip appears once any item is starred and filters the grid. VoiceOver gets the value `מועדף`.
- `.github/workflows/ios-simulator.yml`, `ios-personal.yml`, `screenmind-swift-check.yml` — Push to `claude-handoff/v3-continue` starts the three workflows, and the simulator job uses iPhone 12.

## Left

A device measurement of frame rate. Widget, lock-screen, and ring mockups. The map is still one Canvas, not SceneKit.
