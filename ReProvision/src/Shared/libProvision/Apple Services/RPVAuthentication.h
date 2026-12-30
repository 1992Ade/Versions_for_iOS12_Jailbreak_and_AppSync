//
//  RPVAuthentication.h
//  iOS
//
//  Created by Matt Clarke on 11/11/2019.
//  Copyright © 2019 Matt Clarke. All rights reserved.
//

#import <Foundation/Foundation.h>

@interface RPVAuthentication : NSObject

/**
 * Authenticates against gsa.apple.com with the given username and password
 */
- (void)authenticateWithUsername:(NSString*)username password:(NSString*)password withCompletion:(void(^)(NSError *error, NSString *userIdentity, NSString *gsToken))completion;

/**
 Validates a login code for the current authentication context
 */
- (void)validateLoginCode:(NSString*)code withCompletion:(void(^)(NSError *error, NSString *userIdentity, NSString *gsToken))completion;

/**
 Requests a login code for the current authentication content
 */
- (void)requestLoginCodeWithCompletion:(void(^)(NSError*))completionHandler;
- (void)requestTextMessageCodeWithCompletion:(void(^)(NSError*))completionHandler;

/**
 Requests a login code via direct AuthKit calls
 */
- (void)fallback2FACodeRequest:(void(^)(NSError *error, NSString *userIdentity, NSString *gsToken))completionHandler;

/**
 Authenticates with the Apple ID signed in on this device, through AuthKit
 (no password typed in ReProvision).
 */
- (void)authenticateWithDeviceAccountPresentingViewController:(id)presentingViewController completion:(void(^)(NSError *error, NSString *userIdentity, NSString *gsToken))completion;

- (NSDictionary*)appleIDHeadersForRequest:(NSURLRequest*)request;

@end
