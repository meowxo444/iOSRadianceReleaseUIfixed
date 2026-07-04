// YLPDiagnostics.h — shared live diagnostics state for the settings panel.
//
// The settings panel's Diagnostics section needs live values from across the tweak:
//   - Current track title + artist (from YLPController / MPNowPlayingInfoCenter)
//   - Current lyrics source (from YLPController.currentLines.source)
//   - Current lyrics line count + sync type
//   - Current playback position + clock source
//   - Native lyrics pipeline status (lyricsService / lyricsDataSource class names)
//   - Current karaoke mode + sweep state
//   - Crash-prevention log (last nil-existential interception)
//
// YLPDiagnostics is a singleton that accumulates this state from multiple sources:
//   - YLPController posts kYLPLyricsReadyNotification / kYLPCurrentTrackChangedNotification
//   - YLPLogNativeLyricsPipeline (in Tweak.xm) calls -setNativePipelineInfo:
//   - The crash-fix hooks (Tweak+CrashFix.xm) call -recordCrashPrevention:
//   - The settings panel polls -currentSnapshot for display
//
// The settings panel registers as an observer and refreshes its cells when the
// snapshot changes. This gives the user real-time visibility into what the tweak
// is doing — which provider resolved, what native pipeline TIDAL wired up, how
// many crash-preventions happened, etc.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// A single crash-prevention event (nil-existential intercepted by the crash-fix hooks).
@interface YLPCrashPreventionEvent : NSObject
@property (nonatomic, copy) NSString *className;   // e.g. "MediaController" or "LocalMediaController"
@property (nonatomic, copy) NSString *selector;    // e.g. "timeElapsed" or "isPlaying"
@property (nonatomic, copy) NSString *reason;      // e.g. "nil delegate existential" or "nil __boombox"
@property (nonatomic, strong) NSDate *timestamp;
+ (instancetype)eventWithClass:(NSString *)cls selector:(NSString *)sel reason:(NSString *)reason;
@end

/// A point-in-time snapshot of the tweak's diagnostic state.
@interface YLPDiagnosticSnapshot : NSObject
// Track info
@property (nonatomic, copy) NSString *trackTitle;
@property (nonatomic, copy) NSString *trackArtist;
@property (nonatomic, copy) NSString *trackAlbum;
@property (nonatomic, assign) double trackDuration;     // seconds, 0 if unknown
@property (nonatomic, copy, nullable) NSString *trackIsrc;

// Lyrics info
@property (nonatomic, copy, nullable) NSString *lyricsSource;      // e.g. "LyricsPlus (KPoe)"
@property (nonatomic, assign) NSInteger lyricsLineCount;
@property (nonatomic, assign) BOOL lyricsIsSynced;                  // YES = time-synced, NO = manual
@property (nonatomic, assign) BOOL lyricsHasWords;                  // YES = word-by-word data available
@property (nonatomic, copy, nullable) NSString *lyricsFirstLine;    // first line text (for verification)

// Playback clock info
@property (nonatomic, assign) double playbackPosition;   // seconds
@property (nonatomic, copy) NSString *clockSource;       // "MediaController" / "NowPlaying" / "None"
@property (nonatomic, assign) double clockRate;          // 0 = paused, 1 = playing
@property (nonatomic, assign) double outputLatency;      // seconds

// Karaoke info
@property (nonatomic, copy) NSString *karaokeMode;       // "Word" / "Syllable" / "Line" / "Off"
@property (nonatomic, assign) NSInteger karaokeActiveLine;  // -1 if not sweeping
@property (nonatomic, assign) BOOL karaokeLoopRunning;

// Native pipeline info
@property (nonatomic, copy, nullable) NSString *nativeLyricsServiceClass;     // e.g. "_TtC4WiMP13LyricsService"
@property (nonatomic, copy, nullable) NSString *nativeLyricsDataSourceClass;  // e.g. "_TtC4WiMP17LyricsDataSource"

// Crash prevention
@property (nonatomic, strong) NSArray<YLPCrashPreventionEvent *> *crashPreventions;
@property (nonatomic, assign) NSInteger crashPreventionCount;
@end

/// Singleton that accumulates diagnostic state from across the tweak.
@interface YLPDiagnostics : NSObject

+ (instancetype)shared;

/// Update track + lyrics info from the controller + now-playing center.
/// Called on kYLPLyricsReadyNotification and kYLPCurrentTrackChangedNotification.
- (void)refreshFromController;

/// Update playback-clock info. Called by the settings panel on a 1s timer while visible.
- (void)refreshClockInfo;

/// Set the native-pipeline info (called by YLPLogNativeLyricsPipeline in Tweak.xm).
- (void)setNativeLyricsServiceClass:(nullable NSString *)cls
                lyricsDataSourceClass:(nullable NSString *)dsCls;

/// Record a crash-prevention event (called by the hooks in Tweak+CrashFix.xm).
- (void)recordCrashPreventionWithClass:(NSString *)cls
                             selector:(NSString *)sel
                               reason:(NSString *)reason;

/// Get the current snapshot. The snapshot is a value object — safe to read from any thread.
- (YLPDiagnosticSnapshot *)currentSnapshot;

/// Posted on the main thread whenever the snapshot changes. The settings panel observes
/// this and refreshes its cells.
extern NSString *const kYLPDiagnosticsChangedNotification;

@end

NS_ASSUME_NONNULL_END
