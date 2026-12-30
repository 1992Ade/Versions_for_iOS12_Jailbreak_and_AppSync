//
//  RPVAuthentication.m
//  iOS
//
//  Created by Matt Clarke on 11/11/2019.
//  Copyright © 2019 Matt Clarke. All rights reserved.
//

#import "RPVAuthentication.h"
#import "AuthKit.h"
#include "RPVLoginImpl.h"
#import "RPVAnisette.h"

@interface RPVAuthentication ()

@property (nonatomic, strong) AKAppleIDSession* appleIDSession;
@property (nonatomic, strong) RPVLoginImpl *loginImpl;

@property (nonatomic, strong) NSString *cachedIdmsTokenFor2FA;
@property (nonatomic, strong) NSString *cachedUserIdentityFor2FA;
@property (nonatomic, strong) NSString *cachedUserPasswordFor2FA;
@property (nonatomic, readwrite) int requested2FAMode;

@end

@implementation RPVAuthentication

- (instancetype)init {
    self = [super init];
    
    if (self) {
        self.loginImpl = [[RPVLoginImpl alloc] init];
    }
    
    return self;
}

- (void)authenticateWithUsername:(NSString*)username password:(NSString*)password withCompletion:(void(^)(NSError *error, NSString *userIdentity, NSString *gsToken))completion {
    
    // iOS 9 lacks the corecrypto functions.
    NSOperatingSystemVersion version;
    version.majorVersion = 10;
    version.minorVersion = 0;
    version.patchVersion = 0;
    
    if (![[NSProcessInfo processInfo] isOperatingSystemAtLeastVersion:version]) {
        completion([NSError errorWithDomain:@"RPVAuthentication" code:RPVInternalLoginError userInfo:@{ NSLocalizedDescriptionKey: @"Signing in needs iOS 10 or later." }], nil, nil);
        return;
    }
    
    // Reset cached data for 2FA
    self.cachedUserIdentityFor2FA = nil;
    self.cachedIdmsTokenFor2FA = nil;
    self.cachedUserPasswordFor2FA = nil;
    
    dispatch_async(dispatch_get_global_queue( DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^(void){
        // Ensure username is lowercase!
        [self.loginImpl loginWithUsername:[username lowercaseString]
                                 password:password completion:^(NSError *error, NSString *userIdentity, NSString *gsToken, NSString *idmsToken) {
            if (error.code == RPVInternalLogin2FARequiredSecondaryAuthError ||
                error.code == RPVInternalLogin2FARequiredTrustedDeviceError) {
                self.cachedIdmsTokenFor2FA = idmsToken;
                self.cachedUserIdentityFor2FA = userIdentity;
                self.cachedUserPasswordFor2FA = password;
                self.requested2FAMode = error.code;
            }
            
            completion(error, userIdentity, gsToken);
        }];
    });
}

- (void)requestLoginCodeWithCompletion:(void(^)(NSError*))completionHandler {
    // Off the main thread: the machine identity may be asked again.
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [self.loginImpl requestTwoFactorCodeWithUserIdentity:self.cachedUserIdentityFor2FA
                                                   idmsToken:self.cachedIdmsTokenFor2FA
                                                        mode:self.requested2FAMode
                                               andCompletion:completionHandler];
    });
}

- (void)requestTextMessageCodeWithCompletion:(void(^)(NSError*))completionHandler {
    self.requested2FAMode = RPVInternalLogin2FARequiredSecondaryAuthError;
    [self requestLoginCodeWithCompletion:completionHandler];
}

- (void)validateLoginCode:(NSString*)code withCompletion:(void(^)(NSError *error, NSString *userIdentity, NSString *gsToken))completion {
    NSString *identity = self.cachedUserIdentityFor2FA, *idmsToken = self.cachedIdmsTokenFor2FA, *password = self.cachedUserPasswordFor2FA;
    RPVTwoFactorResultBlock checked = ^(NSError *error) {
        if (error) {
            completion(error, nil, nil);
            return;
        }
        // The code is right: sign in again to get the GS token.
        [self authenticateWithUsername:[identity componentsSeparatedByString:@"|"].lastObject password:password withCompletion:completion];
    };
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        if (self.requested2FAMode == RPVInternalLogin2FARequiredSecondaryAuthError) {
            [self.loginImpl submitTextMessageCode:code withUserIdentity:identity idmsToken:idmsToken andCompletion:checked];
        } else {
            [self.loginImpl submitTwoFactorCode:code withUserIdentity:identity idmsToken:idmsToken andCompletion:checked];
        }
    });
}

- (NSDictionary*)appleIDHeadersForRequest:(NSURLRequest*)request {
    // The same machine identity as at sign-in, or Apple refuses the token.
    // Never this iPhone's under a Mac's name: without a server's identity, the
    // request goes without one and Apple refuses it.
    NSMutableDictionary *headers = [([[RPVAnisette shared] headers] ?: @{}) mutableCopy];
    headers[@"X-Apple-App-Info"] = @"com.apple.gs.xcode.auth";
    headers[@"X-MMe-Client-Info"] = RPVAnisette.clientInfo;
    [headers addEntriesFromDictionary:RPVAnisette.machineHeaders];
    return headers;
}

@end
