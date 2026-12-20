// ReProvision Fix — ReProvision 0.5.2 (Matt Clarke, 2021) signs in to
// Apple's GrandSlam service (gsa.apple.com) presenting itself as
//   <MacBookPro11,5> <Mac OS X;10.14.6;18G103> <com.apple.AuthKit/1 (com.apple.akd/1.0)>
// with the user agent "akd/1.0 CFNetwork/978.0.7 Darwin/18.7.0".
// In 2026 Apple tightened what it accepts there (other sideloaders' notes,
// e.g. Sidelight docs/sign-in.md and docs/apple-changes.md, iloader #1203):
//   - September: 503 to sign-ins presenting as Xcode;
//   - December: 403 on the code endpoints (gsa.apple.com/auth*) to a Mac
//     older than macOS 11, 503 to any system written "macOS".
// What works in December 2026 is a current Mac written "Mac OS X", e.g.
//   <MacBookPro17,1> <Mac OS X;27.2.1;26B131> <com.apple.AuthKit/1 (com.apple.akd/1.0)>
//   akd/1.0 CFNetwork/3896.200.61 Darwin/27.2.0
//
// This tweak, loaded into ReProvision only:
//   1. replaces ReProvision's identity (client info + user agent) on every
//      request to gsa.apple.com and in the client data it sends there
//      (RPVLoginImpl -clientInfoOverride is read everywhere, including the
//      developer-service headers);
//   2. when Apple refuses the first password step (HTTP error instead of
//      its plist), tries the next identity of the list, like Sidelight's
//      "routes", and remembers the one that worked;
//   3. writes Apple's HTTP answers (address, status, Apple's error text, no
//      credentials) to /var/mobile/Documents/ReProvisionFix.log.
// The identity list can be replaced without rebuilding: an "Identities"
// array of { ClientInfo, UserAgent, Name } dictionaries in
// /var/mobile/Library/Preferences/com.rockylabs.reprovisionfix.plist.
// The anisette data (X-Apple-I-MD…) stays the iPhone's own, made by AuthKit.

#import <Foundation/Foundation.h>
#import <sys/utsname.h>
#import <objc/runtime.h>

static NSString *const kTBRFPrefs = @"/var/mobile/Library/Preferences/com.rockylabs.reprovisionfix.plist";
static NSString *const kTBRFLog   = @"/var/mobile/Documents/ReProvisionFix.log";
// Address lookup: Sidelight keeps a separate line for it, which Apple still
// accepted in December 2026.
static NSString *const kTBRFLookupClientInfo =
    @"<MacBookPro13,2> <macOS;13.1;22C65> <com.apple.AuthKit/1 (com.apple.akd/1.0)>";

static NSArray<NSDictionary *> *gIdentities;
static NSInteger gIndex;
static NSInteger gLastGSAStatus;
static NSInteger gRetries;
static BOOL gLocalHooked;

@interface RPVLoginImpl : NSObject
- (NSString *)clientInfoOverride;
- (NSDictionary *)defaultRequestHeaders;
- (void)makeRequestWithParameters:(NSDictionary *)params completion:(void (^)(NSError *, NSDictionary *))completion;
@end

@interface AKDevice : NSObject
+ (instancetype)currentDevice;
- (NSString *)serverFriendlyDescription;
@end

#pragma mark - Log

static void TBRFLog(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[ReProvisionFix] %@", msg);
    static NSDateFormatter *df;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        df = [NSDateFormatter new];
        df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        df.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    });
    NSString *line = [NSString stringWithFormat:@"%@  %@\n", [df stringFromDate:[NSDate date]], msg];
    @synchronized ([NSFileManager class]) {
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:kTBRFLog];
        if (!fh) {
            [[NSFileManager defaultManager] createFileAtPath:kTBRFLog contents:nil attributes:nil];
            fh = [NSFileHandle fileHandleForWritingAtPath:kTBRFLog];
        }
        [fh seekToEndOfFile];
        [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];
    }
}

#pragma mark - Identities

static NSString *TBRFDeviceUserAgent(void) {
    NSString *cfn = [[NSBundle bundleWithIdentifier:@"com.apple.CFNetwork"] objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"978.0.7";
    struct utsname u; uname(&u);
    return [NSString stringWithFormat:@"akd/1.0 CFNetwork/%@ Darwin/%s", cfn, u.release];
}

static void TBRFLoadIdentities(void) {
    NSMutableArray *list = [NSMutableArray array];
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:kTBRFPrefs];
    for (id e in prefs[@"Identities"]) {
        if ([e isKindOfClass:[NSDictionary class]] && [e[@"ClientInfo"] length] && [e[@"UserAgent"] length])
            [list addObject:e];
    }
    if (list.count == 0) {
        [list addObject:@{ @"Name": @"Mac 27.2.1 (Sidelight, Dec 2026)",
            @"ClientInfo": @"<MacBookPro17,1> <Mac OS X;27.2.1;26B131> <com.apple.AuthKit/1 (com.apple.akd/1.0)>",
            @"UserAgent": @"akd/1.0 CFNetwork/3896.200.61 Darwin/27.2.0" }];
        [list addObject:@{ @"Name": @"Mac 27.3 (iloader, Nov 2026)",
            @"ClientInfo": @"<MacBookAir10,1> <Mac OS X;27.3;26C5035r> <com.apple.AuthKit/1 (com.apple.akd/1.0)>",
            @"UserAgent": @"akd/1.0 CFNetwork/3896.300.31 Darwin/27.3.0" }];
        Class AKDeviceC = NSClassFromString(@"AKDevice");
        NSString *own = [[AKDeviceC currentDevice] serverFriendlyDescription];
        if (own.length) {
            [list addObject:@{ @"Name": @"this iPhone", @"ClientInfo": own, @"UserAgent": TBRFDeviceUserAgent() }];
        }
        [list addObject:@{ @"Name": @"ReProvision 0.5.2 original",
            @"ClientInfo": @"<MacBookPro11,5> <Mac OS X;10.14.6;18G103> <com.apple.AuthKit/1 (com.apple.akd/1.0)>",
            @"UserAgent": @"akd/1.0 CFNetwork/978.0.7 Darwin/18.7.0" }];
    }
    gIdentities = list;
    NSInteger saved = [prefs[@"ActiveIdentity"] integerValue];
    gIndex = (saved >= 0 && saved < (NSInteger)list.count) ? saved : 0;
}

static NSDictionary *TBRFCurrent(void) { return gIdentities[gIndex]; }
static NSString *TBRFClientInfo(void) { return TBRFCurrent()[@"ClientInfo"]; }
static NSString *TBRFUserAgent(void) { return TBRFCurrent()[@"UserAgent"]; }

static void TBRFSaveIndex(void) {
    NSMutableDictionary *prefs = [[NSDictionary dictionaryWithContentsOfFile:kTBRFPrefs] mutableCopy] ?: [NSMutableDictionary dictionary];
    prefs[@"ActiveIdentity"] = @(gIndex);
    [prefs writeToFile:kTBRFPrefs atomically:YES];
}

static BOOL TBRFIsGSA(NSURL *url) {
    return [url.host caseInsensitiveCompare:@"gsa.apple.com"] == NSOrderedSame;
}

// The client data (cpd) inside a GrandSlam request carries the client info
// too: put the current one there.
static NSDictionary *TBRFFixParams(NSDictionary *params) {
    if (![params isKindOfClass:[NSDictionary class]]) return params;
    NSDictionary *cpd = params[@"cpd"];
    if (![cpd isKindOfClass:[NSDictionary class]]) return params;
    NSMutableDictionary *c = [cpd mutableCopy];
    for (NSString *k in cpd) {
        if ([k caseInsensitiveCompare:@"X-MMe-Client-Info"] == NSOrderedSame) [c removeObjectForKey:k];
    }
    c[@"X-MMe-Client-Info"] = TBRFClientInfo();
    NSMutableDictionary *p = [params mutableCopy];
    p[@"cpd"] = c;
    return p;
}

#pragma mark - Hooks

%hook RPVLoginImpl

- (NSString *)clientInfoOverride {
    return TBRFClientInfo();
}

- (NSDictionary *)defaultRequestHeaders {
    NSMutableDictionary *d = [%orig mutableCopy] ?: [NSMutableDictionary dictionary];
    d[@"X-MMe-Client-Info"] = TBRFClientInfo();
    d[@"User-Agent"] = TBRFUserAgent();
    return d;
}

- (void)makeRequestWithParameters:(NSDictionary *)params completion:(void (^)(NSError *, NSDictionary *))completion {
    NSString *op = [params isKindOfClass:[NSDictionary class]] ? params[@"o"] : nil;
    BOOL first = [op isEqual:@"init"];
    if (first && gRetries == 0) TBRFLog(@"sign-in, step %@, identity %ld: %@", op, (long)gIndex, TBRFCurrent()[@"Name"]);
    gLastGSAStatus = 0;
    %orig(TBRFFixParams(params), ^(NSError *err, NSDictionary *resp) {
        NSInteger status = gLastGSAStatus;
        // Apple turned the request away before looking at the account (an
        // HTTP error page instead of its plist: no answer and no network
        // error): try the next identity.
        if (first && !resp && !err && gRetries + 1 < (NSInteger)gIdentities.count) {
            gRetries++;
            gIndex = (gIndex + 1) % (NSInteger)gIdentities.count;
            TBRFLog(@"Apple refused the first step (HTTP %ld), trying identity %ld: %@",
                    (long)status, (long)gIndex, TBRFCurrent()[@"Name"]);
            [self makeRequestWithParameters:params completion:completion];
            return;
        }
        if (first) {
            if (resp) {
                TBRFLog(@"first step answered by Apple with identity %ld (%@)", (long)gIndex, TBRFCurrent()[@"Name"]);
                TBRFSaveIndex();
            } else {
                TBRFLog(@"first step refused with every identity (last HTTP %ld)", (long)status);
            }
            gRetries = 0;
        }
        if (resp[@"Status"] && [resp[@"Status"] isKindOfClass:[NSDictionary class]]) {
            NSDictionary *st = resp[@"Status"];
            if ([st[@"ec"] integerValue] != 0)
                TBRFLog(@"Apple: ec=%@ em=%@", st[@"ec"], st[@"em"]);
        }
        completion(err, resp);
    });
}

%end

%hook NSMutableURLRequest

- (void)setValue:(NSString *)value forHTTPHeaderField:(NSString *)field {
    if (value && TBRFIsGSA(self.URL)) {
        if ([field caseInsensitiveCompare:@"X-MMe-Client-Info"] == NSOrderedSame) {
            value = [self.URL.path hasSuffix:@"/lookup"] ? kTBRFLookupClientInfo : TBRFClientInfo();
        } else if ([field caseInsensitiveCompare:@"User-Agent"] == NSOrderedSame && [value hasPrefix:@"akd/"]) {
            value = TBRFUserAgent();
        }
    }
    %orig(value, field);
}

%end

// Wraps a completion handler: logs Apple's answer, keeps GrandSlam's status.
static void (^TBRFWrap(NSURL *url, void (^handler)(NSData *, NSURLResponse *, NSError *)))(NSData *, NSURLResponse *, NSError *) {
    BOOL gsa = TBRFIsGSA(url);
    return ^(NSData *data, NSURLResponse *resp, NSError *error) {
        NSInteger status = [resp isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)resp).statusCode : 0;
        if (gsa) gLastGSAStatus = status;
        if (error) {
            TBRFLog(@"%@ %@ -> error %@", url.host, url.path, error.localizedDescription);
        } else if (status >= 400) {
            NSString *body = data.length ? [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(0, MIN(data.length, (NSUInteger)300))]
                                                                  encoding:NSUTF8StringEncoding] : nil;
            body = [[(body ?: @"") componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]] componentsJoinedByString:@" "];
            TBRFLog(@"%@ %@ -> HTTP %ld %@", url.host, url.path, (long)status, body);
        } else {
            TBRFLog(@"%@ %@ -> HTTP %ld", url.host, url.path, (long)status);
        }
        handler(data, resp, error);
    };
}

%group Base
%hook NSURLSession
- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request
                            completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))handler {
    if (!handler || ![request.URL.host hasSuffix:@"apple.com"]) return %orig;
    if (gLocalHooked && [self isKindOfClass:objc_getClass("__NSURLSessionLocal")]) return %orig;   // wrapped there
    return %orig(request, TBRFWrap(request.URL, handler));
}
%end
%end

// iOS sessions are __NSURLSessionLocal, which may implement the method itself.
%group Local
%hook __NSURLSessionLocal
- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request
                            completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))handler {
    if (!handler || ![request.URL.host hasSuffix:@"apple.com"]) return %orig;
    return %orig(request, TBRFWrap(request.URL, handler));
}
%end
%end

%ctor {
    @autoreleasepool {
        [[NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/AuthKit.framework"] load];
        TBRFLoadIdentities();
        %init;
        %init(Base);
        Class local = objc_getClass("__NSURLSessionLocal");
        SEL sel = @selector(dataTaskWithRequest:completionHandler:);
        if (local && class_getMethodImplementation(local, sel) != class_getMethodImplementation([NSURLSession class], sel)) {
            %init(Local);
            gLocalHooked = YES;
        }
        TBRFLog(@"loaded into ReProvision — %lu identities, active %ld: %@",
                (unsigned long)gIdentities.count, (long)gIndex, TBRFCurrent()[@"Name"]);
    }
}
