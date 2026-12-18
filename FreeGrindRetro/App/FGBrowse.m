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

	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Filters" style:UIBarButtonItemStylePlain target:self action:@selector(filters)];
	self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Location" style:UIBarButtonItemStylePlain target:self action:@selector(location)];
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
	self.navigationItem.leftBarButtonItem.title = [FGLocation shared].manual ? @"📍 Moved" : @"Location";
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
		self.empty.text = @"Nobody around with these filters.";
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

@implementation FGFiltersViewController

+ (NSDictionary *)currentFilters {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSMutableDictionary *f = [NSMutableDictionary dictionary];
	if ([d boolForKey:@"fg.f.online"]) f[@"onlineOnly"] = @YES;
	if ([d boolForKey:@"fg.f.photo"]) f[@"photoOnly"] = @YES;
	if ([d boolForKey:@"fg.f.face"]) f[@"faceOnly"] = @YES;
	if ([d boolForKey:@"fg.f.notchatted"]) f[@"notRecentlyChatted"] = @YES;
	if ([d boolForKey:@"fg.f.album"]) f[@"hasAlbum"] = @YES;
	if ([d boolForKey:@"fg.f.fresh"]) f[@"fresh"] = @YES;
	if ([d boolForKey:@"fg.f.rightnow"]) f[@"rightNow"] = @YES;
	if ([d boolForKey:@"fg.f.favorites"]) f[@"favorites"] = @YES;
	NSInteger ageMin = [d integerForKey:@"fg.f.ageMin"], ageMax = [d integerForKey:@"fg.f.ageMax"];
	if (ageMin >= 18) f[@"ageMin"] = @(ageMin);
	if (ageMax >= 18) f[@"ageMax"] = @(ageMax);
	return f;
}

- (NSArray *)toggles {
	return @[@[@"Online now", @"fg.f.online"], @[@"With photo", @"fg.f.photo"], @[@"Face photo", @"fg.f.face"],
		@[@"Not chatted recently", @"fg.f.notchatted"], @[@"Has album", @"fg.f.album"], @[@"New faces", @"fg.f.fresh"],
		@[@"Right Now", @"fg.f.rightnow"], @[@"Favorites", @"fg.f.favorites"]];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"Filters";
	self.tableView.backgroundColor = [FGTheme background];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	if (self.onChange) self.onChange();
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return section == 0 ? self.toggles.count : section == 1 ? 2 : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	return @[@"Show", @"Age", @"Display"][section];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
	cell.textLabel.textColor = [FGTheme text];
	cell.detailTextLabel.textColor = [FGTheme muted];
	cell.backgroundColor = [FGTheme surface];
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	if (indexPath.section == 0) {
		NSArray *t = self.toggles[indexPath.row];
		cell.textLabel.text = t[0];
		UISwitch *s = [UISwitch new];
		s.on = [d boolForKey:t[1]];
		s.tag = indexPath.row;
		[s addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
		cell.accessoryView = s;
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
	} else if (indexPath.section == 1) {
		NSString *key = indexPath.row == 0 ? @"fg.f.ageMin" : @"fg.f.ageMax";
		cell.textLabel.text = indexPath.row == 0 ? @"Minimum age" : @"Maximum age";
		NSInteger v = [d integerForKey:key];
		cell.detailTextLabel.text = v >= 18 ? [NSString stringWithFormat:@"%ld", (long)v] : @"Any";
	} else {
		cell.textLabel.text = @"Grid columns";
		cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld", (long)MAX(3, [d integerForKey:@"fg.grid.columns"])];
	}
	return cell;
}

- (void)toggled:(UISwitch *)s {
	[[NSUserDefaults standardUserDefaults] setBool:s.on forKey:self.toggles[s.tag][1]];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	if (indexPath.section == 0) return;
	if (indexPath.section == 2) {
		NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
		NSInteger c = MAX(3, [d integerForKey:@"fg.grid.columns"]);
		[d setInteger:c >= 5 ? 3 : c + 1 forKey:@"fg.grid.columns"];
		[tableView reloadData];
		return;
	}
	NSString *key = indexPath.row == 0 ? @"fg.f.ageMin" : @"fg.f.ageMax";
	UIAlertController *a = [UIAlertController alertControllerWithTitle:indexPath.row == 0 ? @"Minimum age" : @"Maximum age"
		message:@"Leave empty for any age" preferredStyle:UIAlertControllerStyleAlert];
	[a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.keyboardType = UIKeyboardTypeNumberPad; }];
	[a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
		[[NSUserDefaults standardUserDefaults] setInteger:a.textFields.firstObject.text.integerValue forKey:key];
		[tableView reloadData];
	}]];
	[self presentViewController:a animated:YES completion:nil];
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
			[FGUtil alert:self title:@"Profile unavailable" message:error.localizedDescription];
			return;
		}
		NSString *name = [FGUtil str:p[@"displayName"]];
		if ([name isEqualToString:@"3"] || [name isEqualToString:@"4"]) {
			// Open Grind's magic names: 3 = unavailable, 4 = blocked.
			[FGUtil alert:self title:@"Profile unavailable" message:nil];
			return;
		}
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
	if (self.isMe) title.text = [title.text stringByAppendingString:@"  (you)"];
	title.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold];
	[self.stack addArrangedSubview:title];

	NSMutableArray *meta = [NSMutableArray array];
	if ([FGUtil isOnline:p[@"onlineUntil"]]) [meta addObject:@"Online"];
	else if (p[@"lastSeen"]) [meta addObject:[NSString stringWithFormat:@"Seen %@ ago", [FGUtil agoText:p[@"lastSeen"]]]];
	NSString *dist = [FGUtil distanceText:p[@"distance"]];
	if (dist.length) [meta addObject:dist];
	if (meta.count) [self.stack addArrangedSubview:[self line:[meta componentsJoinedByString:@" · "] size:14 color:[FGTheme muted]]];

	UIStackView *actions = [UIStackView new];
	actions.axis = UILayoutConstraintAxisHorizontal;
	actions.distribution = UIStackViewDistributionFillEqually;
	actions.spacing = 8;
	if (self.isMe) {
		// My own profile, as others see it: edit instead of chat/tap/block.
		UIButton *edit = [FGTheme primaryButton:@"Edit profile"];
		[edit addTarget:self action:@selector(editMine) forControlEvents:UIControlEventTouchUpInside];
		UIButton *photos = [FGTheme secondaryButton:@"My photos"];
		[photos addTarget:self action:@selector(myPhotos) forControlEvents:UIControlEventTouchUpInside];
		[actions addArrangedSubview:edit];
		[actions addArrangedSubview:photos];
	}
	UIButton *chat = [FGTheme primaryButton:@"Message"];
	[chat addTarget:self action:@selector(chat) forControlEvents:UIControlEventTouchUpInside];
	UIButton *tap = [FGTheme secondaryButton:@"Tap"];
	[tap addTarget:self action:@selector(tap) forControlEvents:UIControlEventTouchUpInside];
	UIButton *fav = [FGTheme secondaryButton:self.favorite ? @"★ Saved" : @"☆ Save"];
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
	if ([p[@"height"] doubleValue] > 0) [facts addObject:[NSString stringWithFormat:@"Height: %.0f cm", [p[@"height"] doubleValue]]];
	if ([p[@"weight"] doubleValue] > 0) [facts addObject:[NSString stringWithFormat:@"Weight: %.0f kg", [p[@"weight"] doubleValue] / 1000.0]];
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
	UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Send a tap" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
	NSArray *types = @[@"Friendly", @"Hot", @"Looking"];
	for (NSUInteger i = 0; i < types.count; i++) {
		[a addAction:[UIAlertAction actionWithTitle:types[i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[FGAPI sendTap:self.profileId type:(NSInteger)i completion:^(id json, NSInteger s, NSError *e) {
				if (e) [FGUtil alert:self title:@"Tap failed" message:e.localizedDescription];
				else [FGUtil alert:self title:[json[@"isMutual"] boolValue] ? @"It's mutual!" : @"Tap sent" message:nil];
			}];
		}]];
	}
	[a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[self presentViewController:a animated:YES completion:nil];
}

- (void)toggleFavorite:(UIButton *)b {
	BOOL on = !self.favorite;
	[FGAPI favorite:self.profileId on:on completion:^(id json, NSInteger s, NSError *e) {
		if (e) { [FGUtil alert:self title:@"Could not update favorites" message:e.localizedDescription]; return; }
		self.favorite = on;
		[b setTitle:on ? @"★ Saved" : @"☆ Save" forState:UIControlStateNormal];
	}];
}

- (void)more {
	UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
	[a addAction:[UIAlertAction actionWithTitle:@"Private note" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self editNote]; }]];
	[a addAction:[UIAlertAction actionWithTitle:@"Block" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
		[FGAPI block:self.profileId on:YES completion:^(id json, NSInteger s, NSError *e) {
			if (e) [FGUtil alert:self title:@"Block failed" message:e.localizedDescription];
			else [self.navigationController popViewControllerAnimated:YES];
		}];
	}]];
	[a addAction:[UIAlertAction actionWithTitle:@"Report" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { [self report]; }]];
	[a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[self presentViewController:a animated:YES completion:nil];
}

- (void)editNote {
	[FGAPI note:self.profileId completion:^(id json, NSInteger s, NSError *e) {
		UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Private note" message:@"Only you can see it" preferredStyle:UIAlertControllerStyleAlert];
		[a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.text = [FGUtil str:[FGUtil value:json path:@"notes"]]; }];
		[a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
		[a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[FGAPI setNote:self.profileId text:a.textFields.firstObject.text completion:^(id j, NSInteger st, NSError *err) {
				if (err) [FGUtil alert:self title:@"Could not save the note" message:err.localizedDescription];
			}];
		}]];
		[self presentViewController:a animated:YES completion:nil];
	}];
}

- (void)report {
	NSArray *reasons = @[@[@"Spam", @"SPAM"], @[@"Harassment or bullying", @"HARASSMENT_BULLYING"], @[@"Hate or discrimination", @"HATE_DISCRIMINATION"],
		@[@"Nudity in public photos", @"NUDITY_PORNOGRAPHY"], @[@"Underage", @"UNDERAGE"], @[@"Impersonation", @"IMPERSONATION"],
		@[@"Illegal activity", @"ILLEGAL_ACTIVITY"], @[@"Serious incident in person", @"SERIOUS_IN_PERSON_INCIDENT"]];
	UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Report" message:@"Why are you reporting this profile?" preferredStyle:UIAlertControllerStyleActionSheet];
	for (NSArray *r in reasons) {
		[a addAction:[UIAlertAction actionWithTitle:r[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[FGAPI report:self.profileId reason:r[1] comment:@"" completion:^(id j, NSInteger s, NSError *e) {
				[FGUtil alert:self title:e ? @"Report failed" : @"Report sent" message:e.localizedDescription];
			}];
		}]];
	}
	[a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[self presentViewController:a animated:YES completion:nil];
}

@end
