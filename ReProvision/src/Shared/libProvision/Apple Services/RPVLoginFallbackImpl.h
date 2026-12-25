//
//  RPVLoginFallbackImpl.h
//  iOS
//
//  Created by Matt Clarke on 14/12/2019.
//  Copyright © 2019 Matt Clarke. All rights reserved.
//

#import <Foundation/Foundation.h>

typedef void (^RPVLoginFallbackResultBlock)(NSError *error, NSString *userIdentity, NSString *gsToken);

@interface RPVLoginFallbackImpl : NSObject

- (instancetype)initWithClientInfoOverride:(NSString*)clientInfoOverride;

- (void)loginWithUsername:(NSString*)username password:(NSString*)password completion:(RPVLoginFallbackResultBlock)completionHandler;

/**
 The Apple ID signed in on this device (Settings > [name]), or nil.
 */
+ (NSString*)deviceAccountUsername;

/**
 Gets the Xcode token (com.apple.gs.xcode.auth) for the Apple ID signed in on
 this device through AuthKit, the way iOS's own services do: silently first,
 then, if iOS needs it, with iOS's own sign-in sheet (password, 2FA) shown
 over presentingViewController. ReProvision never sees the password.
 */
- (void)loginWithDeviceAccountPresentingViewController:(id)presentingViewController completion:(RPVLoginFallbackResultBlock)completionHandler;

@end
