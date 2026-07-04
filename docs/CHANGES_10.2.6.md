# 10.2.7 — App-wide crash fix + live diagnostics

Two major changes: (1) the nil-existential crash fix is now app-wide via method-level
hooks, not just in the karaoke clock; (2) the settings panel's diagnostics section is
completely rewritten to actually work — live, updating every second, with 10 rows of
real data.

## 1. App-wide nil-safe wrapper for `timeElapsed` / `isPlaying`

### The problem (v10.2.1–v10.2.5)

`MediaController.timeElapsed` (imp=`0x1007c7fc8`) derefs a Swift class-existential at
`self+0x20` (the `delegate` ivar) with no nil check:

```asm
ldp x20, x21, [self + 0x20]   ; x20 = object, x21 = witness-table
ldr x23, [x21, #0x48]         ; ← CRASH if x21 == 0 (empty existential)
blr x23                        ; call witness → returns Double
```

At track start, the existential is empty → `EXC_BAD_ACCESS`.

`MediaController.isPlaying` (imp=`0x1007c8054`) has the same pattern (derefs `[x21, #0x58]`).

Since v10.2.1, `YLPPlaybackClock.m` has guarded against the `MediaController` crash by
reading the existential directly and skipping the `timeElapsed` call when it's empty.
**But this only protects the karaoke clock.** Any other TIDAL code that calls `timeElapsed`
— the now-playing info center updater, the remote command center, the progress slider, the
lock screen integration, etc. — would still crash.

### The fix (v10.2.7)

New file `Tweak+CrashFix.xm` hooks `timeElapsed` and `isPlaying` at the method level on
**both** `MediaController` and `LocalMediaController`:

| Class | Method | Guard | Safe default |
|-------|--------|-------|--------------|
| `MediaController` | `timeElapsed` | `delegate` existential at `+0x20` — both words (object + witness-table) must be non-null | `0.0` |
| `MediaController` | `isPlaying` | Same guard (same existential, derefs `+0x58`) | `NO` |
| `LocalMediaController` | `timeElapsed` | `__boombox` at `+0x80` — must be a valid heap object | `0.0` |
| `LocalMediaController` | `isPlaying` | Same `__boombox` guard | `NO` |

If the guard fails, the hook returns the safe default **without calling `%orig`**. If the
guard passes, `%orig` is called normally.

Each crash-prevention event is recorded via `[[YLPDiagnostics shared]
recordCrashPreventionWithClass:selector:reason:]` so the settings panel can display a
live count of how many crashes were prevented.

### LocalMediaController's separate code path

`LocalMediaController` overrides `timeElapsed` (imp=`0x100311568`) with a completely
different implementation that reads `__boombox` at `+0x80` (the BoomBox/SonicPlayer audio
engine, field-offset-vector value confirmed `0x80`) and delegates the time query to it.
This path doesn't hit the `delegate`-existential crash, but it CAN crash if `__boombox` is
nil (before the player is fully initialized). The hook guards both paths.

### Class relationship note

`LocalMediaController` is a subclass of `MediaController` (confirmed via `class_ro_t`).
However, since `LocalMediaController` overrides `timeElapsed` and `isPlaying` with its own
implementations, hooking `MediaController.timeElapsed` alone does NOT catch calls on
`LocalMediaController` — we must hook both classes separately.

## 2. Live diagnostics rewrite

### The problem (v10.2.4–v10.2.5)

The settings panel's Diagnostics section had rows for Track, Artist, Lyrics source, and
Native pipeline — but **none displayed any values**. The screenshot confirmed all rows
were empty. Root causes:

1. **Label-reuse bug:** `refreshDiagnostics` set `.text` on label properties, then called
   `[self.tableView reloadData]`. But `cellForRowAtIndexPath:` recreated those labels from
   scratch (`self.diagTrackLabel = [self makeValueLabel]`), discarding the text that was
   just set. The new labels had no text → empty rows.

2. **No live polling:** `refreshDiagnostics` was only called on `viewWillAppear`. While the
   panel was visible, values never updated.

3. **Native pipeline was useless:** The row just said
   `"(see NSLog for [YouLy+] native lyrics pipeline)"` — no actual data was shown.

### The fix (v10.2.7)

#### New `YLPDiagnostics` singleton (YLPDiagnostics.h/m)

A new shared singleton accumulates live state from across the tweak:

- **Track info** — refreshed on `kYLPLyricsReadyNotification` /
  `kYLPCurrentTrackChangedNotification` / `kYLPModeChangedNotification` from
  `MPNowPlayingInfoCenter` + `YLPController.currentLines`.
- **Clock info** — refreshed on-demand by the settings panel's 1s timer from
  `YLPPlaybackClock.currentTime` + `MPNowPlayingInfoCenter.playbackRate` +
  `AVAudioSession.outputLatency`.
- **Native pipeline** — set by `YLPLogNativeLyricsPipeline` (in `Tweak.xm`) when a
  `NowPlayingPremiumScene` loads, via `setNativeLyricsServiceClass:lyricsDataSourceClass:`.
- **Crash preventions** — recorded by the hooks in `Tweak+CrashFix.xm` via
  `recordCrashPreventionWithClass:selector:reason:`.

Posts `kYLPDiagnosticsChangedNotification` on the main thread whenever the snapshot
changes. The settings panel observes this and refreshes in-place.

Thread-safe via a serial dispatch queue. Crash-prevention events capped at 50 (newest
first) to avoid unbounded growth.

#### Label-reuse fix

Diagnostic labels are now created **ONCE** in `buildControls` and stored as stable
`@property` references. In `cellForRowAtIndexPath:`, these labels are assigned as
`cell.accessoryView`. `refreshDiagnostics` sets `.text` directly on these stable labels.
**No `reloadData` is needed** — the table view doesn't re-query its data source.

#### Live polling + notification-driven updates

Two update mechanisms:
1. **1-second `NSTimer`** — fires `refreshDiagnostics` while the panel is visible (started
   on `viewWillAppear`, stopped on `viewDidDisappear`). Polls `YLPDiagnostics.refreshClockInfo`
   for live playback position.
2. **`kYLPDiagnosticsChangedNotification` observer** — refreshes immediately when any
   diagnostic state changes (lyrics resolve, track changes, mode changes, crash prevented,
   native pipeline discovered). No 1s wait.

Both update labels in-place — no `reloadData`, no cell-requeue, no layout churn.

#### Expanded to 10 diagnostic rows

| Row | Label | Source | Example value |
|-----|-------|--------|---------------|
| 0 | Track | `MPNowPlayingInfoCenter.title` | `Havana (feat. Young Thug)` |
| 1 | Artist | `MPNowPlayingInfoCenter.artist` | `Camila Cabello, Young Thug` |
| 2 | Lyrics source | `YLPResult.source` | `Radiant Lyrics / Apple` |
| 3 | Sync type | `YLPResult.syncType` | `Synced` / `Manual` |
| 4 | Lines loaded | `YLPResult.lines.count` | `35 lines` |
| 5 | Word sync available | `YLPLine.hasWords` | `Yes` / `No` |
| 6 | Position | `YLPPlaybackClock.currentTime` | `1:23` |
| 7 | Clock source | `YLPPlaybackClock.source` | `MediaController` / `NowPlaying` / `None` |
| 8 | Native pipeline | `YLPDiagnostics` (from Tweak.xm) | `LyricsService + LyricsDataSource` |
| 9 | Crash preventions | `YLPDiagnostics.crashPreventions` | `3 prevented` (orange) / `None` |

The native pipeline row shortens Swift-mangled class names for display (e.g.
`_TtC4WiMP13LyricsService` → `LyricsService`).

## Files changed

- **New: `Tweak+CrashFix.xm`** — hooks `MediaController.timeElapsed`/`isPlaying` and
  `LocalMediaController.timeElapsed`/`isPlaying` with nil-safe wrappers + crash-prevention
  event recording.
- **New: `YLPDiagnostics.h/m`** — shared diagnostics singleton with `YLPDiagnosticSnapshot`
  (value object) and `YLPCrashPreventionEvent`. Thread-safe via serial dispatch queue.
- **Updated: `Tweak.xm`** — `YLPLogNativeLyricsPipeline` now calls
  `[YLPDiagnostics.shared setNativeLyricsServiceClass:lyricsDataSourceClass:]` instead of
  the non-existent `YLPController` method. Constructor initializes `[YLPDiagnostics shared]`.
- **Updated: `YLPSettingsViewController.m`** — complete diagnostics rewrite: label-reuse
  fix, 1s live polling timer, `kYLPDiagnosticsChangedNotification` observer, reads from
  `YLPDiagnostics.shared.currentSnapshot`, expanded to 10 rows.
- **Updated: `Makefile`** — added `Tweak+CrashFix.xm` and `YLPDiagnostics.m`.
- **Updated: `control`** — version → 10.2.7; description updated.
- **Updated: `README.md`** — version → 10.2.7; version history table updated.

## Not changed (deliberately)

- `YLPPlaybackClock.m`'s existing nil-existential guard remains as belt-and-suspenders
  (it avoids the method call entirely when the existential is empty, which is slightly
  faster than going through the hook).
- The Swift bridge, karaoke overlay, fetcher, and all other hooks are unchanged.
- arm64-only build target (no arm64e slice) — unchanged.
