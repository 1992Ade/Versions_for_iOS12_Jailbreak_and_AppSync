#import "FG.h"

#pragma mark - Grid cell

@interface FGProfileCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *photo;
@property (nonatomic, strong) UILabel *name;
@property (nonatomic, strong) UIView *dot;
@property (nonatomic, strong) UILabel *badge;
@end

@implementation FGProfileCell

- (instancetype)initWithFrame:(CGRect)frame {
	if ((self = [super initWithFrame:frame])) {
		self.contentView.backgroundColor = [FGTheme surface2];
		self.contentView.layer.cornerRadius = 6;
		self.contentView.clipsToBounds = YES;
		_photo = [[UIImageView alloc] initWithFrame:self.contentView.bounds];
		_photo.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		_photo.contentMode = UIViewContentModeScaleAspectFill;
		_photo.clipsToBounds = YES;
		[self.contentView addSubview:_photo];

		CAGradientLayer *shade = [CAGradientLayer layer];
		shade.colors = @[(id)[UIColor clearColor].CGColor, (id)[[UIColor blackColor] colorWithAlphaComponent:0.75].CGColor];
		shade.frame = CGRectMake(0, frame.size.height * 0.55, frame.size.width, frame.size.height * 0.45);
		[self.contentView.layer addSublayer:shade];

		_dot = [[UIView alloc] initWithFrame:CGRectMake(6, frame.size.height - 15, 8, 8)];
		_dot.layer.cornerRadius = 4;
		_dot.backgroundColor = [FGTheme online];
		[self.contentView addSubview:_dot];

		_name = [[UILabel alloc] initWithFrame:CGRectMake(18, frame.size.height - 20, frame.size.width - 22, 18)];
		_name.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
		_name.textColor = [UIColor whiteColor];
		[self.contentView addSubview:_name];

		_badge = [[UILabel alloc] initWithFrame:CGRectMake(frame.size.width - 24, 4, 20, 18)];
		_badge.backgroundColor = [FGTheme accent];
		_badge.textColor = [FGTheme accentText];
		_badge.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
		_badge.textAlignment = NSTextAlignmentCenter;
		_badge.layer.cornerRadius = 9;
		_badge.clipsToBounds = YES;
		[self.contentView addSubview:_badge];
	}
	return self;
}

- (void)configure:(NSDictionary *)p {
	NSString *hash = [FGUtil str:p[@"primaryMediaHash"]];
	NSString *url = [FGUtil str:p[@"primaryImageUrl"]];
	if (!url.length && hash.length) url = [FGUtil thumbURL:hash];
	[self.photo fg_setURL:url placeholder:nil];
	NSString *name = [FGUtil str:p[@"displayName"]];
	if (!name.length) name = [FGUtil distanceText:p[@"distanceMeters"]];
	self.name.text = name;
	BOOL online = [FGUtil isOnline:p[@"onlineUntil"]];
	self.dot.hidden = !online;
	self.name.frame = CGRectMake(online ? 18 : 6, self.name.frame.origin.y, self.bounds.size.width - 22, 18);
	NSInteger unread = [p[@"unreadCount"] integerValue];
	self.badge.hidden = unread == 0;
	self.badge.text = [NSString stringWithFormat:@"%ld", (long)unread];
}

@end

#pragma mark - Grid

@interface FGGridViewController () <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
@property (nonatomic, strong) UICollectionView *grid;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *profiles;
@property (nonatomic) NSInteger nextPage;
@property (nonatomic) BOOL loading;
@property (nonatomic, strong) UILabel *empty;
@end

@implementation FGGridViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [FGTheme background];
	self.profiles = [NSMutableArray array];

	UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
	layout.minimumInteritemSpacing = 2;
	layout.minimumLineSpacing = 2;
	self.grid = [[UICollectionView alloc] initWithFrame:self.view.bounds collectionViewLayout:layout];
	self.grid.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	self.grid.backgroundColor = [FGTheme background];
	self.grid.dataSource = self;
	self.grid.delegate = self;
	self.grid.alwaysBounceVertical = YES;
	self.grid.contentInset = UIEdgeInsetsMake(2, 2, 2, 2);
	[self.grid registerClass:[FGProfileCell class] forCellWithReuseIdentifier:@"p"];
	UIRefreshControl *refresh = [UIRefreshControl new];
	[refresh addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
	self.grid.refreshControl = refresh;
	[self.view addSubview:self.grid];

	self.empty = [FGTheme label:15 weight:UIFontWeightRegular color:[FGTheme muted]];
	self.empty.numberOfLines = 0;
	self.empty.textAlignment = NSTextAlignmentCenter;
	self.empty.hidden = YES;
	[self.view addSubview:self.empty];
	[NSLayoutConstraint activateConstraints:@[
		[self.empty.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
		[self.empty.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:30],
		[self.empty.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-30],
	]];

	// Top bar: location pin on the left, quick filters in the middle,
	// terminal and full filters on the right.
	self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[FGIcons pin] style:UIBarButtonItemStylePlain target:self action:@selector(location)];
	self.navigationItem.rightBarButtonItems = @[
		[[UIBarButtonItem alloc] initWithImage:[FGIcons sliders] style:UIBarButtonItemStylePlain target:self action:@selector(filters)],
		[[UIBarButtonItem alloc] initWithImage:[FGIcons terminal] style:UIBarButtonItemStylePlain target:self action:@selector(terminal)],
	];
	[self buildQuickFilters];
	[[FGLocation shared] refresh:^(NSString *geohash) { [self reload]; }];
}

- (void)location {
	FGLocationViewController *vc = [FGLocationViewController new];
	__weak typeof(self) weakSelf = self;
	vc.onChange = ^{ [weakSelf reload]; };
	[self.navigationController pushViewController:vc animated:YES];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	// Yellow pin = moved to a chosen place.
	self.navigationItem.leftBarButtonItem.tintColor = [FGLocation shared].manual ? [FGTheme accent] : [FGTheme text];
	[self refreshQuickFilters];
}

// Quick filters: favorites (star), online (green dot), Right Now (bolt).
- (NSArray *)quickKeys { return @[@"favorites", @"onlineOnly", @"rightNow"]; }

- (void)buildQuickFilters {
	UIStackView *bar = [UIStackView new];
	bar.spacing = 6;
	bar.frame = CGRectMake(0, 0, 150, 32);
	for (NSUInteger i = 0; i < self.quickKeys.count; i++) {
		UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
		b.tag = 100 + i;
		b.layer.cornerRadius = 15;
		b.layer.borderWidth = 1;
		[b.widthAnchor constraintEqualToConstant:44].active = YES;
		[b.heightAnchor constraintEqualToConstant:30].active = YES;
		[b addTarget:self action:@selector(quickTapped:) forControlEvents:UIControlEventTouchUpInside];
		[bar addArrangedSubview:b];
	}
	self.navigationItem.titleView = bar;
	[self refreshQuickFilters];
}

- (void)refreshQuickFilters {
	NSDictionary *f = [FGFiltersViewController stored];
	UIView *bar = self.navigationItem.titleView;
	for (NSUInteger i = 0; i < self.quickKeys.count; i++) {
		UIButton *b = [bar viewWithTag:100 + i];
		BOOL on = [f[self.quickKeys[i]] boolValue];
		UIImage *icon = i == 0 ? [FGIcons star:on] : i == 1 ? [FGIcons dot:on ? [FGTheme online] : [FGTheme muted]]
			: [FGIcons bolt:on ? [UIColor colorWithRed:0.35 green:0.75 blue:1 alpha:1] : [FGTheme muted]];
		[b setImage:icon forState:UIControlStateNormal];
		b.backgroundColor = on ? [FGTheme surface2] : [UIColor clearColor];
		b.layer.borderColor = (on ? [FGTheme accent] : [FGTheme border]).CGColor;
	}
}

- (void)quickTapped:(UIButton *)b {
	NSString *key = self.quickKeys[b.tag - 100];
	NSMutableDictionary *f = [FGFiltersViewController stored];
	f[key] = @(![f[key] boolValue]);
	[FGFiltersViewController store:f];
	[self refreshQuickFilters];
	[self reload];
}

- (void)terminal {
	[self.navigationController pushViewController:[FGTerminalViewController new] animated:YES];
}

- (void)filters {
	FGFiltersViewController *f = [[FGFiltersViewController alloc] initWithStyle:UITableViewStyleGrouped];
	__weak typeof(self) weakSelf = self;
	f.onChange = ^{ [weakSelf reload]; };
	[self.navigationController pushViewController:f animated:YES];
}

- (void)reload {
	self.nextPage = 1;
	[self loadMore:YES];
}

- (void)loadMore:(BOOL)reset {
	if (self.loading || self.nextPage <= 0) { [self.grid.refreshControl endRefreshing]; return; }
	self.loading = YES;
	[FGAPI cascadePage:self.nextPage filters:[FGFiltersViewController currentFilters] completion:^(id json, NSInteger status, NSError *error) {
		self.loading = NO;
		[self.grid.refreshControl endRefreshing];
		if (error) {
			if (reset) { self.empty.text = error.localizedDescription; self.empty.hidden = NO; }
			return;
		}
		if (reset) [self.profiles removeAllObjects];
		for (NSDictionary *item in [FGUtil value:json path:@"items"]) {
			NSString *type = item[@"type"];
			NSDictionary *data = item[@"data"];
			if (![data isKindOfClass:[NSDictionary class]]) continue;
			if ([type isEqualToString:@"sponsored_profile_v1"]) data = data[@"alternativeProfile"];
			if (![data isKindOfClass:[NSDictionary class]] || !data[@"profileId"]) continue;
			[self.profiles addObject:data];
		}
		id next = [FGUtil value:json path:@"nextPage"];
		self.nextPage = [next isKindOfClass:[NSNumber class]] ? [next integerValue] : 0;
		self.empty.text = L(@"Nobody around with these filters.");
		self.empty.hidden = self.profiles.count > 0;
		[self.grid reloadData];
	}];
}

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
	return self.profiles.count;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
	FGProfileCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"p" forIndexPath:indexPath];
	[cell configure:self.profiles[indexPath.item]];
	if (indexPath.item > (NSInteger)self.profiles.count - 9) [self loadMore:NO];
	return cell;
}

- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
	NSInteger columns = MAX(3, [[NSUserDefaults standardUserDefaults] integerForKey:@"fg.grid.columns"]);
	CGFloat width = collectionView.bounds.size.width - 4;
	CGFloat side = floor((width - 2 * (columns - 1)) / columns);
	return CGSizeMake(side, side);
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
	NSString *pid = [FGUtil str:self.profiles[indexPath.item][@"profileId"]];
	[self.navigationController pushViewController:[[FGProfileViewController alloc] initWithProfileId:pid] animated:YES];
}

@end

#pragma mark - Filters (stored locally, sent as cascade query parameters)

@interface FGFiltersViewController ()
@property (nonatomic, strong) NSArray *genderOptions;
@end

@implementation FGFiltersViewController

+ (NSMutableDictionary *)stored {
	return [[[NSUserDefaults standardUserDefaults] dictionaryForKey:@"fg.filters"] mutableCopy] ?: [NSMutableDictionary dictionary];
}

+ (void)store:(NSDictionary *)filters {
	[[NSUserDefaults standardUserDefaults] setObject:filters forKey:@"fg.filters"];
}

+ (NSDictionary *)currentFilters {
	// Same rules as open-grind's buildCascadeQuery: booleans only when on, lists only when
	// non-empty (comma-joined by FGQuery), ranges sent with both ends filled from the bounds,
	// and only when they narrow the full range.
	NSDictionary *f = [self stored];
	NSMutableDictionary *q = [NSMutableDictionary dictionary];
	for (NSArray *t in [self toggles]) if ([f[t[0]] boolValue]) q[t[0]] = (__bridge id)kCFBooleanTrue;
	NSMutableArray *listKeys = [NSMutableArray arrayWithObject:@"genders"];
	for (NSArray *l in [self lists]) [listKeys addObject:l[0]];
	for (NSString *k in listKeys) { id v = f[k]; if ([v isKindOfClass:[NSArray class]] && [v count]) q[k] = v; }
	NSArray *bounds = @[@[@"age", @18, @99], @[@"heightCm", @121, @241], @[@"weightGrams", @40823, @272156]];
	for (NSArray *b in bounds) {
		NSString *minKey = [b[0] stringByAppendingString:@"Min"], *maxKey = [b[0] stringByAppendingString:@"Max"];
		double lo = [b[1] doubleValue], hi = [b[2] doubleValue];
		double mn = [f[minKey] doubleValue] > 0 ? MAX(lo, MIN(hi, [f[minKey] doubleValue])) : lo;
		double mx = [f[maxKey] doubleValue] > 0 ? MAX(lo, MIN(hi, [f[maxKey] doubleValue])) : hi;
		if (mn > mx) { double t = mn; mn = mx; mx = t; }
		if (mn == lo && mx == hi) continue;
		q[minKey] = @((long long)llround(mn)); q[maxKey] = @((long long)llround(mx));
	}
	return q;
}

+ (NSArray *)toggles {
	return @[@[@"favorites", @"★ Favorites"], @[@"onlineOnly", @"● Online now"], @[@"rightNow", @"⚡ Right Now"],
		@[@"photoOnly", @"With photos"], @[@"faceOnly", @"Face photos"], @[@"hasAlbum", @"Has albums"],
		@[@"notRecentlyChatted", @"Haven't chatted today"], @[@"fresh", @"New faces"]];
}

// key, title, options (@[value, label])
+ (NSArray *)lists {
	return @[
		@[@"sexualPositions", @"Position", @[@[@1, @"Top"], @[@2, @"Bottom"], @[@3, @"Versatile"], @[@4, @"Vers bottom"], @[@5, @"Vers top"], @[@6, @"Side"]]],
		@[@"tribes", @"Tribes", @[@[@1, @"Bear"], @[@2, @"Clean-cut"], @[@3, @"Daddy"], @[@4, @"Discreet"], @[@5, @"Geek"], @[@6, @"Jock"], @[@7, @"Leather"], @[@8, @"Otter"], @[@9, @"Poz"], @[@10, @"Rugged"], @[@11, @"Trans"], @[@12, @"Twink"], @[@13, @"Sober"]]],
		@[@"bodyTypes", @"Body type", @[@[@1, @"Toned"], @[@2, @"Average"], @[@3, @"Large"], @[@4, @"Muscular"], @[@5, @"Slim"], @[@6, @"Stocky"]]],
		@[@"lookingFor", @"Looking for", @[@[@2, @"Chat"], @[@3, @"Dates"], @[@4, @"Friends"], @[@5, @"Networking"], @[@6, @"Relationship"], @[@7, @"Hookups"]]],
		@[@"meetAt", @"Meet at", @[@[@1, @"My place"], @[@2, @"Your place"], @[@3, @"Bar"], @[@4, @"Coffee shop"], @[@5, @"Restaurant"]]],
		@[@"nsfwPics", @"Accepts NSFW pics", @[@[@1, @"Never"], @[@2, @"Not at first"], @[@3, @"Yes please"]]],
		@[@"relationshipStatuses", @"Relationship status", @[@[@1, @"Single"], @[@2, @"Dating"], @[@3, @"Exclusive"], @[@4, @"Committed"], @[@5, @"Partnered"], @[@6, @"Engaged"], @[@7, @"Married"], @[@8, @"Open relationship"]]],
		@[@"sexualHealth", @"Health practices", @[@[@1, @"Condoms"], @[@2, @"DoxyPEP"], @[@3, @"PrEP"], @[@4, @"HIV undetectable"], @[@5, @"Prefer to discuss"]]],
	];
}

// key, title, unit
+ (NSArray *)ranges {
	return @[@[@"ageMin", @"Minimum age", @""], @[@"ageMax", @"Maximum age", @""],
		@[@"heightCmMin", @"Minimum height", @"cm"], @[@"heightCmMax", @"Maximum height", @"cm"],
		@[@"weightGramsMin", @"Minimum weight", @"kg"], @[@"weightGramsMax", @"Maximum weight", @"kg"]];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = L(@"Filters");
	self.tableView.backgroundColor = [FGTheme background];
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:L(@"Reset") style:UIBarButtonItemStylePlain target:self action:@selector(reset)];
	[FGAPI genders:^(id json, NSInteger s, NSError *e) {
		NSMutableArray *opts = [NSMutableArray array];
		NSArray *list = [json isKindOfClass:[NSArray class]] ? json : [FGUtil value:json path:@"genders"];
		for (NSDictionary *g in list) {
			if (![g isKindOfClass:[NSDictionary class]] || !g[@"genderId"]) continue;
			NSString *label = [FGUtil str:g[@"genderPlural"]].length ? [FGUtil str:g[@"genderPlural"]] : [FGUtil str:g[@"gender"]];
			[opts addObject:@[g[@"genderId"], label]];
		}
		self.genderOptions = opts;
		[self.tableView reloadData];
	}];
}

- (void)reset {
	[FGFiltersViewController store:@{}];
	[self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self.tableView reloadData]; }

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	if (self.isMovingFromParentViewController && self.onChange) self.onChange();
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	if (section == 0) return [FGFiltersViewController toggles].count;
	if (section == 1) return [FGFiltersViewController ranges].count;
	return [FGFiltersViewController lists].count + 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	return L((@[@"Show", @"Age, height, weight", @"Details"][section]));
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	return section == 2 ? @"Grindr may reserve some filters to subscribers and ignore them for free accounts." : nil;
}

- (NSString *)summary:(NSArray *)selected options:(NSArray *)options {
	if (!selected.count) return @"Any";
	NSMutableArray *names = [NSMutableArray array];
	for (NSArray *o in options) if ([selected containsObject:o[0]]) [names addObject:L(o[1])];
	return names.count > 2 ? [NSString stringWithFormat:L(@"%lu selected"), (unsigned long)names.count] : [names componentsJoinedByString:@", "];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
	cell.textLabel.textColor = [FGTheme text];
	cell.detailTextLabel.textColor = [FGTheme muted];
	cell.backgroundColor = [FGTheme surface];
	NSDictionary *f = [FGFiltersViewController stored];
	if (indexPath.section == 0) {
		NSArray *t = [FGFiltersViewController toggles][indexPath.row];
		cell.textLabel.text = L(t[1]);
		UISwitch *sw = [UISwitch new];
		sw.on = [f[t[0]] boolValue];
		sw.tag = indexPath.row;
		[sw addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
		cell.accessoryView = sw;
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
	} else if (indexPath.section == 1) {
		NSArray *r = [FGFiltersViewController ranges][indexPath.row];
		cell.textLabel.text = L(r[1]);
		double v = [f[r[0]] doubleValue];
		if ([r[0] hasPrefix:@"weight"]) v /= 1000.0;
		cell.detailTextLabel.text = v > 0 ? [NSString stringWithFormat:@"%.0f %@", v, r[2]] : L(@"Any");
		cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
	} else if (indexPath.row == 0) {
		cell.textLabel.text = L(@"Gender");
		cell.detailTextLabel.text = [self summary:f[@"genders"] options:self.genderOptions ?: @[]];
		cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
	} else {
		NSArray *l = [FGFiltersViewController lists][indexPath.row - 1];
		cell.textLabel.text = L(l[1]);
		cell.detailTextLabel.text = [self summary:f[l[0]] options:l[2]];
		cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
	}
	return cell;
}

- (void)toggled:(UISwitch *)sw {
	NSMutableDictionary *f = [FGFiltersViewController stored];
	f[[FGFiltersViewController toggles][sw.tag][0]] = @(sw.on);
	[FGFiltersViewController store:f];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	if (indexPath.section == 0) return;
	if (indexPath.section == 1) {
		NSArray *r = [FGFiltersViewController ranges][indexPath.row];
		UIAlertController *a = [UIAlertController alertControllerWithTitle:L(r[1]) message:L(@"Leave empty for any") preferredStyle:UIAlertControllerStyleAlert];
		[a addTextFieldWithConfigurationHandler:^(UITextField *t) { t.keyboardType = UIKeyboardTypeNumberPad; t.placeholder = r[2]; }];
		[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
		[a addAction:[UIAlertAction actionWithTitle:L(@"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			NSMutableDictionary *f = [FGFiltersViewController stored];
			double v = a.textFields.firstObject.text.doubleValue;
			if ([r[0] hasPrefix:@"weight"]) v *= 1000.0;
			if ([r[0] hasPrefix:@"age"] && v > 0 && v < 18) v = 18;
			if (v > 0) f[r[0]] = @((NSInteger)v); else [f removeObjectForKey:r[0]];
			[FGFiltersViewController store:f];
			[tableView reloadData];
		}]];
		[self presentViewController:a animated:YES completion:nil];
		return;
	}
	NSString *key = indexPath.row == 0 ? @"genders" : [FGFiltersViewController lists][indexPath.row - 1][0];
	NSString *title = indexPath.row == 0 ? L(@"Gender") : L([FGFiltersViewController lists][indexPath.row - 1][1]);
	NSArray *options = indexPath.row == 0 ? (self.genderOptions ?: @[]) : [FGFiltersViewController lists][indexPath.row - 1][2];
	FGChecklistViewController *c = [[FGChecklistViewController alloc] initWithTitle:title options:options
		selected:[FGFiltersViewController stored][key] onChange:^(NSArray *selected) {
		NSMutableDictionary *f = [FGFiltersViewController stored];
		f[key] = selected ?: @[];
		[FGFiltersViewController store:f];
	}];
	[self.navigationController pushViewController:c animated:YES];
}

@end

#pragma mark - Profile

@interface FGProfileViewController () <UIScrollViewDelegate>
@property (nonatomic, copy) NSString *profileId;
@property (nonatomic, strong) NSDictionary *profile;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIScrollView *photos;
@property (nonatomic, strong) UIPageControl *pager;
@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, strong) NSArray<NSString *> *hashes;
@property (nonatomic, strong) NSArray *albums;
@property (nonatomic) BOOL favorite;
@property (nonatomic) BOOL isMe;
@end

@implementation FGProfileViewController

- (instancetype)initWithProfileId:(NSString *)profileId {
	if ((self = [super init])) _profileId = [profileId copy];
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [FGTheme background];
	self.isMe = [self.profileId isEqualToString:[FGCore shared].profileId];
	if (!self.isMe) {
		self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"•••" style:UIBarButtonItemStylePlain target:self action:@selector(more)];
	}

	self.scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
	self.scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:self.scroll];

	CGFloat w = self.view.bounds.size.width;
	self.photos = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, w, w)];
	self.photos.pagingEnabled = YES;
	self.photos.showsHorizontalScrollIndicator = NO;
	self.photos.delegate = self;
	self.photos.backgroundColor = [FGTheme surface2];
	[self.photos addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openPhotos)]];
	[self.scroll addSubview:self.photos];
	self.pager = [[UIPageControl alloc] initWithFrame:CGRectMake(0, w - 28, w, 20)];
	self.pager.currentPageIndicatorTintColor = [FGTheme accent];
	self.pager.hidesForSinglePage = YES;
	[self.scroll addSubview:self.pager];

	self.stack = [UIStackView new];
	self.stack.axis = UILayoutConstraintAxisVertical;
	self.stack.spacing = 10;
	self.stack.frame = CGRectMake(16, w + 14, w - 32, 10);
	[self.scroll addSubview:self.stack];

	[self load];
	if (!self.isMe) [FGAPI recordView:self.profileId];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	if (self.isMe && self.profile) [self load];   // back from editing
}

- (void)load {
	[FGAPI profile:self.profileId completion:^(id json, NSInteger status, NSError *error) {
		NSDictionary *p = [[FGUtil value:json path:@"profiles"] firstObject];
		if (error || ![p isKindOfClass:[NSDictionary class]]) {
			[FGUtil alert:self title:L(@"Profile unavailable") message:error.localizedDescription];
			return;
		}
		NSString *name = [FGUtil str:p[@"displayName"]];
		if ([name isEqualToString:@"4"]) { [self showBlocked]; return; }   // blocked (Open Grind's convention)
		if ([name isEqualToString:@"3"]) { [FGUtil alert:self title:L(@"Profile unavailable") message:nil]; return; }
		self.profile = p;
		self.favorite = [p[@"isFavorite"] boolValue];
		[self render];
	}];
	if (self.isMe) return;
	[FGAPI sharedAlbumsOf:self.profileId completion:^(id json, NSInteger status, NSError *error) {
		NSArray *albums = [FGUtil value:json path:@"albums"];
		self.albums = [albums isKindOfClass:[NSArray class]] ? albums : @[];
		if (self.profile) [self render];
	}];
}

- (UILabel *)line:(NSString *)text size:(CGFloat)size color:(UIColor *)color {
	UILabel *l = [UILabel new];
	l.text = text;
	l.numberOfLines = 0;
	l.font = [UIFont systemFontOfSize:size];
	l.textColor = color;
	return l;
}

- (void)render {
	NSDictionary *p = self.profile;
	self.title = [FGUtil str:p[@"displayName"]];
	NSMutableArray *hashes = [NSMutableArray array];
	for (NSDictionary *m in p[@"medias"]) {
		NSString *h = [FGUtil str:m[@"mediaHash"]];
		if (h.length) [hashes addObject:h];
	}
	self.hashes = hashes;
	for (UIView *v in self.photos.subviews) [v removeFromSuperview];
	CGFloat w = self.photos.bounds.size.width;
	for (NSUInteger i = 0; i < hashes.count; i++) {
		UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(i * w, 0, w, w)];
		iv.contentMode = UIViewContentModeScaleAspectFill;
		iv.clipsToBounds = YES;
		[iv fg_setURL:[FGUtil fullURL:hashes[i]] placeholder:nil];
		[self.photos addSubview:iv];
	}
	self.photos.contentSize = CGSizeMake(MAX(1, hashes.count) * w, w);
	self.pager.numberOfPages = hashes.count;

	for (UIView *v in self.stack.arrangedSubviews) [v removeFromSuperview];

	NSMutableArray *head = [NSMutableArray array];
	NSString *name = [FGUtil str:p[@"displayName"]];
	if (name.length) [head addObject:name];
	if (p[@"age"] && p[@"age"] != [NSNull null]) [head addObject:[FGUtil str:p[@"age"]]];
	UILabel *title = [self line:[head componentsJoinedByString:@", "] size:24 color:[FGTheme text]];
	if (self.isMe) title.text = [title.text stringByAppendingString:L(@"  (you)")];
	title.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold];
	[self.stack addArrangedSubview:title];

	NSMutableArray *meta = [NSMutableArray array];
	if ([FGUtil isOnline:p[@"onlineUntil"]]) [meta addObject:@"Online"];
	else if (p[@"lastSeen"]) [meta addObject:[NSString stringWithFormat:L(@"Seen %@ ago"), [FGUtil agoText:p[@"lastSeen"]]]];
	NSString *dist = [FGUtil distanceText:p[@"distance"]];
	if (dist.length) [meta addObject:dist];
	if (meta.count) [self.stack addArrangedSubview:[self line:[meta componentsJoinedByString:@" · "] size:14 color:[FGTheme muted]]];
	UIButton *idButton = [UIButton buttonWithType:UIButtonTypeSystem];
	[idButton setTitle:[NSString stringWithFormat:L(@"ID %@  ·  copy"), self.profileId] forState:UIControlStateNormal];
	[idButton setTitleColor:[FGTheme muted] forState:UIControlStateNormal];
	idButton.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
	idButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
	[idButton addTarget:self action:@selector(copyId:) forControlEvents:UIControlEventTouchUpInside];
	[self.stack addArrangedSubview:idButton];

	UIStackView *actions = [UIStackView new];
	actions.axis = UILayoutConstraintAxisHorizontal;
	actions.distribution = UIStackViewDistributionFillEqually;
	actions.spacing = 8;
	if (self.isMe) {
		// My own profile, as others see it: edit instead of chat/tap/block.
		UIButton *edit = [FGTheme primaryButton:L(@"Edit profile")];
		[edit addTarget:self action:@selector(editMine) forControlEvents:UIControlEventTouchUpInside];
		UIButton *photos = [FGTheme secondaryButton:L(@"My photos")];
		[photos addTarget:self action:@selector(myPhotos) forControlEvents:UIControlEventTouchUpInside];
		[actions addArrangedSubview:edit];
		[actions addArrangedSubview:photos];
	}
	UIButton *chat = [FGTheme primaryButton:L(@"Message")];
	[chat addTarget:self action:@selector(chat) forControlEvents:UIControlEventTouchUpInside];
	UIButton *tap = [FGTheme secondaryButton:L(@"Tap")];
	[tap addTarget:self action:@selector(tap) forControlEvents:UIControlEventTouchUpInside];
	UIButton *fav = [FGTheme secondaryButton:self.favorite ? L(@"★ Saved") : L(@"☆ Save")];
	[fav addTarget:self action:@selector(toggleFavorite:) forControlEvents:UIControlEventTouchUpInside];
	if (!self.isMe) {
		[actions addArrangedSubview:chat];
		[actions addArrangedSubview:tap];
		[actions addArrangedSubview:fav];
	}
	[self.stack addArrangedSubview:actions];

	NSString *about = [FGUtil str:p[@"aboutMe"]];
	if (about.length) [self.stack addArrangedSubview:[self line:about size:15 color:[FGTheme text]]];

	NSMutableArray *facts = [NSMutableArray array];
	if ([p[@"height"] doubleValue] > 0) [facts addObject:[NSString stringWithFormat:L(@"Height: %.0f cm"), [p[@"height"] doubleValue]]];
	if ([p[@"weight"] doubleValue] > 0) [facts addObject:[NSString stringWithFormat:L(@"Weight: %.0f kg"), [p[@"weight"] doubleValue] / 1000.0]];
	NSArray *tags = p[@"profileTags"];
	if ([tags isKindOfClass:[NSArray class]] && tags.count) [facts addObject:[@"Tags: " stringByAppendingString:[tags componentsJoinedByString:@", "]]];
	if ([p[@"rightNow"] isKindOfClass:[NSString class]] && ![p[@"rightNow"] isEqualToString:@"NOT_ACTIVE"]) [facts addObject:@"Right Now active"];
	for (NSString *f in facts) [self.stack addArrangedSubview:[self line:f size:14 color:[FGTheme muted]]];

	if (self.albums.count) {
		UILabel *h = [self line:@"Albums shared with you" size:17 color:[FGTheme text]];
		h.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
		[self.stack addArrangedSubview:h];
		NSInteger i = 0;
		for (NSDictionary *album in self.albums) {
			NSString *label = [FGUtil str:album[@"albumName"]];
			if (!label.length) label = @"Album";
			NSInteger count = [album[@"contentCount"] integerValue];
			if (count) label = [label stringByAppendingFormat:@" (%ld)", (long)count];
			UIButton *b = [FGTheme secondaryButton:label];
			b.tag = i++;
			[b addTarget:self action:@selector(openAlbum:) forControlEvents:UIControlEventTouchUpInside];
			[self.stack addArrangedSubview:b];
		}
	}

	CGSize fit = [self.stack systemLayoutSizeFittingSize:CGSizeMake(self.stack.bounds.size.width, UILayoutFittingCompressedSize.height)
		withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
	CGRect f = self.stack.frame;
	f.size.height = fit.height;
	self.stack.frame = f;
	self.scroll.contentSize = CGSizeMake(self.view.bounds.size.width, CGRectGetMaxY(f) + 30);
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
	if (scrollView == self.photos) self.pager.currentPage = (NSInteger)round(scrollView.contentOffset.x / MAX(1, scrollView.bounds.size.width));
}

- (void)openPhotos {
	if (!self.hashes.count) return;
	NSMutableArray *urls = [NSMutableArray array];
	for (NSString *h in self.hashes) [urls addObject:[FGUtil fullURL:h]];
	// Public profile photos: saving allowed (Free Grind feature).
	FGPhotoViewer *viewer = [[FGPhotoViewer alloc] initWithURLs:urls index:self.pager.currentPage allowSave:YES];
	[self presentViewController:viewer animated:YES completion:nil];
}

- (void)copyId:(UIButton *)b {
	[UIPasteboard generalPasteboard].string = self.profileId;
	[b setTitle:[NSString stringWithFormat:L(@"ID %@  ·  copied"), self.profileId] forState:UIControlStateNormal];
}

// Blocked page (like Open Grind): the profile is replaced by an Unblock
// button; Back leaves it.
- (void)showBlocked {
	for (UIView *v in self.stack.arrangedSubviews) [v removeFromSuperview];
	for (UIView *v in self.photos.subviews) [v removeFromSuperview];
	self.pager.numberOfPages = 0;
	self.navigationItem.rightBarButtonItem = nil;
	UILabel *t = [self line:@"Blocked" size:22 color:[FGTheme text]];
	t.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
	[self.stack addArrangedSubview:t];
	[self.stack addArrangedSubview:[self line:@"You won't see each other anymore. Go back to leave, or unblock." size:15 color:[FGTheme muted]]];
	UIButton *unblock = [FGTheme secondaryButton:L(@"Unblock")];
	[unblock addTarget:self action:@selector(unblock) forControlEvents:UIControlEventTouchUpInside];
	[self.stack addArrangedSubview:unblock];
	CGRect f = self.stack.frame;
	f.size.height = 160;
	self.stack.frame = f;
}

- (void)unblock {
	[FGAPI block:self.profileId on:NO completion:^(id json, NSInteger s, NSError *e) {
		if (e) { [FGUtil alert:self title:L(@"Unblock failed") message:e.localizedDescription]; return; }
		self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"•••" style:UIBarButtonItemStylePlain target:self action:@selector(more)];
		[self load];
	}];
}

- (void)editMine {
	[self.navigationController pushViewController:[[FGEditProfileViewController alloc] initWithStyle:UITableViewStyleGrouped] animated:YES];
}

- (void)myPhotos {
	[self.navigationController pushViewController:[[FGMyPhotosViewController alloc] initWithCollectionViewLayout:[UICollectionViewFlowLayout new]] animated:YES];
}

- (void)openAlbum:(UIButton *)b {
	NSDictionary *album = self.albums[b.tag];
	FGAlbumViewController *vc = [[FGAlbumViewController alloc] initWithAlbumId:[FGUtil str:album[@"albumId"]] title:[FGUtil str:album[@"albumName"]] mine:NO];
	[self.navigationController pushViewController:vc animated:YES];
}

- (void)chat {
	FGChatViewController *vc = [[FGChatViewController alloc] initWithConversationId:nil profileId:self.profileId name:[FGUtil str:self.profile[@"displayName"]]];
	[self.navigationController pushViewController:vc animated:YES];
}

- (void)tap {
	UIAlertController *a = [UIAlertController alertControllerWithTitle:L(@"Send a tap") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
	NSArray *types = @[L(@"Friendly"), L(@"Hot"), L(@"Looking")];
	for (NSUInteger i = 0; i < types.count; i++) {
		[a addAction:[UIAlertAction actionWithTitle:types[i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[FGAPI sendTap:self.profileId type:(NSInteger)i completion:^(id json, NSInteger s, NSError *e) {
				if (e) [FGUtil alert:self title:L(@"Tap failed") message:e.localizedDescription];
				else [FGUtil alert:self title:[json[@"isMutual"] boolValue] ? L(@"It's mutual!") : L(@"Tap sent") message:nil];
			}];
		}]];
	}
	[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
	[self presentViewController:a animated:YES completion:nil];
}

- (void)toggleFavorite:(UIButton *)b {
	BOOL on = !self.favorite;
	[FGAPI favorite:self.profileId on:on completion:^(id json, NSInteger s, NSError *e) {
		if (e) { [FGUtil alert:self title:L(@"Could not update favorites") message:e.localizedDescription]; return; }
		self.favorite = on;
		[b setTitle:on ? L(@"★ Saved") : L(@"☆ Save") forState:UIControlStateNormal];
	}];
}

- (void)more {
	UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Private note") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self editNote]; }]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Hide from my grid") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
		[FGAPI hide:self.profileId on:YES completion:^(id json, NSInteger s, NSError *e) {
			[FGUtil alert:self title:e ? L(@"Hide failed") : L(@"Hidden") message:e ? e.localizedDescription : L(@"Unhide it in Me → Hidden profiles.")];
		}];
	}]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Block") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
		NSString *name = [FGUtil str:self.profile[@"displayName"]];
		UIAlertController *c = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:L(@"Block %@?"), name.length ? name : L(@"this profile")]
			message:L(@"You won't see each other anymore, and your conversation disappears.") preferredStyle:UIAlertControllerStyleAlert];
		[c addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
		[c addAction:[UIAlertAction actionWithTitle:L(@"Block") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *y) {
			[FGAPI block:self.profileId on:YES completion:^(id json, NSInteger s, NSError *e) {
				if (e) [FGUtil alert:self title:L(@"Block failed") message:e.localizedDescription];
				else [self showBlocked];
			}];
		}]];
		[self presentViewController:c animated:YES completion:nil];
	}]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Report") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { [self report]; }]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
	[self presentViewController:a animated:YES completion:nil];
}

- (void)editNote {
	[FGAPI note:self.profileId completion:^(id json, NSInteger s, NSError *e) {
		UIAlertController *a = [UIAlertController alertControllerWithTitle:L(@"Private note") message:L(@"Only you can see it") preferredStyle:UIAlertControllerStyleAlert];
		[a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.text = [FGUtil str:[FGUtil value:json path:@"notes"]]; }];
		[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
		[a addAction:[UIAlertAction actionWithTitle:L(@"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[FGAPI setNote:self.profileId text:a.textFields.firstObject.text completion:^(id j, NSInteger st, NSError *err) {
				if (err) [FGUtil alert:self title:L(@"Could not save the note") message:err.localizedDescription];
			}];
		}]];
		[self presentViewController:a animated:YES completion:nil];
	}];
}

- (void)report {
	NSArray *reasons = @[@[@"Spam", @"SPAM"], @[@"Harassment or bullying", @"HARASSMENT_BULLYING"], @[@"Hate or discrimination", @"HATE_DISCRIMINATION"],
		@[@"Nudity in public photos", @"NUDITY_PORNOGRAPHY"], @[@"Underage", @"UNDERAGE"], @[@"Impersonation", @"IMPERSONATION"],
		@[@"Illegal activity", @"ILLEGAL_ACTIVITY"], @[@"Serious incident in person", @"SERIOUS_IN_PERSON_INCIDENT"]];
	UIAlertController *a = [UIAlertController alertControllerWithTitle:L(@"Report") message:L(@"Why are you reporting this profile?") preferredStyle:UIAlertControllerStyleActionSheet];
	for (NSArray *r in reasons) {
		[a addAction:[UIAlertAction actionWithTitle:L(r[0]) style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[FGAPI report:self.profileId reason:r[1] comment:@"" completion:^(id j, NSInteger s, NSError *e) {
				[FGUtil alert:self title:e ? L(@"Report failed") : L(@"Report sent") message:e.localizedDescription];
			}];
		}]];
	}
	[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
	[self presentViewController:a animated:YES completion:nil];
}

@end
