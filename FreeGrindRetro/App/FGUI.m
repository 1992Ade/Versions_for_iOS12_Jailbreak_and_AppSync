#import "FG.h"
#import <LocalAuthentication/LocalAuthentication.h>

#pragma mark - Icons (drawn in code, original designs)

@implementation FGIcons

+ (UIImage *)draw:(CGSize)size template:(BOOL)tmpl block:(void (^)(void))block {
	UIGraphicsBeginImageContextWithOptions(size, NO, 0);
	block();
	UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return tmpl ? [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] : [img imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

+ (UIImage *)pin {
	return [self draw:CGSizeMake(22, 24) template:YES block:^{
		[[UIColor blackColor] setFill];
		UIBezierPath *p = [UIBezierPath bezierPath];
		[p moveToPoint:CGPointMake(11, 23)];
		[p addCurveToPoint:CGPointMake(3, 9) controlPoint1:CGPointMake(7, 18) controlPoint2:CGPointMake(3, 13)];
		[p addArcWithCenter:CGPointMake(11, 9) radius:8 startAngle:M_PI endAngle:0 clockwise:YES];
		[p addCurveToPoint:CGPointMake(11, 23) controlPoint1:CGPointMake(19, 13) controlPoint2:CGPointMake(15, 18)];
		[p closePath];
		[p appendPath:[[UIBezierPath bezierPathWithOvalInRect:CGRectMake(8, 6, 6, 6)] bezierPathByReversingPath]];
		[p fill];
	}];
}

+ (UIImage *)sliders {
	return [self draw:CGSizeMake(24, 22) template:YES block:^{
		[[UIColor blackColor] set];
		CGFloat ys[3] = {4, 11, 18}, xs[3] = {15, 7, 12};
		for (int i = 0; i < 3; i++) {
			UIBezierPath *l = [UIBezierPath bezierPath];
			[l moveToPoint:CGPointMake(2, ys[i])]; [l addLineToPoint:CGPointMake(22, ys[i])];
			l.lineWidth = 2; l.lineCapStyle = kCGLineCapRound; [l stroke];
			[[UIBezierPath bezierPathWithOvalInRect:CGRectMake(xs[i] - 3, ys[i] - 3, 6, 6)] fill];
		}
	}];
}

+ (UIImage *)terminal {
	return [self draw:CGSizeMake(24, 22) template:YES block:^{
		[[UIColor blackColor] set];
		UIBezierPath *box = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(1.5, 2.5, 21, 17) cornerRadius:3];
		box.lineWidth = 2; [box stroke];
		UIBezierPath *p = [UIBezierPath bezierPath];
		[p moveToPoint:CGPointMake(6, 8)]; [p addLineToPoint:CGPointMake(10, 11)]; [p addLineToPoint:CGPointMake(6, 14)];
		[p moveToPoint:CGPointMake(12, 15)]; [p addLineToPoint:CGPointMake(18, 15)];
		p.lineWidth = 2; p.lineCapStyle = kCGLineCapRound; p.lineJoinStyle = kCGLineJoinRound; [p stroke];
	}];
}

+ (UIImage *)star:(BOOL)filled {
	return [self draw:CGSizeMake(22, 22) template:NO block:^{
		UIBezierPath *p = [UIBezierPath bezierPath];
		for (int i = 0; i < 10; i++) {
			CGFloat r = i % 2 ? 4.5 : 10, a = -M_PI_2 + i * M_PI / 5;
			CGPoint pt = CGPointMake(11 + r * cos(a), 11.5 + r * sin(a));
			i ? [p addLineToPoint:pt] : [p moveToPoint:pt];
		}
		[p closePath];
		if (filled) { [[FGTheme accent] setFill]; [p fill]; }
		else { [[FGTheme muted] setStroke]; p.lineWidth = 1.5; [p stroke]; }
	}];
}

+ (UIImage *)dot:(UIColor *)color {
	return [self draw:CGSizeMake(22, 22) template:NO block:^{
		[color setFill];
		[[UIBezierPath bezierPathWithOvalInRect:CGRectMake(5, 5, 12, 12)] fill];
	}];
}

+ (UIImage *)bolt:(UIColor *)color {
	return [self draw:CGSizeMake(22, 22) template:NO block:^{
		[color setFill];
		UIBezierPath *p = [UIBezierPath bezierPath];
		[p moveToPoint:CGPointMake(13, 1)]; [p addLineToPoint:CGPointMake(4, 13)];
		[p addLineToPoint:CGPointMake(10, 13)]; [p addLineToPoint:CGPointMake(8, 21)];
		[p addLineToPoint:CGPointMake(18, 8)]; [p addLineToPoint:CGPointMake(12, 8)];
		[p closePath]; [p fill];
	}];
}

@end

#pragma mark - App lock

@implementation FGAppLock

static UIView *FGLockCover;

+ (BOOL)enabled { return [[NSUserDefaults standardUserDefaults] boolForKey:@"fg.lock"]; }
+ (void)setEnabled:(BOOL)enabled { [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:@"fg.lock"]; }

+ (void)lockIfNeeded:(UIWindow *)window {
	if (![self enabled] || FGLockCover) return;
	UIView *cover = [[UIView alloc] initWithFrame:window.bounds];
	cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	cover.backgroundColor = [FGTheme background];
	UIButton *unlock = [FGTheme primaryButton:L(@"Unlock")];
	[unlock addTarget:self action:@selector(authenticate) forControlEvents:UIControlEventTouchUpInside];
	[cover addSubview:unlock];
	[NSLayoutConstraint activateConstraints:@[
		[unlock.centerYAnchor constraintEqualToAnchor:cover.centerYAnchor],
		[unlock.leadingAnchor constraintEqualToAnchor:cover.leadingAnchor constant:60],
		[unlock.trailingAnchor constraintEqualToAnchor:cover.trailingAnchor constant:-60],
	]];
	[window addSubview:cover];
	FGLockCover = cover;
	[self authenticate];
}

+ (void)authenticate {
	LAContext *ctx = [LAContext new];
	NSError *err = nil;
	if (![ctx canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:&err]) {
		// No passcode on the device: nothing to check against.
		[FGLockCover removeFromSuperview];
		FGLockCover = nil;
		return;
	}
	[ctx evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:L(@"Unlock Free Grind") reply:^(BOOL success, NSError *error) {
		dispatch_async(dispatch_get_main_queue(), ^{
			if (success) { [FGLockCover removeFromSuperview]; FGLockCover = nil; }
		});
	}];
}

@end

#pragma mark - Checklist

@interface FGChecklistViewController ()
@property (nonatomic, strong) NSArray<NSArray *> *options;   // @[value, label]
@property (nonatomic, strong) NSMutableArray *selected;
@property (nonatomic, copy) void (^onChange)(NSArray *);
@end

@implementation FGChecklistViewController

- (instancetype)initWithTitle:(NSString *)title options:(NSArray<NSArray *> *)options selected:(NSArray *)selected onChange:(void (^)(NSArray *))onChange {
	if ((self = [super initWithStyle:UITableViewStyleGrouped])) {
		self.title = title;
		_options = options;
		_selected = [selected mutableCopy] ?: [NSMutableArray array];
		_onChange = [onChange copy];
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.tableView.backgroundColor = [FGTheme background];
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:L(@"Clear") style:UIBarButtonItemStylePlain target:self action:@selector(clear)];
}

- (void)clear { [self.selected removeAllObjects]; self.onChange(self.selected); [self.tableView reloadData]; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.options.count; }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	return L(@"Nothing selected = no filter.");
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
	cell.backgroundColor = [FGTheme surface];
	cell.textLabel.textColor = [FGTheme text];
	cell.tintColor = [FGTheme accent];
	NSArray *o = self.options[indexPath.row];
	cell.textLabel.text = L(o[1]);
	cell.accessoryType = [self.selected containsObject:o[0]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	id v = self.options[indexPath.row][0];
	if ([self.selected containsObject:v]) [self.selected removeObject:v]; else [self.selected addObject:v];
	self.onChange(self.selected);
	[tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
}

@end

#pragma mark - Terminal

@interface FGTerminalViewController () <UITextFieldDelegate>
@property (nonatomic, strong) UITextField *profileId;
@property (nonatomic, strong) UISegmentedControl *method;
@property (nonatomic, strong) UITextField *path;
@property (nonatomic, strong) UITextView *body;
@property (nonatomic, strong) UITextView *output;
@end

@implementation FGTerminalViewController

- (UITextView *)mono:(BOOL)editable {
	UITextView *t = [UITextView new];
	t.translatesAutoresizingMaskIntoConstraints = NO;
	t.backgroundColor = [FGTheme surface2];
	t.textColor = [FGTheme text];
	t.font = [UIFont fontWithName:@"Menlo" size:12] ?: [UIFont systemFontOfSize:12];
	t.layer.cornerRadius = 10;
	t.editable = editable;
	t.keyboardAppearance = UIKeyboardAppearanceDark;
	t.autocorrectionType = UITextAutocorrectionTypeNo;
	t.autocapitalizationType = UITextAutocapitalizationTypeNone;
	return t;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = L(@"Terminal");
	self.view.backgroundColor = [FGTheme background];

	UILabel *h1 = [FGTheme label:13 weight:UIFontWeightSemibold color:[FGTheme muted]];
	h1.text = L(@"OPEN A PROFILE BY ID");
	self.profileId = [FGTheme field:L(@"Profile ID")];
	self.profileId.keyboardType = UIKeyboardTypeNumberPad;
	UIButton *open = [FGTheme primaryButton:L(@"Open profile")];
	[open addTarget:self action:@selector(openProfile) forControlEvents:UIControlEventTouchUpInside];

	UILabel *h2 = [FGTheme label:13 weight:UIFontWeightSemibold color:[FGTheme muted]];
	h2.text = L(@"API REQUEST (YOUR ACCOUNT)");
	self.method = [[UISegmentedControl alloc] initWithItems:@[@"GET", @"POST", @"PUT", @"PATCH", @"DELETE"]];
	self.method.selectedSegmentIndex = 0;
	self.path = [FGTheme field:@"/v3/me/prefs/settings"];
	self.path.delegate = self;
	self.path.returnKeyType = UIReturnKeySend;
	self.body = [self mono:YES];
	[self.body.heightAnchor constraintEqualToConstant:60].active = YES;
	UIButton *send = [FGTheme secondaryButton:L(@"Send")];
	[send addTarget:self action:@selector(send) forControlEvents:UIControlEventTouchUpInside];
	self.output = [self mono:NO];

	UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[h1, self.profileId, open, h2, self.method, self.path, self.body, send, self.output]];
	stack.axis = UILayoutConstraintAxisVertical;
	stack.spacing = 10;
	stack.translatesAutoresizingMaskIntoConstraints = NO;
	[stack setCustomSpacing:24 afterView:open];
	[self.view addSubview:stack];
	UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
	[NSLayoutConstraint activateConstraints:@[
		[stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12],
		[stack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:14],
		[stack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-14],
		[stack.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-10],
	]];
	[self.output setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisVertical];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField { [self send]; return YES; }

- (void)openProfile {
	NSString *pid = [self.profileId.text stringByTrimmingCharactersInSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]];
	if (!pid.length) return;
	[self.view endEditing:YES];
	[self.navigationController pushViewController:[[FGProfileViewController alloc] initWithProfileId:pid] animated:YES];
}

- (void)send {
	[self.view endEditing:YES];
	NSString *path = [self.path.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
	if (![path hasPrefix:@"/"]) { self.output.text = L(@"The path starts with /, e.g. /v3/me/prefs/settings"); return; }
	NSString *method = [self.method titleForSegmentAtIndex:self.method.selectedSegmentIndex];
	id body = nil;
	if (self.body.text.length) {
		body = [FGUtil parseJSON:self.body.text];
		if (!body) { self.output.text = L(@"The body is not valid JSON."); return; }
	}
	self.output.text = @"…";
	[[FGCore shared] request:method path:path body:body completion:^(id json, NSInteger status, NSError *error) {
		NSString *pretty = @"";
		if (json) {
			NSData *d = [NSJSONSerialization dataWithJSONObject:json options:NSJSONWritingPrettyPrinted error:nil];
			pretty = d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : [json description];
		}
		self.output.text = [NSString stringWithFormat:@"HTTP %ld%@\n\n%@", (long)status,
			error ? [@" — " stringByAppendingString:error.localizedDescription] : @"", pretty];
	}];
}

@end

#pragma mark - Private photos (chat media drawer)

@interface FGPrivatePhotosViewController () <UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) NSArray *media;
@property (nonatomic) BOOL viewOnce;
@end

@implementation FGPrivatePhotosViewController

- (instancetype)init {
	UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
	layout.minimumInteritemSpacing = 4;
	layout.minimumLineSpacing = 4;
	layout.sectionInset = UIEdgeInsetsMake(4, 4, 4, 4);
	return [super initWithCollectionViewLayout:layout];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = self.onPick ? L(@"Send a photo") : L(@"Private photos");
	self.collectionView.backgroundColor = [FGTheme background];
	[self.collectionView registerClass:[UICollectionViewCell class] forCellWithReuseIdentifier:@"c"];
	CGFloat side = floor((self.view.bounds.size.width - 16) / 3);
	((UICollectionViewFlowLayout *)self.collectionViewLayout).itemSize = CGSizeMake(side, side);
	if (self.onPick) {
		UISegmentedControl *mode = [[UISegmentedControl alloc] initWithItems:@[L(@"Photo"), L(@"View once")]];
		mode.selectedSegmentIndex = 0;
		[mode addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];
		self.navigationItem.titleView = mode;
	}
	[self load];
}

- (void)modeChanged:(UISegmentedControl *)s { self.viewOnce = s.selectedSegmentIndex == 1; }

- (void)load {
	[FGAPI drawer:^(id json, NSInteger s, NSError *e) {
		NSArray *list = [json isKindOfClass:[NSArray class]] ? json : [FGUtil value:json path:@"media"];
		NSMutableArray *images = [NSMutableArray array];
		for (NSDictionary *m in list) {
			if ([m isKindOfClass:[NSDictionary class]] && ![[FGUtil str:m[@"contentType"]] hasPrefix:@"video"]) [images addObject:m];
		}
		self.media = images;
		if (e) [FGUtil alert:self title:L(@"Could not load your photos") message:e.localizedDescription];
		[self.collectionView reloadData];
	}];
}

// Item 0 is the "add" tile.
- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section { return self.media.count + 1; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
	UICollectionViewCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"c" forIndexPath:ip];
	UIImageView *iv = [cell.contentView viewWithTag:7];
	UILabel *plus = [cell.contentView viewWithTag:8];
	if (!iv) {
		iv = [[UIImageView alloc] initWithFrame:cell.contentView.bounds];
		iv.tag = 7;
		iv.contentMode = UIViewContentModeScaleAspectFill;
		iv.clipsToBounds = YES;
		iv.layer.cornerRadius = 8;
		iv.backgroundColor = [FGTheme surface2];
		iv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		[cell.contentView addSubview:iv];
		plus = [[UILabel alloc] initWithFrame:cell.contentView.bounds];
		plus.tag = 8;
		plus.textAlignment = NSTextAlignmentCenter;
		plus.numberOfLines = 2;
		plus.textColor = [FGTheme accent];
		plus.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
		plus.text = L(@"＋\nAdd");
		plus.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		[cell.contentView addSubview:plus];
	}
	if (ip.item == 0) {
		iv.image = nil;
		plus.hidden = NO;
	} else {
		plus.hidden = YES;
		[iv fg_setURL:[FGUtil str:self.media[ip.item - 1][@"url"]] placeholder:nil];
	}
	return cell;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
	if (ip.item == 0) {
		UIAlertController *a = [UIAlertController alertControllerWithTitle:L(@"Add a photo") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
		[a addAction:[UIAlertAction actionWithTitle:L(@"Photo library") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[self pick:UIImagePickerControllerSourceTypePhotoLibrary];
		}]];
		if ([UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]) {
			[a addAction:[UIAlertAction actionWithTitle:L(@"Camera") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
				[self pick:UIImagePickerControllerSourceTypeCamera];
			}]];
		}
		[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
		[self presentViewController:a animated:YES completion:nil];
		return;
	}
	NSDictionary *m = self.media[ip.item - 1];
	if (self.onPick) {
		self.onPick(m, self.viewOnce);
		[self.navigationController popViewControllerAnimated:YES];
		return;
	}
	UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
	[a addAction:[UIAlertAction actionWithTitle:L(@"View") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
		[self presentViewController:[[FGPhotoViewer alloc] initWithURLs:@[[FGUtil str:m[@"url"]]] index:0 allowSave:YES] animated:YES completion:nil];
	}]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
		[FGAPI deleteFromDrawer:m[@"id"] completion:^(id j, NSInteger s, NSError *e) {
			if (e) [FGUtil alert:self title:L(@"Not deleted") message:e.localizedDescription];
			[self load];
		}];
	}]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
	[self presentViewController:a animated:YES completion:nil];
}

- (void)pick:(UIImagePickerControllerSourceType)source {
	UIImagePickerController *p = [UIImagePickerController new];
	p.sourceType = source;
	p.delegate = self;
	[self presentViewController:p animated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info {
	[picker dismissViewControllerAnimated:YES completion:nil];
	UIImage *image = info[UIImagePickerControllerOriginalImage];
	if (!image) return;
	CGFloat s = MIN(1, 1600 / MAX(image.size.width, image.size.height));
	CGSize size = CGSizeMake(round(image.size.width * s), round(image.size.height * s));
	UIGraphicsBeginImageContextWithOptions(size, YES, 1);
	[image drawInRect:CGRectMake(0, 0, size.width, size.height)];
	UIImage *scaled = UIGraphicsGetImageFromCurrentImageContext() ?: image;
	UIGraphicsEndImageContext();
	NSString *title = self.title;
	self.title = L(@"Uploading…");
	[FGAPI uploadChatImage:UIImageJPEGRepresentation(scaled, 0.85) completion:^(id json, NSInteger st, NSError *e) {
		self.title = title;
		NSNumber *mediaId = [FGUtil value:json path:@"mediaId"];
		if (e || !mediaId) { [FGUtil alert:self title:L(@"Upload failed") message:e.localizedDescription]; return; }
		[FGAPI saveToDrawer:mediaId completion:^(id j, NSInteger s2, NSError *e2) { [self load]; }];
	}];
}

@end

#pragma mark - Hidden profiles

@interface FGHiddenViewController ()
@property (nonatomic, strong) NSMutableArray *ids;
@property (nonatomic, strong) NSMutableDictionary *profiles;
@end

@implementation FGHiddenViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = L(@"Hidden");
	self.tableView.backgroundColor = [FGTheme background];
	self.tableView.rowHeight = 60;
	self.profiles = [NSMutableDictionary dictionary];
	[FGAPI hidden:^(id json, NSInteger s, NSError *e) {
		self.ids = [NSMutableArray array];
		for (NSDictionary *h in [FGUtil value:json path:@"hides"]) [self.ids addObject:[FGUtil str:h[@"profileId"]]];
		[self.tableView reloadData];
		[FGAPI profiles:self.ids completion:^(id pj, NSInteger ps, NSError *pe) {
			for (NSDictionary *p in [FGUtil value:pj path:@"profiles"]) self.profiles[[FGUtil str:p[@"profileId"]]] = p;
			[self.tableView reloadData];
		}];
	}];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.ids.count; }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	return self.ids.count ? L(@"Hidden profiles don't appear in your grid. Swipe left to unhide.") : L(@"No hidden profiles.");
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
	cell.backgroundColor = [FGTheme surface];
	cell.textLabel.textColor = [FGTheme text];
	cell.detailTextLabel.textColor = [FGTheme muted];
	NSString *pid = self.ids[indexPath.row];
	NSDictionary *p = self.profiles[pid];
	NSString *name = [FGUtil str:p[@"displayName"]];
	cell.textLabel.text = name.length ? name : L(@"Profile");
	cell.detailTextLabel.text = [@"ID " stringByAppendingString:pid];
	cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	[self.navigationController pushViewController:[[FGProfileViewController alloc] initWithProfileId:self.ids[indexPath.row]] animated:YES];
}

- (NSString *)tableView:(UITableView *)tableView titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)indexPath { return @"Unhide"; }

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)indexPath {
	[FGAPI hide:self.ids[indexPath.row] on:NO completion:^(id j, NSInteger s, NSError *e) {
		if (e) { [FGUtil alert:self title:L(@"Failed") message:e.localizedDescription]; return; }
		[self.ids removeObjectAtIndex:indexPath.row];
		[self.tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
	}];
}

@end

#pragma mark - Display settings

@implementation FGDisplaySettingsViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = L(@"Display");
	self.tableView.backgroundColor = [FGTheme background];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 0 ? 2 : section == 1 ? 3 : 1; }

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	return L((@[@"Units", @"Grid columns", @"Chat"][section]));
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
	cell.backgroundColor = [FGTheme surface];
	cell.textLabel.textColor = [FGTheme text];
	cell.tintColor = [FGTheme accent];
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	if (indexPath.section == 0) {
		BOOL imperial = [d boolForKey:@"fg.imperial"];
		cell.textLabel.text = indexPath.row == 0 ? L(@"Metric (km, cm, kg)") : L(@"Imperial (mi, ft, lb)");
		cell.accessoryType = (indexPath.row == 1) == imperial ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
	} else if (indexPath.section == 1) {
		NSInteger c = MAX(3, [d integerForKey:@"fg.grid.columns"]);
		cell.textLabel.text = [NSString stringWithFormat:L(@"%ld columns"), (long)indexPath.row + 3];
		cell.accessoryType = c == indexPath.row + 3 ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
	} else {
		cell.textLabel.text = L(@"GIF search (GIPHY)");
		UISwitch *s = [UISwitch new];
		s.on = ![d boolForKey:@"fg.giphy.off"];
		[s addTarget:self action:@selector(giphy:) forControlEvents:UIControlEventValueChanged];
		cell.accessoryView = s;
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
	}
	return cell;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	return section == 2 ? @"Off: the GIF button is hidden and the app never contacts GIPHY." : nil;
}

- (void)giphy:(UISwitch *)s { [[NSUserDefaults standardUserDefaults] setBool:!s.on forKey:@"fg.giphy.off"]; }

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	if (indexPath.section == 0) [d setBool:indexPath.row == 1 forKey:@"fg.imperial"];
	else if (indexPath.section == 1) [d setInteger:indexPath.row + 3 forKey:@"fg.grid.columns"];
	[tableView reloadData];
}

@end
