#import "FG.h"
#import <Photos/Photos.h>

static UITableViewCell *FGCell(UITableViewCellStyle style) {
	UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:style reuseIdentifier:nil];
	cell.backgroundColor = [FGTheme surface];
	cell.textLabel.textColor = [FGTheme text];
	cell.detailTextLabel.textColor = [FGTheme muted];
	UIView *sel = [UIView new];
	sel.backgroundColor = [FGTheme surface2];
	cell.selectedBackgroundView = sel;
	return cell;
}

static UIImage *FGScaled(UIImage *image, CGFloat max) {
	CGFloat s = MIN(1, max / MAX(image.size.width, image.size.height));
	CGSize size = CGSizeMake(round(image.size.width * s), round(image.size.height * s));
	UIGraphicsBeginImageContextWithOptions(size, YES, 1);
	[image drawInRect:CGRectMake(0, 0, size.width, size.height)];
	UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return out ?: image;
}

#pragma mark - Me

@interface FGMeViewController ()
@property (nonatomic, strong) NSDictionary *me;
@end

@implementation FGMeViewController

- (instancetype)init { return [super initWithStyle:UITableViewStyleGrouped]; }

- (void)viewDidLoad {
	[super viewDidLoad];
	self.tableView.backgroundColor = [FGTheme background];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[FGAPI myProfile:^(id json, NSInteger s, NSError *e) {
		NSDictionary *p = [[FGUtil value:json path:@"profiles"] firstObject];
		if ([p isKindOfClass:[NSDictionary class]]) self.me = p;
		[self.tableView reloadData];
	}];
}

- (NSArray *)sections {
	return @[
		@[@"View my profile", @"Edit profile", @"Private photos", @"My albums", @"Albums shared with me"],
		@[@"Account & privacy", @"Blocked profiles", @"Hidden profiles"],
		@[@"Notifications", @"Real-time notifications"],
		@[@"Display", @"App lock", @"Discreet icon", @"Clear image cache", @"Check for updates", @"About Free Grind Retro"],
		@[@"Sign out"],
	];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return [self.sections[section] count]; }

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	if (section == 0) {
		NSString *name = [FGUtil str:self.me[@"displayName"]];
		return name.length ? name : L(@"My profile");
	}
	return L((@[@"", @"Account", @"Notifications", @"App", @""][section]));
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	if (section == 2) {
		return L(@"Notifications: Grindr only pushes to its own app. Free Grind Retro checks your inbox when iOS wakes it in the background (every 15 minutes or more) and shows a local notification.\n\nReal time keeps the app running in the background with a silent audio session, so every message is notified at once, and the inbox is also checked every minute. It uses more battery, and iOS can still close the app when memory runs low.");
	}
	return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = FGCell(UITableViewCellStyleValue1);
	NSString *title = self.sections[indexPath.section][indexPath.row];
	cell.textLabel.text = L(title);
	cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
	if ([title isEqualToString:@"Location"]) {
		cell.detailTextLabel.text = [FGLocation shared].manual ? ([[FGLocation shared] manualName] ?: L(@"Manual")) : L(@"Automatic");
	} else if ([title isEqualToString:@"Notifications"]) {
		UISwitch *s = [UISwitch new];
		s.on = [FGNotifier shared].enabled;
		[s addTarget:self action:@selector(notifyToggled:) forControlEvents:UIControlEventValueChanged];
		cell.accessoryView = s;
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
	} else if ([title isEqualToString:@"Real-time notifications"]) {
		UISwitch *s = [UISwitch new];
		s.on = [FGNotifier shared].realtime;
		[s addTarget:self action:@selector(realtimeToggled:) forControlEvents:UIControlEventValueChanged];
		cell.accessoryView = s;
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
	} else if ([title isEqualToString:@"App lock"]) {
		UISwitch *s = [UISwitch new];
		s.on = [FGAppLock enabled];
		[s addTarget:self action:@selector(lockToggled:) forControlEvents:UIControlEventValueChanged];
		cell.accessoryView = s;
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
		cell.detailTextLabel.text = L(@"Touch ID / passcode");
	} else if ([title isEqualToString:@"Discreet icon"]) {
		UISwitch *s = [UISwitch new];
		if (@available(iOS 10.3, *)) s.on = [UIApplication sharedApplication].alternateIconName != nil;
		[s addTarget:self action:@selector(iconToggled:) forControlEvents:UIControlEventValueChanged];
		cell.accessoryView = s;
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
	} else if ([title isEqualToString:@"Sign out"]) {
		cell.textLabel.textColor = [FGTheme danger];
		cell.accessoryType = UITableViewCellAccessoryNone;
	} else if ([title isEqualToString:@"Clear image cache"] || [title isEqualToString:@"Check for updates"]) {
		cell.accessoryType = UITableViewCellAccessoryNone;
	}
	return cell;
}

- (void)lockToggled:(UISwitch *)s { [FGAppLock setEnabled:s.on]; }

- (void)iconToggled:(UISwitch *)s {
	if (@available(iOS 10.3, *)) {
		[[UIApplication sharedApplication] setAlternateIconName:s.on ? @"Discreet" : nil completionHandler:^(NSError *error) {
			dispatch_async(dispatch_get_main_queue(), ^{
				if (error) { [FGUtil alert:self title:L(@"Icon not changed") message:error.localizedDescription]; [self.tableView reloadData]; }
			});
		}];
	}
}

- (void)clearCache {
	NSString *dir = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"fg-images"];
	unsigned long long size = 0;
	for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil]) {
		size += [[[NSFileManager defaultManager] attributesOfItemAtPath:[dir stringByAppendingPathComponent:f] error:nil] fileSize];
	}
	[[NSFileManager defaultManager] removeItemAtPath:dir error:nil];
	[[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
	[[FGImageLoader shared] clearMemory];
	[FGUtil alert:self title:L(@"Cache cleared") message:[NSString stringWithFormat:L(@"%.1f MB freed."), size / 1048576.0]];
}

// Compares with the newest .ipa of the free-grind-retro release on GitHub.
- (void)checkUpdates {
	NSURL *api = [NSURL URLWithString:@"https://api.github.com/repos/1992Ade/Versions_for_iOS12_Jailbreak_and_AppSync/releases/tags/free-grind-retro"];
	NSString *current = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
	[[[NSURLSession sharedSession] dataTaskWithURL:api completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
		NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
		NSString *latest = nil;
		for (NSDictionary *asset in json[@"assets"]) {
			NSString *name = asset[@"name"];
			if ([name hasPrefix:@"FreeGrindRetro-"] && [name hasSuffix:@".ipa"]) {
				latest = [[name stringByReplacingOccurrencesOfString:@"FreeGrindRetro-" withString:@""] stringByReplacingOccurrencesOfString:@".ipa" withString:@""];
			}
		}
		dispatch_async(dispatch_get_main_queue(), ^{
			if (!latest) { [FGUtil alert:self title:L(@"Could not check") message:e.localizedDescription]; return; }
			if ([latest compare:current options:NSNumericSearch] != NSOrderedDescending) {
				[FGUtil alert:self title:L(@"Up to date") message:[NSString stringWithFormat:L(@"Version %@"), current]];
				return;
			}
			UIAlertController *a = [UIAlertController alertControllerWithTitle:L(@"Update available")
				message:[NSString stringWithFormat:L(@"Version %@ is available (you have %@)."), latest, current] preferredStyle:UIAlertControllerStyleAlert];
			[a addAction:[UIAlertAction actionWithTitle:L(@"Later") style:UIAlertActionStyleCancel handler:nil]];
			[a addAction:[UIAlertAction actionWithTitle:L(@"Open release") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
				[[UIApplication sharedApplication] openURL:[NSURL URLWithString:json[@"html_url"]] options:@{} completionHandler:nil];
			}]];
			[self presentViewController:a animated:YES completion:nil];
		});
	}] resume];
}

- (void)notifyToggled:(UISwitch *)s {
	[FGNotifier shared].enabled = s.on;
	if (!s.on) [FGNotifier shared].realtime = NO;
	[self.tableView reloadData];
}

- (void)realtimeToggled:(UISwitch *)s {
	if (!s.on) {
		[FGNotifier shared].realtime = NO;
		[self.tableView reloadData];
		return;
	}
	UIAlertController *a = [UIAlertController alertControllerWithTitle:L(@"Real-time notifications")
		message:L(@"The app keeps running in the background with a silent audio session, so messages arrive at once and the inbox is checked every minute.\n\nThis uses noticeably more battery, which matters on older iPhones. Without it, iOS checks for new messages on its own schedule (every 15 minutes or more).")
		preferredStyle:UIAlertControllerStyleAlert];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *x) {
		[s setOn:NO animated:YES];
	}]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Turn on") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
		[FGNotifier shared].realtime = YES;
		[self.tableView reloadData];
	}]];
	[self presentViewController:a animated:YES completion:nil];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	NSString *title = self.sections[indexPath.section][indexPath.row];
	UIViewController *vc = nil;
	if ([title isEqualToString:@"View my profile"]) vc = [[FGProfileViewController alloc] initWithProfileId:[FGCore shared].profileId];
	else if ([title isEqualToString:@"Edit profile"]) vc = [[FGEditProfileViewController alloc] initWithStyle:UITableViewStyleGrouped];
	else if ([title isEqualToString:@"Private photos"]) vc = [FGPrivatePhotosViewController new];
	else if ([title isEqualToString:@"Hidden profiles"]) vc = [[FGHiddenViewController alloc] initWithStyle:UITableViewStylePlain];
	else if ([title isEqualToString:@"Display"]) vc = [[FGDisplaySettingsViewController alloc] initWithStyle:UITableViewStyleGrouped];
	else if ([title isEqualToString:@"Clear image cache"]) { [self clearCache]; return; }
	else if ([title isEqualToString:@"Check for updates"]) { [self checkUpdates]; return; }
	else if ([title isEqualToString:@"Albums shared with me"]) vc = [[FGReceivedAlbumsViewController alloc] initWithStyle:UITableViewStylePlain];
	else if ([title isEqualToString:@"My albums"]) vc = [[FGAlbumsViewController alloc] initWithStyle:UITableViewStylePlain];
	else if ([title isEqualToString:@"Account & privacy"]) vc = [[FGAccountSettingsViewController alloc] initWithStyle:UITableViewStyleGrouped];
	else if ([title isEqualToString:@"Blocked profiles"]) vc = [[FGBlockedViewController alloc] initWithStyle:UITableViewStylePlain];
	else if ([title hasPrefix:@"About"]) { [self about]; return; }
	else if ([title isEqualToString:@"Sign out"]) { [self signOut]; return; }
	if (vc) [self.navigationController pushViewController:vc animated:YES];
}

- (void)about {
	NSDictionary *v = [[FGCore shared] versions];
	NSString *app = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
	NSString *text = [NSString stringWithFormat:
		@"Version %@ (core %@, Grindr API %@)\n\n"
		"A native client for iOS 12 and later, built on Open Grind's grindr.rs library (MIT). "
		"Look and name from Free Grind by imaoreo (MIT).\n\n"
		"Not affiliated with or endorsed by Grindr LLC.", app, v[@"core"], v[@"grindrApp"]];
	[FGUtil alert:self title:L(@"Free Grind Retro") message:text];
}

- (void)signOut {
	UIAlertController *a = [UIAlertController alertControllerWithTitle:L(@"Sign out?") message:nil preferredStyle:UIAlertControllerStyleAlert];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Sign out") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
		[[FGCore shared] signOut];
		[(FGAppDelegate *)[UIApplication sharedApplication].delegate showSignIn];
	}]];
	[self presentViewController:a animated:YES completion:nil];
}

@end

#pragma mark - Edit profile (text fields)

@interface FGEditProfileViewController ()
@property (nonatomic, strong) NSDictionary *me;
@property (nonatomic, strong) NSMutableDictionary *edits;
@end

@implementation FGEditProfileViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = L(@"Edit profile");
	self.tableView.backgroundColor = [FGTheme background];
	self.edits = [NSMutableDictionary dictionary];
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemSave target:self action:@selector(save)];
	[FGAPI myProfile:^(id json, NSInteger s, NSError *e) {
		self.me = [[FGUtil value:json path:@"profiles"] firstObject];
		[self.tableView reloadData];
	}];
}

- (NSArray *)fields {
	// key, label, numeric
	return @[@[@"displayName", @"Display name", @NO], @[@"aboutMe", @"About me", @NO], @[@"age", @"Age", @YES],
		@[@"height", @"Height (cm)", @YES], @[@"weight", @"Weight (kg)", @YES]];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.fields.count + 2; }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	return L(@"Changes are saved to your Grindr profile. Grindr may review some of them.");
}

- (id)currentValue:(NSString *)key {
	id v = self.edits[key] ?: self.me[key];
	if ([key isEqualToString:@"weight"] && [v isKindOfClass:[NSNumber class]] && !self.edits[key]) return @([v doubleValue] / 1000.0);
	return v;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = FGCell(UITableViewCellStyleValue1);
	if (indexPath.row < (NSInteger)self.fields.count) {
		NSArray *f = self.fields[indexPath.row];
		cell.textLabel.text = L(f[1]);
		NSString *v = [FGUtil str:[self currentValue:f[0]]];
		cell.detailTextLabel.text = v.length ? v : @"—";
	} else if (indexPath.row == (NSInteger)self.fields.count) {
		cell.textLabel.text = L(@"Show my age");
		UISwitch *s = [UISwitch new];
		s.on = [self.edits[@"showAge"] ?: self.me[@"showAge"] boolValue];
		s.tag = 1;
		[s addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
		cell.accessoryView = s;
	} else {
		cell.textLabel.text = L(@"Show my distance");
		UISwitch *s = [UISwitch new];
		s.on = [self.edits[@"showDistance"] ?: self.me[@"showDistance"] boolValue];
		s.tag = 2;
		[s addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
		cell.accessoryView = s;
	}
	return cell;
}

- (void)toggle:(UISwitch *)s { self.edits[s.tag == 1 ? @"showAge" : @"showDistance"] = @(s.on); }

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	if (indexPath.row >= (NSInteger)self.fields.count) return;
	NSArray *f = self.fields[indexPath.row];
	UIAlertController *a = [UIAlertController alertControllerWithTitle:f[1] message:nil preferredStyle:UIAlertControllerStyleAlert];
	[a addTextFieldWithConfigurationHandler:^(UITextField *t) {
		t.text = [FGUtil str:[self currentValue:f[0]]];
		if ([f[2] boolValue]) t.keyboardType = UIKeyboardTypeDecimalPad;
	}];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"OK") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
		NSString *text = a.textFields.firstObject.text;
		self.edits[f[0]] = [f[2] boolValue] ? (text.length ? @(text.doubleValue) : (id)[NSNull null]) : text;
		[tableView reloadData];
	}]];
	[self presentViewController:a animated:YES completion:nil];
}

- (void)save {
	if (!self.edits.count) { [self.navigationController popViewControllerAnimated:YES]; return; }
	NSMutableDictionary *patch = [self.edits mutableCopy];
	if ([patch[@"weight"] isKindOfClass:[NSNumber class]]) patch[@"weight"] = @([patch[@"weight"] doubleValue] * 1000.0);
	if ([patch[@"age"] isKindOfClass:[NSNumber class]]) patch[@"age"] = @([patch[@"age"] integerValue]);
	[FGAPI patchMyProfile:patch completion:^(id json, NSInteger s, NSError *e) {
		if (e) { [FGUtil alert:self title:L(@"Not saved") message:e.localizedDescription]; return; }
		[self.navigationController popViewControllerAnimated:YES];
	}];
}

@end

#pragma mark - My photos

@interface FGMyPhotosViewController () <UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) NSMutableArray<NSString *> *hashes;
@end

@implementation FGMyPhotosViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = L(@"My photos");
	self.collectionView.backgroundColor = [FGTheme background];
	[self.collectionView registerClass:[UICollectionViewCell class] forCellWithReuseIdentifier:@"c"];
	UICollectionViewFlowLayout *layout = (UICollectionViewFlowLayout *)self.collectionViewLayout;
	CGFloat side = floor((self.view.bounds.size.width - 16) / 3);
	layout.itemSize = CGSizeMake(side, side);
	layout.minimumInteritemSpacing = 4;
	layout.minimumLineSpacing = 4;
	layout.sectionInset = UIEdgeInsetsMake(4, 4, 4, 4);
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(add)];
	[self load];
}

- (void)load {
	[FGAPI myProfile:^(id json, NSInteger s, NSError *e) {
		NSDictionary *p = [[FGUtil value:json path:@"profiles"] firstObject];
		self.hashes = [NSMutableArray array];
		for (NSDictionary *m in p[@"medias"]) {
			NSString *h = [FGUtil str:m[@"mediaHash"]];
			if (h.length) [self.hashes addObject:h];
		}
		[self.collectionView reloadData];
	}];
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section { return self.hashes.count; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
	UICollectionViewCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"c" forIndexPath:ip];
	UIImageView *iv = [cell.contentView viewWithTag:7];
	if (!iv) {
		iv = [[UIImageView alloc] initWithFrame:cell.contentView.bounds];
		iv.tag = 7;
		iv.contentMode = UIViewContentModeScaleAspectFill;
		iv.clipsToBounds = YES;
		iv.layer.cornerRadius = 6;
		iv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		[cell.contentView addSubview:iv];
	}
	iv.layer.borderWidth = ip.item == 0 ? 2 : 0;
	iv.layer.borderColor = [FGTheme accent].CGColor;
	[iv fg_setURL:[FGUtil thumbURL:self.hashes[ip.item]] placeholder:nil];
	return cell;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
	NSString *hash = self.hashes[ip.item];
	UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
	if (ip.item > 0) {
		[a addAction:[UIAlertAction actionWithTitle:L(@"Make main photo") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[self.hashes removeObjectAtIndex:ip.item];
			[self.hashes insertObject:hash atIndex:0];
			[self commit];
		}]];
	}
	[a addAction:[UIAlertAction actionWithTitle:L(@"Remove") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
		[self.hashes removeObjectAtIndex:ip.item];
		[self commit];
	}]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
	[self presentViewController:a animated:YES completion:nil];
}

- (void)commit {
	[self.collectionView reloadData];
	[FGAPI saveProfilePhotos:self.hashes completion:^(id j, NSInteger s, NSError *e) {
		if (e) [FGUtil alert:self title:L(@"Not saved") message:e.localizedDescription];
		[self load];
	}];
}

- (void)add {
	UIImagePickerController *p = [UIImagePickerController new];
	p.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
	p.delegate = self;
	[self presentViewController:p animated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info {
	[picker dismissViewControllerAnimated:YES completion:nil];
	UIImage *image = info[UIImagePickerControllerOriginalImage];
	if (!image) return;
	self.title = L(@"Uploading…");
	[FGAPI uploadProfilePhoto:UIImageJPEGRepresentation(FGScaled(image, 1600), 0.88) completion:^(id json, NSInteger s, NSError *e) {
		self.title = L(@"My photos");
		NSString *hash = [FGUtil str:[[FGUtil value:json path:@"imageSizes"] firstObject][@"mediaHash"]];
		if (e || !hash.length) { [FGUtil alert:self title:L(@"Upload failed") message:e.localizedDescription]; return; }
		[self.hashes addObject:hash];
		[self commit];
		[FGUtil alert:self title:L(@"Photo added") message:L(@"Grindr reviews new photos before showing them.")];
	}];
}

@end

#pragma mark - My albums (and album picker for sharing in a chat)

@interface FGAlbumsViewController ()
@property (nonatomic, strong) NSArray *albums;
@end

@implementation FGAlbumsViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = self.shareTarget ? L(@"Share an album") : L(@"My albums");
	self.tableView.backgroundColor = [FGTheme background];
	self.tableView.rowHeight = 64;
	if (!self.shareTarget) {
		self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(create)];
	}
	[self load];
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self load]; }

- (void)load {
	[FGAPI myAlbums:^(id json, NSInteger s, NSError *e) {
		NSArray *list = [FGUtil value:json path:@"albums"];
		self.albums = [list isKindOfClass:[NSArray class]] ? list : @[];
		[self.tableView reloadData];
	}];
}

- (void)create {
	UIAlertController *a = [UIAlertController alertControllerWithTitle:L(@"New album") message:nil preferredStyle:UIAlertControllerStyleAlert];
	[a addTextFieldWithConfigurationHandler:^(UITextField *t) { t.placeholder = L(@"Name"); }];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
	[a addAction:[UIAlertAction actionWithTitle:L(@"Create") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
		[FGAPI createAlbum:a.textFields.firstObject.text ?: @"" completion:^(id j, NSInteger s, NSError *e) {
			if (e) [FGUtil alert:self title:L(@"Failed") message:e.localizedDescription];
			[self load];
		}];
	}]];
	[self presentViewController:a animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.albums.count; }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	return self.albums.count ? nil : @"No albums yet.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = FGCell(UITableViewCellStyleSubtitle);
	NSDictionary *album = self.albums[indexPath.row];
	NSString *name = [FGUtil str:album[@"albumName"]];
	cell.textLabel.text = name.length ? name : L(@"Untitled album");
	NSArray *content = album[@"content"];
	NSInteger count = [content isKindOfClass:[NSArray class]] ? content.count : [album[@"contentCount"] integerValue];
	cell.detailTextLabel.text = [NSString stringWithFormat:L(@"%ld items · shared with %@"), (long)count, album[@"sharedCount"] ?: @0];
	cell.accessoryType = self.shareTarget ? UITableViewCellAccessoryNone : UITableViewCellAccessoryDisclosureIndicator;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	NSDictionary *album = self.albums[indexPath.row];
	NSString *albumId = [FGUtil str:album[@"albumId"]];
	if (self.shareTarget) {
		[FGAPI shareAlbum:albumId with:self.shareTarget completion:^(id j, NSInteger s, NSError *e) {
			if (e) { [FGUtil alert:self title:L(@"Not shared") message:e.localizedDescription]; return; }
			if (self.onShared) self.onShared();
			[self.navigationController popViewControllerAnimated:YES];
		}];
		return;
	}
	FGAlbumViewController *vc = [[FGAlbumViewController alloc] initWithAlbumId:albumId title:[FGUtil str:album[@"albumName"]] mine:YES];
	[self.navigationController pushViewController:vc animated:YES];
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath { return !self.shareTarget; }

- (NSArray<UITableViewRowAction *> *)tableView:(UITableView *)tableView editActionsForRowAtIndexPath:(NSIndexPath *)indexPath {
	NSDictionary *album = self.albums[indexPath.row];
	NSString *albumId = [FGUtil str:album[@"albumId"]];
	UITableViewRowAction *del = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleDestructive title:L(@"Delete")
		handler:^(UITableViewRowAction *a, NSIndexPath *ip) {
		[FGAPI deleteAlbum:albumId completion:^(id j, NSInteger s, NSError *e) { [self load]; }];
	}];
	UITableViewRowAction *rename = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal title:L(@"Rename")
		handler:^(UITableViewRowAction *a, NSIndexPath *ip) {
		UIAlertController *al = [UIAlertController alertControllerWithTitle:L(@"Rename") message:nil preferredStyle:UIAlertControllerStyleAlert];
		[al addTextFieldWithConfigurationHandler:^(UITextField *t) { t.text = [FGUtil str:album[@"albumName"]]; }];
		[al addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
		[al addAction:[UIAlertAction actionWithTitle:L(@"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[FGAPI renameAlbum:albumId name:al.textFields.firstObject.text ?: @"" completion:^(id j, NSInteger s, NSError *e) { [self load]; }];
		}]];
		[self presentViewController:al animated:YES completion:nil];
	}];
	rename.backgroundColor = [FGTheme border];
	return @[del, rename];
}

@end

#pragma mark - Album content (mine or shared with me)

@interface FGAlbumViewController () <UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, copy) NSString *albumId;
@property (nonatomic) BOOL mine;
@property (nonatomic, strong) NSArray *content;
@property (nonatomic, strong) UILabel *empty;
@property (nonatomic, strong) UIDocumentInteractionController *doc;
@end

@implementation FGAlbumViewController

- (instancetype)initWithAlbumId:(NSString *)albumId title:(NSString *)title mine:(BOOL)mine {
	UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
	if ((self = [super initWithCollectionViewLayout:layout])) {
		_albumId = [albumId copy];
		_mine = mine;
		self.title = title.length ? title : L(@"Album");
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.collectionView.backgroundColor = [FGTheme background];
	[self.collectionView registerClass:[UICollectionViewCell class] forCellWithReuseIdentifier:@"c"];
	UICollectionViewFlowLayout *layout = (UICollectionViewFlowLayout *)self.collectionViewLayout;
	CGFloat side = floor((self.view.bounds.size.width - 16) / 3);
	layout.itemSize = CGSizeMake(side, side);
	layout.minimumInteritemSpacing = 4;
	layout.minimumLineSpacing = 4;
	layout.sectionInset = UIEdgeInsetsMake(4, 4, 4, 4);
	if (self.mine) {
		self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(add)];
	}
	self.empty = [FGTheme label:15 weight:UIFontWeightRegular color:[FGTheme muted]];
	self.empty.textAlignment = NSTextAlignmentCenter;
	self.empty.numberOfLines = 0;
	[self.view addSubview:self.empty];
	[NSLayoutConstraint activateConstraints:@[
		[self.empty.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
		[self.empty.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:30],
		[self.empty.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-30],
	]];
	[self load];
}

- (void)load {
	FGJSONBlock done = ^(id json, NSInteger s, NSError *e) {
		NSArray *content = [FGUtil value:json path:@"content"];
		self.content = [content isKindOfClass:[NSArray class]] ? content : @[];
		if (e) self.empty.text = s == 403 ? L(@"This album is no longer shared with you.") : e.localizedDescription;
		else self.empty.text = self.content.count ? nil : L(@"Empty album.");
		[self.collectionView reloadData];
	};
	if (self.mine) [[FGCore shared] request:@"GET" path:[NSString stringWithFormat:@"/v2/albums/%@", self.albumId] body:nil completion:done];
	else [FGAPI openAlbum:self.albumId completion:done];
}

- (NSString *)thumb:(NSDictionary *)c {
	NSString *t = [FGUtil str:c[@"thumbUrl"]];
	return t.length ? t : [FGUtil str:c[@"coverUrl"]];
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section { return self.content.count; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
	UICollectionViewCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"c" forIndexPath:ip];
	UIImageView *iv = [cell.contentView viewWithTag:7];
	if (!iv) {
		iv = [[UIImageView alloc] initWithFrame:cell.contentView.bounds];
		iv.tag = 7;
		iv.contentMode = UIViewContentModeScaleAspectFill;
		iv.clipsToBounds = YES;
		iv.layer.cornerRadius = 6;
		iv.backgroundColor = [FGTheme surface2];
		iv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		[cell.contentView addSubview:iv];
		UILabel *play = [[UILabel alloc] initWithFrame:cell.contentView.bounds];
		play.tag = 8;
		play.text = @"▶";
		play.textAlignment = NSTextAlignmentCenter;
		play.textColor = [UIColor whiteColor];
		play.font = [UIFont systemFontOfSize:28];
		[cell.contentView addSubview:play];
	}
	NSDictionary *c = self.content[ip.item];
	[iv fg_setURL:[self thumb:c] placeholder:nil];
	[cell.contentView viewWithTag:8].hidden = ![[FGUtil str:c[@"contentType"]] hasPrefix:@"video"];
	return cell;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
	NSDictionary *c = self.content[ip.item];
	if ([[FGUtil str:c[@"contentType"]] hasPrefix:@"video"]) {
		NSString *url = [FGUtil str:c[@"url"]];
		if (!url.length) return;
		[[FGImageLoader shared] loadData:url completion:^(NSData *data) {
			dispatch_async(dispatch_get_main_queue(), ^{
				if (!data) return;
				NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"fg-album.mp4"];
				[data writeToFile:path atomically:YES];
				self.doc = [UIDocumentInteractionController interactionControllerWithURL:[NSURL fileURLWithPath:path]];
				self.doc.delegate = (id<UIDocumentInteractionControllerDelegate>)self;
				[self.doc presentPreviewAnimated:YES];
			});
		}];
		return;
	}
	if (self.mine) {
		UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
		[a addAction:[UIAlertAction actionWithTitle:L(@"View") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self showPhotosFrom:ip.item]; }]];
		[a addAction:[UIAlertAction actionWithTitle:L(@"Remove from album") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
			[FGAPI deleteAlbumContent:self.albumId contentId:[FGUtil str:c[@"contentId"]] completion:^(id j, NSInteger s, NSError *e) { [self load]; }];
		}]];
		[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
		[self presentViewController:a animated:YES completion:nil];
		return;
	}
	[self showPhotosFrom:ip.item];
}

- (void)showPhotosFrom:(NSInteger)index {
	NSMutableArray *urls = [NSMutableArray array];
	NSInteger start = 0;
	for (NSInteger i = 0; i < (NSInteger)self.content.count; i++) {
		NSDictionary *c = self.content[i];
		if ([[FGUtil str:c[@"contentType"]] hasPrefix:@"video"]) continue;
		if (i == index) start = urls.count;
		NSString *url = [FGUtil str:c[@"url"]];
		[urls addObject:url.length ? url : [self thumb:c]];
	}
	// Saving only for my own albums; someone else's album stays in the app.
	FGPhotoViewer *viewer = [[FGPhotoViewer alloc] initWithURLs:urls index:start allowSave:self.mine];
	[self presentViewController:viewer animated:YES completion:nil];
}

- (UIViewController *)documentInteractionControllerViewControllerForPreview:(UIDocumentInteractionController *)controller { return self; }

- (void)add {
	UIImagePickerController *p = [UIImagePickerController new];
	p.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
	p.delegate = self;
	[self presentViewController:p animated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info {
	[picker dismissViewControllerAnimated:YES completion:nil];
	UIImage *image = info[UIImagePickerControllerOriginalImage];
	if (!image) return;
	NSString *title = self.title;
	self.title = L(@"Uploading…");
	[FGAPI addImage:UIImageJPEGRepresentation(FGScaled(image, 1600), 0.88) toAlbum:self.albumId completion:^(id j, NSInteger s, NSError *e) {
		self.title = title;
		if (e) [FGUtil alert:self title:L(@"Upload failed") message:e.localizedDescription];
		[self load];
	}];
}

@end

#pragma mark - Photo viewer

@interface FGPhotoViewer () <UIScrollViewDelegate>
@property (nonatomic, strong) NSArray<NSString *> *urls;
@property (nonatomic) NSInteger index;
@property (nonatomic) BOOL allowSave;
@property (nonatomic, strong) UIScrollView *pages;
@property (nonatomic, strong) NSMutableArray<UIScrollView *> *zooms;
@end

@implementation FGPhotoViewer

- (instancetype)initWithURLs:(NSArray<NSString *> *)urls index:(NSInteger)index allowSave:(BOOL)allowSave {
	if ((self = [super init])) {
		_urls = urls;
		_index = index;
		_allowSave = allowSave;
		self.modalPresentationStyle = UIModalPresentationFullScreen;
	}
	return self;
}

- (BOOL)prefersStatusBarHidden { return YES; }

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor blackColor];
	CGRect b = self.view.bounds;
	self.pages = [[UIScrollView alloc] initWithFrame:b];
	self.pages.pagingEnabled = YES;
	self.pages.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	self.pages.contentSize = CGSizeMake(b.size.width * self.urls.count, b.size.height);
	[self.view addSubview:self.pages];
	self.zooms = [NSMutableArray array];
	for (NSUInteger i = 0; i < self.urls.count; i++) {
		UIScrollView *z = [[UIScrollView alloc] initWithFrame:CGRectMake(i * b.size.width, 0, b.size.width, b.size.height)];
		z.minimumZoomScale = 1;
		z.maximumZoomScale = 4;
		z.delegate = self;
		UIImageView *iv = [[UIImageView alloc] initWithFrame:z.bounds];
		iv.contentMode = UIViewContentModeScaleAspectFit;
		iv.tag = 1;
		[iv fg_setURL:self.urls[i] placeholder:nil];
		[z addSubview:iv];
		[self.pages addSubview:z];
		[self.zooms addObject:z];
	}
	self.pages.contentOffset = CGPointMake(self.index * b.size.width, 0);

	UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
	close.frame = CGRectMake(12, 24, 70, 40);
	[close setTitle:L(@"Close") forState:UIControlStateNormal];
	[close setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
	[close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:close];

	if (self.allowSave) {
		UIButton *save = [UIButton buttonWithType:UIButtonTypeSystem];
		save.frame = CGRectMake(b.size.width - 82, 24, 70, 40);
		save.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[save setTitle:L(@"Save") forState:UIControlStateNormal];
		[save setTitleColor:[FGTheme accent] forState:UIControlStateNormal];
		[save addTarget:self action:@selector(save) forControlEvents:UIControlEventTouchUpInside];
		[self.view addSubview:save];
	}
	UISwipeGestureRecognizer *down = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(close)];
	down.direction = UISwipeGestureRecognizerDirectionDown;
	[self.view addGestureRecognizer:down];
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView { return [scrollView viewWithTag:1]; }

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)save {
	NSInteger i = (NSInteger)round(self.pages.contentOffset.x / MAX(1, self.pages.bounds.size.width));
	if (i < 0 || i >= (NSInteger)self.urls.count) return;
	[[FGImageLoader shared] loadData:self.urls[i] completion:^(NSData *data) {
		dispatch_async(dispatch_get_main_queue(), ^{
			if (!data) { [FGUtil alert:self title:L(@"Could not load the photo") message:nil]; return; }
			[PHPhotoLibrary requestAuthorization:^(PHAuthorizationStatus status) {
				if (status != PHAuthorizationStatusAuthorized) {
					dispatch_async(dispatch_get_main_queue(), ^{ [FGUtil alert:self title:L(@"No access to Photos") message:L(@"Allow it in Settings → Privacy → Photos.")]; });
					return;
				}
				[[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
					PHAssetCreationRequest *req = [PHAssetCreationRequest creationRequestForAsset];
					[req addResourceWithType:PHAssetResourceTypePhoto data:data options:nil];
				} completionHandler:^(BOOL success, NSError *error) {
					dispatch_async(dispatch_get_main_queue(), ^{
						[FGUtil alert:self title:success ? L(@"Saved to Photos") : L(@"Not saved") message:error.localizedDescription];
					});
				}];
			}];
		});
	}];
}

@end
