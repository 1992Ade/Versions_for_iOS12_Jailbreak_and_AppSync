// TrollBox Close All — iOS 12 app switcher "Close all" button.
//
// A red, centred button at the bottom of the app switcher. Tapping it
// really closes every app: each app's process is terminated through
// BackBoardServices (what the system does when you swipe a card up), then
// every card is removed from the switcher in one pass. The button hides
// itself when there is nothing to close.
//
// 1.0.0 removed the cards one by one with a delay and never terminated the
// apps: SpringBoard's own card animation fought the delayed removals, the
// cards ended up shifted and overlapping, and the apps kept running.
//
// SpringBoard API (iOS 11–13): SBMainSwitcherViewController keeps the app
// layouts shown in the switcher (-recentAppLayouts) and removes them with
// -_deleteAppLayoutsMatchingBundleIdentifier: (or -_deleteAppLayout:
// forReason:). An SBAppLayout lists its SBDisplayItems (-allItems), each
// with the app's bundle id (-displayIdentifier). Every call is guarded with
// -respondsToSelector:, so an unexpected iOS build just does nothing.

#import <UIKit/UIKit.h>
#import <dlfcn.h>

@interface SBMainSwitcherViewController : UIViewController
+ (instancetype)sharedInstance;
- (NSArray *)recentAppLayouts;
- (void)_deleteAppLayout:(id)layout forReason:(long long)reason;
- (void)_deleteAppLayoutsMatchingBundleIdentifier:(NSString *)bundleID;
@end

@interface SBMainSwitcherViewController (TBCloseAll)
- (void)tbca_installButton;
- (void)tbca_refreshButton;
- (NSArray *)tbca_layouts;
- (void)tbca_closeAll;
@end

// SBAppLayout / SBDisplayItem accessors (iOS 11–13).
@interface NSObject (TBCASpringBoard)
- (id)allItems;
- (NSString *)displayIdentifier;
@end

// BackBoardServices: terminate an app the way the switcher does.
typedef void (*TBCATerminateFn)(NSString *bundleID, int reason, BOOL report, NSString *description);

static void TBCATerminate(NSString *bundleID) {
    static TBCATerminateFn fn = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *h = dlopen("/System/Library/PrivateFrameworks/BackBoardServices.framework/BackBoardServices", RTLD_LAZY);
        if (h) fn = (TBCATerminateFn)dlsym(h, "BKSTerminateApplicationForReasonAndReportWithDescription");
    });
    if (fn && bundleID.length) fn(bundleID, 1, NO, @"TrollBox Close All");
}

// Bundle ids of the apps in one switcher card.
static NSArray<NSString *> *TBCABundleIDs(id layout) {
    NSMutableArray<NSString *> *ids = [NSMutableArray array];
    if (![layout respondsToSelector:@selector(allItems)]) return ids;
    id items = [layout allItems];
    if ([items isKindOfClass:[NSSet class]]) items = [items allObjects];
    if (![items isKindOfClass:[NSArray class]]) return ids;
    for (id item in items) {
        if (![item respondsToSelector:@selector(displayIdentifier)]) continue;
        id bid = [item displayIdentifier];
        if ([bid isKindOfClass:[NSString class]] && ![ids containsObject:bid]) [ids addObject:bid];
    }
    return ids;
}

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
    NSArray *layouts = [[self tbca_layouts] copy];
    if (layouts.count == 0) return;
    BOOL byBundle = [self respondsToSelector:@selector(_deleteAppLayoutsMatchingBundleIdentifier:)];
    BOOL byLayout = [self respondsToSelector:@selector(_deleteAppLayout:forReason:)];
    NSMutableArray<NSString *> *all = [NSMutableArray array];
    for (id layout in layouts) {
        NSArray<NSString *> *ids = TBCABundleIDs(layout);
        for (NSString *bid in ids) if (![all containsObject:bid]) [all addObject:bid];
        // Remove every card in this same pass, like the common iOS 11–12
        // close-all tweaks, so SpringBoard lays the switcher out once.
        if (byBundle && ids.count) {
            for (NSString *bid in ids) [self _deleteAppLayoutsMatchingBundleIdentifier:bid];
        } else if (byLayout) {
            [self _deleteAppLayout:layout forReason:1];
        }
    }
    // Then end the apps themselves (removing a card alone may leave the
    // process running on some builds).
    for (NSString *bid in all) TBCATerminate(bid);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [self tbca_refreshButton]; });
}

%end
