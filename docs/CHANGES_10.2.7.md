# 10.2.7 — Settings redesign (dark card-based UI)

Complete visual redesign of the YouLy+ settings panel to match the reference screenshot
provided by the user. The old design used standard iOS grouped table view styling with
segmented controls; the new design uses a dark card-based layout with checkbox-style radio
selection, matching the aesthetic of modern music-app settings panels.

## Visual changes

### Color scheme
- **Background:** Pure black (`#000000`) — matches iOS Dark Mode
- **Cards:** Dark gray (`#1C1C1E`) — subtle elevation against the black background
- **Separators:** `#3A3A3C` — thin lines between rows within a card
- **Section headers:** Medium gray (`#8E8E93`), uppercase, 12pt semibold
- **Primary text:** White (`#FFFFFF`), 17pt for titles, 16pt for value rows
- **Secondary text:** Medium gray (`#8E8E93`), 13pt for subtitles
- **Accent:** TIDAL blue (`#1E90FF`-ish) for checkboxes, slider track, toggle on-state

### Section layout (6 sections, top to bottom)

1. **KARAOKE MODE** (4 rows) — Word / Syllable / Line / Off
   - Each row has a title + subtitle description
   - Checkbox-style radio: filled circle with checkmark (selected) or empty circle outline (unselected)
   - Tapping a row selects it and updates the mode immediately

2. **LYRICS PROVIDER** (4 rows) — Automatic / LyricsPlus (KPoe) / Radiant / LRCLIB
   - Same checkbox-style radio as Karaoke Mode
   - Each row has a subtitle describing the provider's characteristics
   - Tapping a row selects it and triggers an immediate re-fetch

3. **SYNC OFFSET** (2 rows)
   - Row 0: "Offset" label + slider (-2.0s to +2.0s) + live value label (`+0.30s`)
   - Row 1: "Reset to 0.00s" — centered blue text, tappable to reset

4. **NOW PLAYING** (7 rows) — live diagnostics
   - Track: current track title from `MPNowPlayingInfoCenter`
   - Artist: current track artist
   - Source: current lyrics source (e.g. "Radiant Lyrics / Apple") with a green status dot
   - Lines: number of lyrics lines loaded
   - Clock: playback clock source ("MediaController" / "NowPlaying" / "None")
   - Word sync: Yes/No — whether word-by-word timing is available
   - Crash prevents: count of crash-prevention events (orange if > 0)
   - All values update live: 1s polling timer + `kYLPDiagnosticsChangedNotification`

5. **INTERFACE** (1 row)
   - "Floating mode button" + toggle switch (on/off)
   - Persisted to `NSUserDefaults.floatingModeButton` (new key in v10.2.7)

6. **ABOUT** (3 rows)
   - Version: `10.2.7 (build 7555)`
   - TIDAL build: `2.148.2 (7555)`
   - Providers: `KPoe ✅ · LRCLIB ✅ · Radiant ✅`

### Cell styling details

- **Radio cells:** `UITableViewCellStyleSubtitle` — title (white, 17pt) + subtitle (gray, 13pt) + checkbox accessory (24×24pt circle)
- **Value cells:** `UITableViewCellStyleValue1` — label (white, 16pt) + value (white, 14pt monospaced)
- **Slider cell:** Custom layout — label + `UISlider` (blue track) + value label (64pt wide, right-aligned)
- **Toggle cell:** Label + `UISwitch` (blue on-state)
- **Action cell:** Centered blue text (17pt medium) — used for "Reset to 0.00s"

### Navigation bar
- Black background (`UIBarStyleBlack`)
- Blue tint color (matching the accent)
- Title: "YouLy+" (not large title — standard inline title)

## New features

### Floating mode button toggle
New `NSUserDefaults` key `floatingModeButton` (default: YES). When set to NO, the floating
mode button on the lyrics view will not be added. The `YLPModeButton` class can check this
key in its `addToView:` method and bail out if disabled. (This is a forward-compatible
change — the mode button code itself doesn't need modification until a future version
implements the check.)

## Files changed

- **`YLPSettingsViewController.h`** — updated header comment for v10.2.7
- **`YLPSettingsViewController.m`** — complete rewrite: new color palette, checkbox-style
  radio cells, slider cell, toggle cell, 6-section layout, custom header/footer views,
  `registerCells` method, cell-style-aware dequeue
- **`Tweak.xm`** — header comment + constructor log updated for v10.2.7
- **`control`** — version → 10.2.7
- **`README.md`** — version → 10.2.7
- **`docs/CHANGES_10.2.7.md`** — this changelog

## Not changed (deliberately)

- `YLPDiagnostics.h/m` — the diagnostics singleton from v10.2.6 is unchanged; the settings
  panel reads from it exactly as before, just with a new visual presentation
- `Tweak+CrashFix.xm` — the crash-fix hooks from v10.2.6 are unchanged
- The Swift bridge, karaoke overlay, playback clock, fetcher, and all other hooks are unchanged
- arm64-only build target (no arm64e slice) — unchanged
