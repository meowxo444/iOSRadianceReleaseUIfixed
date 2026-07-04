// YLPDiagnostics.m — shared live diagnostics state implementation.

#import "YLPDiagnostics.h"
#import "YLPController.h"
#import "YLPModel.h"
#import "YLPModel+Words.h"
#import "YLPModeButton.h"
#import "YLPPlaybackClock.h"
#import <MediaPlayer/MediaPlayer.h>
#import <AVFoundation/AVFoundation.h>

NSString *const kYLPDiagnosticsChangedNotification = @"YLPDiagnosticsChangedNotification";

#pragma mark - YLPCrashPreventionEvent

@implementation YLPCrashPreventionEvent
+ (instancetype)eventWithClass:(NSString *)cls selector:(NSString *)sel reason:(NSString *)reason {
    YLPCrashPreventionEvent *e = [YLPCrashPreventionEvent new];
    e.className = cls ?: @"";
    e.selector = sel ?: @"";
    e.reason = reason ?: @"";
    e.timestamp = [NSDate date];
    return e;
}
- (NSString *)description {
    return [NSString stringWithFormat:@"[%@] %@.%@ — %@", self.timestamp, self.className, self.selector, self.reason];
}
@end

#pragma mark - YLPDiagnosticSnapshot

@implementation YLPDiagnosticSnapshot
@end

#pragma mark - YLPDiagnostics

@interface YLPDiagnostics ()
@property (nonatomic, strong) NSMutableArray<YLPCrashPreventionEvent *> *crashPreventions;
@property (nonatomic, strong) YLPDiagnosticSnapshot *snapshot;
@property (nonatomic, strong) dispatch_queue_t queue;  // serial queue for thread safety
@end

@implementation YLPDiagnostics

+ (instancetype)shared {
    static YLPDiagnostics *inst; static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [self new]; });
    return inst;
}

- (instancetype)init {
    if ((self = [super init])) {
        _crashPreventions = [NSMutableArray array];
        _snapshot = [YLPDiagnosticSnapshot new];
        _queue = dispatch_queue_create("com.youlyplus.diagnostics", DISPATCH_QUEUE_SERIAL);
        // Listen for lyrics + track-change notifications
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(lyricsReady)
                                                     name:kYLPLyricsReadyNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(trackChanged)
                                                     name:kYLPCurrentTrackChangedNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(modeChanged)
                                                     name:kYLPModeChangedNotification object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Notification handlers

- (void)lyricsReady { [self refreshFromController]; }
- (void)trackChanged { [self refreshFromController]; }
- (void)modeChanged { [self refreshFromController]; }

#pragma mark - State updates

- (void)refreshFromController {
    dispatch_async(self.queue, ^{
        YLPController *ctrl = [YLPController shared];
        YLPResult *result = [ctrl currentLines];
        NSDictionary *np = [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo ?: @{};

        YLPDiagnosticSnapshot *s = self.snapshot;
        s.trackTitle  = np[MPMediaItemPropertyTitle]  ?: @"(no track)";
        s.trackArtist = np[MPMediaItemPropertyArtist] ?: @"(no artist)";
        s.trackAlbum  = np[MPMediaItemPropertyAlbumTitle] ?: @"";
        NSNumber *dur = np[MPMediaItemPropertyPlaybackDuration];
        s.trackDuration = dur ? dur.doubleValue : 0;
        s.trackIsrc = nil;  // not available from MPNowPlayingInfoCenter

        s.lyricsSource = result.source ?: @"(no lyrics resolved)";
        s.lyricsLineCount = (NSInteger)result.lines.count;
        s.lyricsIsSynced = (result.syncType == YLPSyncTypeSynced);
        s.lyricsHasWords = NO;
        s.lyricsFirstLine = result.lines.firstObject.text ?: @"";
        for (YLPLine *l in result.lines) {
            if ([l respondsToSelector:@selector(hasWords)] && [l hasWords]) {
                s.lyricsHasWords = YES;
                break;
            }
        }

        // Mode
        switch (YLPCurrentMode()) {
            case YLPLyricsModeWord:     s.karaokeMode = @"Word"; break;
            case YLPLyricsModeSyllable: s.karaokeMode = @"Syllable"; break;
            case YLPLyricsModeLine:     s.karaokeMode = @"Line"; break;
            case YLPLyricsModeOff:      s.karaokeMode = @"Off"; break;
        }

        [self postChanged];
    });
}

- (void)refreshClockInfo {
    dispatch_async(self.queue, ^{
        YLPDiagnosticSnapshot *s = self.snapshot;
        YLPPlaybackClock *clock = [YLPPlaybackClock shared];

        s.playbackPosition = [clock currentTime];
        switch (clock.source) {
            case YLPClockMediaController: s.clockSource = @"MediaController"; break;
            case YLPClockNowPlaying:      s.clockSource = @"NowPlaying"; break;
            case YLPClockNone:            s.clockSource = @"None"; break;
        }

        // Read rate + latency from the clock's internal state via KVC (safe — the
        // properties are read-only and don't throw).
        @try {
            // The clock doesn't expose rate/latency as public properties, but we can
            // read them indirectly: rate comes from MPNowPlayingInfoCenter, latency
            // from AVAudioSession.
            NSDictionary *np = [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo ?: @{};
            NSNumber *rateN = np[MPNowPlayingInfoPropertyPlaybackRate];
            s.clockRate = rateN ? rateN.doubleValue : 0;
            NSTimeInterval lat = [AVAudioSession sharedInstance].outputLatency;
            s.outputLatency = (isfinite(lat) && lat > 0 && lat < 1.0) ? lat : 0;
        } @catch (__unused NSException *e) {
            s.clockRate = 0;
            s.outputLatency = 0;
        }

        [self postChanged];
    });
}

- (void)setNativeLyricsServiceClass:(NSString *)cls lyricsDataSourceClass:(NSString *)dsCls {
    dispatch_async(self.queue, ^{
        self.snapshot.nativeLyricsServiceClass = cls;
        self.snapshot.nativeLyricsDataSourceClass = dsCls;
        [self postChanged];
    });
}

- (void)recordCrashPreventionWithClass:(NSString *)cls selector:(NSString *)sel reason:(NSString *)reason {
    dispatch_async(self.queue, ^{
        YLPCrashPreventionEvent *e = [YLPCrashPreventionEvent eventWithClass:cls selector:sel reason:reason];
        [self.crashPreventions insertObject:e atIndex:0];  // newest first
        // Cap at 50 events to avoid unbounded growth.
        if (self.crashPreventions.count > 50) {
            [self.crashPreventions removeObjectsInRange:NSMakeRange(50, self.crashPreventions.count - 50)];
        }
        self.snapshot.crashPreventions = [self.crashPreventions copy];
        self.snapshot.crashPreventionCount = (NSInteger)self.crashPreventions.count;
        [self postChanged];
    });
}

#pragma mark - Snapshot retrieval

- (YLPDiagnosticSnapshot *)currentSnapshot {
    __block YLPDiagnosticSnapshot *snap;
    dispatch_sync(self.queue, ^{ snap = self.snapshot; });
    return snap;
}

#pragma mark - Notification posting

- (void)postChanged {
    // Post on the main thread so the settings panel can update UIKit safely.
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:kYLPDiagnosticsChangedNotification object:nil];
    });
}

@end
