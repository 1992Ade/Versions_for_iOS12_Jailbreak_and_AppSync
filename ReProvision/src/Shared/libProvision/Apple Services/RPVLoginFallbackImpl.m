//
//  RPVLoginFallbackImpl.m
//  iOS
//
//  Created by Matt Clarke on 14/12/2019.
//  Copyright © 2019 Matt Clarke. All rights reserved.
//

#import "RPVLoginFallbackImpl.h"
#import "AuthKit.h"
#import <dlfcn.h>
#import <objc/message.h>

@interface RPVLoginFallbackImpl ()
@property (nonatomic, strong) AKAppleIDAuthenticationController* authenticationController;
@property (nonatomic, strong) NSString *clientInfoOverride;
@property (nonatomic, strong) AKAppleIDAuthenticationContext *currentContext;

@end

@implementation RPVLoginFallbackImpl

- (instancetype)initWithClientInfoOverride:(NSString*)clientInfoOverride {
    self = [super init];
    
    if (self) {
        self.clientInfoOverride = clientInfoOverride;
    }
    
    return self;
}

- (void)_ensureAuthenticationController {
    if (!self.authenticationController) {
        // Setup AKDevice override
        [[AKDevice currentDevice] setServerFriendlyDescription:self.clientInfoOverride];
        
        AKAppleIDAuthenticationController *controller = [AKAppleIDAuthenticationController alloc];
        
        if ([controller respondsToSelector:@selector(initWithIdentifier:daemonXPCEndpoint:)])
            controller = [controller initWithIdentifier:nil daemonXPCEndpoint:nil];
        else
            controller = [controller initWithIdentifier:nil];
        
        self.authenticationController = controller;
    }
}

- (void)loginWithUsername:(NSString*)username password:(NSString*)password completion:(RPVLoginFallbackResultBlock)completionHandler {
    
    // Configure authentication context
    self.currentContext = [[AKAppleIDAuthenticationContext alloc] init];
    [self.currentContext setUsername:username];
    [self.currentContext _setPassword:password];
    
    if ([self.currentContext respondsToSelector:@selector(setAuthenticationType:)])
        [self.currentContext setAuthenticationType:2];
    
    [self.currentContext setServiceIdentifier:@"com.apple.gs.xcode.auth"];
    [self.currentContext setServiceIdentifiers:[NSArray arrayWithObject:@"com.apple.gs.xcode.auth"]];
    
    // Directly call into AuthKit for this context
    [self _ensureAuthenticationController];
    
    // 2FA is handled internally by this implementation
    [self.authenticationController authenticateWithContext:self.currentContext completion:^(id result, id error) {
        NSLog(@"AUTHENTICATE WITH CONTEXT: %@, %@", result, error);
        
        if (error) {
            completionHandler(error, nil, nil);
            return;
        }
        
        NSString* AKUsername = [result objectForKey:@"AKUsername"];
        NSDictionary* IDMSToken = [result objectForKey:@"AKIDMSToken"];
        NSString* AKAltDSID = [result objectForKey:@"AKAltDSID"];
        
        NSString* GSToken = [IDMSToken objectForKey:@"com.apple.gs.xcode.auth"];
        NSString* username = [[NSString alloc] initWithFormat:@"%@|%@", AKAltDSID, AKUsername];
        
        completionHandler(nil, username, GSToken);
    }];
}


#pragma mark - Apple ID of this device

// AKAppleIDAuthenticationContext.authenticationType (AuthKit)
static const unsigned long long RPVAuthenticationTypeSilent = 1;
static const unsigned long long RPVAuthenticationTypeInteractive = 2;

+ (NSString*)deviceAccountUsername {
    // AuthKit's own account (iOS 10+)
    Class managerClass = NSClassFromString(@"AKAccountManager");
    if ([managerClass respondsToSelector:@selector(sharedInstance)]) {
        id manager = [managerClass performSelector:@selector(sharedInstance)];
        if ([manager respondsToSelector:@selector(primaryAuthKitAccount)]) {
            id account = [manager performSelector:@selector(primaryAuthKitAccount)];
            NSString *username = nil;
            if (account && [manager respondsToSelector:@selector(usernameForAccount:)])
                username = [manager performSelector:@selector(usernameForAccount:) withObject:account];
            if (!username.length && [account respondsToSelector:@selector(username)])
                username = [account performSelector:@selector(username)];
            if (username.length) return username;
        }
    }

    // The iCloud account (AppleAccount.framework category on ACAccountStore)
    dlopen("/System/Library/PrivateFrameworks/AppleAccount.framework/AppleAccount", RTLD_LAZY);
    Class storeClass = NSClassFromString(@"ACAccountStore");
    id store = [[storeClass alloc] init];
    if ([store respondsToSelector:@selector(aa_primaryAppleAccount)]) {
        id account = [store performSelector:@selector(aa_primaryAppleAccount)];
        if ([account respondsToSelector:@selector(username)]) {
            NSString *username = [account performSelector:@selector(username)];
            if (username.length) return username;
        }
    }
    return nil;
}

- (AKAppleIDAuthenticationContext*)_deviceAccountContextWithUsername:(NSString*)username type:(unsigned long long)type presentingViewController:(id)presentingViewController {
    AKAppleIDAuthenticationContext *context = nil;

    if (type == RPVAuthenticationTypeInteractive) {
        // iOS's sign-in sheet, shown in this app (AuthKitUI)
        dlopen("/System/Library/PrivateFrameworks/AuthKitUI.framework/AuthKitUI", RTLD_LAZY);
        Class inAppClass = NSClassFromString(@"AKAppleIDAuthenticationInAppContext");
        if (inAppClass) {
            context = [[inAppClass alloc] init];
            if (presentingViewController && [context respondsToSelector:@selector(setPresentingViewController:)])
                [context performSelector:@selector(setPresentingViewController:) withObject:presentingViewController];
        }
    }
    if (!context) context = [[AKAppleIDAuthenticationContext alloc] init];

    [context setUsername:username];
    if ([context respondsToSelector:@selector(setIsUsernameEditable:)])
        ((void (*)(id, SEL, BOOL))objc_msgSend)(context, @selector(setIsUsernameEditable:), NO);
    if ([context respondsToSelector:@selector(setAuthenticationType:)])
        [context setAuthenticationType:type];
    if ([context respondsToSelector:@selector(setReason:)])
        [context setReason:@"ReProvision Reborn needs your Apple ID to sign apps on this device."];

    [context setServiceIdentifier:@"com.apple.gs.xcode.auth"];
    [context setServiceIdentifiers:[NSArray arrayWithObject:@"com.apple.gs.xcode.auth"]];
    return context;
}

- (void)_authenticateDeviceAccount:(NSString*)username type:(unsigned long long)type presentingViewController:(id)presentingViewController completion:(void(^)(NSError *error, NSString *userIdentity, NSString *gsToken))completion {
    [self _ensureAuthenticationController];
    self.currentContext = [self _deviceAccountContextWithUsername:username type:type presentingViewController:presentingViewController];

    [self.authenticationController authenticateWithContext:self.currentContext completion:^(id result, id error) {
        [RPVLoginFallbackImpl writeDeviceLoginDiagnostic:result error:error type:type];

        if (error) {
            completion(error, nil, nil);
            return;
        }

        NSString *AKAltDSID = [result objectForKey:@"AKAltDSID"];
        NSString *GSToken = [RPVLoginFallbackImpl xcodeTokenFromResult:result];

        // The account is authenticated but AuthKit returned no Grand Slam
        // token for com.apple.gs.xcode.auth in the result. Ask explicitly for
        // the app token of that service (iOS mints it from the session).
        if (!GSToken.length) {
            [self _appTokenForContext:self.currentContext completion:^(NSString *token) {
                [RPVLoginFallbackImpl finishDeviceLogin:result dsid:AKAltDSID
                                                  token:(token.length ? token : GSToken)
                                               username:username completion:completion];
            }];
            return;
        }

        [RPVLoginFallbackImpl finishDeviceLogin:result dsid:AKAltDSID token:GSToken
                                       username:username completion:completion];
    }];
}

// Reads the Xcode Grand Slam token from an AuthKit result, whatever key
// iOS 12 uses for it.
+ (NSString*)xcodeTokenFromResult:(id)result {
    if (![result respondsToSelector:@selector(objectForKey:)]) return nil;
    NSString *service = @"com.apple.gs.xcode.auth";
    // Nested token dictionaries AuthKit may use.
    for (NSString *key in @[ @"AKIDMSToken", @"appTokens", @"AKAppTokens", @"serviceTokens", @"grandSlamTokens" ]) {
        id dict = [result objectForKey:key];
        if ([dict isKindOfClass:[NSDictionary class]]) {
            id value = [dict objectForKey:service];
            // Some builds nest again under { "token": ... } or { "pet": ... }.
            if ([value isKindOfClass:[NSDictionary class]])
                value = [value objectForKey:@"token"] ?: [value objectForKey:@"pet"] ?: [value objectForKey:@"value"];
            if ([value isKindOfClass:[NSString class]] && [value length]) return value;
        }
    }
    // A flat token on the result itself.
    for (NSString *key in @[ service, @"AKAuthenticationToken", @"AKToken", @"pet" ]) {
        id value = [result objectForKey:key];
        if ([value isKindOfClass:[NSString class]] && [value length]) return value;
    }
    return nil;
}

// Asks AuthKit for the app token of a service for the already-signed-in
// account (AKAppleIDAuthenticationController appTokensForServices:...).
- (void)_appTokenForContext:(AKAppleIDAuthenticationContext*)context completion:(void(^)(NSString *token))completion {
    SEL selector = NSSelectorFromString(@"appTokensForServices:withContext:completion:");
    if (![self.authenticationController respondsToSelector:selector]) { completion(nil); return; }
    void (^handler)(id, id) = ^(id tokens, id error) {
        [RPVLoginFallbackImpl writeDeviceLoginDiagnostic:tokens error:error type:99];
        completion([RPVLoginFallbackImpl xcodeTokenFromResult:tokens]);
    };
    NSArray *services = @[ @"com.apple.gs.xcode.auth" ];
    // -performSelector can't pass a block; call through NSInvocation.
    NSMethodSignature *signature = [self.authenticationController methodSignatureForSelector:selector];
    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    invocation.target = self.authenticationController;
    invocation.selector = selector;
    [invocation setArgument:&services atIndex:2];
    [invocation setArgument:&context atIndex:3];
    [invocation setArgument:&handler atIndex:4];
    [invocation invoke];
}

+ (void)finishDeviceLogin:(id)result dsid:(NSString*)AKAltDSID token:(NSString*)GSToken username:(NSString*)username completion:(void(^)(NSError *error, NSString *userIdentity, NSString *gsToken))completion {
    NSString *AKUsername = [result objectForKey:@"AKUsername"] ?: username;
    if (!GSToken.length || !AKAltDSID.length) {
        NSString *reason = !AKAltDSID.length
            ? @"iOS signed in, but gave no account id (AKAltDSID)."
            : @"iOS signed in, but did not release a developer (Xcode) token for this Apple ID. On iOS 12 this is usually blocked for third-party apps; see /var/mobile/Documents/ReProvision/device-login.txt.";
        completion([NSError errorWithDomain:@"RPVDeviceAccount" code:5000 userInfo:@{ NSLocalizedDescriptionKey: reason }], nil, nil);
        return;
    }
    completion(nil, [NSString stringWithFormat:@"%@|%@", AKAltDSID, AKUsername], GSToken);
}

// What AuthKit returned (keys and value types, no secrets), for diagnosis.
+ (void)writeDeviceLoginDiagnostic:(id)result error:(id)error type:(unsigned long long)type {
    NSMutableString *text = [NSMutableString string];
    [text appendFormat:@"type %llu\n", type];
    if (error) [text appendFormat:@"error: %@\n", error];
    if ([result respondsToSelector:@selector(allKeys)]) {
        for (NSString *key in [result allKeys]) {
            id value = [result objectForKey:key];
            NSString *shape;
            if ([value isKindOfClass:[NSDictionary class]]) shape = [NSString stringWithFormat:@"dict{%@}", [[value allKeys] componentsJoinedByString:@", "]];
            else if ([value isKindOfClass:[NSString class]]) shape = [NSString stringWithFormat:@"string(len %lu)", (unsigned long)[value length]];
            else if ([value isKindOfClass:[NSArray class]]) shape = [NSString stringWithFormat:@"array(%lu)", (unsigned long)[value count]];
            else shape = NSStringFromClass([value class]);
            [text appendFormat:@"  %@ = %@\n", key, shape];
        }
    } else {
        [text appendFormat:@"result class: %@\n", NSStringFromClass([result class])];
    }
    NSString *directory = @"/var/mobile/Documents/ReProvision";
    [NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
    [text writeToFile:[directory stringByAppendingPathComponent:@"device-login.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSLog(@"RPV device login: %@", text);
}

- (void)loginWithDeviceAccountPresentingViewController:(id)presentingViewController completion:(RPVLoginFallbackResultBlock)completionHandler {
    NSString *username = [RPVLoginFallbackImpl deviceAccountUsername];
    if (!username.length) {
        completionHandler([NSError errorWithDomain:@"RPVDeviceAccount" code:5000 userInfo:@{
            NSLocalizedDescriptionKey: @"No Apple ID is signed in on this device (Settings > Sign in)."
        }], nil, nil);
        return;
    }

    // Silently first: iOS uses the Apple ID it already holds.
    [self _authenticateDeviceAccount:username type:RPVAuthenticationTypeSilent presentingViewController:nil completion:^(NSError *error, NSString *userIdentity, NSString *gsToken) {
        if (!error) {
            completionHandler(nil, userIdentity, gsToken);
            return;
        }
        // Then with iOS's own sign-in sheet (password and 2FA handled by iOS).
        dispatch_async(dispatch_get_main_queue(), ^{
            [self _authenticateDeviceAccount:username type:RPVAuthenticationTypeInteractive presentingViewController:presentingViewController completion:completionHandler];
        });
    }];
}

@end
