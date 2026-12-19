#import "FG.h"

#pragma mark - Inbox

@interface FGInboxViewController ()
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *entries;
@property (nonatomic) NSInteger nextPage;
@property (nonatomic) BOOL loading;
@property (nonatomic, strong) UISegmentedControl *segment;   // Messages | Albums
@property (nonatomic, strong) NSMutableArray *albums;
@property (nonatomic, strong) UIView *chips;
@end

@implementation FGInboxViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.entries = [NSMutableArray array];
	self.tableView.backgroundColor = [FGTheme background];
	self.tableView.rowHeight = 72;
	self.refreshControl = [UIRefreshControl new];
	[self.refreshControl addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
	self.tableView.allowsMultipleSelectionDuringEditing = YES;
	self.segment = [[UISegmentedControl alloc] initWithItems:@[L(@"Messages"), L(@"Albums")]];
	self.segment.selectedSegmentIndex = 0;
	[self.segment addTarget:self action:@selector(segmentChanged) forControlEvents:UIControlEventValueChanged];
	self.navigationItem.titleView = self.segment;
	self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:L(@"Select") style:UIBarButtonItemStylePlain target:self action:@selector(toggleSelect)];
	[self buildChips];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(wsEvent:) name:FGWSEventNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reload) name:FGInboxChangedNotification object:nil];
	[self reload];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self reload];
}

- (void)wsEvent:(NSNotification *)note {
	NSString *type = note.userInfo[@"type"];
	if ([type hasPrefix:@"chat.v1.message"] || [type hasPrefix:@"chat.v1.conversation"]) {
		[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(reload) object:nil];
		[self performSelector:@selector(reload) withObject:nil afterDelay:0.6];
	}
}

#pragma mark Filters, albums, selection

- (NSArray *)chipDefs {
	return @[@[@"unreadOnly", @"Unread"], @[@"favoritesOnly", @"★ Favorites"], @[@"onlineNowOnly", @"● Online"], @[@"rightNowOnly", @"⚡ Right Now"]];
}

- (NSDictionary *)inboxFilters {
	return [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"fg.inbox.filters"] ?: @{};
}

- (void)buildChips {
	UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 46)];
	scroll.showsHorizontalScrollIndicator = NO;
	CGFloat x = 10;
	NSInteger i = 0;
	for (NSArray *c in self.chipDefs) {
		UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
		[b setTitle:L(c[1]) forState:UIControlStateNormal];
		b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
		CGFloat w = [L(c[1]) sizeWithAttributes:@{NSFontAttributeName: b.titleLabel.font}].width + 26;
		b.frame = CGRectMake(x, 8, w, 30);
		b.layer.cornerRadius = 15;
		b.layer.borderWidth = 1;
		b.tag = 200 + i++;
		[b addTarget:self action:@selector(chipTapped:) forControlEvents:UIControlEventTouchUpInside];
		[scroll addSubview:b];
		x += w + 8;
	}
	scroll.contentSize = CGSizeMake(x, 46);
	self.chips = scroll;
	self.tableView.tableHeaderView = scroll;
	[self refreshChips];
}

- (void)refreshChips {
	NSDictionary *f = self.inboxFilters;
	for (NSUInteger i = 0; i < self.chipDefs.count; i++) {
		UIButton *b = [self.chips viewWithTag:200 + i];
		BOOL on = [f[self.chipDefs[i][0]] boolValue];
		b.backgroundColor = on ? [FGTheme accent] : [FGTheme surface2];
		[b setTitleColor:on ? [FGTheme accentText] : [FGTheme text] forState:UIControlStateNormal];
		b.layer.borderColor = (on ? [FGTheme accent] : [FGTheme border]).CGColor;
	}
}

- (void)chipTapped:(UIButton *)b {
	NSMutableDictionary *f = [self.inboxFilters mutableCopy];
	NSString *key = self.chipDefs[b.tag - 200][0];
	f[key] = @(![f[key] boolValue]);
	[[NSUserDefaults standardUserDefaults] setObject:f forKey:@"fg.inbox.filters"];
	[self refreshChips];
	[self reload];
}

- (BOOL)showingAlbums { return self.segment.selectedSegmentIndex == 1; }

- (void)segmentChanged {
	if (self.tableView.editing) [self toggleSelect];
	self.tableView.tableHeaderView = self.showingAlbums ? nil : self.chips;
	self.navigationItem.leftBarButtonItem.enabled = !self.showingAlbums;
	[self.tableView reloadData];
	[self reload];
}

- (void)toggleSelect {
	BOOL editing = !self.tableView.editing;
	[self.tableView setEditing:editing animated:YES];
	self.navigationItem.leftBarButtonItem.title = editing ? L(@"Done") : L(@"Select");
	self.navigationItem.leftBarButtonItem.style = editing ? UIBarButtonItemStyleDone : UIBarButtonItemStylePlain;
	if (editing) {
		UIBarButtonItem *flex = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
		self.toolbarItems = @[
			[[UIBarButtonItem alloc] initWithTitle:L(@"Pin") style:UIBarButtonItemStylePlain target:self action:@selector(bulkPin)], flex,
			[[UIBarButtonItem alloc] initWithTitle:L(@"Unpin") style:UIBarButtonItemStylePlain target:self action:@selector(bulkUnpin)], flex,
			[[UIBarButtonItem alloc] initWithTitle:L(@"Mute") style:UIBarButtonItemStylePlain target:self action:@selector(bulkMute)], flex,
			[[UIBarButtonItem alloc] initWithTitle:L(@"Read") style:UIBarButtonItemStylePlain target:self action:@selector(bulkRead)], flex,
			[[UIBarButtonItem alloc] initWithTitle:L(@"Delete") style:UIBarButtonItemStylePlain target:self action:@selector(bulkDelete)],
		];
		self.toolbarItems.lastObject.tintColor = [FGTheme danger];
		self.navigationController.toolbar.barStyle = UIBarStyleBlack;
		self.navigationController.toolbar.barTintColor = [FGTheme surface];
		self.navigationController.toolbar.tintColor = [FGTheme accent];
	}
	[self.navigationController setToolbarHidden:!editing animated:YES];
	self.tabBarController.tabBar.hidden = editing;
}

- (NSArray<NSDictionary *> *)selectedEntries {
	NSMutableArray *list = [NSMutableArray array];
	for (NSIndexPath *ip in self.tableView.indexPathsForSelectedRows) {
		if (ip.row < (NSInteger)self.entries.count) [list addObject:self.entries[ip.row]];
	}
	return list;
}

- (void)bulk:(void (^)(NSString *cid, FGJSONBlock done))action {
	NSArray *items = self.selectedEntries;
	if (!items.count) return;
	dispatch_group_t group = dispatch_group_create();
	__block NSInteger failures = 0;
	for (NSDictionary *d in items) {
		dispatch_group_enter(group);
		action([FGUtil str:d[@"conversationId"]], ^(id j, NSInteger s, NSError *e) {
			if (e) failures++;
			dispatch_group_leave(group);
		});
	}
	dispatch_group_notify(group, dispatch_get_main_queue(), ^{
		if (failures) [FGUtil alert:self title:[NSString stringWithFormat:L(@"%ld failed"), (long)failures] message:nil];
		[self toggleSelect];
		[self reload];
	});
}

- (void)bulkPin { [self bulk:^(NSString *cid, FGJSONBlock done) { [FGAPI pinConversation:cid pinned:YES completion:done]; }]; }
- (void)bulkUnpin { [self bulk:^(NSString *cid, FGJSONBlock done) { [FGAPI pinConversation:cid pinned:NO completion:done]; }]; }
- (void)bulkMute { [self bulk:^(NSString *cid, FGJSONBlock done) { [FGAPI muteConversation:cid muted:YES completion:done]; }]; }
- (void)bulkRead {
	[self bulk:^(NSString *cid, FGJSONBlock done) { [FGAPI markRead:cid messageId:nil]; done(nil, 200, nil); }];
}

- (void)bulkDelete {
	NSUInteger n = self.selectedEntries.count;
	if (!n) return;
	UIAlertController *a = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:L(@"Delete %lu conversation%@?"), (unsigned long)n, n > 1 ? @"s" : @""]
		message:L(@"They are removed from your inbox.") preferredStyle:UIAlertControllerStyleAlert];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
		[self bulk:^(NSString *cid, FGJSONBlock done) { [FGAPI deleteConversation:cid completion:done]; }];
	}]];
	[self presentViewController:a animated:YES completion:nil];
}

#pragma mark Loading

- (void)reload {
	if (self.showingAlbums) {
		[FGAPI albumsSharedWithMe:^(id json, NSInteger s, NSError *e) {
			[self.refreshControl endRefreshing];
			NSArray *list = [FGUtil value:json path:@"sharedAlbums"];
			self.albums = [list isKindOfClass:[NSArray class]] ? [list mutableCopy] : [NSMutableArray array];
			[self.tableView reloadData];
		}];
		return;
	}
	self.nextPage = 1;
	[self loadPage:YES];
}

- (void)loadPage:(BOOL)reset {
	if (self.loading || self.nextPage <= 0) { [self.refreshControl endRefreshing]; return; }
	self.loading = YES;
	NSDictionary *filters = self.inboxFilters;
	BOOL anyFilter = NO;
	for (id v in filters.allValues) if ([v boolValue]) anyFilter = YES;
	[FGAPI inboxPage:self.nextPage filters:anyFilter ? filters : nil completion:^(id json, NSInteger status, NSError *error) {
		self.loading = NO;
		[self.refreshControl endRefreshing];
		if (error) return;
		if (reset) [self.entries removeAllObjects];
		NSInteger unread = 0;
		for (NSDictionary *e in [FGUtil value:json path:@"entries"]) {
			if ([e[@"data"] isKindOfClass:[NSDictionary class]]) {
				[self.entries addObject:e[@"data"]];
				NSDictionary *other = [e[@"data"][@"participants"] firstObject];
				[[FGNotifier shared] rememberName:[FGUtil str:e[@"data"][@"name"]] forProfile:[FGUtil str:other[@"profileId"]]];
				unread += [e[@"data"][@"unreadCount"] integerValue];
			}
		}
		id next = [FGUtil value:json path:@"nextPage"];
		self.nextPage = [next isKindOfClass:[NSNumber class]] ? [next integerValue] : 0;
		self.navigationController.tabBarItem.badgeValue = unread ? [NSString stringWithFormat:@"%ld", (long)unread] : nil;
		if (reset && !anyFilter) [[FGNotifier shared] setUnreadMessages:unread];
		[self.tableView reloadData];
	}];
}

- (NSString *)previewText:(NSDictionary *)d {
	NSDictionary *p = d[@"preview"];
	if (![p isKindOfClass:[NSDictionary class]]) return @"";
	NSString *type = [FGUtil str:p[@"type"]];
	NSString *text = [FGUtil str:p[@"text"]];
	if (text.length) return text;
	NSDictionary *labels = @{@"Image": @"📷 Photo", @"ExpiringImage": @"📷 View-once photo", @"Album": @"🗂 Album",
		@"ExpiringAlbum": @"🗂 Album", @"ExpiringAlbumV2": @"🗂 Album", @"Audio": @"🎤 Voice message", @"Video": @"🎬 Video",
		@"Location": @"📍 Location", @"Giphy": @"GIF", @"Gaymoji": @"Gaymoji", @"Retract": @"Message unsent"};
	return labels[type] ? L(labels[type]) : type;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return self.showingAlbums ? self.albums.count : self.entries.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	if (self.showingAlbums) return self.albums.count ? L(@"Albums shared with you. Swipe left to remove one.") : L(@"Nobody has shared an album with you.");
	return self.entries.count ? nil : @"No conversations.";
}

- (UITableViewCell *)albumCell:(NSIndexPath *)indexPath {
	UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
	cell.backgroundColor = [FGTheme surface];
	cell.textLabel.textColor = [FGTheme text];
	cell.detailTextLabel.textColor = [FGTheme muted];
	cell.imageView.layer.cornerRadius = 8;
	cell.imageView.clipsToBounds = YES;
	NSDictionary *a = self.albums[indexPath.row];
	NSString *owner = [FGUtil str:[FGUtil value:a path:@"profile.name"]];
	NSString *name = [FGUtil str:a[@"name"]];
	cell.textLabel.text = [NSString stringWithFormat:@"%@%@", owner.length ? owner : L(@"Someone"), name.length ? [@" — " stringByAppendingString:name] : @""];
	NSInteger photos = [a[@"imageCount"] integerValue], videos = [a[@"videoCount"] integerValue];
	NSMutableArray *d = [NSMutableArray array];
	if (photos) [d addObject:[NSString stringWithFormat:L(@"%ld photo%@"), (long)photos, photos > 1 ? @"s" : @""]];
	if (videos) [d addObject:[NSString stringWithFormat:L(@"%ld video%@"), (long)videos, videos > 1 ? @"s" : @""]];
	if ([a[@"hasUnseenContent"] boolValue]) [d addObject:@"new"];
	cell.detailTextLabel.text = [d componentsJoinedByString:@" · "];
	static UIImage *ph;
	if (!ph) { UIGraphicsBeginImageContextWithOptions(CGSizeMake(52, 52), YES, 0); [[FGTheme surface2] setFill]; UIRectFill(CGRectMake(0, 0, 52, 52)); ph = UIGraphicsGetImageFromCurrentImageContext(); UIGraphicsEndImageContext(); }
	[cell.imageView fg_setURL:[FGUtil str:[FGUtil value:a path:@"coverContent.location"]] placeholder:ph];
	cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
	return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	if (self.showingAlbums) return [self albumCell:indexPath];
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"c"];
	if (!cell) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"c"];
		cell.backgroundColor = [FGTheme surface];
		cell.textLabel.textColor = [FGTheme text];
		cell.detailTextLabel.textColor = [FGTheme muted];
		cell.imageView.layer.cornerRadius = 26;
		cell.imageView.clipsToBounds = YES;
		cell.imageView.contentMode = UIViewContentModeScaleAspectFill;
		UIView *sel = [UIView new]; sel.backgroundColor = [FGTheme surface2];
		cell.selectedBackgroundView = sel;
	}
	NSDictionary *d = self.entries[indexPath.row];
	NSDictionary *other = [d[@"participants"] firstObject];
	NSString *hash = [FGUtil str:other[@"primaryMediaHash"]];
	static UIImage *placeholder;
	if (!placeholder) {
		UIGraphicsBeginImageContextWithOptions(CGSizeMake(52, 52), YES, 0);
		[[FGTheme surface2] setFill]; UIRectFill(CGRectMake(0, 0, 52, 52));
		placeholder = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
	}
	[cell.imageView fg_setURL:hash.length ? [FGUtil thumbURL:hash] : nil placeholder:placeholder];
	NSString *name = [FGUtil str:d[@"name"]];
	NSInteger unread = [d[@"unreadCount"] integerValue];
	NSMutableString *title = [NSMutableString stringWithString:name.length ? name : @"Someone"];
	if ([d[@"pinned"] boolValue]) [title insertString:@"📌 " atIndex:0];
	if ([d[@"muted"] boolValue]) [title appendString:@" 🔕"];
	if ([FGUtil isOnline:other[@"onlineUntil"]]) [title appendString:@" •"];
	cell.textLabel.text = title;
	cell.textLabel.font = [UIFont systemFontOfSize:16 weight:unread ? UIFontWeightBold : UIFontWeightRegular];
	cell.detailTextLabel.text = [NSString stringWithFormat:@"%@  ·  %@", [self previewText:d], [FGUtil agoText:d[@"lastActivityTimestamp"]]];
	if (unread) {
		UILabel *badge = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 26, 22)];
		badge.text = [NSString stringWithFormat:@"%ld", (long)unread];
		badge.textAlignment = NSTextAlignmentCenter;
		badge.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
		badge.backgroundColor = [FGTheme accent];
		badge.textColor = [FGTheme accentText];
		badge.layer.cornerRadius = 11;
		badge.clipsToBounds = YES;
		cell.accessoryView = badge;
	} else {
		cell.accessoryView = nil;
	}
	if (indexPath.row == (NSInteger)self.entries.count - 3) [self loadPage:NO];
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	if (tableView.editing) return;   // selection mode
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	if (self.showingAlbums) {
		NSDictionary *a = self.albums[indexPath.row];
		NSString *owner = [FGUtil str:[FGUtil value:a path:@"profile.name"]];
		[self.navigationController pushViewController:[[FGAlbumViewController alloc] initWithAlbumId:[FGUtil str:a[@"albumId"]]
			title:owner.length ? owner : [FGUtil str:a[@"name"]] mine:NO] animated:YES];
		return;
	}
	NSDictionary *d = self.entries[indexPath.row];
	NSDictionary *other = [d[@"participants"] firstObject];
	FGChatViewController *vc = [[FGChatViewController alloc] initWithConversationId:[FGUtil str:d[@"conversationId"]]
		profileId:[FGUtil str:other[@"profileId"]] name:[FGUtil str:d[@"name"]]];
	[self.navigationController pushViewController:vc animated:YES];
}

- (NSArray<UITableViewRowAction *> *)tableView:(UITableView *)tableView editActionsForRowAtIndexPath:(NSIndexPath *)indexPath {
	if (self.showingAlbums) {
		NSDictionary *a = self.albums[indexPath.row];
		return @[[UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleDestructive title:L(@"Remove") handler:^(UITableViewRowAction *x, NSIndexPath *ip) {
			[FGAPI removeShareFromMe:[FGUtil str:a[@"albumId"]] completion:^(id j, NSInteger s, NSError *e) {
				if (e && s != 403) { [FGUtil alert:self title:L(@"Failed") message:e.localizedDescription]; return; }
				[self.albums removeObjectAtIndex:ip.row];
				[self.tableView deleteRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationAutomatic];
			}];
		}]];
	}
	NSDictionary *d = self.entries[indexPath.row];
	NSString *cid = [FGUtil str:d[@"conversationId"]];
	FGJSONBlock done = ^(id j, NSInteger s, NSError *e) {
		if (e) [FGUtil alert:self title:L(@"Failed") message:e.localizedDescription];
		[self reload];
	};
	UITableViewRowAction *del = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleDestructive title:L(@"Delete")
		handler:^(UITableViewRowAction *a, NSIndexPath *ip) { [FGAPI deleteConversation:cid completion:done]; }];
	BOOL pinned = [d[@"pinned"] boolValue];
	UITableViewRowAction *pin = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal title:pinned ? L(@"Unpin") : L(@"Pin")
		handler:^(UITableViewRowAction *a, NSIndexPath *ip) { [FGAPI pinConversation:cid pinned:!pinned completion:done]; }];
	pin.backgroundColor = [FGTheme border];
	BOOL muted = [d[@"muted"] boolValue];
	UITableViewRowAction *mute = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal title:muted ? L(@"Unmute") : L(@"Mute")
		handler:^(UITableViewRowAction *a, NSIndexPath *ip) { [FGAPI muteConversation:cid muted:!muted completion:done]; }];
	mute.backgroundColor = [FGTheme surface2];
	return @[del, pin, mute];
}

@end

#pragma mark - Message cell

@interface FGMessageCell : UITableViewCell
@property (nonatomic, strong) UIView *bubble;
@property (nonatomic, strong) UILabel *body;
@property (nonatomic, strong) UIImageView *photo;
@property (nonatomic, strong) UILabel *time;
@end

@implementation FGMessageCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
		self.backgroundColor = [UIColor clearColor];
		self.selectionStyle = UITableViewCellSelectionStyleNone;
		_bubble = [UIView new];
		_bubble.layer.cornerRadius = 16;
		_bubble.clipsToBounds = YES;
		[self.contentView addSubview:_bubble];
		_photo = [UIImageView new];
		_photo.contentMode = UIViewContentModeScaleAspectFill;
		_photo.clipsToBounds = YES;
		[_bubble addSubview:_photo];
		_body = [UILabel new];
		_body.numberOfLines = 0;
		_body.font = [UIFont systemFontOfSize:16];
		[_bubble addSubview:_body];
		_time = [UILabel new];
		_time.font = [UIFont systemFontOfSize:10];
		_time.textColor = [FGTheme muted];
		[self.contentView addSubview:_time];
	}
	return self;
}

@end

#pragma mark - Chat

@interface FGChatViewController () <UITableViewDataSource, UITableViewDelegate, UITextViewDelegate,
	UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, copy) NSString *conversationId;
@property (nonatomic, copy) NSString *profileId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *messages;   // oldest first
@property (nonatomic, copy) NSString *myId;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UIView *composer;
@property (nonatomic, strong) UITextView *input;
@property (nonatomic, strong) NSLayoutConstraint *composerBottom;
@property (nonatomic, copy) NSString *pageKey;
@property (nonatomic) BOOL loadingOlder;
@property (nonatomic) BOOL noMore;
@property (nonatomic) BOOL nextImageViewOnce;
@property (nonatomic, strong) UIDocumentInteractionController *doc;
@end

@implementation FGChatViewController

- (instancetype)initWithConversationId:(NSString *)conversationId profileId:(NSString *)profileId name:(NSString *)name {
	if ((self = [super init])) {
		_profileId = [profileId copy];
		_name = [name copy];
		_myId = [FGCore shared].profileId;
		// Direct conversations are named "<lower id>:<higher id>".
		if (!conversationId.length && _myId.length) {
			long long a = _myId.longLongValue, b = profileId.longLongValue;
			conversationId = [NSString stringWithFormat:@"%lld:%lld", MIN(a, b), MAX(a, b)];
		}
		_conversationId = [conversationId copy];
		_messages = [NSMutableArray array];
		self.hidesBottomBarWhenPushed = YES;
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = self.name.length ? self.name : L(@"Chat");
	self.view.backgroundColor = [FGTheme background];
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:L(@"Profile") style:UIBarButtonItemStylePlain target:self action:@selector(openProfile)];

	self.table = [UITableView new];
	self.table.translatesAutoresizingMaskIntoConstraints = NO;
	self.table.backgroundColor = [FGTheme background];
	self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
	self.table.dataSource = self;
	self.table.delegate = self;
	self.table.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
	self.table.estimatedRowHeight = 60;
	[self.table registerClass:[FGMessageCell class] forCellReuseIdentifier:@"m"];
	[self.table addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPress:)]];
	[self.view addSubview:self.table];

	self.composer = [UIView new];
	self.composer.translatesAutoresizingMaskIntoConstraints = NO;
	self.composer.backgroundColor = [FGTheme surface];
	[self.view addSubview:self.composer];

	UIButton *attach = [UIButton buttonWithType:UIButtonTypeSystem];
	attach.translatesAutoresizingMaskIntoConstraints = NO;
	[attach setTitle:@"＋" forState:UIControlStateNormal];
	attach.titleLabel.font = [UIFont systemFontOfSize:26];
	[attach addTarget:self action:@selector(attach) forControlEvents:UIControlEventTouchUpInside];
	[self.composer addSubview:attach];

	self.input = [UITextView new];
	self.input.translatesAutoresizingMaskIntoConstraints = NO;
	self.input.backgroundColor = [FGTheme surface2];
	self.input.textColor = [FGTheme text];
	self.input.tintColor = [FGTheme accent];
	self.input.font = [UIFont systemFontOfSize:16];
	self.input.layer.cornerRadius = 18;
	self.input.textContainerInset = UIEdgeInsetsMake(9, 10, 9, 10);
	self.input.scrollEnabled = NO;
	self.input.keyboardAppearance = UIKeyboardAppearanceDark;
	self.input.delegate = self;
	[self.composer addSubview:self.input];

	UIButton *send = [UIButton buttonWithType:UIButtonTypeSystem];
	send.translatesAutoresizingMaskIntoConstraints = NO;
	[send setTitle:L(@"Send") forState:UIControlStateNormal];
	send.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
	[send addTarget:self action:@selector(sendText) forControlEvents:UIControlEventTouchUpInside];
	[self.composer addSubview:send];

	UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
	self.composerBottom = [self.composer.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor];
	[NSLayoutConstraint activateConstraints:@[
		[self.table.topAnchor constraintEqualToAnchor:safe.topAnchor],
		[self.table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
		[self.table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
		[self.table.bottomAnchor constraintEqualToAnchor:self.composer.topAnchor],
		[self.composer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
		[self.composer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
		self.composerBottom,
		[attach.leadingAnchor constraintEqualToAnchor:self.composer.leadingAnchor constant:8],
		[attach.bottomAnchor constraintEqualToAnchor:self.composer.bottomAnchor constant:-8],
		[attach.widthAnchor constraintEqualToConstant:36],
		[self.input.leadingAnchor constraintEqualToAnchor:attach.trailingAnchor constant:4],
		[self.input.topAnchor constraintEqualToAnchor:self.composer.topAnchor constant:8],
		[self.input.bottomAnchor constraintEqualToAnchor:self.composer.bottomAnchor constant:-8],
		[self.input.heightAnchor constraintLessThanOrEqualToConstant:120],
		[self.input.heightAnchor constraintGreaterThanOrEqualToConstant:36],
		[send.leadingAnchor constraintEqualToAnchor:self.input.trailingAnchor constant:8],
		[send.trailingAnchor constraintEqualToAnchor:self.composer.trailingAnchor constant:-10],
		[send.bottomAnchor constraintEqualToAnchor:self.composer.bottomAnchor constant:-12],
	]];

	NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
	[nc addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillChangeFrameNotification object:nil];
	[nc addObserver:self selector:@selector(wsEvent:) name:FGWSEventNotification object:nil];
	[self loadLatest];
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (void)openProfile {
	[self.navigationController pushViewController:[[FGProfileViewController alloc] initWithProfileId:self.profileId] animated:YES];
}

- (void)keyboard:(NSNotification *)note {
	CGRect end = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
	CGRect local = [self.view convertRect:end fromView:nil];
	CGFloat overlap = MAX(0, CGRectGetMaxY(self.view.bounds) - local.origin.y - self.view.safeAreaInsets.bottom);
	self.composerBottom.constant = -overlap;
	[UIView animateWithDuration:[note.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue] animations:^{
		[self.view layoutIfNeeded];
	} completion:^(BOOL f) { [self scrollToBottom:YES]; }];
}

- (void)textViewDidChange:(UITextView *)textView {
	textView.scrollEnabled = textView.contentSize.height > 120;
}

#pragma mark Data

- (void)ingest:(NSArray *)list {
	// API returns newest first; keep oldest first, deduplicated by messageId.
	NSMutableDictionary *byId = [NSMutableDictionary dictionary];
	for (NSDictionary *m in self.messages) byId[[FGUtil str:m[@"messageId"]]] = m;
	for (NSDictionary *m in list) {
		if (![m isKindOfClass:[NSDictionary class]]) continue;
		NSString *mid = [FGUtil str:m[@"messageId"]];
		if (!mid.length) continue;
		byId[mid] = m;
	}
	NSArray *sorted = [byId.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
		double ta = [a[@"timestamp"] respondsToSelector:@selector(doubleValue)] ? [a[@"timestamp"] doubleValue] : 0;
		double tb = [b[@"timestamp"] respondsToSelector:@selector(doubleValue)] ? [b[@"timestamp"] doubleValue] : 0;
		return ta < tb ? NSOrderedAscending : ta > tb ? NSOrderedDescending : NSOrderedSame;
	}];
	[self.messages setArray:sorted];
}

- (void)loadLatest {
	[FGAPI messages:self.conversationId pageKey:nil completion:^(id json, NSInteger status, NSError *error) {
		if (error && status != 404) {
			if (status == 403) [FGUtil alert:self title:L(@"Conversation unavailable") message:nil];
			return;
		}
		NSArray *list = [FGUtil value:json path:@"messages"];
		[self ingest:[list isKindOfClass:[NSArray class]] ? list : @[]];
		self.pageKey = [self oldestPageKey];
		self.noMore = list.count == 0;
		[self.table reloadData];
		[self scrollToBottom:NO];
		[FGAPI markRead:self.conversationId messageId:[FGUtil str:self.messages.lastObject[@"messageId"]]];
		[[NSNotificationCenter defaultCenter] postNotificationName:FGInboxChangedNotification object:nil];
	}];
}

- (NSString *)oldestPageKey {
	return [FGUtil str:self.messages.firstObject[@"messageId"]];
}

- (void)loadOlder {
	if (self.loadingOlder || self.noMore || !self.pageKey.length) return;
	self.loadingOlder = YES;
	[FGAPI messages:self.conversationId pageKey:self.pageKey completion:^(id json, NSInteger status, NSError *error) {
		self.loadingOlder = NO;
		NSArray *list = [FGUtil value:json path:@"messages"];
		if (error || ![list isKindOfClass:[NSArray class]] || !list.count) { self.noMore = YES; return; }
		NSUInteger before = self.messages.count;
		CGFloat fromBottom = self.table.contentSize.height - self.table.contentOffset.y;
		[self ingest:list];
		if (self.messages.count == before) { self.noMore = YES; return; }
		self.pageKey = [self oldestPageKey];
		[self.table reloadData];
		[self.table layoutIfNeeded];
		self.table.contentOffset = CGPointMake(0, self.table.contentSize.height - fromBottom);
	}];
}

- (void)scrollToBottom:(BOOL)animated {
	if (!self.messages.count) return;
	[self.table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:self.messages.count - 1 inSection:0]
		atScrollPosition:UITableViewScrollPositionBottom animated:animated];
}

- (void)wsEvent:(NSNotification *)note {
	NSString *type = note.userInfo[@"type"];
	NSDictionary *payload = note.userInfo[@"payload"];
	if (![payload isKindOfClass:[NSDictionary class]]) return;
	// Message events carry the message under "payload" (or are the message).
	NSDictionary *message = [payload[@"payload"] isKindOfClass:[NSDictionary class]] ? payload[@"payload"] : payload;
	if ([message[@"message"] isKindOfClass:[NSDictionary class]]) message = message[@"message"];
	NSString *cid = [FGUtil str:message[@"conversationId"]];
	if (![cid isEqualToString:self.conversationId]) return;
	if ([type hasPrefix:@"chat.v1.message"]) {
		[self ingest:@[message]];
		[self.table reloadData];
		[self scrollToBottom:YES];
		if (![[FGUtil str:message[@"senderId"]] isEqualToString:self.myId]) {
			[FGAPI markRead:self.conversationId messageId:[FGUtil str:message[@"messageId"]]];
		}
	}
}

#pragma mark Sending

- (void)send:(NSDictionary *)outbound {
	NSString *ref = [FGUtil uuid];
	NSDictionary *body = @{
		@"type": outbound[@"type"],
		@"target": @{@"type": @"Direct", @"targetId": @(self.profileId.longLongValue)},
		@"body": outbound[@"body"],
		@"ref": ref,
	};
	if ([FGCore shared].wsConnected && [[FGCore shared] sendCommand:@"chat.v1.message.send" ref:ref payload:body]) {
		// The server echoes the stored message as an event.
		return;
	}
	[FGAPI sendMessage:outbound to:self.profileId completion:^(id json, NSInteger status, NSError *error) {
		if (error) { [FGUtil alert:self title:L(@"Not sent") message:error.localizedDescription]; return; }
		if ([json isKindOfClass:[NSDictionary class]]) {
			[self ingest:@[json]];
			[self.table reloadData];
			[self scrollToBottom:YES];
		}
	}];
}

- (void)sendText {
	NSString *text = [self.input.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (!text.length) return;
	self.input.text = @"";
	[self textViewDidChange:self.input];
	[self send:@{@"type": @"Text", @"body": @{@"text": text}}];
}

- (void)attach {
	UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Photo") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
		// Grindr's saved chat photos ("private photos"), with an Add tile.
		FGPrivatePhotosViewController *picker = [FGPrivatePhotosViewController new];
		__weak typeof(self) ws = self;
		picker.onPick = ^(NSDictionary *media, BOOL viewOnce) {
			NSNumber *mediaId = media[@"id"];
			if (!mediaId) return;
			if (viewOnce) [ws send:@{@"type": @"ExpiringImage", @"body": @{@"mediaId": mediaId, @"expiring": @YES}}];
			else [ws send:@{@"type": @"Image", @"body": @{@"mediaId": mediaId}}];
		};
		[self.navigationController pushViewController:picker animated:YES];
	}]];
	__weak typeof(self) weakSelf = self;
	[a addAction:[UIAlertAction actionWithTitle:L(@"Voice message") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
		FGVoiceRecorder *rec = [[FGVoiceRecorder alloc] initWithCompletion:^(NSData *m4a, NSInteger durationMs) {
			[weakSelf sendVoice:m4a];
		}];
		[self.navigationController pushViewController:rec animated:YES];
	}]];
	if (![[NSUserDefaults standardUserDefaults] boolForKey:@"fg.giphy.off"]) {
		[a addAction:[UIAlertAction actionWithTitle:L(@"GIF") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[self.navigationController pushViewController:[[FGGifPicker alloc] initWithCompletion:^(NSDictionary *m) { [weakSelf send:m]; }] animated:YES];
		}]];
	}
	[a addAction:[UIAlertAction actionWithTitle:L(@"Gaymoji") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
		[self.navigationController pushViewController:[[FGGaymojiPicker alloc] initWithCompletion:^(NSDictionary *m) { [weakSelf send:m]; }] animated:YES];
	}]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Share an album") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
		FGAlbumsViewController *albums = [[FGAlbumsViewController alloc] initWithStyle:UITableViewStylePlain];
		albums.shareTarget = self.profileId;
		albums.onShared = ^{ [self loadLatest]; };
		[self.navigationController pushViewController:albums animated:YES];
	}]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"My location") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self sendLocation]; }]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
	[self presentViewController:a animated:YES completion:nil];
}

- (void)sendVoice:(NSData *)m4a {
	self.title = L(@"Uploading…");
	[FGAPI uploadVoice:m4a completion:^(id json, NSInteger status, NSError *error) {
		self.title = self.name.length ? self.name : L(@"Chat");
		NSNumber *mediaId = [FGUtil value:json path:@"mediaId"];
		if (error || !mediaId) { [FGUtil alert:self title:L(@"Upload failed") message:error.localizedDescription]; return; }
		[self send:@{@"type": @"Audio", @"body": @{@"mediaId": mediaId}}];
	}];
}

- (void)sendLocation {
	CLLocationManager *m = [CLLocationManager new];
	CLLocation *l = m.location;
	if (!l) { [FGUtil alert:self title:L(@"Location unavailable") message:nil]; return; }
	[self send:@{@"type": @"Location", @"body": @{@"lat": @(l.coordinate.latitude), @"lon": @(l.coordinate.longitude)}}];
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
	NSData *jpeg = UIImageJPEGRepresentation([self scaled:image max:1600], 0.85);
	BOOL viewOnce = self.nextImageViewOnce;
	self.title = L(@"Uploading…");
	[FGAPI uploadChatImage:jpeg completion:^(id json, NSInteger status, NSError *error) {
		self.title = self.name.length ? self.name : L(@"Chat");
		NSNumber *mediaId = [FGUtil value:json path:@"mediaId"];
		if (error || !mediaId) { [FGUtil alert:self title:L(@"Upload failed") message:error.localizedDescription]; return; }
		if (viewOnce) [self send:@{@"type": @"ExpiringImage", @"body": @{@"mediaId": mediaId, @"expiring": @YES}}];
		else [self send:@{@"type": @"Image", @"body": @{@"mediaId": mediaId}}];
	}];
}

- (UIImage *)scaled:(UIImage *)image max:(CGFloat)max {
	CGFloat s = MIN(1, max / MAX(image.size.width, image.size.height));
	CGSize size = CGSizeMake(round(image.size.width * s), round(image.size.height * s));
	UIGraphicsBeginImageContextWithOptions(size, YES, 1);
	[image drawInRect:CGRectMake(0, 0, size.width, size.height)];
	UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return out ?: image;
}

#pragma mark Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.messages.count; }

- (NSString *)textFor:(NSDictionary *)m {
	NSString *type = [FGUtil str:m[@"type"]];
	NSDictionary *b = [m[@"body"] isKindOfClass:[NSDictionary class]] ? m[@"body"] : @{};
	if ([m[@"unsent"] boolValue] || [type isEqualToString:@"Retract"]) return @"Message unsent";
	if ([type isEqualToString:@"Text"]) return [FGUtil str:b[@"text"]];
	if ([type isEqualToString:@"ExpiringImage"]) {
		NSString *url = [FGUtil str:b[@"url"]];
		return url.length ? @"📷 View-once photo — tap to view" : @"📷 View-once photo (opened)";
	}
	if ([type hasPrefix:@"Album"] || [type hasPrefix:@"ExpiringAlbum"]) {
		return [b[@"isViewable"] boolValue] == NO && b[@"isViewable"] ? @"🗂 Album (no longer shared)" : @"🗂 Album — tap to open";
	}
	if ([type isEqualToString:@"Location"]) return @"📍 Location — tap to open in Maps";
	if ([type isEqualToString:@"Audio"]) return @"🎤 Voice message — tap to play";
	if ([type isEqualToString:@"Video"] || [type isEqualToString:@"NonExpiringVideo"]) return @"🎬 Video — tap to play";
	if ([type isEqualToString:@"Giphy"]) return @"GIF";
	if ([type isEqualToString:@"ProfilePhotoReply"]) return [FGUtil str:b[@"photoContentReply"]];
	if ([type isEqualToString:@"AlbumContentReply"]) return [FGUtil str:b[@"albumContentReply"]];
	if ([type isEqualToString:@"RightNowRequest"]) return @"⚡ Right Now request";
	return type;
}

- (NSString *)imageFor:(NSDictionary *)m {
	NSString *type = [FGUtil str:m[@"type"]];
	NSDictionary *b = [m[@"body"] isKindOfClass:[NSDictionary class]] ? m[@"body"] : @{};
	if ([m[@"unsent"] boolValue]) return nil;
	if ([type isEqualToString:@"Image"]) return [FGUtil str:b[@"url"]];
	if ([type isEqualToString:@"Giphy"]) {
		NSString *still = [FGUtil str:b[@"stillPath"]];
		return still.length ? still : [FGUtil str:b[@"urlPath"]];
	}
	if ([type isEqualToString:@"Gaymoji"] || [type isEqualToString:@"ProfilePhotoReply"]) {
		NSString *hash = [FGUtil str:b[@"imageHash"]];
		if ([type isEqualToString:@"Gaymoji"]) {
			NSString *gid = [hash hasPrefix:@"gaymoji/"] ? [hash substringFromIndex:8] : hash;
			return [@"https://cdns.grindr.com/grindr/chat/gaymoji/" stringByAppendingString:
				[gid stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]]];
		}
		return hash.length ? [FGUtil thumbURL:hash] : nil;
	}
	if ([type hasPrefix:@"Album"] || [type hasPrefix:@"ExpiringAlbum"]) {
		NSString *cover = [FGUtil str:b[@"coverUrl"]];
		return cover.length ? cover : nil;
	}
	return nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	NSDictionary *m = self.messages[indexPath.row];
	CGFloat maxW = tableView.bounds.size.width * 0.72;
	if ([self imageFor:m]) {
		BOOL withText = [[FGUtil str:m[@"type"]] isEqualToString:@"ProfilePhotoReply"] || [[FGUtil str:m[@"type"]] hasPrefix:@"Album"];
		return 200 + (withText ? 34 : 0) + 22;
	}
	NSString *text = [self textFor:m];
	CGRect r = [text boundingRectWithSize:CGSizeMake(maxW - 24, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin
		attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:16]} context:nil];
	return ceil(r.size.height) + 20 + 22;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	FGMessageCell *cell = [tableView dequeueReusableCellWithIdentifier:@"m" forIndexPath:indexPath];
	NSDictionary *m = self.messages[indexPath.row];
	BOOL mine = [[FGUtil str:m[@"senderId"]] isEqualToString:self.myId];
	CGFloat W = tableView.bounds.size.width, maxW = W * 0.72;
	NSString *image = [self imageFor:m];
	NSString *text = [self textFor:m];
	CGFloat height = [self tableView:tableView heightForRowAtIndexPath:indexPath] - 22;

	cell.bubble.backgroundColor = mine ? [FGTheme accent] : [FGTheme surface2];
	cell.body.textColor = mine ? [FGTheme accentText] : [FGTheme text];
	if ([m[@"unsent"] boolValue]) cell.body.textColor = mine ? [[FGTheme accentText] colorWithAlphaComponent:0.6] : [FGTheme muted];

	CGFloat bw;
	if (image) {
		bw = 200;
		cell.photo.hidden = NO;
		cell.photo.frame = CGRectMake(0, 0, 200, 200);
		[cell.photo fg_setURL:image placeholder:nil];
		BOOL withText = height > 200;
		cell.body.hidden = !withText;
		cell.body.text = text;
		cell.body.frame = CGRectMake(12, 204, 176, 28);
	} else {
		cell.photo.hidden = YES;
		cell.photo.image = nil;
		cell.body.hidden = NO;
		cell.body.text = text;
		CGRect r = [text boundingRectWithSize:CGSizeMake(maxW - 24, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin
			attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:16]} context:nil];
		bw = ceil(r.size.width) + 24;
		cell.body.frame = CGRectMake(12, 10, ceil(r.size.width), ceil(r.size.height));
	}
	CGFloat x = mine ? W - bw - 10 : 10;
	cell.bubble.frame = CGRectMake(x, 4, bw, height);

	NSMutableString *meta = [NSMutableString stringWithString:[FGUtil agoText:m[@"timestamp"]]];
	if ([m[@"reactions"] isKindOfClass:[NSArray class]] && [m[@"reactions"] count]) [meta appendString:@"  🔥"];
	cell.time.text = meta;
	cell.time.textAlignment = mine ? NSTextAlignmentRight : NSTextAlignmentLeft;
	cell.time.frame = CGRectMake(14, height + 5, W - 28, 14);

	if (indexPath.row == 0) [self loadOlder];
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	NSDictionary *m = self.messages[indexPath.row];
	NSString *type = [FGUtil str:m[@"type"]];
	NSDictionary *b = [m[@"body"] isKindOfClass:[NSDictionary class]] ? m[@"body"] : @{};
	if ([m[@"unsent"] boolValue]) return;
	if ([type isEqualToString:@"Image"]) {
		// Ordinary chat photo: saving allowed (Free Grind feature).
		[self presentViewController:[[FGPhotoViewer alloc] initWithURLs:@[[FGUtil str:b[@"url"]]] index:0 allowSave:YES] animated:YES completion:nil];
	} else if ([type isEqualToString:@"ExpiringImage"]) {
		NSString *url = [FGUtil str:b[@"url"]];
		if (!url.length) return;
		// View-once: shown, never saved.
		[self presentViewController:[[FGPhotoViewer alloc] initWithURLs:@[url] index:0 allowSave:NO] animated:YES completion:nil];
		[self performSelector:@selector(loadLatest) withObject:nil afterDelay:2];
	} else if ([type hasPrefix:@"Album"] || [type hasPrefix:@"ExpiringAlbum"]) {
		NSString *albumId = [FGUtil str:b[@"albumId"]];
		if (!albumId.length) return;
		BOOL mine = [[FGUtil str:m[@"senderId"]] isEqualToString:self.myId];
		[self.navigationController pushViewController:[[FGAlbumViewController alloc] initWithAlbumId:albumId title:L(@"Album") mine:mine] animated:YES];
	} else if ([type isEqualToString:@"Location"]) {
		NSString *url = [NSString stringWithFormat:@"https://maps.apple.com/?ll=%@,%@", b[@"lat"], b[@"lon"]];
		[[UIApplication sharedApplication] openURL:[NSURL URLWithString:url] options:@{} completionHandler:nil];
	} else if ([type isEqualToString:@"Audio"] || [type isEqualToString:@"Video"] || [type isEqualToString:@"NonExpiringVideo"]) {
		NSString *url = [FGUtil str:b[@"url"]];
		if (url.length) [self playMedia:url];
	}
}

- (void)playMedia:(NSString *)url {
	self.title = L(@"Loading…");
	[[FGImageLoader shared] loadData:url completion:^(NSData *data) {
		dispatch_async(dispatch_get_main_queue(), ^{
			self.title = self.name.length ? self.name : L(@"Chat");
			if (!data) { [FGUtil alert:self title:L(@"Could not load the media") message:nil]; return; }
			NSString *ext = [url containsString:@".mp4"] || [url containsString:@"video"] ? @"mp4" : @"m4a";
			NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"fg-play.%@", ext]];
			[data writeToFile:path atomically:YES];
			self.doc = [UIDocumentInteractionController interactionControllerWithURL:[NSURL fileURLWithPath:path]];
			self.doc.delegate = (id<UIDocumentInteractionControllerDelegate>)self;
			[self.doc presentPreviewAnimated:YES];
		});
	}];
}

- (UIViewController *)documentInteractionControllerViewControllerForPreview:(UIDocumentInteractionController *)controller { return self; }

- (void)longPress:(UILongPressGestureRecognizer *)g {
	if (g.state != UIGestureRecognizerStateBegan) return;
	NSIndexPath *ip = [self.table indexPathForRowAtPoint:[g locationInView:self.table]];
	if (!ip) return;
	NSDictionary *m = self.messages[ip.row];
	NSString *mid = [FGUtil str:m[@"messageId"]];
	BOOL mine = [[FGUtil str:m[@"senderId"]] isEqualToString:self.myId];
	UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
	if ([[FGUtil str:m[@"type"]] isEqualToString:@"Text"]) {
		[a addAction:[UIAlertAction actionWithTitle:L(@"Copy") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[UIPasteboard generalPasteboard].string = [self textFor:m];
		}]];
	}
	if (!mine) {
		[a addAction:[UIAlertAction actionWithTitle:L(@"🔥 React") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[FGAPI react:self.conversationId messageId:mid completion:^(id j, NSInteger s, NSError *e) { [self loadLatest]; }];
		}]];
	}
	if (mine && ![m[@"unsent"] boolValue]) {
		[a addAction:[UIAlertAction actionWithTitle:L(@"Unsend for everyone") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
			[FGAPI unsendMessage:self.conversationId messageId:mid completion:^(id j, NSInteger s, NSError *e) {
				if (e) [FGUtil alert:self title:L(@"Failed") message:e.localizedDescription];
				[self loadLatest];
			}];
		}]];
	}
	[a addAction:[UIAlertAction actionWithTitle:L(@"Delete for me") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
		[FGAPI deleteMessage:self.conversationId messageId:mid completion:^(id j, NSInteger s, NSError *e) {
			if (e) { [FGUtil alert:self title:L(@"Failed") message:e.localizedDescription]; return; }
			[self.messages removeObject:m];
			[self.table reloadData];
		}];
	}]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
	[self presentViewController:a animated:YES completion:nil];
}

@end
