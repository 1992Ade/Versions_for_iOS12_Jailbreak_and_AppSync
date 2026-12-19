#import "FG.h"
#import <UserNotifications/UserNotifications.h>
#import <WebKit/WebKit.h>

@interface FGAppDelegate () <UNUserNotificationCenterDelegate>
@end

@implementation FGAppDelegate

// Recovery after crashes at launch: 2 in a row clear caches, 3 also put the
// saved session aside (sign in again). The crash reason is shown once.
- (NSString *)recoverIfNeeded {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSInteger unfinished = [d integerForKey:@"fg.unfinishedLaunches"] - 1;   // this launch already counted
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *dir = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject
		stringByAppendingPathComponent:@"FreeGrindRetro"];
	NSMutableString *report = [NSMutableString string];
	for (NSString *name in @[@"crash.txt", @"panic.txt"]) {
		NSString *path = [dir stringByAppendingPathComponent:name];
		NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
		if (text.length) [report appendFormat:@"%@\n", text];
		[fm removeItemAtPath:path error:nil];
	}
	if (unfinished >= 2) {
		NSString *caches = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject
			stringByAppendingPathComponent:@"fg-images"];
		[fm removeItemAtPath:caches error:nil];
		for (NSString *key in @[@"fg.notify.seen", @"fg.notify.lastMessage", @"fg.names"]) [d removeObjectForKey:key];
		[report appendString:@"\n[Recovery] Image cache and notification state cleared."];
	}
	if (unfinished >= 3) {
		for (NSString *name in @[@"session.json", @"signing.json"]) {
			NSString *path = [dir stringByAppendingPathComponent:name];
			[fm removeItemAtPath:[path stringByAppendingString:@".bak"] error:nil];
			[fm moveItemAtPath:path toPath:[path stringByAppendingString:@".bak"] error:nil];
		}
		[report appendString:@"\n[Recovery] Saved session put aside: sign in again."];
	}
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		[d setInteger:0 forKey:@"fg.unfinishedLaunches"];
	});
	return report.length ? report : nil;
}

- (void)showCrashReport:(NSString *)report {
	UIAlertController *a = [UIAlertController alertControllerWithTitle:L(@"The app crashed last time")
		message:[@"Send this report so it can be fixed:\n\n" stringByAppendingString:report.length > 1500 ? [report substringToIndex:1500] : report]
		preferredStyle:UIAlertControllerStyleAlert];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Copy report") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
		[UIPasteboard generalPasteboard].string = report;
	}]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Close") style:UIAlertActionStyleCancel handler:nil]];
	[self.window.rootViewController presentViewController:a animated:YES completion:nil];
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
	NSString *report = [self recoverIfNeeded];
	[FGTheme apply];
	self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
	self.window.backgroundColor = [FGTheme background];
	self.window.tintColor = [FGTheme accent];
	[UNUserNotificationCenter currentNotificationCenter].delegate = self;
	[application setMinimumBackgroundFetchInterval:[FGNotifier shared].enabled
		? UIApplicationBackgroundFetchIntervalMinimum : UIApplicationBackgroundFetchIntervalNever];

	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(signedOut:) name:FGSignedOutNotification object:nil];

	if ([FGCore shared].hasSession) [self showMain];
	else [self showSignIn];
	[self.window makeKeyAndVisible];
	if ([FGCore shared].hasSession) [FGAppLock lockIfNeeded:self.window];
	if (report) {
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			[self showCrashReport:report];
		});
	}
	return YES;
}

- (void)showMain {
	[[FGCore shared] start];
	[[FGNotifier shared] performSelector:@selector(requestBadgePermission)];   // also starts listening
	[FGAPI taps:^(id json, NSInteger s, NSError *e) {
		if (!e) [[FGNotifier shared] updateTaps:[FGUtil value:json path:@"profiles"]];
	}];
	[FGAPI inboxPage:1 completion:^(id json, NSInteger s, NSError *e) {
		if (e) return;
		NSInteger unread = 0;
		for (NSDictionary *entry in [FGUtil value:json path:@"entries"]) unread += [[FGUtil value:entry path:@"data.unreadCount"] integerValue];
		[[FGNotifier shared] setUnreadMessages:unread];
	}];
	[[FGLocation shared] refresh:nil];

	UITabBarController *tabs = [UITabBarController new];
	NSArray *items = @[
		@[[FGGridViewController new], @"Explorer", @"square.grid"],
		@[[FGRightNowViewController new], @"Right Now", @"bolt"],
		@[[FGInterestViewController new], @"Interest", @"flame"],
		@[[FGInboxViewController new], @"Chats", @"bubble"],
		@[[FGMeViewController new], @"Me", @"person"],
	];
	NSMutableArray *navs = [NSMutableArray array];
	NSInteger i = 0;
	for (NSArray *item in items) {
		UIViewController *vc = item[0];
		// No screen titles at the top: that space holds each tab's filters.
		vc.navigationItem.title = @"";
		UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
		nav.tabBarItem = [[UITabBarItem alloc] initWithTitle:L(item[1]) image:[self tabIcon:i] tag:i];
		[navs addObject:nav];
		i++;
	}
	tabs.viewControllers = navs;
	self.window.rootViewController = tabs;
}

// Simple drawn tab icons (no SF Symbols on iOS 12).
- (UIImage *)tabIcon:(NSInteger)index {
	CGSize size = CGSizeMake(26, 26);
	UIGraphicsBeginImageContextWithOptions(size, NO, 0);
	[[UIColor blackColor] setStroke];
	[[UIColor blackColor] setFill];
	UIBezierPath *p;
	switch (index) {
		case 0: { // grid
			for (int r = 0; r < 3; r++) for (int c = 0; c < 3; c++) {
				[[UIBezierPath bezierPathWithRoundedRect:CGRectMake(2 + c * 8, 2 + r * 8, 6, 6) cornerRadius:1.5] fill];
			}
			break;
		}
		case 1: { // bolt
			p = [UIBezierPath bezierPath];
			[p moveToPoint:CGPointMake(15, 2)]; [p addLineToPoint:CGPointMake(5, 15)];
			[p addLineToPoint:CGPointMake(12, 15)]; [p addLineToPoint:CGPointMake(10, 24)];
			[p addLineToPoint:CGPointMake(21, 10)]; [p addLineToPoint:CGPointMake(14, 10)];
			[p closePath]; [p fill];
			break;
		}
		case 2: { // flame
			p = [UIBezierPath bezierPath];
			[p moveToPoint:CGPointMake(13, 2)];
			[p addCurveToPoint:CGPointMake(13, 24) controlPoint1:CGPointMake(28, 12) controlPoint2:CGPointMake(22, 24)];
			[p addCurveToPoint:CGPointMake(13, 2) controlPoint1:CGPointMake(4, 24) controlPoint2:CGPointMake(-2, 12)];
			p.lineWidth = 2; [p stroke];
			break;
		}
		case 3: { // bubble
			p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(2, 3, 22, 16) cornerRadius:6];
			p.lineWidth = 2; [p stroke];
			UIBezierPath *tail = [UIBezierPath bezierPath];
			[tail moveToPoint:CGPointMake(7, 19)]; [tail addLineToPoint:CGPointMake(6, 24)]; [tail addLineToPoint:CGPointMake(12, 19)];
			tail.lineWidth = 2; [tail stroke];
			break;
		}
		default: { // person
			[[UIBezierPath bezierPathWithOvalInRect:CGRectMake(8, 2, 10, 10)] fill];
			p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3, 14, 20, 10) byRoundingCorners:UIRectCornerTopLeft | UIRectCornerTopRight cornerRadii:CGSizeMake(10, 10)];
			[p fill];
		}
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

- (void)showSignIn {
	UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:[FGSignInViewController new]];
	nav.navigationBarHidden = YES;
	self.window.rootViewController = nav;
}

- (void)signedOut:(NSNotification *)note {
	[[FGCore shared] signOut];
	[self showSignIn];
	if ([note.userInfo[@"type"] isEqualToString:@"fg.banned"]) {
		[FGUtil alert:self.window.rootViewController title:L(@"Account restricted") message:L(@"Grindr reports this account as banned.")];
	}
}

- (void)applicationWillEnterForeground:(UIApplication *)application {
	[FGAppLock lockIfNeeded:self.window];
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
	[[FGNotifier shared] enterForeground];
	[[FGCore shared] setActive:YES];
	[[FGNotifier shared] resetBadge];
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
	[[FGNotifier shared] enterBackground];
	if ([FGNotifier shared].realtime) return;   // stays connected, see FGNotifier
	// Keep the socket a little while so a reply in progress still arrives.
	__block UIBackgroundTaskIdentifier task = [application beginBackgroundTaskWithExpirationHandler:^{
		[[FGCore shared] setActive:NO];
		[application endBackgroundTask:task];
		task = UIBackgroundTaskInvalid;
	}];
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		if (application.applicationState == UIApplicationStateBackground) [[FGCore shared] setActive:NO];
		if (task != UIBackgroundTaskInvalid) { [application endBackgroundTask:task]; task = UIBackgroundTaskInvalid; }
	});
}

- (void)application:(UIApplication *)application performFetchWithCompletionHandler:(void (^)(UIBackgroundFetchResult))completionHandler {
	[[FGCore shared] setActive:YES];
	[[FGNotifier shared] backgroundFetch:^(UIBackgroundFetchResult result) {
		if (application.applicationState == UIApplicationStateBackground && ![FGNotifier shared].realtime) [[FGCore shared] setActive:NO];
		completionHandler(result);
	}];
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center willPresentNotification:(UNNotification *)notification
	withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completionHandler {
	completionHandler(UNNotificationPresentationOptionAlert | UNNotificationPresentationOptionSound);
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center didReceiveNotificationResponse:(UNNotificationResponse *)response
	withCompletionHandler:(void (^)(void))completionHandler {
	UITabBarController *tabs = (UITabBarController *)self.window.rootViewController;
	if ([tabs isKindOfClass:[UITabBarController class]]) tabs.selectedIndex = 3;
	completionHandler();
}

@end

#pragma mark - Sign in

@interface FGSignInViewController () <UITextFieldDelegate>
@property (nonatomic, strong) UITextField *email;
@property (nonatomic, strong) UITextField *password;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UIStackView *stack;
@end

@implementation FGSignInViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [FGTheme background];

	UIScrollView *scroll = [UIScrollView new];
	scroll.translatesAutoresizingMaskIntoConstraints = NO;
	scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
	[self.view addSubview:scroll];

	UIImageView *logo = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"Logo"]];
	logo.contentMode = UIViewContentModeScaleAspectFit;
	logo.translatesAutoresizingMaskIntoConstraints = NO;
	[logo.heightAnchor constraintEqualToConstant:96].active = YES;

	UILabel *title = [FGTheme label:28 weight:UIFontWeightBold color:[FGTheme text]];
	title.text = L(@"Free Grind Retro");
	title.textAlignment = NSTextAlignmentCenter;
	UILabel *sub = [FGTheme label:14 weight:UIFontWeightRegular color:[FGTheme muted]];
	sub.text = L(@"Unofficial client for older iPhones");
	sub.textAlignment = NSTextAlignmentCenter;

	self.email = [FGTheme field:L(@"Email")];
	self.email.keyboardType = UIKeyboardTypeEmailAddress;
	self.email.returnKeyType = UIReturnKeyNext;
	self.email.delegate = self;
	self.password = [FGTheme field:L(@"Password")];
	self.password.secureTextEntry = YES;
	self.password.returnKeyType = UIReturnKeyGo;
	self.password.delegate = self;

	UIButton *signIn = [FGTheme primaryButton:L(@"Sign in")];
	[signIn addTarget:self action:@selector(signInEmail) forControlEvents:UIControlEventTouchUpInside];
	UIButton *google = [FGTheme secondaryButton:L(@"Continue with Google")];
	[google addTarget:self action:@selector(signInGoogle) forControlEvents:UIControlEventTouchUpInside];
	UIButton *apple = [FGTheme secondaryButton:L(@"Continue with Apple")];
	[apple addTarget:self action:@selector(signInApple) forControlEvents:UIControlEventTouchUpInside];
	UIButton *facebook = [FGTheme secondaryButton:L(@"Continue with Facebook")];
	[facebook addTarget:self action:@selector(signInFacebook) forControlEvents:UIControlEventTouchUpInside];

	UILabel *note = [FGTheme label:12 weight:UIFontWeightRegular color:[FGTheme muted]];
	note.numberOfLines = 0;
	note.textAlignment = NSTextAlignmentCenter;
	note.text = L(@"Not affiliated with Grindr. Using an unofficial client may break Grindr's Terms of Service. New accounts are created in the official app or on web.grindr.com.");

	self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
	self.spinner.hidesWhenStopped = YES;

	self.stack = [[UIStackView alloc] initWithArrangedSubviews:@[logo, title, sub, self.email, self.password, signIn, google, apple, facebook, self.spinner, note]];
	self.stack.axis = UILayoutConstraintAxisVertical;
	self.stack.spacing = 14;
	self.stack.translatesAutoresizingMaskIntoConstraints = NO;
	[self.stack setCustomSpacing:28 afterView:sub];
	[self.stack setCustomSpacing:24 afterView:signIn];
	[scroll addSubview:self.stack];

	[NSLayoutConstraint activateConstraints:@[
		[scroll.topAnchor constraintEqualToAnchor:self.view.topAnchor],
		[scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
		[scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
		[scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
		[self.stack.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:60],
		[self.stack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-30],
		[self.stack.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:24],
		[self.stack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-48],
	]];
	[[FGLocation shared] refresh:nil];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
	if (textField == self.email) [self.password becomeFirstResponder];
	else [self signInEmail];
	return YES;
}

- (void)busy:(BOOL)busy {
	self.view.userInteractionEnabled = !busy;
	busy ? [self.spinner startAnimating] : [self.spinner stopAnimating];
}

- (void)handle:(NSDictionary *)result {
	[self busy:NO];
	if ([result[@"ok"] boolValue]) {
		[(FGAppDelegate *)[UIApplication sharedApplication].delegate showMain];
	} else {
		[FGUtil alert:self title:L(@"Sign-in failed") message:[FGUtil str:result[@"error"]]];
	}
}

- (void)signInEmail {
	[self.view endEditing:YES];
	if (!self.email.text.length || !self.password.text.length) return;
	[self busy:YES];
	[[FGCore shared] signInEmail:self.email.text password:self.password.text completion:^(NSDictionary *result) {
		[self handle:result];
	}];
}

- (void)signInWith:(NSString *)provider {
	FGWebAuthViewController *web = [[FGWebAuthViewController alloc] initWithProvider:provider completion:^(NSString *token, NSString *error) {
		[self dismissViewControllerAnimated:YES completion:nil];
		if (!token) {
			if (error.length) [FGUtil alert:self title:L(@"Sign-in failed") message:error];
			return;
		}
		[self busy:YES];
		[[FGCore shared] signInProvider:provider token:token completion:^(NSDictionary *result) { [self handle:result]; }];
	}];
	UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:web];
	[self presentViewController:nav animated:YES completion:nil];
}

- (void)signInGoogle { [self signInWith:@"google"]; }
- (void)signInApple { [self signInWith:@"apple"]; }
- (void)signInFacebook { [self signInWith:@"facebook"]; }

@end

#pragma mark - Web sign-in (same flows as Open Grind's iOS sign-in sheet)
// Apple: Grindr Web's "Sign in with Apple", code returned in the redirect
// fragment to web.grindr.com/apple-login.
// Google: Grindr Web's Google authorization with Open Grind's relay script
// (grindr-google-oauth-webextension), which hands the token to
// web.grindr.com/__open_grind_oauth__.

@interface FGWebAuthViewController () <WKNavigationDelegate>
@property (nonatomic, copy) NSString *provider;
@property (nonatomic, copy) void (^completion)(NSString *, NSString *);
@property (nonatomic, copy) NSString *nonce;
@property (nonatomic, strong) WKWebView *web;
@property (nonatomic) BOOL done;
@end

@implementation FGWebAuthViewController

- (instancetype)initWithProvider:(NSString *)provider completion:(void (^)(NSString *, NSString *))completion {
	if ((self = [super init])) {
		_provider = provider;
		_completion = [completion copy];
		_nonce = [[FGUtil uuid] stringByReplacingOccurrencesOfString:@"-" withString:@""];
	}
	return self;
}

- (NSString *)iphoneSafariUA {
	NSOperatingSystemVersion v = [NSProcessInfo processInfo].operatingSystemVersion;
	NSString *os = [NSString stringWithFormat:@"%ld_%ld", (long)v.majorVersion, (long)v.minorVersion];
	return [NSString stringWithFormat:@"Mozilla/5.0 (iPhone; CPU iPhone OS %@ like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/%ld.%ld Mobile/15E148 Safari/604.1",
		os, (long)v.majorVersion, (long)v.minorVersion];
}

- (NSString *)resource:(NSString *)name ext:(NSString *)ext {
	NSString *path = [[NSBundle mainBundle] pathForResource:name ofType:ext];
	return path ? [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] : nil;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = [self.provider isEqualToString:@"apple"] ? L(@"Sign in with Apple")
		: [self.provider isEqualToString:@"facebook"] ? L(@"Sign in with Facebook") : L(@"Sign in with Google");
	self.view.backgroundColor = [UIColor whiteColor];
	self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];

	WKWebViewConfiguration *config = [WKWebViewConfiguration new];
	config.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
	NSURL *start = nil;

	if ([self.provider isEqualToString:@"apple"]) {
		NSURLComponents *c = [NSURLComponents componentsWithString:@"https://appleid.apple.com/auth/authorize"];
		c.queryItems = @[
			[NSURLQueryItem queryItemWithName:@"client_id" value:@"com.grindrguy.grindrx.signin"],
			[NSURLQueryItem queryItemWithName:@"redirect_uri" value:@"https://web.grindr.com/apple-login"],
			[NSURLQueryItem queryItemWithName:@"response_type" value:@"code"],
			[NSURLQueryItem queryItemWithName:@"response_mode" value:@"fragment"],
			[NSURLQueryItem queryItemWithName:@"state" value:self.nonce],
		];
		start = c.URL;
	} else if ([self.provider isEqualToString:@"facebook"]) {
		// Grindr Web's Facebook app, token returned in the fragment of web.grindr.com/.
		NSURLComponents *c = [NSURLComponents componentsWithString:@"https://www.facebook.com/v16.0/dialog/oauth"];
		c.queryItems = @[
			[NSURLQueryItem queryItemWithName:@"client_id" value:@"1273378622718674"],
			[NSURLQueryItem queryItemWithName:@"redirect_uri" value:@"https://web.grindr.com/"],
			[NSURLQueryItem queryItemWithName:@"response_type" value:@"token"],
			[NSURLQueryItem queryItemWithName:@"scope" value:@"public_profile,email"],
			[NSURLQueryItem queryItemWithName:@"display" value:@"popup"],
			[NSURLQueryItem queryItemWithName:@"state" value:self.nonce],
		];
		start = c.URL;
	} else {
		NSString *settingsText = [self resource:@"google-authorize" ext:@"json"];
		NSString *relay = [self resource:@"google-relay" ext:@"js"];
		NSString *init = [self resource:@"oauth_init" ext:@"js"];
		NSDictionary *settings = settingsText ? [FGUtil parseJSON:settingsText] : nil;
		if (!settings || !relay || !init) {
			dispatch_async(dispatch_get_main_queue(), ^{ [self finish:nil error:@"Google sign-in files are missing from this build."]; });
			return;
		}
		NSInteger digits = MAX(1, [settings[@"requestIdDigits"] integerValue]);
		uint32_t floorV = 1; for (NSInteger i = 1; i < digits; i++) floorV *= 10;
		uint32_t requestId = floorV + arc4random_uniform(9 * floorV);
		NSURLComponents *c = [NSURLComponents componentsWithString:settings[@"endpoint"]];
		NSMutableArray *items = [NSMutableArray array];
		[settings[@"params"] enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSString *v, BOOL *stop) {
			[items addObject:[NSURLQueryItem queryItemWithName:k value:v]];
		}];
		[items addObject:[NSURLQueryItem queryItemWithName:@"redirect_uri"
			value:[NSString stringWithFormat:@"%@%u", settings[@"redirectUri"], requestId]]];
		c.queryItems = items;
		start = c.URL;
		NSString *script = [NSString stringWithFormat:@"%@\n(%@)(%@);", relay, init, [FGUtil jsonString:@{@"nonce": self.nonce}]];
		[config.userContentController addUserScript:[[WKUserScript alloc] initWithSource:script
			injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:NO]];
	}

	self.web = [[WKWebView alloc] initWithFrame:self.view.bounds configuration:config];
	self.web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	self.web.navigationDelegate = self;
	self.web.customUserAgent = [self iphoneSafariUA];
	[self.view addSubview:self.web];
	[self.web loadRequest:[NSURLRequest requestWithURL:start]];
}

- (void)cancel { [self finish:nil error:nil]; }

- (void)finish:(NSString *)token error:(NSString *)error {
	if (self.done) return;
	self.done = YES;
	[self.web stopLoading];
	self.completion(token, error);
}

- (NSDictionary *)pairs:(NSString *)query {
	NSMutableDictionary *d = [NSMutableDictionary dictionary];
	for (NSString *part in [query componentsSeparatedByString:@"&"]) {
		NSArray *kv = [part componentsSeparatedByString:@"="];
		if (kv.count != 2) continue;
		NSString *v = [[kv[1] stringByReplacingOccurrencesOfString:@"+" withString:@" "] stringByRemovingPercentEncoding];
		d[kv[0]] = v ?: kv[1];
	}
	return d;
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action
	decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
	NSURL *url = action.request.URL;
	if ([url.host isEqualToString:@"web.grindr.com"] && [url.path isEqualToString:@"/apple-login"]) {
		NSDictionary *f = [self pairs:url.fragment ?: @""];
		decisionHandler(WKNavigationActionPolicyCancel);
		if ([f[@"error"] isEqualToString:@"user_cancelled_authorize"]) [self finish:nil error:nil];
		else if (f[@"code"] && [f[@"state"] isEqualToString:self.nonce]) [self finish:f[@"code"] error:nil];
		else [self finish:nil error:@"Apple refused the sign-in."];
		return;
	}
	if ([url.host isEqualToString:@"web.grindr.com"] && [url.path isEqualToString:@"/__open_grind_oauth__"]) {
		NSDictionary *q = [self pairs:url.query ?: @""];
		decisionHandler(WKNavigationActionPolicyCancel);
		if (![q[@"nonce"] isEqualToString:self.nonce]) [self finish:nil error:@"Sign-in could not be verified."];
		else if (q[@"token"]) [self finish:q[@"token"] error:nil];
		else [self finish:nil error:q[@"error"] ?: @"Google refused the sign-in."];
		return;
	}
	if ([self.provider isEqualToString:@"facebook"] && [url.host isEqualToString:@"web.grindr.com"] &&
		(url.path.length == 0 || [url.path isEqualToString:@"/"])) {
		NSDictionary *f = [self pairs:url.fragment ?: @""];
		NSDictionary *q = [self pairs:url.query ?: @""];
		decisionHandler(WKNavigationActionPolicyCancel);
		if (q[@"error"]) {
			[self finish:nil error:[q[@"error"] isEqualToString:@"access_denied"] ? nil : (q[@"error_description"] ?: @"Facebook refused the sign-in.")];
		} else if (f[@"access_token"] && [f[@"state"] isEqualToString:self.nonce]) {
			[self finish:f[@"access_token"] error:nil];
		} else {
			[self finish:nil error:@"Sign-in could not be verified."];
		}
		return;
	}
	NSString *scheme = url.scheme.lowercaseString;
	decisionHandler(([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"about"]) ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

@end
