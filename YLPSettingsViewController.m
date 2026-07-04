// YLPSettingsViewController.m — the YouLy+ settings panel implementation (v10.2.7 redesign).
//
// v10.2.7 — complete visual redesign to match the reference screenshot:
//   - Pure black background (#000000), dark gray rounded cards (#1C1C1E)
//   - Uppercase section headers in medium gray (#8E8E93)
//   - Checkbox-style radio selection for lyrics mode + provider (replaces segmented controls)
//   - Slider with live value label for sync offset
//   - Toggle switch for floating mode button
//   - "Now Playing" diagnostics section with live values (Source, Lines, Clock, etc.)
//   - TIDAL blue accent (#1E90FF) for selected checkboxes, slider, toggles
//
// All settings persist to NSUserDefaults suite "com.aspiro.TIDAL.youlyplus" — the same
// suite YLPFetcher (preferredSource), YLPPlaybackClock (syncOffset), and YLPModeButton
// (lyricsMode) already read from.

#import "YLPSettingsViewController.h"
#import "YLPController.h"
#import "YLPModel.h"
#import "YLPModeButton.h"
#import "YLPDiagnostics.h"
#import <MediaPlayer/MediaPlayer.h>

// ─── Color palette (matching the reference screenshot) ───────────────────────
static UIColor *const kColorBg          = ^{ return [UIColor colorWithRed:0.0 green:0.0 blue:0.0 alpha:1.0]; }();
static UIColor *const kColorCard        = ^{ return [UIColor colorWithRed:0.11 green:0.11 blue:0.12 alpha:1.0]; }();  // #1C1C1E
static UIColor *const kColorSeparator   = ^{ return [UIColor colorWithRed:0.23 green:0.23 blue:0.24 alpha:1.0]; }();  // #3A3A3C
static UIColor *const kColorHeaderGray  = ^{ return [UIColor colorWithRed:0.56 green:0.56 blue:0.58 alpha:1.0]; }();  // #8E8E93
static UIColor *const kColorPrimaryText = [UIColor whiteColor];
static UIColor *const kColorSecondary   = ^{ return [UIColor colorWithRed:0.56 green:0.56 blue:0.58 alpha:1.0]; }();
static UIColor *const kColorAccent      = ^{ return [UIColor colorWithRed:0.12 green:0.56 blue:1.0 alpha:1.0]; }();  // TIDAL blue
static UIColor *const kColorAccentTeal  = ^{ return [UIColor colorWithRed:0.0 green:0.75 blue:0.65 alpha:1.0]; }();  // #00BFA5 (alt)
static UIColor *const kColorGreenDot    = ^{ return [UIColor colorWithRed:0.30 green:0.85 blue:0.40 alpha:1.0]; }();
static UIColor *const kColorOrange      = [UIColor systemOrangeColor];

// ─── Constants ────────────────────────────────────────────────────────────────
static NSString *const kSuite         = @"com.aspiro.TIDAL.youlyplus";
static NSString *const kModeKey       = @"lyricsMode";
static NSString *const kSyncOffsetKey = @"syncOffset";
static NSString *const kSourceKey     = @"preferredSource";
static NSString *const kFloatingBtnKey = @"floatingModeButton";  // new in v10.2.7

// ─── Section layout ──────────────────────────────────────────────────────────
typedef NS_ENUM(NSInteger, YLPSection) {
    kSectionKaraokeMode   = 0,   // 4 rows: Word, Syllable, Line, Off (radio checkboxes)
    kSectionLyricsProvider = 1,  // 4 rows: Automatic, KPoe, Radiant, LRCLIB (radio checkboxes)
    kSectionSyncOffset    = 2,   // 2 rows: Offset slider, Reset button
    kSectionNowPlaying    = 3,   // 6 rows: Track, Artist, Source, Lines, Clock, Word sync
    kSectionInterface     = 4,   // 1 row: Floating mode button toggle
    kSectionAbout         = 5,   // 3 rows: version, TIDAL build, crash preventions
    kSectionCount         = 6,
};

// ─── Cell reuse identifiers ──────────────────────────────────────────────────
static NSString *const kCellRadio    = @"ylp_radio";     // checkbox + label + subtitle
static NSString *const kCellSlider   = @"ylp_slider";    // label + slider + value
static NSString *const kCellToggle   = @"ylp_toggle";    // label + toggle switch
static NSString *const kCellValue    = @"ylp_value";     // label + value label
static NSString *const kCellAction   = @"ylp_action";    // tappable label (e.g. Reset)
static NSString *const kCellPlain    = @"ylp_plain";     // label only (about section)

// ─── Radio option definitions ────────────────────────────────────────────────
typedef struct {
    NSString *title;
    NSString *subtitle;
} YLPRadioOption;

static YLPRadioOption kKaraokeOptions[] = {
    { .title = @"Word",      .subtitle = @"Highlight sweeps word by word" },
    { .title = @"Syllable",  .subtitle = @"Finest sweep, syllable by syllable" },
    { .title = @"Line",      .subtitle = @"Whole-line highlight (native)" },
    { .title = @"Off",       .subtitle = @"Hide external lyrics overlay" },
};

static YLPRadioOption kProviderOptions[] = {
    { .title = @"Automatic",        .subtitle = @"Best match across every source" },
    { .title = @"LyricsPlus (KPoe)", .subtitle = @"Word-timed karaoke when available" },
    { .title = @"Radiant",           .subtitle = @"Word-timed, large catalogue" },
    { .title = @"LRCLIB",            .subtitle = @"Fast, community line-sync" },
};

// ─── View controller ─────────────────────────────────────────────────────────
@interface YLPSettingsViewController ()
// Radio state
@property (nonatomic, assign) NSInteger selectedModeIndex;
@property (nonatomic, assign) NSInteger selectedProviderIndex;
// Slider
@property (nonatomic, strong) UISlider *offsetSlider;
@property (nonatomic, strong) UILabel *offsetValueLabel;
// Toggle
@property (nonatomic, strong) UISwitch *floatingBtnToggle;
// Diagnostic value labels (stable, updated in-place)
@property (nonatomic, strong) UILabel *diagTrackLabel;
@property (nonatomic, strong) UILabel *diagArtistLabel;
@property (nonatomic, strong) UILabel *diagSourceLabel;
@property (nonatomic, strong) UILabel *diagLinesLabel;
@property (nonatomic, strong) UILabel *diagClockLabel;
@property (nonatomic, strong) UILabel *diagWordSyncLabel;
@property (nonatomic, strong) UILabel *diagCrashLabel;
@property (nonatomic, strong) UIView  *diagSourceDot;  // green status dot
// Timer
@property (nonatomic, weak) NSTimer *diagTimer;
@end

@implementation YLPSettingsViewController

+ (instancetype)controller {
    return [[YLPSettingsViewController alloc] initWithStyle:UITableViewStyleGrouped];
}

- (instancetype)initWithStyle:(UITableViewStyle)style {
    return [super initWithStyle:UITableViewStyleGrouped];
}

#pragma mark - Lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"YouLy+";

    // Pure black background
    self.view.backgroundColor = kColorBg;
    self.tableView.backgroundColor = kColorBg;
    self.tableView.separatorColor = kColorSeparator;
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 16, 0, 0);
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 56;
    // Remove the top padding above the first section
    if (@available(iOS 15.0, *)) {
        self.tableView.sectionHeaderTopPadding = 0;
    }

    [self loadState];
    [self buildControls];
    [self registerCells];
    [self refreshDiagnostics];

    // Live diagnostics observer
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onDiagChanged)
                                                 name:kYLPDiagnosticsChangedNotification
                                               object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // Force dark-mode appearance
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
    self.navigationController.navigationBar.tintColor = kColorAccent;

    [self refreshDiagnostics];
    [self startDiagTimer];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self stopDiagTimer];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopDiagTimer];
}

#pragma mark - State loading

- (void)loadState {
    self.selectedModeIndex = YLPCurrentMode();

    NSString *src = [[NSUserDefaults alloc] initWithSuiteName:kSuite] stringForKey:kSourceKey];
    NSInteger pIdx = 0;
    if ([src isEqualToString:@"kpoe"])         pIdx = 1;
    else if ([src isEqualToString:@"radiant"]) pIdx = 2;
    else if ([src isEqualToString:@"lrclib"])  pIdx = 3;
    self.selectedProviderIndex = pIdx;
}

- (void)registerCells {
    // Register cells with appropriate styles. The radio cell needs subtitle style for
    // the description text below the title. The value/action/plain cells use value1 style.
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:kCellRadio];
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:kCellSlider];
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:kCellToggle];
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:kCellValue];
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:kCellAction];
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:kCellPlain];
}

// Override cell creation to use the subtitle style for radio cells (so detailTextLabel works).
// The default dequeueReusableCellWithIdentifier:forIndexPath: creates cells with Default style
// which have no detailTextLabel. We need to pre-create cells with the right style.
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    NSString *reuse = nil;
    UITableViewCellStyle style = UITableViewCellStyleDefault;
    switch (ip.section) {
        case kSectionKaraokeMode:
        case kSectionLyricsProvider:
            reuse = kCellRadio;
            style = UITableViewCellStyleSubtitle;
            break;
        case kSectionSyncOffset:
            reuse = (ip.row == 0) ? kCellSlider : kCellAction;
            style = UITableViewCellStyleDefault;
            break;
        case kSectionNowPlaying:
            reuse = kCellValue;
            style = UITableViewCellStyleValue1;
            break;
        case kSectionInterface:
            reuse = kCellToggle;
            style = UITableViewCellStyleDefault;
            break;
        case kSectionAbout:
            reuse = kCellPlain;
            style = UITableViewCellStyleValue1;
            break;
    }
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:reuse];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:style reuseIdentifier:reuse];
    }
    // Reset cell content before re-populating
    cell.textLabel.text = nil;
    cell.detailTextLabel.text = nil;
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.imageView.image = nil;
    [cell.contentView.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];

    return [self configureCell:cell forIndexPath:ip];
}

- (UITableViewCell *)configureCell:(UITableViewCell *)cell forIndexPath:(NSIndexPath *)ip {
    switch (ip.section) {
        // ─── KARAOKE MODE — radio checkboxes ───
        case kSectionKaraokeMode: {
            [self configureRadioCell:cell
                              option:kKaraokeOptions[ip.row]
                           selected:(ip.row == self.selectedModeIndex)
                              color:kColorAccent];
            return cell;
        }
        // ─── LYRICS PROVIDER — radio checkboxes ───
        case kSectionLyricsProvider: {
            [self configureRadioCell:cell
                              option:kProviderOptions[ip.row]
                           selected:(ip.row == self.selectedProviderIndex)
                              color:kColorAccent];
            return cell;
        }
        // ─── SYNC OFFSET — slider + reset ───
        case kSectionSyncOffset: {
            if (ip.row == 0) {
                [self configureSliderCell:cell];
                return cell;
            } else {
                cell.textLabel.text = @"Reset to 0.00s";
                cell.textLabel.textColor = kColorAccent;
                cell.textLabel.textAlignment = NSTextAlignmentCenter;
                cell.textLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
                cell.selectionStyle = UITableViewCellSelectionStyleDefault;
                cell.backgroundColor = kColorCard;
                return cell;
            }
        }
        // ─── NOW PLAYING — live diagnostics ───
        case kSectionNowPlaying: {
            cell.backgroundColor = kColorCard;
            cell.textLabel.textColor = kColorPrimaryText;
            cell.textLabel.font = [UIFont systemFontOfSize:16];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;

            switch (ip.row) {
                case 0: // Track
                    cell.textLabel.text = @"Track";
                    cell.accessoryView = self.diagTrackLabel;
                    break;
                case 1: // Artist
                    cell.textLabel.text = @"Artist";
                    cell.accessoryView = self.diagArtistLabel;
                    break;
                case 2: // Source
                    cell.textLabel.text = @"Source";
                    {
                        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.diagSourceDot, self.diagSourceLabel]];
                        stack.axis = UILayoutConstraintAxisHorizontal;
                        stack.spacing = 6;
                        stack.alignment = UIStackViewAlignmentCenter;
                        cell.accessoryView = stack;
                    }
                    break;
                case 3: // Lines
                    cell.textLabel.text = @"Lines";
                    cell.accessoryView = self.diagLinesLabel;
                    break;
                case 4: // Clock
                    cell.textLabel.text = @"Clock";
                    cell.accessoryView = self.diagClockLabel;
                    break;
                case 5: // Word sync
                    cell.textLabel.text = @"Word sync";
                    cell.accessoryView = self.diagWordSyncLabel;
                    break;
                case 6: // Crash preventions
                    cell.textLabel.text = @"Crash prevents";
                    cell.accessoryView = self.diagCrashLabel;
                    break;
            }
            return cell;
        }
        // ─── INTERFACE — toggle ───
        case kSectionInterface: {
            cell.backgroundColor = kColorCard;
            cell.textLabel.text = @"Floating mode button";
            cell.textLabel.textColor = kColorPrimaryText;
            cell.textLabel.font = [UIFont systemFontOfSize:17];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.accessoryView = self.floatingBtnToggle;
            return cell;
        }
        // ─── ABOUT ───
        case kSectionAbout: {
            cell.backgroundColor = kColorCard;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.textColor = kColorPrimaryText;
            cell.textLabel.font = [UIFont systemFontOfSize:16];
            cell.detailTextLabel.textColor = kColorSecondary;
            cell.detailTextLabel.font = [UIFont systemFontOfSize:14];
            switch (ip.row) {
                case 0:
                    cell.textLabel.text = @"Version";
                    cell.detailTextLabel.text = @"10.2.7 (build 7555)";
                    break;
                case 1:
                    cell.textLabel.text = @"TIDAL build";
                    cell.detailTextLabel.text = @"2.148.2 (7555)";
                    break;
                case 2:
                    cell.textLabel.text = @"Providers";
                    cell.detailTextLabel.text = @"KPoe ✅ · LRCLIB ✅ · Radiant ✅";
                    break;
            }
            return cell;
        }
        default:
            return cell;
    }
}

#pragma mark - Control construction

- (void)buildControls {
    // ─── Sync offset slider ───
    self.offsetSlider = [[UISlider alloc] init];
    self.offsetSlider.minimumValue = -2.0f;
    self.offsetSlider.maximumValue =  2.0f;
    double curOff = [[NSUserDefaults alloc] initWithSuiteName:kSuite] doubleForKey:kSyncOffsetKey];
    self.offsetSlider.value = (float)curOff;
    self.offsetSlider.tintColor = kColorAccent;
    self.offsetSlider.minimumTrackTintColor = kColorAccent;
    [self.offsetSlider addTarget:self action:@selector(offsetSliderChanged:)
                forControlEvents:UIControlEventValueChanged];
    [self.offsetSlider addTarget:self action:@selector(offsetSliderReleased:)
                forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];

    self.offsetValueLabel = [[UILabel alloc] init];
    self.offsetValueLabel.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightMedium];
    self.offsetValueLabel.textColor = kColorPrimaryText;
    self.offsetValueLabel.textAlignment = NSTextAlignmentRight;
    [self updateOffsetLabel];

    // ─── Floating mode button toggle ───
    self.floatingBtnToggle = [[UISwitch alloc] init];
    self.floatingBtnToggle.onTintColor = kColorAccent;
    BOOL showFloating = [[NSUserDefaults alloc] initWithSuiteName:kSuite]
                         boolForKey:kFloatingBtnKey] ?: YES;  // default ON
    self.floatingBtnToggle.on = showFloating;
    [self.floatingBtnToggle addTarget:self action:@selector(floatingToggleChanged:)
                forControlEvents:UIControlEventValueChanged];

    // ─── Diagnostic value labels ───
    self.diagTrackLabel    = [self makeDiagLabel];
    self.diagArtistLabel   = [self makeDiagLabel];
    self.diagSourceLabel   = [self makeDiagLabel];
    self.diagLinesLabel    = [self makeDiagLabel];
    self.diagClockLabel    = [self makeDiagLabel];
    self.diagWordSyncLabel = [self makeDiagLabel];
    self.diagCrashLabel    = [self makeDiagLabel];

    // Green status dot for the Source row
    self.diagSourceDot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 8)];
    self.diagSourceDot.layer.cornerRadius = 4;
    self.diagSourceDot.backgroundColor = kColorGreenDot;
}

- (UILabel *)makeDiagLabel {
    UILabel *l = [[UILabel alloc] init];
    l.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightRegular];
    l.textColor = kColorPrimaryText;
    l.textAlignment = NSTextAlignmentRight;
    l.numberOfLines = 1;
    l.lineBreakMode = NSLineBreakByTruncatingTail;
    l.adjustsFontSizeToFitWidth = YES;
    l.minimumScaleFactor = 0.7;
    return l;
}

- (void)updateOffsetLabel {
    double v = (double)self.offsetSlider.value;
    NSString *sign = v >= 0 ? @"+" : @"";
    self.offsetValueLabel.text = [NSString stringWithFormat:@"%@%.2fs", sign, v];
}

#pragma mark - Actions

- (void)offsetSliderChanged:(UISlider *)s {
    [self updateOffsetLabel];
}

- (void)offsetSliderReleased:(UISlider *)s {
    [[NSUserDefaults alloc] initWithSuiteName:kSuite] setDouble:(double)s.value forKey:kSyncOffsetKey];
}

- (void)floatingToggleChanged:(UISwitch *)s {
    [[NSUserDefaults alloc] initWithSuiteName:kSuite] setBool:s.on forKey:kFloatingBtnKey];
    // The mode button checks this key on next appearance; no notification needed.
}

- (void)resetOffset {
    self.offsetSlider.value = 0.0f;
    [self updateOffsetLabel];
    [[NSUserDefaults alloc] initWithSuiteName:kSuite] setDouble:0.0 forKey:kSyncOffsetKey];
}

#pragma mark - Diagnostics

- (void)onDiagChanged { [self refreshDiagnostics]; }

- (void)startDiagTimer {
    [self stopDiagTimer];
    self.diagTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self
                                                   selector:@selector(refreshDiagnostics)
                                                   userInfo:nil repeats:YES];
    self.diagTimer.tolerance = 0.2;
}

- (void)stopDiagTimer {
    [self.diagTimer invalidate];
    self.diagTimer = nil;
}

- (void)refreshDiagnostics {
    [[YLPDiagnostics shared] refreshClockInfo];
    YLPDiagnosticSnapshot *s = [[YLPDiagnostics shared] currentSnapshot];

    self.diagTrackLabel.text    = s.trackTitle.length  ? s.trackTitle  : @"—";
    self.diagArtistLabel.text   = s.trackArtist.length ? s.trackArtist : @"—";
    self.diagSourceLabel.text   = s.lyricsSource ?: @"—";
    self.diagLinesLabel.text    = s.lyricsLineCount > 0
        ? [NSString stringWithFormat:@"%ld", (long)s.lyricsLineCount]
        : @"0";
    self.diagClockLabel.text    = s.clockSource ?: @"None";
    self.diagWordSyncLabel.text = s.lyricsHasWords ? @"Yes" : @"No";

    if (s.crashPreventionCount > 0) {
        self.diagCrashLabel.text = [NSString stringWithFormat:@"%ld", (long)s.crashPreventionCount];
        self.diagCrashLabel.textColor = kColorOrange;
    } else {
        self.diagCrashLabel.text = @"0";
        self.diagCrashLabel.textColor = kColorSecondary;
    }

    // Show/hide the green source dot
    self.diagSourceDot.hidden = !(s.lyricsSource && s.lyricsSource.length > 0 &&
                                  ![s.lyricsSource containsString:@"no lyrics"]);
}

#pragma mark - Table view data source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv {
    return kSectionCount;
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case kSectionKaraokeMode:    return 4;
        case kSectionLyricsProvider: return 4;
        case kSectionSyncOffset:     return 2;
        case kSectionNowPlaying:     return 7;  // track, artist, source, lines, clock, word sync, crash prevents
        case kSectionInterface:      return 1;
        case kSectionAbout:          return 3;
        default: return 0;
    }
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case kSectionKaraokeMode:    return @"KARAOKE MODE";
        case kSectionLyricsProvider: return @"LYRICS PROVIDER";
        case kSectionSyncOffset:     return @"SYNC OFFSET";
        case kSectionNowPlaying:     return @"NOW PLAYING";
        case kSectionInterface:      return @"INTERFACE";
        case kSectionAbout:          return @"ABOUT";
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)section {
    switch (section) {
        case kSectionNowPlaying:
            return @"Live values from the current playback session. Updated every second.";
        default:
            return nil;
    }
}

#pragma mark - Cell configuration helpers

- (void)configureRadioCell:(UITableViewCell *)cell option:(YLPRadioOption)opt selected:(BOOL)sel color:(UIColor *)color {
    cell.backgroundColor = kColorCard;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.accessoryType = UITableViewCellAccessoryNone;

    // Use a subtitle-style layout: title + subtitle stacked
    cell.textLabel.text = opt.title;
    cell.textLabel.textColor = kColorPrimaryText;
    cell.textLabel.font = [UIFont systemFontOfSize:17];
    cell.detailTextLabel.text = opt.subtitle;
    cell.detailTextLabel.textColor = kColorSecondary;
    cell.detailTextLabel.font = [UIFont systemFontOfSize:13];
    cell.detailTextLabel.numberOfLines = 0;

    // Checkbox accessory: circle outline (unselected) or filled circle with check (selected)
    // We use a UIButton styled as a checkbox for crisp rendering.
    UIButton *cb = [UIButton buttonWithType:UIButtonTypeSystem];
    cb.frame = CGRectMake(0, 0, 24, 24);
    cb.userInteractionEnabled = NO;
    if (sel) {
        // Filled circle with checkmark
        cb.layer.cornerRadius = 12;
        cb.layer.masksToBounds = YES;
        cb.backgroundColor = color;
        [cb setImage:[UIImage systemImageNamed:@"checkmark"] forState:UIControlStateNormal];
        cb.tintColor = [UIColor whiteColor];
    } else {
        // Empty circle outline
        cb.layer.cornerRadius = 12;
        cb.layer.masksToBounds = YES;
        cb.layer.borderWidth = 1.5;
        cb.layer.borderColor = color.CGColor;
        cb.backgroundColor = [UIColor clearColor];
        [cb setImage:nil forState:UIControlStateNormal];
    }
    cell.accessoryView = cb;
}

- (void)configureSliderCell:(UITableViewCell *)cell {
    cell.backgroundColor = kColorCard;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.text = @"Offset";
    cell.textLabel.textColor = kColorPrimaryText;
    cell.textLabel.font = [UIFont systemFontOfSize:16];

    // Stack: slider + value label
    self.offsetSlider.translatesAutoresizingMaskIntoConstraints = NO;
    self.offsetValueLabel.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.offsetSlider, self.offsetValueLabel]];
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.spacing = 12;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.translatesAutoresizingMaskIntoConstraints = NO;

    // Remove any previous stack
    [cell.contentView.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    [cell.contentView addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-16],
        [stack.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:12],
        [stack.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-12],
        [self.offsetValueLabel.widthAnchor constraintEqualToConstant:64],
    ]];
}

#pragma mark - Table view delegate

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];

    switch (ip.section) {
        case kSectionKaraokeMode:
            self.selectedModeIndex = ip.row;
            YLPSetMode((YLPLyricsMode)ip.row);
            [tv reloadSections:[NSIndexSet indexSetWithIndex:ip.section]
                   withRowAnimation:UITableViewRowAnimationNone];
            break;

        case kSectionLyricsProvider: {
            self.selectedProviderIndex = ip.row;
            NSString *src = @"auto";
            switch (ip.row) {
                case 1: src = @"kpoe";    break;
                case 2: src = @"radiant"; break;
                case 3: src = @"lrclib";  break;
            }
            [[NSUserDefaults alloc] initWithSuiteName:kSuite] setObject:src forKey:kSourceKey];
            [[YLPController shared] refreshFromNowPlaying];
            [tv reloadSections:[NSIndexSet indexSetWithIndex:ip.section]
                   withRowAnimation:UITableViewRowAnimationNone];
            break;
        }

        case kSectionSyncOffset:
            if (ip.row == 1) {
                // Reset button
                [self resetOffset];
            }
            break;
    }
}

#pragma mark - Header / footer styling

- (UIView *)tableView:(UITableView *)tv viewForHeaderInSection:(NSInteger)section {
    NSString *title = [self tableView:tv titleForHeaderInSection:section];
    if (!title) return nil;

    // Wrap the default header text in a view with our color
    UIView *header = [[UIView alloc] init];
    header.backgroundColor = kColorBg;

    UILabel *label = [[UILabel alloc] init];
    label.text = title;
    label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    label.textColor = kColorHeaderGray;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [header addSubview:label];

    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:20],
        [label.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],
        [label.topAnchor constraintEqualToAnchor:header.topAnchor constant:14],
        [label.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-6],
    ]];
    return header;
}

- (CGFloat)tableView:(UITableView *)tv heightForHeaderInSection:(NSInteger)section {
    return 36;
}

- (UIView *)tableView:(UITableView *)tv viewForFooterInSection:(NSInteger)section {
    NSString *footer = [self tableView:tv titleForFooterInSection:section];
    if (!footer) return nil;

    UIView *fv = [[UIView alloc] init];
    fv.backgroundColor = kColorBg;

    UILabel *label = [[UILabel alloc] init];
    label.text = footer;
    label.font = [UIFont systemFontOfSize:12];
    label.textColor = kColorSecondary;
    label.numberOfLines = 0;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [fv addSubview:label];

    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:fv.leadingAnchor constant:20],
        [label.trailingAnchor constraintEqualToAnchor:fv.trailingAnchor constant:-16],
        [label.topAnchor constraintEqualToAnchor:fv.topAnchor constant:6],
        [label.bottomAnchor constraintEqualToAnchor:fv.bottomAnchor constant:-2],
    ]];
    return fv;
}

- (CGFloat)tableView:(UITableView *)tv heightForFooterInSection:(NSInteger)section {
    NSString *footer = [self tableView:tv titleForFooterInSection:section];
    return footer ? 28 : 0.01;  // minimal height for no-footer sections (avoids default gap)
}

@end
