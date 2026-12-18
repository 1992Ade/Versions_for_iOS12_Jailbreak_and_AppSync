#import "FG.h"
#import "fgcore.h"

NSString *const FGWSEventNotification = @"FGWSEventNotification";
NSString *const FGSignedOutNotification = @"FGSignedOutNotification";
NSString *const FGInboxChangedNotification = @"FGInboxChangedNotification";

static NSString *FGTake(char *raw) {
	if (!raw) return @"";
	NSString *s = [NSString stringWithUTF8String:raw] ?: @"";
	fg_free(raw);
	return s;
}

static void FGEventTrampoline(const char *type, const char *json, void *ctx) {
	NSString *t = type ? [NSString stringWithUTF8String:type] : @"";
	NSString *j = json ? [NSString stringWithUTF8String:json] : @"{}";
	id payload = [FGUtil parseJSON:j] ?: @{};
	dispatch_async(dispatch_get_main_queue(), ^{
		FGCore *core = (__bridge FGCore *)ctx;
		[core performSelector:@selector(handleEvent:payload:) withObject:t withObject:payload];
	});
}

@interface FGCore ()
@property (nonatomic, readwrite) BOOL hasSession;
@property (nonatomic, readwrite) BOOL wsConnected;
@property (nonatomic, strong) dispatch_queue_t queue;
@property (nonatomic) BOOL started;
@end

@implementation FGCore

+ (instancetype)shared {
	static FGCore *core;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ core = [FGCore new]; });
	return core;
}

- (instancetype)init {
	if ((self = [super init])) {
		_queue = dispatch_queue_create("fg.core", DISPATCH_QUEUE_CONCURRENT);
		NSString *dir = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject
			stringByAppendingPathComponent:@"FreeGrindRetro"];
		[[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
		// Keep account files out of iCloud/iTunes backups.
		NSURL *url = [NSURL fileURLWithPath:dir];
		[url setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
		_hasSession = fg_init(dir.UTF8String) == 1;
	}
	return self;
}

- (NSString *)profileId {
	return FGTake(fg_profile_id());
}

- (void)start {
	if (self.started) return;
	self.started = YES;
	fg_ws_start(FGEventTrampoline, (__bridge void *)self);
}

- (void)handleEvent:(NSString *)type payload:(id)payload {
	if ([type isEqualToString:@"fg.ws_state"]) {
		self.wsConnected = [payload[@"connected"] boolValue];
	} else if ([type isEqualToString:@"fg.signed_out"] || [type isEqualToString:@"fg.banned"]) {
		self.hasSession = NO;
		[[NSNotificationCenter defaultCenter] postNotificationName:FGSignedOutNotification object:nil userInfo:@{@"type": type}];
		return;
	}
	[[NSNotificationCenter defaultCenter] postNotificationName:FGWSEventNotification object:nil
		userInfo:@{@"type": type ?: @"", @"payload": payload ?: @{}}];
}

- (void)signInResult:(NSString *)text completion:(void (^)(NSDictionary *))completion {
	NSDictionary *result = [FGUtil parseJSON:text] ?: @{@"ok": @NO, @"error": @"invalid response"};
	dispatch_async(dispatch_get_main_queue(), ^{
		if ([result[@"ok"] boolValue]) self.hasSession = YES;
		completion(result);
	});
}

- (void)signInEmail:(NSString *)email password:(NSString *)password completion:(void (^)(NSDictionary *))completion {
	NSString *geohash = [FGLocation shared].geohash;
	dispatch_async(self.queue, ^{
		NSString *text = FGTake(fg_sign_in_email(email.UTF8String, password.UTF8String, geohash.UTF8String));
		[self signInResult:text completion:completion];
	});
}

- (void)signInProvider:(NSString *)provider token:(NSString *)token completion:(void (^)(NSDictionary *))completion {
	NSString *geohash = [FGLocation shared].geohash;
	dispatch_async(self.queue, ^{
		NSString *text = FGTake(fg_sign_in_third_party(provider.UTF8String, token.UTF8String, geohash.UTF8String));
		[self signInResult:text completion:completion];
	});
}

- (void)signOut {
	self.hasSession = NO;
	dispatch_async(self.queue, ^{ fg_sign_out(); });
	[[FGImageLoader shared] clearMemory];
}

- (void)finish:(NSString *)text completion:(FGJSONBlock)completion {
	NSDictionary *wrap = [FGUtil parseJSON:text];
	id json = nil;
	NSInteger status = 0;
	NSError *error = nil;
	if (![wrap[@"ok"] boolValue]) {
		error = [NSError errorWithDomain:@"FG" code:-1 userInfo:@{NSLocalizedDescriptionKey: [FGUtil str:wrap[@"error"]] ?: @"Network error"}];
	} else {
		status = [wrap[@"status"] integerValue];
		NSString *body = wrap[@"body"];
		if ([body isKindOfClass:[NSString class]] && body.length) json = [FGUtil parseJSON:body];
		if (status < 200 || status >= 300) {
			NSString *message = [FGUtil str:[FGUtil value:json path:@"message"]];
			if (!message.length) message = [NSString stringWithFormat:@"HTTP %ld", (long)status];
			error = [NSError errorWithDomain:@"FG" code:status userInfo:@{NSLocalizedDescriptionKey: message}];
		}
	}
	dispatch_async(dispatch_get_main_queue(), ^{ completion(json, status, error); });
}

- (void)request:(NSString *)method path:(NSString *)path body:(id)body completion:(FGJSONBlock)completion {
	NSString *bodyText = body ? [FGUtil jsonString:body] : nil;
	dispatch_async(self.queue, ^{
		NSString *text = FGTake(fg_request(method.UTF8String, path.UTF8String, bodyText.UTF8String));
		[self finish:text completion:completion];
	});
}

- (void)upload:(NSString *)path method:(NSString *)method contentType:(NSString *)type data:(NSData *)data signed:(BOOL)sign completion:(FGJSONBlock)completion {
	dispatch_async(self.queue, ^{
		NSString *text = FGTake(fg_upload(method.UTF8String, path.UTF8String, type.UTF8String,
			(const uint8_t *)data.bytes, data.length, sign ? 1 : 0));
		[self finish:text completion:completion];
	});
}

- (void)fetchMedia:(NSString *)url video:(BOOL)video completion:(void (^)(NSData *))completion {
	dispatch_async(self.queue, ^{
		size_t len = 0;
		uint8_t *bytes = fg_fetch_media(url.UTF8String, video ? 1 : 0, &len);
		NSData *data = nil;
		if (bytes) {
			data = [NSData dataWithBytes:bytes length:len];
			fg_free_bytes(bytes, len);
		}
		completion(data);
	});
}

- (BOOL)sendCommand:(NSString *)type ref:(NSString *)ref payload:(id)payload {
	return fg_ws_send(type.UTF8String, ref.UTF8String, [FGUtil jsonString:payload].UTF8String) == 1;
}

- (void)setActive:(BOOL)active {
	fg_set_active(active ? 1 : 0);
}

- (NSDictionary *)versions {
	return [FGUtil parseJSON:FGTake(fg_version())] ?: @{};
}

@end
