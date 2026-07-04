// YLPSettingsViewController.h — the YouLy+ settings panel, pushed from TIDAL's SettingsScene.
//
// v10.2.7 redesign: dark card-based layout matching the reference design.
//   - Pure black background, dark gray rounded cards
//   - Uppercase section headers in medium gray
//   - Checkbox-style radio selection for lyrics mode + provider
//   - Slider with live value label for sync offset
//   - Toggle switch for interface options
//   - "Now Playing" diagnostics section with live values
//
// The controller is designed to be pushed onto the same UINavigationController that
// SettingsScene uses, so it inherits TIDAL's navigation bar styling and back-button behavior.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface YLPSettingsViewController : UITableViewController

/// Convenience constructor.
+ (instancetype)controller;

@end

NS_ASSUME_NONNULL_END
