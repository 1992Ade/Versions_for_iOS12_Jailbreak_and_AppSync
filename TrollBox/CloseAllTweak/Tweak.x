// TrollBox Close All — iOS 12 app switcher "Close all" button.
//
// A red, centred button at the bottom of the app switcher. Tapping it
// removes the switcher cards one after the other, exactly like swiping each
// card up (SpringBoard's own removal path), then the switcher stays open,
// empty. The button hides itself when there is nothing to close.
//
// SpringBoard API (iOS 11–13): SBMainSwitcherViewController keeps the app
// layouts shown in the switcher and removes one with
// -_deleteAppLayout:forReason:. Every call is guarded with
// -respondsToSelector:, so an unexpected iOS build just does nothing.

#import <UIKit/UIKit.h>

@interface SBMainSwitcherViewController : UIViewController
+ (instancetype)sharedInstance;
- (NSArray *)recentAppLayouts;
- (void)_deleteAppLayout:(id)layout forReason:(long long)reason;
@end

@interface SBMainSwitcherViewController (TBCloseAll)
- (void)tbca_installButton;
- (void)tbca_refreshButton;
- (NSArray *)tbca_layouts;
- (void)tbca_closeAll;
@end

static NSInteger const kTBCAButtonTag = 0x7B0CA11;

// "Close all" in the user's language (same 8 languages as TrollBox).
static NSString *TBCATitle(void) {
    NSString *lang = [[NSLocale preferredLanguages] firstObject] ?: @"en";
    NSDictionary *t = @{
        @"fr": @"Tout fermer", @"en": @"Close all", @"es": @"Cerrar todo",
        @"pt": @"Fechar tudo", @"it": @"Chiudi tutto", @"de": @"Alle schließen",
        @"ru": @"Закрыть все", @"zh": @"全部关闭",
    };
    NSString *base = [[lang componentsSeparatedByString:@"-"] firstObject];
    return t[base] ?: t[@"en"];
}

%hook SBMainSwitcherViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    [self tbca_installButton];
    [self tbca_refreshButton];
}

- (void)viewDidLayoutSubviews {
    %orig;
    [self tbca_installButton];
    UIView *b = [self.view viewWithTag:kTBCAButtonTag];
    if (b) [self.view bringSubviewToFront:b];
}

%new
- (NSArray *)tbca_layouts {
    if ([self respondsToSelector:@selector(recentAppLayouts)]) {
        NSArray *a = [self recentAppLayouts];
        if ([a isKindOfClass:[NSArray class]]) return a;
    }
    return @[];
}

%new
- (void)tbca_installButton {
    if ([self.view viewWithTag:kTBCAButtonTag]) return;
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.tag = kTBCAButtonTag;
    [b setTitle:TBCATitle() forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    b.backgroundColor = [UIColor colorWithRed:1.0 green:0.23 blue:0.19 alpha:0.95];
    b.layer.cornerRadius = 22;
    b.contentEdgeInsets = UIEdgeInsetsMake(0, 28, 0, 28);
    b.translatesAutoresizingMaskIntoConstraints = NO;
    [b addTarget:self action:@selector(tbca_closeAll) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:b];
    [NSLayoutConstraint activateConstraints:@[
        [b.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [b.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-24],
        [b.heightAnchor constraintEqualToConstant:44],
    ]];
}

%new
- (void)tbca_refreshButton {
    UIView *b = [self.view viewWithTag:kTBCAButtonTag];
    b.hidden = ([self tbca_layouts].count == 0);
}

%new
- (void)tbca_closeAll {
    if (![self respondsToSelector:@selector(_deleteAppLayout:forReason:)]) return;
    NSArray *layouts = [[self tbca_layouts] copy];
    // One card after the other, like successive swipes up.
    [layouts enumerateObjectsUsingBlock:^(id layout, NSUInteger i, BOOL *stop) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 0.12 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [self _deleteAppLayout:layout forReason:1];
            if (i + 1 == layouts.count) [self tbca_refreshButton];
        });
    }];
}

%end
