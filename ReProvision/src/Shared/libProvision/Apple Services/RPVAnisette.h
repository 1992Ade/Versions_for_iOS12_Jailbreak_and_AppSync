//
//  RPVAnisette.h
//  ReProvision Omnisette
//
//  The "machine identity" Apple asks for with every sign-in and developer
//  request, obtained from an anisette server (protocol v3, the one SideStore
//  and iloader use) instead of this device: Apple refuses the one iOS 12
//  makes (-22410).
//
//  The server never gets the Apple ID nor its password. It sees a random
//  identifier made here, and the provisioning data Apple sends for it.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface RPVAnisette : NSObject

+ (instancetype)shared;

/// The Mac we present ourselves as, the same in every request.
+ (NSString *)clientInfo;
+ (NSString *)userAgent;
+ (NSString *)xcodeVersion;

/// X-Apple-I-MD, X-Apple-I-MD-M and X-Mme-Device-Id; nil when no server
/// answered. Waits for the network: provisioning, the first time, takes a few
/// seconds.
- (nullable NSDictionary<NSString *, NSString *> *)headers;

/// The same after Apple asked to synchronise the identity (Status hsc 434
/// with X-Apple-I-MD-DATA, `data`).
- (nullable NSDictionary<NSString *, NSString *> *)headersAfterResyncWithData:(NSString *)data;

@end

NS_ASSUME_NONNULL_END
