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
	self.segment = [[UISegmentedControl alloc] initWithItems:@[@"Taps", @"Viewed me"]];
	self.segment.selectedSegmentIndex = 0;
	[self.segment addTarget:self action:@selector(switched) forControlEvents:UIControlEventValueChanged];
	self.navigationItem.titleView = self.segment;
	self.refreshControl = [UIRefreshControl new];
	[self.refreshControl addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
	[self reload];
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reload]; }

- (void)switched { [self.tableView reloadData]; }

- (void)reload {
	[FGAPI taps:^(id json, NSInteger s, NSError *e) {
		self.taps = [FGUtil value:json path:@"profiles"] ?: @[];
		[self.refreshControl endRefreshing];
		[self.tableView reloadData];
	}];
	[FGAPI views:^(id json, NSInteger s, NSError *e) {
		NSArray *profiles = [FGUtil value:json path:@"profiles"] ?: @[];
		self.views = profiles;
		NSArray *previews = [FGUtil value:json path:@"previews"];
		self.viewsNote = [previews isKindOfClass:[NSArray class]] && previews.count && !profiles.count
			? [NSString stringWithFormat:@"%lu people viewed you. Grindr only shows who with a subscription.", (unsigned long)previews.count] : nil;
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
	cell.textLabel.text = name.length ? name : @"Someone";
	NSMutableArray *detail = [NSMutableArray array];
	if (self.segment.selectedSegmentIndex == 0) {
		NSArray *kinds = @[@"Friendly", @"Hot", @"Looking"];
		NSInteger t = [p[@"tapType"] integerValue];
		[detail addObject:(t >= 0 && t < (NSInteger)kinds.count) ? kinds[t] : @"Tap"];
		if ([p[@"isMutual"] boolValue]) [detail addObject:@"mutual"];
		[detail addObject:[FGUtil agoText:p[@"timestamp"]]];
	} else {
		[detail addObject:[NSString stringWithFormat:@"Viewed %@ ago", [FGUtil agoText:p[@"lastViewed"]]]];
		if ([p[@"viewedCount"] integerValue] > 1) [detail addObject:[NSString stringWithFormat:@"%@ times", p[@"viewedCount"]]];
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
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"My post" style:UIBarButtonItemStylePlain target:self action:@selector(compose)];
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
@end

@implementation FGBlockedViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"Blocked";
	self.tableView.backgroundColor = [FGTheme background];
	self.tableView.rowHeight = 60;
	[FGAPI blocks:^(id json, NSInteger s, NSError *e) {
		NSArray *list = [FGUtil value:json path:@"profiles"];
		if (![list isKindOfClass:[NSArray class]]) list = [FGUtil value:json path:@"blocks"];
		self.profiles = [list isKindOfClass:[NSArray class]] ? [list mutableCopy] : [NSMutableArray array];
		[self.tableView reloadData];
	}];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.profiles.count; }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	return self.profiles.count ? @"Swipe left to unblock." : @"Nobody blocked.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = FGPersonCell(tableView);
	cell.accessoryType = UITableViewCellAccessoryNone;
	id item = self.profiles[indexPath.row];
	NSDictionary *p = [item isKindOfClass:[NSDictionary class]] ? item : @{@"profileId": item};
	NSString *name = [FGUtil str:p[@"displayName"]];
	cell.textLabel.text = name.length ? name : [NSString stringWithFormat:@"Profile %@", p[@"profileId"]];
	NSString *hash = [FGUtil str:p[@"mediaHash"]];
	if (!hash.length) hash = [FGUtil str:p[@"profileImageMediaHash"]];
	[cell.imageView fg_setURL:hash.length ? [FGUtil thumbURL:hash] : nil placeholder:FGAvatarPlaceholder()];
	cell.detailTextLabel.text = nil;
	return cell;
}

- (NSString *)tableView:(UITableView *)tableView titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)indexPath { return @"Unblock"; }

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)indexPath {
	id item = self.profiles[indexPath.row];
	NSString *pid = [FGUtil str:[item isKindOfClass:[NSDictionary class]] ? item[@"profileId"] : item];
	[FGAPI block:pid on:NO completion:^(id j, NSInteger s, NSError *e) {
		if (e) { [FGUtil alert:self title:@"Failed" message:e.localizedDescription]; return; }
		[self.profiles removeObjectAtIndex:indexPath.row];
		[self.tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
	}];
}

@end
