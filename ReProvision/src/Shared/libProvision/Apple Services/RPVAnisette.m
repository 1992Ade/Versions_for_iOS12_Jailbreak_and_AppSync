//
//  RPVAnisette.m
//  ReProvision Omnisette
//
//  Follows isideload's RemoteV3AnisetteProvider (MIT, github.com/nab138/isideload)
//  and SideStore's omnisette.
//

#import "RPVAnisette.h"
#import "SAMKeychain.h"
#import <CommonCrypto/CommonDigest.h>
#import <Security/Security.h>
#import <SocketRocket/SRWebSocket.h>

static NSString *const kKeychainService = @"com.1992ade.reprovisionomnisette";
static NSString *const kKeychainAccount = @"anisetteState3"; // An identity belongs to the serial number it was made with.
static const NSTimeInterval kLifetime = 50;   // The one-time password changes every minute.
static const NSTimeInterval kTimeout = 20;

/// Steps only: no identifier, password or token is written.
static void AnisetteLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void AnisetteLog(NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSString *text = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    NSLog(@"[Anisette] %@", text);
    NSString *folder = @"/var/mobile/Documents/ReProvision";
    [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *path = [folder stringByAppendingPathComponent:@"anisette.txt"];
    if (![NSFileManager.defaultManager fileExistsAtPath:path]) [NSFileManager.defaultManager createFileAtPath:path contents:nil attributes:nil];
    NSFileHandle *file = [NSFileHandle fileHandleForWritingAtPath:path];
    [file seekToEndOfFile];
    [file writeData:[[NSString stringWithFormat:@"%@ %@\n", NSDate.date, text] dataUsingEncoding:NSUTF8StringEncoding]];
    [file closeFile];
}

#pragma mark - Provisioning conversation

@interface RPVAnisetteProvisioning : NSObject <SRWebSocketDelegate>
@property (nonatomic, strong) SRWebSocket *socket;
@property (nonatomic, strong) dispatch_semaphore_t done;
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy, nullable) NSString *adiPb;
@property (nonatomic, copy, nullable) NSString *failure;
/// Sends a request to Apple's start (cpim nil) or finish address.
@property (nonatomic, copy) NSDictionary *_Nullable (^askApple)(NSString *_Nullable cpim);
@end

@implementation RPVAnisetteProvisioning

- (void)finishWithFailure:(NSString *)failure {
    if (failure && !self.failure) self.failure = failure;
    dispatch_semaphore_signal(self.done);
}

- (void)reply:(NSDictionary *)message {
    NSData *data = [NSJSONSerialization dataWithJSONObject:message options:0 error:nil];
    NSError *error = nil;
    if (![self.socket sendString:[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] error:&error]) {
        [self finishWithFailure:error.localizedDescription ?: @"could not answer the server"];
    }
}

- (void)webSocket:(SRWebSocket *)webSocket didReceiveMessage:(id)message {
    NSData *data = [message isKindOfClass:NSData.class] ? message : [message dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![json isKindOfClass:NSDictionary.class]) {
        [self finishWithFailure:@"the server's message is not JSON"];
        return;
    }
    NSString *result = json[@"result"];
    AnisetteLog(@"provisioning: %@", result);
    if ([result isEqualToString:@"GiveIdentifier"]) {
        [self reply:@{ @"identifier": self.identifier }];
    } else if ([result isEqualToString:@"GiveStartProvisioningData"]) {
        NSString *spim = self.askApple(nil)[@"spim"];
        if (![spim isKindOfClass:NSString.class]) return [self finishWithFailure:@"Apple refused to start provisioning"];
        [self reply:@{ @"spim": spim }];
    } else if ([result isEqualToString:@"GiveEndProvisioningData"]) {
        NSString *cpim = json[@"cpim"];
        NSDictionary *end = [cpim isKindOfClass:NSString.class] ? self.askApple(cpim) : nil;
        NSString *ptm = end[@"ptm"], *tk = end[@"tk"];
        if (![ptm isKindOfClass:NSString.class] || ![tk isKindOfClass:NSString.class]) {
            return [self finishWithFailure:@"Apple refused to finish provisioning"];
        }
        [self reply:@{ @"ptm": ptm, @"tk": tk }];
    } else if ([result isEqualToString:@"ProvisioningSuccess"]) {
        self.adiPb = json[@"adi_pb"];
        [self finishWithFailure:self.adiPb.length ? nil : @"no provisioning data"];
    } else {
        [self finishWithFailure:[NSString stringWithFormat:@"%@ %@", result, json[@"message"] ?: @""]];
    }
}

- (void)webSocket:(SRWebSocket *)webSocket didFailWithError:(NSError *)error {
    [self finishWithFailure:error.localizedDescription ?: @"socket error"];
}

- (void)webSocket:(SRWebSocket *)webSocket didCloseWithCode:(NSInteger)code reason:(NSString *)reason wasClean:(BOOL)wasClean {
    [self finishWithFailure:[NSString stringWithFormat:@"socket closed (%ld)", (long)code]];
}

@end

#pragma mark -

@interface RPVAnisette ()
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, copy, readwrite) NSString *routingInfo;
@property (nonatomic, strong, nullable) NSDictionary *cached;
@property (nonatomic, strong, nullable) NSDate *cachedAt;
@property (nonatomic, strong, nullable) NSDictionary *lookupURLs;
/// Servers whose identity Apple refused since the app was opened: tried last.
@property (nonatomic, strong) NSMutableArray<NSString *> *refusedServers;
@end

@implementation RPVAnisette

+ (instancetype)shared {
    static RPVAnisette *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [RPVAnisette new]; });
    return shared;
}

// Apple refuses old ones; these are the values iloader signs in with.
+ (NSString *)clientInfo { return @"<MacBookPro17,1> <Mac OS X;27.2.1;26B131> <com.apple.AuthKit/1 (com.apple.akd/1.0)>"; }
+ (NSString *)userAgent { return @"akd/1.0 CFNetwork/3896.200.61 Darwin/27.2.0"; }
+ (NSString *)xcodeVersion { return @"27.0 (27A5218g)"; }

// Since 25 December 2026 Apple answers -20970 ("Your account information was
// entered incorrectly"), before looking at the account, to a sign-in that
// doesn't name its app, and since 31 December to iloader's former values (Xcode,
// C02000000000). As isideload does now, this names the real app. Not a real
// Mac's serial number: the fourth character of a real one is a letter.
+ (NSDictionary<NSString *, NSString *> *)machineHeaders {
    return @{ @"X-Apple-I-SRL-NO": @"C02000010000",
              @"X-Apple-Client-App-Name": @"ReProvision",
              @"X-Apple-I-Client-Bundle-Id": @"com.1992ade.reprovisionomnisette" };
}

/// iloader's list (December 2026): Mac servers, whose identities Apple accepts.
+ (NSArray<NSString *> *)servers {
    return @[ @"https://mac-ani.jkcoxson.com", @"https://ani.iloader.app",
              @"https://new.ani.sidestore.io", @"https://ani3.stikstore.app" ];
}

- (instancetype)init {
    if ((self = [super init])) {
        NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        configuration.timeoutIntervalForRequest = kTimeout;
        // Its own queue: `headers` may be called, and wait, on the main one.
        _refusedServers = [NSMutableArray array];
        _routingInfo = @"17106176";
        _session = [NSURLSession sessionWithConfiguration:configuration delegate:nil delegateQueue:[NSOperationQueue new]];
    }
    return self;
}

#pragma mark Requests

- (nullable NSData *)send:(NSURLRequest *)request what:(NSString *)what {
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSData *answer = nil;
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (error) {
            AnisetteLog(@"%@: %@", what, error.localizedDescription);
        } else if (status >= 400) {
            AnisetteLog(@"%@: HTTP %ld", what, (long)status);
        } else {
            answer = data;
        }
        dispatch_semaphore_signal(done);
    }] resume];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    return answer;
}

- (NSMutableURLRequest *)appleRequest:(NSString *)address {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:address]];
    [request setValue:@"text/x-xml-plist" forHTTPHeaderField:@"Content-Type"];
    [request setValue:@"text/x-xml-plist" forHTTPHeaderField:@"Accept"];
    [request setValue:RPVAnisette.clientInfo forHTTPHeaderField:@"X-Mme-Client-Info"];
    [request setValue:RPVAnisette.userAgent forHTTPHeaderField:@"User-Agent"];
    [request setValue:RPVAnisette.xcodeVersion forHTTPHeaderField:@"X-Xcode-Version"];
    [request setValue:@"com.apple.gs.xcode.auth" forHTTPHeaderField:@"X-Apple-App-Info"];
    [RPVAnisette.machineHeaders enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSString *value, BOOL *stop) {
        [request setValue:value forHTTPHeaderField:key];
    }];
    return request;
}

- (nullable NSString *)appleAddress:(NSString *)name {
    if (!self.lookupURLs) {
        NSData *data = [self send:[self appleRequest:@"https://gsa.apple.com/grandslam/GsService2/lookup"] what:@"Apple's addresses"];
        NSDictionary *plist = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:nil error:nil] : nil;
        if ([plist isKindOfClass:NSDictionary.class] && [plist[@"urls"] isKindOfClass:NSDictionary.class]) self.lookupURLs = plist[@"urls"];
    }
    return self.lookupURLs[name];
}

#pragma mark State

+ (NSString *)deviceIdFor:(NSString *)identifier {
    NSData *bytes = [[NSData alloc] initWithBase64EncodedString:identifier options:0];
    if (bytes.length != 16) return nil;
    return [[NSUUID alloc] initWithUUIDBytes:bytes.bytes].UUIDString.lowercaseString;
}

+ (NSString *)localUserFor:(NSString *)identifier {
    NSData *bytes = [[NSData alloc] initWithBase64EncodedString:identifier options:0];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(bytes.bytes, (CC_LONG)bytes.length, digest);
    NSMutableString *hex = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

- (nullable NSDictionary *)savedState {
    NSString *text = [SAMKeychain passwordForService:kKeychainService account:kKeychainAccount];
    NSDictionary *state = text ? [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
    if (![state isKindOfClass:NSDictionary.class]) return nil;
    return [state[@"server"] length] && [state[@"identifier"] length] && [state[@"adi_pb"] length] ? state : nil;
}

- (void)saveState:(NSDictionary *)state {
    NSData *data = [NSJSONSerialization dataWithJSONObject:state options:0 error:nil];
    [SAMKeychain setPassword:[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
                  forService:kKeychainService account:kKeychainAccount];
}

#pragma mark Server

- (nullable NSDictionary *)provisionOn:(NSString *)server {
    AnisetteLog(@"provisioning a new identity on %@", server);
    NSString *start = [self appleAddress:@"midStartProvisioning"], *finish = [self appleAddress:@"midFinishProvisioning"];
    if (!start || !finish) {
        AnisetteLog(@"Apple's provisioning addresses are missing");
        return nil;
    }
    uint8_t random[16];
    if (SecRandomCopyBytes(kSecRandomDefault, sizeof random, random) != errSecSuccess) return nil;
    NSString *identifier = [[NSData dataWithBytes:random length:sizeof random] base64EncodedStringWithOptions:0];

    RPVAnisetteProvisioning *talk = [RPVAnisetteProvisioning new];
    talk.identifier = identifier;
    talk.done = dispatch_semaphore_create(0);
    __weak typeof(self) weakSelf = self;
    talk.askApple = ^NSDictionary *(NSString *cpim) {
        NSMutableURLRequest *request = [weakSelf appleRequest:cpim ? finish : start];
        request.HTTPMethod = @"POST";
        [request setValue:[RPVAnisette localUserFor:identifier] forHTTPHeaderField:@"X-Apple-I-MD-LU"];
        [request setValue:[RPVAnisette deviceIdFor:identifier] forHTTPHeaderField:@"X-Mme-Device-Id"];
        request.HTTPBody = [NSPropertyListSerialization dataWithPropertyList:@{ @"Header": @{}, @"Request": cpim ? @{ @"cpim": cpim } : @{} }
                                                                      format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
        NSData *data = [weakSelf send:request what:cpim ? @"Apple, finish" : @"Apple, start"];
        NSDictionary *plist = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:nil error:nil] : nil;
        NSDictionary *answer = [plist isKindOfClass:NSDictionary.class] ? plist[@"Response"] : nil;
        if (![answer isKindOfClass:NSDictionary.class]) return nil;
        NSDictionary *status = answer[@"Status"];
        if ([status isKindOfClass:NSDictionary.class] && [status[@"ec"] integerValue] != 0) {
            AnisetteLog(@"Apple: %@ %@", status[@"ec"], status[@"em"]);
        }
        return answer;
    };
    NSURL *address = [NSURL URLWithString:[[server stringByReplacingOccurrencesOfString:@"https://" withString:@"wss://"]
                                              stringByAppendingString:@"/v3/provisioning_session"]];
    SRWebSocket *socket = [[SRWebSocket alloc] initWithURL:address];
    socket.delegateDispatchQueue = dispatch_queue_create("com.1992ade.reprovision.anisette", DISPATCH_QUEUE_SERIAL);
    socket.delegate = talk;
    talk.socket = socket;
    [socket open];
    long late = dispatch_semaphore_wait(talk.done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(60 * NSEC_PER_SEC)));
    socket.delegate = nil;
    [socket close];
    if (late || !talk.adiPb.length) {
        AnisetteLog(@"provisioning failed on %@: %@", server, late ? @"no answer in time" : talk.failure);
        return nil;
    }
    NSDictionary *state = @{ @"server": server, @"identifier": identifier, @"adi_pb": talk.adiPb };
    [self saveState:state];
    return state;
}

- (nullable NSDictionary *)headersFrom:(NSDictionary *)state resync:(nullable NSString *)sim needsProvisioning:(BOOL *)needsProvisioning {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:
        [NSURL URLWithString:[state[@"server"] stringByAppendingString:@"/v3/get_headers"]]];
    request.HTTPMethod = @"POST";
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    NSMutableDictionary *body = [@{ @"identifier": state[@"identifier"], @"adi_pb": state[@"adi_pb"] } mutableCopy];
    if (sim) {
        body[@"sim"] = sim;
        body[@"device_id"] = [RPVAnisette deviceIdFor:state[@"identifier"]];
        body[@"md_lu"] = [RPVAnisette localUserFor:state[@"identifier"]];
    }
    request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    NSData *data = [self send:request what:state[@"server"]];
    NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![json isKindOfClass:NSDictionary.class]) return nil;
    NSString *password = json[@"X-Apple-I-MD"], *machine = json[@"X-Apple-I-MD-M"];
    if (![password isKindOfClass:NSString.class] || ![machine isKindOfClass:NSString.class]) {
        NSString *message = [NSString stringWithFormat:@"%@", json[@"message"]];
        AnisetteLog(@"%@: %@", state[@"server"], message);
        *needsProvisioning = [message containsString:@"-45061"];
        return nil;
    }
    if ([json[@"X-Apple-I-MD-RINFO"] isKindOfClass:NSString.class]) self.routingInfo = json[@"X-Apple-I-MD-RINFO"];
    return @{ @"X-Apple-I-MD": password, @"X-Apple-I-MD-M": machine,
              @"X-Mme-Device-Id": [RPVAnisette deviceIdFor:state[@"identifier"]] ?: @"" };
}

- (nullable NSDictionary<NSString *, NSString *> *)headersAfterResyncWithData:(NSString *)data {
    @synchronized (self) {
        NSDictionary *state = [self savedState];
        if (!state) return nil;
        AnisetteLog(@"Apple asks to synchronise the identity");
        BOOL needsProvisioning = NO;
        NSDictionary *headers = [self headersFrom:state resync:data needsProvisioning:&needsProvisioning];
        self.cached = headers;
        self.cachedAt = NSDate.date;
        return headers;
    }
}

+ (void)log:(NSString *)step { AnisetteLog(@"%@", step); }

- (void)forgetRefusedIdentity {
    @synchronized (self) {
        NSString *server = [self savedState][@"server"];
        AnisetteLog(@"Apple refused the identity from %@ (-29004): the next sign-in makes another", server);
        if (server) {
            [self.refusedServers removeObject:server];
            [self.refusedServers addObject:server];
        }
        [SAMKeychain deletePasswordForService:kKeychainService account:kKeychainAccount];
        self.cached = nil;
    }
}

- (nullable NSDictionary<NSString *, NSString *> *)headers {
    @synchronized (self) {
        if (self.cached && -self.cachedAt.timeIntervalSinceNow < kLifetime) return self.cached;
        self.cached = nil;

        // The identity already provisioned first: a new one is a new device
        // for Apple, which then asks for a verification code again.
        NSDictionary *state = [self savedState];
        NSMutableArray<NSString *> *servers = [RPVAnisette.servers mutableCopy];
        for (NSString *refused in self.refusedServers) {
            [servers removeObject:refused];
            [servers addObject:refused];
        }
        if (state) {
            [servers removeObject:state[@"server"]];
            [servers insertObject:state[@"server"] atIndex:0];
        }
        for (NSString *server in servers) {
            NSDictionary *current = [state[@"server"] isEqualToString:server] ? state : [self provisionOn:server];
            if (!current) continue;
            BOOL needsProvisioning = NO;
            NSDictionary *headers = [self headersFrom:current resync:nil needsProvisioning:&needsProvisioning];
            if (!headers && needsProvisioning && (current = [self provisionOn:server])) {
                headers = [self headersFrom:current resync:nil needsProvisioning:&needsProvisioning];
            }
            if (headers) {
                AnisetteLog(@"identity from %@", server);
                self.cached = headers;
                self.cachedAt = NSDate.date;
                return headers;
            }
        }
        AnisetteLog(@"no server answered");
        return nil;
    }
}

@end
