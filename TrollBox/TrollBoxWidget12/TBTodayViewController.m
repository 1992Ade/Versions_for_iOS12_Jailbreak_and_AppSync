// ============================================================================
// TrollBoxWidget12 — Today widget (Today View / Notification Center) for
// iOS 12. Same widget as the TrollStore version (WidgetKit, iOS 14+): two
// buttons side by side.
//   • Close all apps  — opens trollbox://killall (Clear All) in the main app
//   • Clean up        — opens trollbox://reclaim in the main app
//
// A widget can't run the work itself (it lives in its own sandboxed
// process), so, like the WidgetKit version, each button opens the matching
// trollbox:// URL and TBURLHandler in TrollBox does the real work.
// iOS 12 has no WidgetKit/SwiftUI: this is a classic NotificationCenter
// extension (com.apple.widget-extension, iOS 8+), in Objective-C.
// ============================================================================

#import <UIKit/UIKit.h>
#import <NotificationCenter/NotificationCenter.h>

@interface TBTodayViewController : UIViewController <NCWidgetProviding>
@end

@implementation TBTodayViewController

static NSString *TBWL(NSString *key) {
    return [[NSBundle bundleForClass:[TBTodayViewController class]] localizedStringForKey:key value:key table:nil];
}

- (UIButton *)tileWithTitle:(NSString *)title glyph:(NSString *)glyph color:(UIColor *)color url:(NSString *)url {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.backgroundColor = color;
    b.layer.cornerRadius = 12;
    b.clipsToBounds = YES;
    b.accessibilityLabel = title;
    b.accessibilityIdentifier = url;
    b.titleLabel.numberOfLines = 2;
    b.titleLabel.textAlignment = NSTextAlignmentCenter;
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = 0.7;
    b.contentEdgeInsets = UIEdgeInsetsMake(6, 8, 6, 8);
    // The glyph stands in for the SF Symbol of the iOS 14 widget
    // (xmark.circle.fill / trash.fill): SF Symbols need iOS 13.
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc] init];
    NSMutableParagraphStyle *p = [[NSMutableParagraphStyle alloc] init];
    p.alignment = NSTextAlignmentCenter;
    p.lineSpacing = 2;
    [s appendAttributedString:[[NSAttributedString alloc] initWithString:[glyph stringByAppendingString:@"\n"] attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:22 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: UIColor.whiteColor, NSParagraphStyleAttributeName: p }]];
    [s appendAttributedString:[[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: UIColor.whiteColor, NSParagraphStyleAttributeName: p }]];
    [b setAttributedTitle:s forState:UIControlStateNormal];
    [b addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
    [b addTarget:self action:@selector(pressed:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [b addTarget:self action:@selector(released:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchDragExit | UIControlEventTouchCancel];
    return b;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIButton *kill = [self tileWithTitle:TBWL(@"Close all apps") glyph:@"✕"
                                   color:[UIColor colorWithRed:1.0 green:0.23 blue:0.19 alpha:1]
                                     url:@"trollbox://killall"];
    UIButton *clean = [self tileWithTitle:TBWL(@"Clean up") glyph:@"🗑"
                                    color:[UIColor colorWithRed:0.20 green:0.78 blue:0.35 alpha:1]
                                      url:@"trollbox://reclaim"];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[kill, clean]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.distribution = UIStackViewDistributionFillEqually;
    row.spacing = 10;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [row.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [row.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:10],
        [row.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-10],
    ]];
    // Compact only (110 pt): both buttons fit, nothing to expand.
    self.extensionContext.widgetLargestAvailableDisplayMode = NCWidgetDisplayModeCompact;
    self.preferredContentSize = CGSizeMake(0, 110);
}

- (void)pressed:(UIButton *)b { b.alpha = 0.6; }
- (void)released:(UIButton *)b { b.alpha = 1.0; }

- (void)tapped:(UIButton *)b {
    NSURL *url = [NSURL URLWithString:b.accessibilityIdentifier];
    [self.extensionContext openURL:url completionHandler:nil];
}

- (void)widgetPerformUpdateWithCompletionHandler:(void (^)(NCUpdateResult))completionHandler {
    completionHandler(NCUpdateResultNoData);  // static content
}

@end
