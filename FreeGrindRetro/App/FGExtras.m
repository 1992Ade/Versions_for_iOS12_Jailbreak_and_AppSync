#import "FG.h"
#import <AVFoundation/AVFoundation.h>

static UITableViewCell *FGXCell(UITableViewCellStyle style) {
	UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:style reuseIdentifier:nil];
	cell.backgroundColor = [FGTheme surface];
	cell.textLabel.textColor = [FGTheme text];
	cell.detailTextLabel.textColor = [FGTheme muted];
	cell.detailTextLabel.numberOfLines = 0;
	return cell;
}

#pragma mark - Account settings (/v3/me/prefs/settings)

@interface FGAccountSettingsViewController ()
@property (nonatomic, strong) NSMutableDictionary *settings;
@end

@implementation FGAccountSettingsViewController

- (NSArray *)rows {
	return @[
		@[@"incognito", @"Incognito", @"Hide your profile from the grid"],
		@[@"hideViewedMe", @"Hide my views", @"Others don't see you in Viewed Me"],
		@[@"approximateDistance", @"Approximate distance", @"Show a rounded distance"],
		@[@"locationSearchOptOut", @"Hide from location search", @"Not shown to people exploring your area"],
		@[@"viewRightNowNsfw", @"Show NSFW in Right Now", @""],
		@[@"showOnMap", @"Show me on the map", @""],
	];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = L(@"Account & privacy");
	self.tableView.backgroundColor = [FGTheme background];
	[FGAPI settings:^(id json, NSInteger s, NSError *e) {
		// GET returns the preferences at the top level ({incognito, …});
		// PUT takes them under "settings".
		NSDictionary *settings = [json isKindOfClass:[NSDictionary class]] ? json : nil;
		if ([settings[@"settings"] isKindOfClass:[NSDictionary class]]) settings = settings[@"settings"];
		self.settings = settings ? [settings mutableCopy] : [NSMutableDictionary dictionary];
		if (e) [FGUtil alert:self title:L(@"Could not load settings") message:e.localizedDescription];
		[self.tableView reloadData];
	}];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	NSInteger n = 0;
	for (NSArray *r in self.rows) if (self.settings[r[0]] && self.settings[r[0]] != [NSNull null]) n++;
	return n;
}

- (NSArray *)visibleRows {
	NSMutableArray *list = [NSMutableArray array];
	for (NSArray *r in self.rows) if (self.settings[r[0]] && self.settings[r[0]] != [NSNull null]) [list addObject:r];
	return list;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	NSArray *r = self.visibleRows[indexPath.row];
	UITableViewCell *cell = FGXCell(UITableViewCellStyleSubtitle);
	cell.textLabel.text = r[1];
	cell.detailTextLabel.text = r[2];
	cell.selectionStyle = UITableViewCellSelectionStyleNone;
	UISwitch *sw = [UISwitch new];
	sw.on = [self.settings[r[0]] boolValue];
	sw.tag = indexPath.row;
	[sw addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
	cell.accessoryView = sw;
	return cell;
}

- (void)toggled:(UISwitch *)sw {
	NSString *key = self.visibleRows[sw.tag][0];
	[FGAPI putSettings:@{key: @(sw.on)} completion:^(id j, NSInteger s, NSError *e) {
		if (e) {
			sw.on = !sw.on;
			[FGUtil alert:self title:L(@"Not saved") message:e.localizedDescription];
			return;
		}
		self.settings[key] = @(sw.on);
	}];
}

@end

#pragma mark - Right Now composer

@interface FGRightNowComposer () <UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) NSDictionary *active;
@property (nonatomic, copy) NSString *text;
@property (nonatomic) BOOL hosting;
@property (nonatomic, copy) NSString *shareLocation;
@property (nonatomic, strong) NSNumber *mediaId;
@property (nonatomic, strong) UIImage *preview;
@end

@implementation FGRightNowComposer

- (instancetype)init { return [super initWithStyle:UITableViewStyleGrouped]; }

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = L(@"Right Now");
	self.tableView.backgroundColor = [FGTheme background];
	self.text = @"";
	self.shareLocation = @"DISTANCE_ONLY";
	[FGAPI activeRightNowPost:^(id json, NSInteger s, NSError *e) {
		NSDictionary *post = [FGUtil value:json path:@"post"];
		if ([post isKindOfClass:[NSDictionary class]]) {
			self.active = post;
			self.text = [FGUtil str:post[@"text"]];
			self.hosting = [post[@"hosting"] boolValue];
			NSString *share = [FGUtil str:post[@"shareLocation"]];
			if (share.length) self.shareLocation = share;
		}
		[self refreshButton];
		[self.tableView reloadData];
	}];
	[self refreshButton];
}

- (void)refreshButton {
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:self.active ? L(@"Update") : L(@"Post")
		style:UIBarButtonItemStyleDone target:self action:@selector(submit)];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.active ? 4 : 3; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return section == 1 ? 4 : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	return L((@[@"What are you looking for?", @"Details", @"Photo", @""][section]));
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	if (section == 3) return @"A post ends on its own after its time. Hide it to take it off the feed now.";
	if (section == 2 && self.active) return @"The photo can only be set when creating a post.";
	return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = FGXCell(UITableViewCellStyleValue1);
	if (indexPath.section == 0) {
		cell.textLabel.text = self.text.length ? self.text : L(@"Tap to write");
		cell.textLabel.numberOfLines = 0;
		cell.textLabel.textColor = self.text.length ? [FGTheme text] : [FGTheme muted];
	} else if (indexPath.section == 1) {
		if (indexPath.row == 0) {
			cell.textLabel.text = L(@"I can host");
			UISwitch *sw = [UISwitch new];
			sw.on = self.hosting;
			[sw addTarget:self action:@selector(hostToggled:) forControlEvents:UIControlEventValueChanged];
			cell.accessoryView = sw;
			cell.selectionStyle = UITableViewCellSelectionStyleNone;
		} else {
			NSArray *options = @[@"DISTANCE_AND_MAP", @"DISTANCE_ONLY", @"NONE"];
			NSArray *labels = @[@"Show distance and map", @"Show distance only", @"Hide my location"];
			cell.textLabel.text = labels[indexPath.row - 1];
			cell.accessoryType = [self.shareLocation isEqualToString:options[indexPath.row - 1]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
		}
	} else if (indexPath.section == 2) {
		cell.textLabel.text = self.preview ? L(@"Photo selected") : L(@"Add a photo (optional)");
		cell.imageView.image = self.preview;
		cell.textLabel.textColor = self.active ? [FGTheme muted] : [FGTheme accent];
	} else {
		BOOL hidden = [self.active[@"hidden"] boolValue];
		cell.textLabel.text = hidden ? L(@"Show my post again") : L(@"Hide my post");
		cell.textLabel.textColor = [FGTheme danger];
	}
	return cell;
}

- (void)hostToggled:(UISwitch *)sw { self.hosting = sw.on; }

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	if (indexPath.section == 0) {
		UIAlertController *a = [UIAlertController alertControllerWithTitle:L(@"Your post") message:nil preferredStyle:UIAlertControllerStyleAlert];
		[a addTextFieldWithConfigurationHandler:^(UITextField *t) { t.text = self.text; }];
		[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
		[a addAction:[UIAlertAction actionWithTitle:L(@"OK") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			self.text = a.textFields.firstObject.text ?: @"";
			[tableView reloadData];
		}]];
		[self presentViewController:a animated:YES completion:nil];
	} else if (indexPath.section == 1 && indexPath.row > 0) {
		self.shareLocation = @[@"DISTANCE_AND_MAP", @"DISTANCE_ONLY", @"NONE"][indexPath.row - 1];
		[tableView reloadData];
	} else if (indexPath.section == 2 && !self.active) {
		UIImagePickerController *p = [UIImagePickerController new];
		p.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
		p.delegate = self;
		[self presentViewController:p animated:YES completion:nil];
	} else if (indexPath.section == 3) {
		BOOL hidden = ![self.active[@"hidden"] boolValue];
		[FGAPI hideRightNowPost:[FGUtil str:self.active[@"id"] ?: self.active[@"postId"]] hidden:hidden completion:^(id j, NSInteger s, NSError *e) {
			if (e) { [FGUtil alert:self title:L(@"Failed") message:e.localizedDescription]; return; }
			NSMutableDictionary *m = [self.active mutableCopy];
			m[@"hidden"] = @(hidden);
			self.active = m;
			[tableView reloadData];
			if (self.onDone) self.onDone();
		}];
	}
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info {
	[picker dismissViewControllerAnimated:YES completion:nil];
	UIImage *image = info[UIImagePickerControllerOriginalImage];
	if (!image) return;
	CGFloat s = MIN(1, 1400 / MAX(image.size.width, image.size.height));
	CGSize size = CGSizeMake(round(image.size.width * s), round(image.size.height * s));
	UIGraphicsBeginImageContextWithOptions(size, YES, 1);
	[image drawInRect:CGRectMake(0, 0, size.width, size.height)];
	UIImage *scaled = UIGraphicsGetImageFromCurrentImageContext() ?: image;
	UIGraphicsEndImageContext();
	self.title = L(@"Uploading…");
	[FGAPI uploadRightNowPhoto:UIImageJPEGRepresentation(scaled, 0.85) completion:^(id json, NSInteger st, NSError *e) {
		self.title = L(@"Right Now");
		NSNumber *mediaId = [FGUtil value:json path:@"mediaId"];
		if (e || !mediaId) { [FGUtil alert:self title:L(@"Upload failed") message:e.localizedDescription]; return; }
		self.mediaId = mediaId;
		UIGraphicsBeginImageContextWithOptions(CGSizeMake(40, 40), YES, 0);
		[scaled drawInRect:CGRectMake(0, 0, 40, 40)];
		self.preview = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		[self.tableView reloadData];
	}];
}

- (void)submit {
	if (self.active) {
		NSString *postId = [FGUtil str:self.active[@"id"] ?: self.active[@"postId"]];
		[FGAPI updateRightNowPost:postId changes:@{@"text": self.text, @"hosting": @(self.hosting), @"shareLocation": self.shareLocation}
			completion:^(id j, NSInteger s, NSError *e) {
			if (e) { [FGUtil alert:self title:L(@"Not updated") message:e.localizedDescription]; return; }
			if (self.onDone) self.onDone();
			[self.navigationController popViewControllerAnimated:YES];
		}];
		return;
	}
	NSMutableDictionary *post = [@{@"shareLocation": self.shareLocation, @"hosting": @(self.hosting),
		@"media": self.mediaId ? @[@{@"type": @"image_v1", @"data": @{@"id": self.mediaId}}] : @[]} mutableCopy];
	if (self.text.length) post[@"text"] = self.text;
	[FGAPI createRightNowPost:post completion:^(id json, NSInteger s, NSError *e) {
		if (e) {
			NSString *msg = s == 400 ? @"You already have a post running." : e.localizedDescription;
			[FGUtil alert:self title:L(@"Not posted") message:msg];
			return;
		}
		if ([[FGUtil str:[FGUtil value:json path:@"post.postStatus"]] isEqualToString:@"AWAITING_PAYMENT"]) {
			[FGUtil alert:self title:L(@"No free post left") message:L(@"Grindr limits free Right Now posts.")];
			return;
		}
		if (self.onDone) self.onDone();
		[self.navigationController popViewControllerAnimated:YES];
	}];
}

@end

#pragma mark - GIF picker (GIPHY, same key and rating as Open Grind)

static NSString *const FGGiphyKey = @"zf7gBZ531pHaTJN3ne0jDdAepsNreB2X";

@interface FGGifPicker () <UISearchBarDelegate, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
@property (nonatomic, copy) void (^completion)(NSDictionary *);
@property (nonatomic, strong) UISearchBar *search;
@property (nonatomic, strong) UICollectionView *grid;
@property (nonatomic, strong) NSArray *gifs;
@end

@implementation FGGifPicker

- (instancetype)initWithCompletion:(void (^)(NSDictionary *))completion {
	if ((self = [super init])) _completion = [completion copy];
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = L(@"GIF");
	self.view.backgroundColor = [FGTheme background];
	self.search = [UISearchBar new];
	self.search.translatesAutoresizingMaskIntoConstraints = NO;
	self.search.barStyle = UIBarStyleBlack;
	self.search.placeholder = L(@"Search GIPHY");
	self.search.keyboardAppearance = UIKeyboardAppearanceDark;
	self.search.delegate = self;
	[self.view addSubview:self.search];
	UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
	layout.minimumInteritemSpacing = 2;
	layout.minimumLineSpacing = 2;
	self.grid = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
	self.grid.translatesAutoresizingMaskIntoConstraints = NO;
	self.grid.backgroundColor = [FGTheme background];
	self.grid.dataSource = self;
	self.grid.delegate = self;
	self.grid.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
	[self.grid registerClass:[UICollectionViewCell class] forCellWithReuseIdentifier:@"g"];
	[self.view addSubview:self.grid];
	UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
	[NSLayoutConstraint activateConstraints:@[
		[self.search.topAnchor constraintEqualToAnchor:safe.topAnchor],
		[self.search.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
		[self.search.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
		[self.grid.topAnchor constraintEqualToAnchor:self.search.bottomAnchor],
		[self.grid.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
		[self.grid.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
		[self.grid.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
	]];
	[self load:nil];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
	[searchBar resignFirstResponder];
	[self load:searchBar.text];
}

- (void)load:(NSString *)query {
	NSString *url;
	if (query.length) {
		NSString *q = [query stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
		url = [NSString stringWithFormat:@"https://api.giphy.com/v1/gifs/search?limit=50&rating=r&q=%@&api_key=%@", q, FGGiphyKey];
	} else {
		url = [NSString stringWithFormat:@"https://api.giphy.com/v1/gifs/trending?limit=50&rating=r&api_key=%@", FGGiphyKey];
	}
	[[[NSURLSession sharedSession] dataTaskWithURL:[NSURL URLWithString:url] completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
		NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
		NSArray *list = [json isKindOfClass:[NSDictionary class]] ? json[@"data"] : nil;
		dispatch_async(dispatch_get_main_queue(), ^{
			self.gifs = [list isKindOfClass:[NSArray class]] ? list : @[];
			[self.grid reloadData];
		});
	}] resume];
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section { return self.gifs.count; }

- (CGSize)collectionView:(UICollectionView *)cv layout:(UICollectionViewLayout *)l sizeForItemAtIndexPath:(NSIndexPath *)ip {
	CGFloat side = floor((cv.bounds.size.width - 4) / 3);
	return CGSizeMake(side, side);
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
	UICollectionViewCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"g" forIndexPath:ip];
	UIImageView *iv = [cell.contentView viewWithTag:7];
	if (!iv) {
		iv = [[UIImageView alloc] initWithFrame:cell.contentView.bounds];
		iv.tag = 7;
		iv.contentMode = UIViewContentModeScaleAspectFill;
		iv.clipsToBounds = YES;
		iv.backgroundColor = [FGTheme surface2];
		iv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		[cell.contentView addSubview:iv];
	}
	NSString *still = [FGUtil value:self.gifs[ip.item] path:@"images.fixed_width_still.url"];
	iv.image = nil;
	if (still.length) {
		[[[NSURLSession sharedSession] dataTaskWithURL:[NSURL URLWithString:still] completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
			UIImage *img = d ? [UIImage imageWithData:d] : nil;
			dispatch_async(dispatch_get_main_queue(), ^{
				UICollectionViewCell *now = [cv cellForItemAtIndexPath:ip];
				UIImageView *target = [now.contentView viewWithTag:7];
				if (img && target) target.image = img;
			});
		}] resume];
	}
	return cell;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
	NSDictionary *g = self.gifs[ip.item];
	NSDictionary *orig = [FGUtil value:g path:@"images.original"];
	NSString *gifId = [FGUtil str:g[@"id"]];
	NSString *url = [FGUtil str:orig[@"url"]];
	NSString *still = [FGUtil str:[FGUtil value:g path:@"images.original_still.url"]];
	if (!gifId.length || !url.length) return;
	NSDictionary *body = @{
		@"id": gifId, @"urlPath": url, @"previewPath": url, @"stillPath": still.length ? still : url,
		@"width": @([orig[@"width"] integerValue]), @"height": @([orig[@"height"] integerValue]),
		@"imageHash": [@"giphy/" stringByAppendingString:gifId],
	};
	self.completion(@{@"type": @"Giphy", @"body": body});
	[self.navigationController popViewControllerAnimated:YES];
}

@end

#pragma mark - Gaymoji picker (Grindr's manifest on its CDN)

@interface FGGaymojiPicker ()
@property (nonatomic, copy) void (^completion)(NSDictionary *);
@property (nonatomic, strong) NSArray *items;
@end

@implementation FGGaymojiPicker

- (instancetype)initWithCompletion:(void (^)(NSDictionary *))completion {
	UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
	layout.itemSize = CGSizeMake(64, 64);
	layout.minimumInteritemSpacing = 6;
	layout.minimumLineSpacing = 6;
	layout.sectionInset = UIEdgeInsetsMake(8, 8, 8, 8);
	if ((self = [super initWithCollectionViewLayout:layout])) _completion = [completion copy];
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = L(@"Gaymoji");
	self.collectionView.backgroundColor = [FGTheme background];
	[self.collectionView registerClass:[UICollectionViewCell class] forCellWithReuseIdentifier:@"e"];
	[[FGCore shared] fetchMedia:@"https://cdns.grindr.com/grindr/chat/gaymoji" video:NO completion:^(NSData *data) {
		NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
		NSMutableArray *items = [NSMutableArray array];
		double now = [[NSDate date] timeIntervalSince1970] * 1000;
		for (NSDictionary *g in ([json isKindOfClass:[NSDictionary class]] ? json[@"gaymoji"] : nil)) {
			if (![g isKindOfClass:[NSDictionary class]] || ![g[@"id"] isKindOfClass:[NSString class]]) continue;
			if (g[@"expiredTime"] && [g[@"expiredTime"] doubleValue] < now) continue;
			[items addObject:g];
		}
		dispatch_async(dispatch_get_main_queue(), ^{
			self.items = items;
			[self.collectionView reloadData];
			if (!items.count) [FGUtil alert:self title:L(@"Gaymoji unavailable") message:nil];
		});
	}];
}

- (NSString *)urlFor:(NSDictionary *)g {
	NSString *gid = [g[@"id"] stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]];
	return [@"https://cdns.grindr.com/grindr/chat/gaymoji/" stringByAppendingString:gid];
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section { return self.items.count; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
	UICollectionViewCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"e" forIndexPath:ip];
	UIImageView *iv = [cell.contentView viewWithTag:7];
	if (!iv) {
		iv = [[UIImageView alloc] initWithFrame:cell.contentView.bounds];
		iv.tag = 7;
		iv.contentMode = UIViewContentModeScaleAspectFit;
		[cell.contentView addSubview:iv];
	}
	[iv fg_setURL:[self urlFor:self.items[ip.item]] placeholder:nil];
	return cell;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
	NSDictionary *g = self.items[ip.item];
	self.completion(@{@"type": @"Gaymoji", @"body": @{@"imageHash": [@"gaymoji/" stringByAppendingString:g[@"id"]]}});
	[self.navigationController popViewControllerAnimated:YES];
}

@end

#pragma mark - Voice recorder

@interface FGVoiceRecorder ()
@property (nonatomic, copy) void (^completion)(NSData *, NSInteger);
@property (nonatomic, strong) AVAudioRecorder *recorder;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UIButton *record;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, copy) NSString *path;
@end

@implementation FGVoiceRecorder

- (instancetype)initWithCompletion:(void (^)(NSData *, NSInteger))completion {
	if ((self = [super init])) _completion = [completion copy];
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = L(@"Voice message");
	self.view.backgroundColor = [FGTheme background];
	self.timeLabel = [FGTheme label:44 weight:UIFontWeightLight color:[FGTheme text]];
	self.timeLabel.text = @"0:00";
	self.timeLabel.textAlignment = NSTextAlignmentCenter;
	self.record = [FGTheme primaryButton:L(@"Start recording")];
	[self.record addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
	UILabel *hint = [FGTheme label:13 weight:UIFontWeightRegular color:[FGTheme muted]];
	hint.text = L(@"Tap again to stop and send. Up to 2 minutes.");
	hint.textAlignment = NSTextAlignmentCenter;
	UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.timeLabel, self.record, hint]];
	stack.axis = UILayoutConstraintAxisVertical;
	stack.spacing = 24;
	stack.translatesAutoresizingMaskIntoConstraints = NO;
	[self.view addSubview:stack];
	[NSLayoutConstraint activateConstraints:@[
		[stack.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
		[stack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:32],
		[stack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-32],
	]];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[self.timer invalidate];
	if (self.recorder.recording) [self.recorder stop];
}

- (void)toggle {
	if (self.recorder.recording) { [self finish]; return; }
	AVAudioSession *session = [AVAudioSession sharedInstance];
	[session requestRecordPermission:^(BOOL granted) {
		dispatch_async(dispatch_get_main_queue(), ^{
			if (!granted) { [FGUtil alert:self title:L(@"No access to the microphone") message:L(@"Allow it in Settings → Privacy → Microphone.")]; return; }
			[session setCategory:AVAudioSessionCategoryPlayAndRecord withOptions:AVAudioSessionCategoryOptionDefaultToSpeaker error:nil];
			[session setActive:YES error:nil];
			self.path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"fg-voice.m4a"];
			[[NSFileManager defaultManager] removeItemAtPath:self.path error:nil];
			NSDictionary *settings = @{AVFormatIDKey: @(kAudioFormatMPEG4AAC), AVSampleRateKey: @44100,
				AVNumberOfChannelsKey: @1, AVEncoderAudioQualityKey: @(AVAudioQualityMedium)};
			self.recorder = [[AVAudioRecorder alloc] initWithURL:[NSURL fileURLWithPath:self.path] settings:settings error:nil];
			if (![self.recorder recordForDuration:120]) { [FGUtil alert:self title:L(@"Could not record") message:nil]; return; }
			[self.record setTitle:L(@"Stop and send") forState:UIControlStateNormal];
			self.timer = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(tick) userInfo:nil repeats:YES];
		});
	}];
}

- (void)tick {
	NSTimeInterval t = self.recorder.currentTime;
	self.timeLabel.text = [NSString stringWithFormat:@"%d:%02d", (int)t / 60, (int)t % 60];
	if (!self.recorder.recording) [self finish];
}

- (void)finish {
	[self.timer invalidate];
	NSTimeInterval duration = self.recorder.currentTime;
	if (self.recorder.recording) [self.recorder stop];
	[[AVAudioSession sharedInstance] setActive:NO error:nil];
	NSData *data = [NSData dataWithContentsOfFile:self.path];
	if (data.length < 1000) { [self.navigationController popViewControllerAnimated:YES]; return; }
	self.completion(data, (NSInteger)(MAX(duration, 1) * 1000));
	[self.navigationController popViewControllerAnimated:YES];
}

@end
