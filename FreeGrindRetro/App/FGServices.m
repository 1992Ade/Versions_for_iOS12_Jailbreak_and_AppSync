#import "FG.h"
#import <objc/runtime.h>
#import <UserNotifications/UserNotifications.h>
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>

#pragma mark - Image loader (memory + disk cache, CDN through the core)

@interface FGImageLoader ()
@property (nonatomic, strong) NSCache *memory;
@property (nonatomic, copy) NSString *diskDir;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableArray *> *waiting;
@end

@implementation FGImageLoader

+ (instancetype)shared {
	static FGImageLoader *loader;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ loader = [FGImageLoader new]; });
	return loader;
}

- (instancetype)init {
	if ((self = [super init])) {
		_memory = [NSCache new];
		_memory.totalCostLimit = 40 * 1024 * 1024;   // gentle on 1 GB devices
		_waiting = [NSMutableDictionary dictionary];
		_diskDir = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject
			stringByAppendingPathComponent:@"fg-images"];
		[[NSFileManager defaultManager] createDirectoryAtPath:_diskDir withIntermediateDirectories:YES attributes:nil error:nil];
		[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(clearMemory)
			name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
	}
	return self;
}

- (void)clearMemory { [self.memory removeAllObjects]; }

- (NSString *)diskPath:(NSString *)url {
	NSUInteger h = url.hash;
	return [self.diskDir stringByAppendingPathComponent:[NSString stringWithFormat:@"%lx-%lu", (unsigned long)h, (unsigned long)url.length]];
}

- (void)loadData:(NSString *)url completion:(void (^)(NSData *))completion {
	NSString *path = [self diskPath:url];
	NSData *disk = [NSData dataWithContentsOfFile:path];
	if (disk) { completion(disk); return; }
	@synchronized (self) {
		NSMutableArray *list = self.waiting[url];
		if (list) { [list addObject:[completion copy]]; return; }
		self.waiting[url] = [NSMutableArray arrayWithObject:[completion copy]];
	}
	BOOL video = [url containsString:@".mp4"] || [url containsString:@"video"];
	[[FGCore shared] fetchMedia:url video:video completion:^(NSData *data) {
		if (data) [data writeToFile:path atomically:YES];
		NSArray *list;
		@synchronized (self) {
			list = self.waiting[url];
			[self.waiting removeObjectForKey:url];
		}
		for (void (^block)(NSData *) in list) block(data);
	}];
}

- (void)load:(NSString *)url completion:(void (^)(UIImage *))completion {
	if (!url.length) { completion(nil); return; }
	UIImage *cached = [self.memory objectForKey:url];
	if (cached) { completion(cached); return; }
	[self loadData:url completion:^(NSData *data) {
		// Decode a downsampled bitmap off the main thread: a full-size chat
		// photo decoded as is takes tens of MB, too much for a 1 GB iPhone.
		UIImage *image = nil;
		if (data.length) {
			CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
			if (src && CGImageSourceGetCount(src) > 0) {
				NSDictionary *opts = @{
					(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
					(id)kCGImageSourceCreateThumbnailWithTransform: @YES,
					(id)kCGImageSourceShouldCacheImmediately: @YES,
					(id)kCGImageSourceThumbnailMaxPixelSize: @1400,
				};
				CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
				if (cg) {
					image = [UIImage imageWithCGImage:cg];
					CGImageRelease(cg);
				}
			}
			if (src) CFRelease(src);
		}
		if (image) {
			[self.memory setObject:image forKey:url cost:(NSUInteger)(image.size.width * image.size.height * 4)];
		}
		dispatch_async(dispatch_get_main_queue(), ^{ completion(image); });
	}];
}

@end

static char FGURLKey;

@implementation UIImageView (FGLoad)

- (void)fg_setURL:(NSString *)url placeholder:(UIImage *)placeholder {
	objc_setAssociatedObject(self, &FGURLKey, url, OBJC_ASSOCIATION_COPY_NONATOMIC);
	self.image = placeholder;
	if (!url.length) return;
	__weak UIImageView *weakSelf = self;
	[[FGImageLoader shared] load:url completion:^(UIImage *image) {
		UIImageView *view = weakSelf;
		if (!view || !image) return;
		if (![objc_getAssociatedObject(view, &FGURLKey) isEqualToString:url]) return;
		view.image = image;
	}];
}

@end

#pragma mark - Location

@interface FGLocation ()
@property (nonatomic, strong) CLLocationManager *manager;
@property (nonatomic, strong) NSMutableArray *pending;
@property (nonatomic, readwrite, nullable) NSString *geohash;
@end

@implementation FGLocation

+ (instancetype)shared {
	static FGLocation *loc;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ loc = [FGLocation new]; });
	return loc;
}

- (instancetype)init {
	if ((self = [super init])) {
		_manager = [CLLocationManager new];
		_manager.delegate = self;
		_manager.desiredAccuracy = kCLLocationAccuracyHundredMeters;
		_pending = [NSMutableArray array];
		NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
		_manual = [d boolForKey:@"fg.loc.manual"];
		_geohash = _manual ? [d stringForKey:@"fg.loc.manualHash"] : [d stringForKey:@"fg.loc.hash"];
	}
	return self;
}

- (NSString *)manualName { return [[NSUserDefaults standardUserDefaults] stringForKey:@"fg.loc.manualName"]; }

- (void)setManualLatitude:(double)lat longitude:(double)lon name:(NSString *)name {
	NSString *hash = [FGUtil geohashForLatitude:lat longitude:lon precision:12];
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[d setBool:YES forKey:@"fg.loc.manual"];
	[d setObject:hash forKey:@"fg.loc.manualHash"];
	[d setObject:name forKey:@"fg.loc.manualName"];
	self.manual = YES;
	self.geohash = hash;
	[FGAPI updateLocation:hash];
}

- (void)clearManual {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[d setBool:NO forKey:@"fg.loc.manual"];
	self.manual = NO;
	self.geohash = [d stringForKey:@"fg.loc.hash"];
}

- (void)refresh:(void (^)(NSString *))completion {
	if (self.manual) { completion(self.geohash); return; }
	if (completion) [self.pending addObject:[completion copy]];
	CLAuthorizationStatus status = [CLLocationManager authorizationStatus];
	if (status == kCLAuthorizationStatusNotDetermined) {
		[self.manager requestWhenInUseAuthorization];
	} else if (status == kCLAuthorizationStatusDenied || status == kCLAuthorizationStatusRestricted) {
		[self flush];
	} else {
		[self.manager requestLocation];
	}
}

- (void)flush {
	NSArray *list = [self.pending copy];
	[self.pending removeAllObjects];
	for (void (^b)(NSString *) in list) b(self.geohash);
}

- (void)locationManager:(CLLocationManager *)manager didChangeAuthorizationStatus:(CLAuthorizationStatus)status {
	if (status == kCLAuthorizationStatusAuthorizedWhenInUse || status == kCLAuthorizationStatusAuthorizedAlways) {
		if (self.pending.count) [manager requestLocation];
	} else if (status != kCLAuthorizationStatusNotDetermined) {
		[self flush];
	}
}

- (void)locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray<CLLocation *> *)locations {
	CLLocation *l = locations.lastObject;
	if (l && !self.manual) {
		self.geohash = [FGUtil geohashForLatitude:l.coordinate.latitude longitude:l.coordinate.longitude precision:12];
		[[NSUserDefaults standardUserDefaults] setObject:self.geohash forKey:@"fg.loc.hash"];
		if ([FGCore shared].hasSession) [FGAPI updateLocation:self.geohash];
	}
	[self flush];
}

- (void)locationManager:(CLLocationManager *)manager didFailWithError:(NSError *)error {
	[self flush];
}

@end

#pragma mark - API (paths and bodies follow Open Grind's src/lib/api)

static void FGReq(NSString *method, NSString *path, id body, FGJSONBlock completion) {
	[[FGCore shared] request:method path:path body:body completion:completion ?: ^(id j, NSInteger s, NSError *e) {}];
}

static NSString *FGQuery(NSDictionary *params) {
	NSMutableArray *parts = [NSMutableArray array];
	NSMutableCharacterSet *allowed = [[NSCharacterSet URLQueryAllowedCharacterSet] mutableCopy];
	[allowed removeCharactersInString:@"&=+?,"];
	[params enumerateKeysAndObjectsUsingBlock:^(NSString *key, id value, BOOL *stop) {
		// Booleans as true/false and arrays comma-joined, like Open Grind.
		NSString *v;
		if ([value isKindOfClass:[NSNumber class]] && CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) {
			v = [value boolValue] ? @"true" : @"false";
		} else if ([value isKindOfClass:[NSArray class]]) {
			NSMutableArray *items = [NSMutableArray array];
			for (id x in value) [items addObject:[FGUtil str:x]];
			v = [items componentsJoinedByString:@","];
		} else {
			v = [FGUtil str:value];
		}
		[parts addObject:[NSString stringWithFormat:@"%@=%@", key, [v stringByAddingPercentEncodingWithAllowedCharacters:allowed]]];
	}];
	return [parts componentsJoinedByString:@"&"];
}

@implementation FGAPI

+ (void)updateLocation:(NSString *)geohash {
	if (!geohash.length) return;
	// Coarsened like Open Grind (precision 8 ≈ 20 m).
	FGReq(@"PUT", @"/v4/location", @{@"geohash": [FGUtil coarseGeohash:geohash]}, nil);
}

+ (void)cascadePage:(NSInteger)page filters:(NSDictionary *)filters completion:(FGJSONBlock)completion {
	NSString *hash = [FGLocation shared].geohash;
	if (!hash.length) { completion(nil, 0, [NSError errorWithDomain:@"FG" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Location unavailable. Allow location or set one in Me → Location."}]); return; }
	NSMutableDictionary *q = [filters mutableCopy];
	q[@"nearbyGeoHash"] = [FGUtil coarseGeohash:hash];
	q[@"pageNumber"] = @(page);
	FGReq(@"GET", [@"/v4/cascade?" stringByAppendingString:FGQuery(q)], nil, completion);
}

+ (void)profile:(NSString *)profileId completion:(FGJSONBlock)completion {
	FGReq(@"GET", [NSString stringWithFormat:@"/v7/profiles/%@", profileId], nil, completion);
}

+ (void)recordView:(NSString *)profileId {
	FGReq(@"POST", [NSString stringWithFormat:@"/v5/views/%@", profileId], @{@"source": @"UNKNOWN", @"foundVia": [NSNull null]}, nil);
}

+ (void)myProfile:(FGJSONBlock)completion {
	NSString *me = [FGCore shared].profileId;
	[self profile:me completion:completion];
}

+ (void)patchMyProfile:(NSDictionary *)patch completion:(FGJSONBlock)completion {
	FGReq(@"PATCH", @"/v4/me/profile", patch, completion);
}

+ (void)inboxPage:(NSInteger)page completion:(FGJSONBlock)completion {
	[self inboxPage:page filters:nil completion:completion];
}

+ (void)inboxPage:(NSInteger)page filters:(NSDictionary *)filters completion:(FGJSONBlock)completion {
	NSDictionary *body = nil;
	if (filters.count) {
		body = @{@"unreadOnly": @([filters[@"unreadOnly"] boolValue]), @"favoritesOnly": @([filters[@"favoritesOnly"] boolValue]),
			@"rightNowOnly": @([filters[@"rightNowOnly"] boolValue]), @"onlineNowOnly": @([filters[@"onlineNowOnly"] boolValue]),
			@"distanceMeters": [NSNull null], @"positions": @[]};
	}
	FGReq(@"POST", [NSString stringWithFormat:@"/v4/inbox?page=%ld", (long)page], body, completion);
}

+ (void)profiles:(NSArray *)profileIds completion:(FGJSONBlock)completion {
	NSMutableArray *ids = [NSMutableArray array];
	for (id x in profileIds) [ids addObject:@([[FGUtil str:x] longLongValue])];
	if (!ids.count) { completion(@{@"profiles": @[]}, 200, nil); return; }
	FGReq(@"POST", @"/v3/profiles", @{@"targetProfileIds": [ids subarrayWithRange:NSMakeRange(0, MIN((NSUInteger)30, ids.count))]}, completion);
}

+ (void)drawer:(FGJSONBlock)completion { FGReq(@"GET", @"/v4/chat/media/drawer", nil, completion); }

+ (void)saveToDrawer:(NSNumber *)mediaId completion:(FGJSONBlock)completion {
	FGReq(@"PUT", [NSString stringWithFormat:@"/v4/chat/media/drawer/%@", mediaId], nil, completion);
}

+ (void)deleteFromDrawer:(NSNumber *)mediaId completion:(FGJSONBlock)completion {
	FGReq(@"DELETE", [NSString stringWithFormat:@"/v4/chat/media/drawer/%@", mediaId], nil, completion);
}

+ (void)hidden:(FGJSONBlock)completion { FGReq(@"GET", @"/v1/hides", nil, completion); }

+ (void)hide:(NSString *)profileId on:(BOOL)on completion:(FGJSONBlock)completion {
	if (on) FGReq(@"POST", [NSString stringWithFormat:@"/v1/me/hides/%@", profileId], nil, completion);
	else FGReq(@"DELETE", [NSString stringWithFormat:@"/v1/hides/%@", profileId], nil, completion);
}

+ (void)genders:(FGJSONBlock)completion { FGReq(@"GET", @"/public/v2/genders", nil, completion); }

+ (void)messages:(NSString *)conversationId pageKey:(NSString *)pageKey completion:(FGJSONBlock)completion {
	NSMutableDictionary *q = [@{@"profile": @"true"} mutableCopy];
	if (pageKey.length) q[@"pageKey"] = pageKey;
	FGReq(@"GET", [NSString stringWithFormat:@"/v5/chat/conversation/%@/message?%@", conversationId, FGQuery(q)], nil, completion);
}

+ (void)markRead:(NSString *)conversationId messageId:(NSString *)messageId {
	NSString *mid = messageId.length ? messageId : @"0:00000000-0000-0000-0000-000000000000";
	FGReq(@"POST", [NSString stringWithFormat:@"/v4/chat/conversation/%@/read/%@", conversationId, mid], nil, nil);
}

+ (void)sendMessage:(NSDictionary *)message to:(NSString *)profileId completion:(FGJSONBlock)completion {
	NSString *ref = [FGUtil uuid];
	NSDictionary *body = @{
		@"type": message[@"type"],
		@"target": @{@"type": @"Direct", @"targetId": @(profileId.longLongValue)},
		@"body": message[@"body"],
		@"ref": ref,
	};
	FGReq(@"POST", @"/v4/chat/message/send", body, completion);
}

+ (void)deleteConversation:(NSString *)cid completion:(FGJSONBlock)completion {
	FGReq(@"DELETE", [NSString stringWithFormat:@"/v4/chat/conversation/%@", cid], nil, completion);
}

+ (void)pinConversation:(NSString *)cid pinned:(BOOL)pinned completion:(FGJSONBlock)completion {
	FGReq(@"POST", [NSString stringWithFormat:@"/v4/chat/conversation/%@/%@", cid, pinned ? @"pin" : @"unpin"], nil, completion);
}

+ (void)muteConversation:(NSString *)cid muted:(BOOL)muted completion:(FGJSONBlock)completion {
	FGReq(@"POST", [NSString stringWithFormat:@"/v1/push/conversation/%@/%@", cid, muted ? @"mute" : @"unmute"], nil, completion);
}

+ (void)unsendMessage:(NSString *)cid messageId:(NSString *)mid completion:(FGJSONBlock)completion {
	FGReq(@"POST", @"/v4/chat/message/unsend", @{@"conversationId": cid, @"messageId": mid}, completion);
}

+ (void)deleteMessage:(NSString *)cid messageId:(NSString *)mid completion:(FGJSONBlock)completion {
	FGReq(@"POST", @"/v4/chat/message/delete", @{@"conversationId": cid, @"messageId": mid}, completion);
}

+ (void)react:(NSString *)cid messageId:(NSString *)mid completion:(FGJSONBlock)completion {
	FGReq(@"POST", @"/v4/chat/message/reaction", @{@"conversationId": cid, @"messageId": mid, @"reactionType": @1}, completion);
}

+ (void)uploadChatImage:(NSData *)jpeg completion:(FGJSONBlock)completion {
	[[FGCore shared] upload:@"/v5/chat/media/upload?takenOnGrindr=false" method:@"POST" contentType:@"image/jpeg" data:jpeg signed:YES completion:completion];
}

+ (void)taps:(FGJSONBlock)completion { FGReq(@"GET", @"/v2/taps/received", nil, completion); }

+ (void)sendTap:(NSString *)profileId type:(NSInteger)tapType completion:(FGJSONBlock)completion {
	FGReq(@"POST", @"/v2/taps/add", @{@"recipientId": @(profileId.longLongValue), @"tapType": @(tapType)}, completion);
}

+ (void)views:(FGJSONBlock)completion { FGReq(@"GET", @"/v7/views/list", nil, completion); }

+ (void)favorite:(NSString *)profileId on:(BOOL)on completion:(FGJSONBlock)completion {
	FGReq(on ? @"POST" : @"DELETE", [NSString stringWithFormat:@"/v3/me/favorites/%@", profileId], nil, completion);
}

+ (void)block:(NSString *)profileId on:(BOOL)on completion:(FGJSONBlock)completion {
	FGReq(on ? @"POST" : @"DELETE", [NSString stringWithFormat:@"/v3/me/blocks/%@", profileId], nil, completion);
}

+ (void)blocks:(FGJSONBlock)completion { FGReq(@"GET", @"/v3.1/me/blocks", nil, completion); }

+ (void)note:(NSString *)profileId completion:(FGJSONBlock)completion {
	FGReq(@"GET", [NSString stringWithFormat:@"/v1/favorites/notes/%@", profileId], nil, completion);
}

+ (void)setNote:(NSString *)profileId text:(NSString *)text completion:(FGJSONBlock)completion {
	if (!text.length) {
		FGReq(@"DELETE", [NSString stringWithFormat:@"/v1/favorites/notes/%@", profileId], nil, completion);
		return;
	}
	FGReq(@"PUT", [NSString stringWithFormat:@"/v1/favorites/notes/%@", profileId], @{@"notes": text, @"phoneNumber": @""}, completion);
}

// reason: SPAM, HARASSMENT_BULLYING, HATE_DISCRIMINATION, NUDITY_PORNOGRAPHY,
// UNDERAGE, IMPERSONATION, ILLEGAL_ACTIVITY, SEXUAL_SOLICITATION,
// SERIOUS_IN_PERSON_INCIDENT.
+ (void)report:(NSString *)profileId reason:(NSString *)reason comment:(NSString *)comment completion:(FGJSONBlock)completion {
	FGReq(@"POST", [NSString stringWithFormat:@"/v5/flags/%@", profileId],
		@{@"reason": reason, @"comment": comment ?: @"", @"locations": @[@"PROFILE_INFORMATION"]}, completion);
}

// Albums a profile shared with me (Free Grind feature, absent from Open Grind).
+ (void)sharedAlbumsOf:(NSString *)profileId completion:(FGJSONBlock)completion {
	FGReq(@"GET", [NSString stringWithFormat:@"/v2/albums/shares/%@", profileId], nil, completion);
}

// Every album shared with me, newest first (Free Grind's "Shared albums").
+ (void)albumsSharedWithMe:(FGJSONBlock)completion {
	FGReq(@"POST", @"/v3/pressie-albums/feed", @{}, completion);
}

// Removes my access to someone else's album. 403 means already gone.
+ (void)removeShareFromMe:(NSString *)albumId completion:(FGJSONBlock)completion {
	FGReq(@"PUT", [NSString stringWithFormat:@"/v1/albums/%@/shares/remove", albumId], nil, completion);
}

// Marks the album as opened (the server counts views), then loads its content.
+ (void)openAlbum:(NSString *)albumId completion:(FGJSONBlock)completion {
	FGReq(@"GET", [NSString stringWithFormat:@"/v3/albums/%@/view", albumId], nil, ^(id j, NSInteger s, NSError *e) {
		FGReq(@"GET", [NSString stringWithFormat:@"/v2/albums/%@", albumId], nil, completion);
	});
}

+ (void)myAlbums:(FGJSONBlock)completion { FGReq(@"GET", @"/v1/albums", nil, completion); }

+ (void)createAlbum:(NSString *)name completion:(FGJSONBlock)completion {
	FGReq(@"POST", @"/v2/albums", @{@"albumName": name}, completion);
}

+ (void)renameAlbum:(NSString *)albumId name:(NSString *)name completion:(FGJSONBlock)completion {
	FGReq(@"PUT", [NSString stringWithFormat:@"/v2/albums/%@", albumId], @{@"albumName": name}, completion);
}

+ (void)deleteAlbum:(NSString *)albumId completion:(FGJSONBlock)completion {
	FGReq(@"DELETE", [NSString stringWithFormat:@"/v1/albums/%@", albumId], nil, completion);
}

+ (void)deleteAlbumContent:(NSString *)albumId contentId:(NSString *)contentId completion:(FGJSONBlock)completion {
	FGReq(@"DELETE", [NSString stringWithFormat:@"/v1/albums/%@/content/%@", albumId, contentId], nil, completion);
}

+ (void)addImage:(NSData *)jpeg toAlbum:(NSString *)albumId completion:(FGJSONBlock)completion {
	// Multipart form with a single "content" part, as Open Grind sends it.
	NSString *path = [NSString stringWithFormat:@"/v1/albums/%@/content?isFresh=false", albumId];
	NSString *boundary = [FGUtil uuid];
	NSMutableData *body = [NSMutableData data];
	[body appendData:[[NSString stringWithFormat:@"--%@\r\nContent-Disposition: form-data; name=\"content\"; filename=\"\"\r\nContent-Type: image/jpeg\r\n\r\n", boundary] dataUsingEncoding:NSUTF8StringEncoding]];
	[body appendData:jpeg];
	[body appendData:[[NSString stringWithFormat:@"\r\n--%@--\r\n", boundary] dataUsingEncoding:NSUTF8StringEncoding]];
	[[FGCore shared] upload:path method:@"POST" contentType:[@"multipart/form-data; boundary=" stringByAppendingString:boundary]
		data:body signed:NO completion:completion];
}

+ (void)shareAlbum:(NSString *)albumId with:(NSString *)profileId completion:(FGJSONBlock)completion {
	FGReq(@"POST", [NSString stringWithFormat:@"/v4/albums/%@/shares", albumId],
		@{@"profiles": @[@{@"profileId": @(profileId.longLongValue), @"expirationType": @"INDEFINITE"}]}, completion);
}

+ (void)unshareAlbum:(NSString *)albumId with:(NSString *)profileId completion:(FGJSONBlock)completion {
	FGReq(@"PUT", [NSString stringWithFormat:@"/v1/albums/%@/unshares", albumId],
		@{@"profiles": @[@{@"profileId": @(profileId.longLongValue)}]}, completion);
}

+ (void)uploadProfilePhoto:(NSData *)jpeg completion:(FGJSONBlock)completion {
	[[FGCore shared] upload:@"/v4/media/upload?takenOnGrindr=false" method:@"POST" contentType:@"image/jpeg" data:jpeg signed:NO completion:completion];
}

+ (void)saveProfilePhotos:(NSArray<NSString *> *)hashes completion:(FGJSONBlock)completion {
	FGReq(@"PUT", @"/v3/me/profile/images", @{
		@"primaryImageHash": hashes.firstObject ?: [NSNull null],
		@"secondaryImageHashes": hashes.count > 1 ? [hashes subarrayWithRange:NSMakeRange(1, hashes.count - 1)] : @[],
	}, completion);
}

+ (void)rightNowFeed:(FGJSONBlock)completion {
	FGReq(@"GET", @"/v4/rightnow/feed?sort=DISTANCE", nil, completion);
}

+ (void)activeRightNowPost:(FGJSONBlock)completion { FGReq(@"GET", @"/v3/rightnow/active-post", nil, completion); }

+ (void)createRightNowPost:(NSDictionary *)post completion:(FGJSONBlock)completion {
	FGReq(@"POST", @"/v3/rightnow/posts", post, completion);
}

+ (void)updateRightNowPost:(NSString *)postId changes:(NSDictionary *)changes completion:(FGJSONBlock)completion {
	FGReq(@"PATCH", [NSString stringWithFormat:@"/v4/rightnow/posts/%@", postId], changes, completion);
}

+ (void)hideRightNowPost:(NSString *)postId hidden:(BOOL)hidden completion:(FGJSONBlock)completion {
	FGReq(@"PATCH", [NSString stringWithFormat:@"/v1/rightnow/posts/%@/settings", postId], @{@"hidden": @(hidden)}, completion);
}

+ (void)uploadRightNowPhoto:(NSData *)jpeg completion:(FGJSONBlock)completion {
	[[FGCore shared] upload:@"/v2/media/upload" method:@"POST" contentType:@"image/jpeg" data:jpeg signed:NO completion:completion];
}

// Voice notes are recorded in the app, so they go through the signed
// "taken on Grindr" upload, as in Open Grind.
+ (void)uploadVoice:(NSData *)m4a completion:(FGJSONBlock)completion {
	[[FGCore shared] upload:@"/v6/chat/media/upload?takenOnGrindr=true" method:@"POST" contentType:@"audio/mp4" data:m4a signed:YES completion:completion];
}

+ (void)placesSearch:(NSString *)query completion:(FGJSONBlock)completion {
	FGReq(@"GET", [@"/v3/places/search?" stringByAppendingString:FGQuery(@{@"placeName": query})], nil, completion);
}

+ (void)settings:(FGJSONBlock)completion { FGReq(@"GET", @"/v3/me/prefs/settings", nil, completion); }

+ (void)putSettings:(NSDictionary *)settings completion:(FGJSONBlock)completion {
	FGReq(@"PUT", @"/v3/me/prefs/settings", @{@"settings": settings}, completion);
}

@end

#pragma mark - Notifier
// Grindr only pushes to its own app. Here iOS wakes the app for background
// fetch (roughly every 15 min or more, at the system's discretion), the app
// checks the inbox and posts a local notification for new unread messages.

@interface FGNotifier ()
@property (nonatomic, strong) AVAudioPlayer *silence;
@property (nonatomic) BOOL inBackground;
@property (nonatomic, strong) NSTimer *poll;
@end

@implementation FGNotifier

+ (instancetype)shared {
	static FGNotifier *n;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		n = [FGNotifier new];
		[[NSNotificationCenter defaultCenter] addObserver:n selector:@selector(wsEvent:) name:FGWSEventNotification object:nil];
		[[NSNotificationCenter defaultCenter] addObserver:n selector:@selector(audioInterrupted:)
			name:AVAudioSessionInterruptionNotification object:nil];
	});
	return n;
}

- (BOOL)realtime { return [[NSUserDefaults standardUserDefaults] boolForKey:@"fg.notify.realtime"]; }

- (void)setRealtime:(BOOL)realtime {
	[[NSUserDefaults standardUserDefaults] setBool:realtime forKey:@"fg.notify.realtime"];
	if (realtime) { self.enabled = YES; [self requestPermission]; }
}

- (void)rememberName:(NSString *)name forProfile:(NSString *)profileId {
	if (!name.length || !profileId.length) return;
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSMutableDictionary *names = [[d dictionaryForKey:@"fg.names"] mutableCopy] ?: [NSMutableDictionary dictionary];
	if ([names[profileId] isEqualToString:name]) return;
	names[profileId] = name;
	[d setObject:names forKey:@"fg.names"];
}

// One second of silence (8 kHz mono 16-bit WAV), looped while in background.
- (NSData *)silentWav {
	uint32_t rate = 8000, samples = 8000, dataBytes = samples * 2;
	NSMutableData *d = [NSMutableData dataWithCapacity:44 + dataBytes];
	uint32_t u32; uint16_t u16;
	[d appendBytes:"RIFF" length:4]; u32 = 36 + dataBytes; [d appendBytes:&u32 length:4];
	[d appendBytes:"WAVEfmt " length:8]; u32 = 16; [d appendBytes:&u32 length:4];
	u16 = 1; [d appendBytes:&u16 length:2]; u16 = 1; [d appendBytes:&u16 length:2];
	[d appendBytes:&rate length:4]; u32 = rate * 2; [d appendBytes:&u32 length:4];
	u16 = 2; [d appendBytes:&u16 length:2]; u16 = 16; [d appendBytes:&u16 length:2];
	[d appendBytes:"data" length:4]; [d appendBytes:&dataBytes length:4];
	[d increaseLengthBy:dataBytes];
	return d;
}

- (void)startSilence {
	AVAudioSession *session = [AVAudioSession sharedInstance];
	[session setCategory:AVAudioSessionCategoryPlayback withOptions:AVAudioSessionCategoryOptionMixWithOthers error:nil];
	[session setActive:YES error:nil];
	if (!self.silence) {
		self.silence = [[AVAudioPlayer alloc] initWithData:[self silentWav] error:nil];
		self.silence.numberOfLoops = -1;
		self.silence.volume = 0;
	}
	[self.silence play];
}

- (void)stopSilence {
	[self.silence stop];
	[[AVAudioSession sharedInstance] setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
}

- (void)audioInterrupted:(NSNotification *)note {
	NSUInteger type = [note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
	if (type == AVAudioSessionInterruptionTypeEnded && self.inBackground && self.realtime) [self startSilence];
}

- (void)enterBackground {
	self.inBackground = YES;
	if (self.realtime && [FGCore shared].hasSession) {
		[self startSilence];
		// Safety net: check the inbox every minute in case the socket dropped
		// silently (mobile network changes). Already notified messages are skipped.
		[self.poll invalidate];
		self.poll = [NSTimer scheduledTimerWithTimeInterval:60 target:self selector:@selector(pollInbox) userInfo:nil repeats:YES];
		self.poll.tolerance = 5;
	}
}

- (void)enterForeground {
	self.inBackground = NO;
	[self.poll invalidate];
	self.poll = nil;
	[self stopSilence];
}

- (void)pollInbox {
	if (!self.inBackground || !self.realtime) return;
	[self backgroundFetch:^(UIBackgroundFetchResult result) {}];
}

// Marks a conversation as notified up to this time, so the inbox check does
// not notify the same message again.
- (void)markSeen:(NSString *)conversationId at:(NSNumber *)timestamp {
	if (!conversationId.length || !timestamp) return;
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSMutableDictionary *seen = [[d dictionaryForKey:@"fg.notify.seen"] mutableCopy] ?: [NSMutableDictionary dictionary];
	if ([seen[conversationId] doubleValue] >= timestamp.doubleValue) return;
	seen[conversationId] = timestamp;
	[d setObject:seen forKey:@"fg.notify.seen"];
}

// While in background (real time on), notify each incoming message.
- (void)wsEvent:(NSNotification *)note {
	if (!self.inBackground || !self.realtime) return;
	NSString *type = note.userInfo[@"type"];
	if (![type hasPrefix:@"chat.v1.message"]) return;
	NSDictionary *payload = note.userInfo[@"payload"];
	if (![payload isKindOfClass:[NSDictionary class]]) return;
	NSDictionary *m = [payload[@"payload"] isKindOfClass:[NSDictionary class]] ? payload[@"payload"] : payload;
	if ([m[@"message"] isKindOfClass:[NSDictionary class]]) m = m[@"message"];
	NSString *sender = [FGUtil str:m[@"senderId"]];
	NSString *mid = [FGUtil str:m[@"messageId"]];
	if (!sender.length || !mid.length || [sender isEqualToString:[FGCore shared].profileId]) return;
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSString *last = [d stringForKey:@"fg.notify.lastMessage"];
	if ([last isEqualToString:mid]) return;
	[d setObject:mid forKey:@"fg.notify.lastMessage"];
	[self markSeen:[FGUtil str:m[@"conversationId"]] at:m[@"timestamp"]];

	NSString *msgType = [FGUtil str:m[@"type"]];
	NSString *text = [FGUtil str:[FGUtil value:m path:@"body.text"]];
	if (!text.length) {
		NSDictionary *labels = @{@"Image": @"📷 Photo", @"ExpiringImage": @"📷 View-once photo", @"Album": @"🗂 Album",
			@"Audio": @"🎤 Voice message", @"Video": @"🎬 Video", @"Location": @"📍 Location", @"Giphy": @"GIF", @"Gaymoji": @"Gaymoji"};
		text = labels[msgType] ?: @"New message";
	}
	NSString *name = [d dictionaryForKey:@"fg.names"][sender];
	UNMutableNotificationContent *content = [UNMutableNotificationContent new];
	content.title = name.length ? name : L(@"Free Grind");
	content.body = text;
	content.sound = [UNNotificationSound defaultSound];
	content.threadIdentifier = [FGUtil str:m[@"conversationId"]];
	content.userInfo = @{@"conversationId": [FGUtil str:m[@"conversationId"]]};
	[[UNUserNotificationCenter currentNotificationCenter] addNotificationRequest:
		[UNNotificationRequest requestWithIdentifier:mid content:content trigger:nil] withCompletionHandler:nil];
	NSUserDefaults *dd = [NSUserDefaults standardUserDefaults];
	[self setUnreadMessages:[dd integerForKey:@"fg.badge.messages"] + 1];
}

- (BOOL)enabled { return [[NSUserDefaults standardUserDefaults] boolForKey:@"fg.notify"]; }

- (void)setEnabled:(BOOL)enabled {
	[[NSUserDefaults standardUserDefaults] setBool:enabled forKey:@"fg.notify"];
	[[UIApplication sharedApplication] setMinimumBackgroundFetchInterval:
		enabled ? UIApplicationBackgroundFetchIntervalMinimum : UIApplicationBackgroundFetchIntervalNever];
	if (enabled) [self requestPermission];
}

- (void)requestBadgePermission {
	[[UNUserNotificationCenter currentNotificationCenter] requestAuthorizationWithOptions:UNAuthorizationOptionBadge
		completionHandler:^(BOOL granted, NSError *error) {}];
}

- (void)requestPermission {
	[[UNUserNotificationCenter currentNotificationCenter] requestAuthorizationWithOptions:
		(UNAuthorizationOptionAlert | UNAuthorizationOptionSound | UNAuthorizationOptionBadge)
		completionHandler:^(BOOL granted, NSError *error) {}];
}

- (void)resetBadge {
	[self refreshBadge];
}

- (void)refreshBadge {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSInteger total = [d integerForKey:@"fg.badge.messages"] + [d integerForKey:@"fg.badge.taps"];
	[UIApplication sharedApplication].applicationIconBadgeNumber = total;
}

- (void)setUnreadMessages:(NSInteger)count {
	[[NSUserDefaults standardUserDefaults] setInteger:MAX(0, count) forKey:@"fg.badge.messages"];
	[self refreshBadge];
}

- (void)updateTaps:(NSArray *)taps {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	double seen = [d doubleForKey:@"fg.taps.seenAt"];
	NSInteger fresh = 0;
	for (NSDictionary *t in taps) {
		if ([t isKindOfClass:[NSDictionary class]] && [t[@"timestamp"] doubleValue] > seen) fresh++;
	}
	[d setInteger:fresh forKey:@"fg.badge.taps"];
	[self refreshBadge];
}

- (void)markTapsSeen {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[d setDouble:[[NSDate date] timeIntervalSince1970] * 1000 forKey:@"fg.taps.seenAt"];
	[d setInteger:0 forKey:@"fg.badge.taps"];
	[self refreshBadge];
}

- (void)backgroundFetch:(void (^)(UIBackgroundFetchResult))completion {
	if (!self.enabled || ![FGCore shared].hasSession) { completion(UIBackgroundFetchResultNoData); return; }
	[FGAPI inboxPage:1 completion:^(id json, NSInteger status, NSError *error) {
		if (error) { completion(UIBackgroundFetchResultFailed); return; }
		NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
		NSDictionary *seen = [d dictionaryForKey:@"fg.notify.seen"] ?: @{};
		NSMutableDictionary *next = [seen mutableCopy];
		NSInteger unreadTotal = 0, fresh = 0;
		for (NSDictionary *entry in [FGUtil value:json path:@"entries"]) {
			NSDictionary *data = entry[@"data"];
			NSString *cid = [FGUtil str:data[@"conversationId"]];
			NSInteger unread = [data[@"unreadCount"] integerValue];
			NSNumber *activity = data[@"lastActivityTimestamp"];
			if (!cid.length) continue;
			if ([activity doubleValue] > [next[cid] doubleValue]) next[cid] = activity;
			unreadTotal += unread;
			if (unread > 0 && [data[@"muted"] boolValue] == NO &&
				[activity doubleValue] > [seen[cid] doubleValue]) {
				fresh++;
				UNMutableNotificationContent *content = [UNMutableNotificationContent new];
				content.title = [FGUtil str:data[@"name"]].length ? [FGUtil str:data[@"name"]] : L(@"Free Grind Retro");
				NSString *text = [FGUtil str:[FGUtil value:data path:@"preview.text"]];
				content.body = text.length ? text : L(@"New message");
				content.sound = [UNNotificationSound defaultSound];
				content.threadIdentifier = cid;
				content.userInfo = @{@"conversationId": cid};
				UNNotificationRequest *req = [UNNotificationRequest requestWithIdentifier:[NSString stringWithFormat:@"%@-%@", cid, activity]
					content:content trigger:nil];
				[[UNUserNotificationCenter currentNotificationCenter] addNotificationRequest:req withCompletionHandler:nil];
			}
		}
		[d setObject:next forKey:@"fg.notify.seen"];
		[self setUnreadMessages:unreadTotal];
		[FGAPI taps:^(id tj, NSInteger ts, NSError *te) {
			if (!te) [self updateTaps:[FGUtil value:tj path:@"profiles"]];
		}];
		completion(fresh ? UIBackgroundFetchResultNewData : UIBackgroundFetchResultNoData);
	}];
}

@end
