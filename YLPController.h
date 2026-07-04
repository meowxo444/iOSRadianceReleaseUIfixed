// YLPController.h — track detection, cache, and orchestration.
//
// Replaces the userscript's TidalIntegration. Detects the current track via
// real signals (PlayerScene track-change hook + MPNowPlayingInfoCenter poll),
// applies the userscript's metadata-cleaning guards, runs the fetch waterfall
// off the main thread with abort-on-change, caches results, and exposes the
// current track's lines to the LyricsScene hook for injection.

#import <Foundation/Foundation.h>
#import "YLPModel.h"

NS_ASSUME_NONNULL_BEGIN

extern NSString *const kYLPLyricsReadyNotification;   // posted (main thread) when lines for current track resolve/clear
extern NSString *const kYLPCurrentTrackChangedNotification;  // posted (main thread) when track changes, before new lyrics are fetched

/// Lightweight diagnostic snapshot — read by the settings panel's Diagnostics section.
/// Updated whenever the track changes or lyrics resolve. All fields are main-thread-safe.
@interface YLPDiagnosticInfo : NSObject
@property (nonatomic, copy)   NSString *trackTitle;       // from MPNowPlayingInfoCenter
@property (nonatomic, copy)   NSString *trackArtist;      // from MPNowPlayingInfoCenter
@property (nonatomic, copy)   NSString *trackAlbum;       // from MPNowPlayingInfoCenter
@property (nonatomic, copy)   NSString *lyricsSource;     // from YLPResult.source
@property (nonatomic, assign) NSInteger lyricsLineCount;  // from YLPResult.lines.count
@property (nonatomic, copy)   NSString *lyricsSyncType;   // "synced" / "unsynced" / "(none)"
@property (nonatomic, copy)   NSString *nativePipelineService;     // TIDAL's native LyricsService class name
@property (nonatomic, copy)   NSString *nativePipelineDataSource;  // TIDAL's native LyricsDataSource class name
@property (nonatomic, copy)   NSString *playbackClockSource;       // "MediaController" / "NowPlaying" / "none"
@property (nonatomic, assign) double playbackPosition;    // current elapsed time (seconds)
@property (nonatomic, assign) double playbackDuration;    // track duration (seconds)
@property (nonatomic, copy)   NSString *cacheKey;         // the controller's current cache key
@end

@interface YLPController : NSObject
+ (instancetype)shared;

/// Start MPNowPlayingInfoCenter polling.
- (void)start;

/// Feed a candidate track object (from a PlayerScene/PlayQueue hook). Extracts
/// metadata best-effort; if unusable it falls back to MPNowPlayingInfoCenter.
- (void)observeTrackObject:(nullable id)trackObject;

/// Re-evaluate the current track from MPNowPlayingInfoCenter (poll/notification).
- (void)refreshFromNowPlaying;

/// Lines for the currently playing track, or nil if none fetched yet.
- (nullable YLPResult *)currentLines;

/// Whether we currently have external lines for the playing track.
- (BOOL)hasLinesForCurrentTrack;

/// Snapshot of live diagnostic data for the settings panel. Always returns a non-nil
/// object (fields may be empty strings if no data is available yet).
- (YLPDiagnosticInfo *)diagnosticInfo;

/// Update the native-pipeline diagnostic fields. Called by YLPLogNativeLyricsPipeline
/// in Tweak.xm when a NowPlayingPremiumScene loads.
- (void)setNativePipelineService:(nullable NSString *)svc
                     dataSource:(nullable NSString *)ds;

/// Update the playback-clock diagnostic fields. Called by YLPPlaybackClock when it
/// resyncs (so the settings panel shows the live clock source + position).
- (void)setPlaybackClockSource:(nullable NSString *)src
                      position:(double)pos
                      duration:(double)dur;
@end

NS_ASSUME_NONNULL_END
