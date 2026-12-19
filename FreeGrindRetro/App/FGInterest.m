#import "FG.h"

static UIImage *FGAvatarPlaceholder(void) {
	static UIImage *img;
	if (!img) {
		UIGraphicsBeginImageContextWithOptions(CGSizeMake(52, 52), YES, 0);
		[[FGTheme surface2] setFill];
		UIRectFill(CGRectMake(0, 0, 52, 52));
		img = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
	}
	return img;
}

static UITableViewCell *FGPersonCell(UITableView *tv) {
	UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"person"];
	if (!cell) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"person"];
		cell.backgroundColor = [FGTheme surface];
		cell.textLabel.textColor = [FGTheme text];
		cell.detailTextLabel.textColor = [FGTheme muted];
		cell.detailTextLabel.numberOfLines = 2;
		cell.imageView.layer.cornerRadius = 26;
		cell.imageView.clipsToBounds = YES;
		cell.imageView.contentMode = UIViewContentModeScaleAspectFill;
		cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
	}
	return cell;
}

#pragma mark - Taps and views

@interface FGInterestViewController ()
@property (nonatomic, strong) UISegmentedControl *segment;
@property (nonatomic, strong) NSArray *taps;
@property (nonatomic, strong) NSArray *views;
@property (nonatomic, copy) NSString *viewsNote;
@end

@implementation FGInterestViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.tableView.backgroundColor = [FGTheme background];
	self.tableView.rowHeight = 68;
	self.segment = [[UISegmentedControl alloc] initWithItems:@[L(@"Taps"), L(@"Viewed me")]];
	self.segment.selectedSegmentIndex = 0;
	[self.segment addTarget:self action:@selector(switched) forControlEvents:UIControlEventValueChanged];
	self.navigationItem.titleView = self.segment;
	self.refreshControl = [UIRefreshControl new];
	[self.refreshControl addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
	[self reload];
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reload]; }

- (void)viewDidAppear:(BOOL)animated {
	[super viewDidAppear:animated];
	[[FGNotifier shared] markTapsSeen];
	self.navigationController.tabBarItem.badgeValue = nil;
}

- (void)switched { [self.tableView reloadData]; }

- (void)reload {
	[FGAPI taps:^(id json, NSInteger s, NSError *e) {
		self.taps = [FGUtil value:json path:@"profiles"] ?: @[];
		if (self.view.window) [[FGNotifier shared] markTapsSeen];
		[self.refreshControl endRefreshing];
		[self.tableView reloadData];
	}];
	[FGAPI views:^(id json, NSInteger s, NSError *e) {
		NSArray *profiles = [FGUtil value:json path:@"profiles"] ?: @[];
		self.views = profiles;
		NSArray *previews = [FGUtil value:json path:@"previews"];
		self.viewsNote = [previews isKindOfClass:[NSArray class]] && previews.count && !profiles.count
			? [NSString stringWithFormat:L(@"%lu people viewed you. Grindr only shows who with a subscription."), (unsigned long)previews.count] : nil;
		[self.tableView reloadData];
	}];
}

- (NSArray *)list { return self.segment.selectedSegmentIndex == 0 ? self.taps : self.views; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.list.count; }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	if (self.segment.selectedSegmentIndex == 1) return self.viewsNote;
	return self.taps.count ? nil : @"No taps yet.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = FGPersonCell(tableView);
	NSDictionary *p = self.list[indexPath.row];
	NSString *hash = [FGUtil str:p[@"profileImageMediaHash"]];
	[cell.imageView fg_setURL:hash.length ? [FGUtil thumbURL:hash] : nil placeholder:FGAvatarPlaceholder()];
	NSString *name = [FGUtil str:p[@"displayName"]];
	cell.textLabel.text = name.length ? name : L(@"Someone");
	NSMutableArray *detail = [NSMutableArray array];
	if (self.segment.selectedSegmentIndex == 0) {
		// Tap types: 0 friendly, 1 hot, 2 looking (3 = none).
		NSArray *kinds = @[[@"👋 " stringByAppendingString:L(@"Friendly")], [@"🔥 " stringByAppendingString:L(@"Hot")], [@"😈 " stringByAppendingString:L(@"Looking")]];
		id raw = p[@"tapType"];
		NSInteger t = [raw respondsToSelector:@selector(integerValue)] ? [raw integerValue] : -1;
		NSString *kind = (t >= 0 && t < (NSInteger)kinds.count) ? kinds[t] : @"Tap";
		cell.textLabel.text = [NSString stringWithFormat:@"%@ — %@", kind, cell.textLabel.text];
		if ([p[@"isMutual"] boolValue]) [detail addObject:@"mutual"];
		[detail addObject:[FGUtil agoText:p[@"timestamp"]]];
	} else {
		[detail addObject:[NSString stringWithFormat:L(@"Viewed %@ ago"), [FGUtil agoText:p[@"lastViewed"]]]];
		if ([p[@"viewedCount"] integerValue] > 1) [detail addObject:[NSString stringWithFormat:L(@"%@ times"), p[@"viewedCount"]]];
	}
	NSString *dist = [FGUtil distanceText:p[@"distance"]];
	if (dist.length) [detail addObject:dist];
	if ([FGUtil isOnline:p[@"onlineUntil"]]) [detail addObject:@"online"];
	cell.detailTextLabel.text = [detail componentsJoinedByString:@" · "];
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	NSString *pid = [FGUtil str:self.list[indexPath.row][@"profileId"]];
	[self.navigationController pushViewController:[[FGProfileViewController alloc] initWithProfileId:pid] animated:YES];
}

@end

#pragma mark - Right Now (read the nearby feed)

@interface FGRightNowViewController ()
@property (nonatomic, strong) NSArray *posts;
@property (nonatomic, copy) NSString *note;
@end

@implementation FGRightNowViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.tableView.backgroundColor = [FGTheme background];
	self.tableView.estimatedRowHeight = 90;
	self.tableView.rowHeight = UITableViewAutomaticDimension;
	self.refreshControl = [UIRefreshControl new];
	[self.refreshControl addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:L(@"My post") style:UIBarButtonItemStylePlain target:self action:@selector(compose)];
	[self reload];
}

- (void)compose {
	FGRightNowComposer *c = [FGRightNowComposer new];
	__weak typeof(self) weakSelf = self;
	c.onDone = ^{ [weakSelf reload]; };
	[self.navigationController pushViewController:c animated:YES];
}

- (void)reload {
	[FGAPI rightNowFeed:^(id json, NSInteger s, NSError *e) {
		[self.refreshControl endRefreshing];
		NSMutableArray *posts = [NSMutableArray array];
		for (NSDictionary *item in [FGUtil value:json path:@"items"]) {
			NSString *type = [FGUtil str:item[@"type"]];
			if ([type containsString:@"post"] && ![type containsString:@"locked"] && [item[@"data"] isKindOfClass:[NSDictionary class]]) {
				[posts addObject:item[@"data"]];
			}
		}
		self.posts = posts;
		self.note = e ? e.localizedDescription : (posts.count ? nil : @"No Right Now posts nearby.");
		[self.tableView reloadData];
	}];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.posts.count; }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section { return self.note; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = FGPersonCell(tableView);
	cell.detailTextLabel.numberOfLines = 4;
	NSDictionary *post = self.posts[indexPath.row];
	NSDictionary *profile = [post[@"profile"] isKindOfClass:[NSDictionary class]] ? post[@"profile"] : post;
	NSString *hash = [FGUtil str:profile[@"mediaHash"]];
	[cell.imageView fg_setURL:hash.length ? [FGUtil thumbURL:hash] : nil placeholder:FGAvatarPlaceholder()];
	NSMutableArray *head = [NSMutableArray array];
	NSString *name = [FGUtil str:profile[@"displayName"]];
	[head addObject:name.length ? name : @"Someone"];
	if (profile[@"age"] && profile[@"age"] != [NSNull null]) [head addObject:[FGUtil str:profile[@"age"]]];
	cell.textLabel.text = [head componentsJoinedByString:@", "];
	NSMutableArray *detail = [NSMutableArray array];
	NSString *text = [FGUtil str:post[@"text"]];
	if (text.length) [detail addObject:text];
	NSMutableArray *meta = [NSMutableArray array];
	NSString *dist = [FGUtil distanceText:post[@"distance"] ?: profile[@"distance"]];
	if (dist.length) [meta addObject:dist];
	if (post[@"hosting"] && [post[@"hosting"] boolValue]) [meta addObject:@"can host"];
	if (post[@"posted"]) [meta addObject:[FGUtil agoText:post[@"posted"]]];
	if (meta.count) [detail addObject:[meta componentsJoinedByString:@" · "]];
	cell.detailTextLabel.text = [detail componentsJoinedByString:@"\n"];
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	NSDictionary *post = self.posts[indexPath.row];
	NSDictionary *profile = [post[@"profile"] isKindOfClass:[NSDictionary class]] ? post[@"profile"] : post;
	NSString *pid = [FGUtil str:profile[@"profileId"]];
	if (pid.length) [self.navigationController pushViewController:[[FGProfileViewController alloc] initWithProfileId:pid] animated:YES];
}

@end

#pragma mark - Blocked profiles

@interface FGBlockedViewController ()
@property (nonatomic, strong) NSMutableArray *profiles;
@property (nonatomic, strong) NSMutableDictionary *details;
@end

@implementation FGBlockedViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = L(@"Blocked");
	self.tableView.backgroundColor = [FGTheme background];
	self.tableView.rowHeight = 60;
	self.details = [NSMutableDictionary dictionary];
	[FGAPI blocks:^(id json, NSInteger s, NSError *e) {
		// {"blocking": [{profileId, blockedTime}]}, newest first.
		NSArray *list = [FGUtil value:json path:@"blocking"];
		NSArray *sorted = [list isKindOfClass:[NSArray class]] ? [list sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
			return [b[@"blockedTime"] doubleValue] < [a[@"blockedTime"] doubleValue] ? NSOrderedAscending : NSOrderedDescending;
		}] : @[];
		self.profiles = [sorted mutableCopy];
		if (e) [FGUtil alert:self title:L(@"Could not load the list") message:e.localizedDescription];
		[self.tableView reloadData];
		NSMutableArray *ids = [NSMutableArray array];
		for (NSDictionary *b in sorted) [ids addObject:[FGUtil str:b[@"profileId"]]];
		for (NSUInteger i = 0; i < ids.count; i += 30) {
			[FGAPI profiles:[ids subarrayWithRange:NSMakeRange(i, MIN((NSUInteger)30, ids.count - i))] completion:^(id pj, NSInteger ps, NSError *pe) {
				for (NSDictionary *p in [FGUtil value:pj path:@"profiles"]) self.details[[FGUtil str:p[@"profileId"]]] = p;
				[self.tableView reloadData];
			}];
		}
	}];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.profiles.count; }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	return self.profiles.count ? L(@"Swipe left to unblock.") : L(@"Nobody blocked.");
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = FGPersonCell(tableView);
	cell.accessoryType = UITableViewCellAccessoryNone;
	NSDictionary *b = self.profiles[indexPath.row];
	NSString *pid = [FGUtil str:b[@"profileId"]];
	NSDictionary *p = self.details[pid];
	NSString *name = [FGUtil str:p[@"displayName"]];
	cell.textLabel.text = name.length && ![name isEqualToString:@"4"] ? name : L(@"Blocked profile");
	NSString *hash = [FGUtil str:[[p[@"medias"] firstObject] valueForKey:@"mediaHash"]];
	[cell.imageView fg_setURL:hash.length ? [FGUtil thumbURL:hash] : nil placeholder:FGAvatarPlaceholder()];
	cell.detailTextLabel.text = [NSString stringWithFormat:L(@"ID %@ · blocked %@ ago"), pid, [FGUtil agoText:b[@"blockedTime"]]];
	return cell;
}

- (NSString *)tableView:(UITableView *)tableView titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)indexPath { return @"Unblock"; }

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)indexPath {
	NSString *pid = [FGUtil str:self.profiles[indexPath.row][@"profileId"]];
	[FGAPI block:pid on:NO completion:^(id j, NSInteger s, NSError *e) {
		if (e) { [FGUtil alert:self title:L(@"Failed") message:e.localizedDescription]; return; }
		[self.profiles removeObjectAtIndex:indexPath.row];
		[self.tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
	}];
}

@end

#pragma mark - Albums shared with me

@interface FGReceivedAlbumsViewController ()
@property (nonatomic, strong) NSMutableArray *albums;
@property (nonatomic, copy) NSString *note;
@end

@implementation FGReceivedAlbumsViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = L(@"Shared with me");
	self.tableView.backgroundColor = [FGTheme background];
	self.tableView.rowHeight = 68;
	self.refreshControl = [UIRefreshControl new];
	[self.refreshControl addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
	[self reload];
}

- (void)reload {
	[FGAPI albumsSharedWithMe:^(id json, NSInteger s, NSError *e) {
		[self.refreshControl endRefreshing];
		NSArray *list = [FGUtil value:json path:@"sharedAlbums"];
		self.albums = [list isKindOfClass:[NSArray class]] ? [list mutableCopy] : [NSMutableArray array];
		self.note = e ? e.localizedDescription : (self.albums.count ? L(@"Swipe left to remove an album from your list.") : L(@"Nobody has shared an album with you."));
		[self.tableView reloadData];
	}];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.albums.count; }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section { return self.note; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = FGPersonCell(tableView);
	NSDictionary *a = self.albums[indexPath.row];
	NSDictionary *profile = [a[@"profile"] isKindOfClass:[NSDictionary class]] ? a[@"profile"] : @{};
	NSString *cover = [FGUtil str:[FGUtil value:a path:@"coverContent.location"]];
	NSString *avatar = [FGUtil str:profile[@"profileUrl"]];
	[cell.imageView fg_setURL:cover.length ? cover : (avatar.length ? avatar : nil) placeholder:FGAvatarPlaceholder()];
	NSString *owner = [FGUtil str:profile[@"name"]];
	NSString *name = [FGUtil str:a[@"name"]];
	cell.textLabel.text = [NSString stringWithFormat:@"%@%@", owner.length ? owner : L(@"Someone"),
		name.length ? [@" — " stringByAppendingString:name] : @""];
	NSMutableArray *detail = [NSMutableArray array];
	NSInteger photos = [a[@"imageCount"] integerValue], videos = [a[@"videoCount"] integerValue];
	if (photos) [detail addObject:[NSString stringWithFormat:L(@"%ld photo%@"), (long)photos, photos > 1 ? @"s" : @""]];
	if (videos) [detail addObject:[NSString stringWithFormat:L(@"%ld video%@"), (long)videos, videos > 1 ? @"s" : @""]];
	if ([a[@"hasUnseenContent"] boolValue]) [detail addObject:@"new"];
	if (a[@"expiresAt"]) [detail addObject:[NSString stringWithFormat:L(@"expires in %@"), [FGUtil agoText:@(2 * [[NSDate date] timeIntervalSince1970] * 1000 - [a[@"expiresAt"] doubleValue])]]];
	if (a[@"albumViewable"] && ![a[@"albumViewable"] boolValue]) [detail addObject:@"not viewable"];
	cell.detailTextLabel.text = [detail componentsJoinedByString:@" · "];
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	NSDictionary *a = self.albums[indexPath.row];
	NSString *owner = [FGUtil str:[FGUtil value:a path:@"profile.name"]];
	FGAlbumViewController *vc = [[FGAlbumViewController alloc] initWithAlbumId:[FGUtil str:a[@"albumId"]]
		title:owner.length ? owner : [FGUtil str:a[@"name"]] mine:NO];
	[self.navigationController pushViewController:vc animated:YES];
}

- (NSArray<UITableViewRowAction *> *)tableView:(UITableView *)tableView editActionsForRowAtIndexPath:(NSIndexPath *)indexPath {
	NSDictionary *a = self.albums[indexPath.row];
	NSString *albumId = [FGUtil str:a[@"albumId"]];
	NSString *ownerId = [FGUtil str:a[@"ownerProfileId"]];
	UITableViewRowAction *remove = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleDestructive title:L(@"Remove")
		handler:^(UITableViewRowAction *x, NSIndexPath *ip) {
		[FGAPI removeShareFromMe:albumId completion:^(id j, NSInteger s, NSError *e) {
			if (e && s != 403) { [FGUtil alert:self title:L(@"Failed") message:e.localizedDescription]; return; }
			[self.albums removeObjectAtIndex:ip.row];
			[self.tableView deleteRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationAutomatic];
		}];
	}];
	UITableViewRowAction *profile = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal title:L(@"Profile")
		handler:^(UITableViewRowAction *x, NSIndexPath *ip) {
		if (ownerId.length) [self.navigationController pushViewController:[[FGProfileViewController alloc] initWithProfileId:ownerId] animated:YES];
	}];
	profile.backgroundColor = [FGTheme border];
	return @[remove, profile];
}

@end
