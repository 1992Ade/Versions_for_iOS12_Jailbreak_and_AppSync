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

/// Adds a step to anisette.txt: never a code, a password or a token.
+ (void)log:(NSString *)step;

/// The Mac we present ourselves as, the same in every request.
+ (NSString *)clientInfo;
+ (NSString *)userAgent;
+ (NSString *)xcodeVersion;

/// What else that Mac says of itself: serial number, app name and identifier.
/// Since December 2026 Apple refuses most identities provisioned without the
/// serial number (-29004, "possible environment mismatch").
+ (NSDictionary<NSString *, NSString *> *)machineHeaders;

/// X-Apple-I-MD, X-Apple-I-MD-M and X-Mme-Device-Id; nil when no server
/// answered. Waits for the network: provisioning, the first time, takes a few
/// seconds.
- (nullable NSDictionary<NSString *, NSString *> *)headers;

/// X-Apple-I-MD-RINFO, which the verification code requests also carry.
@property (nonatomic, copy, readonly) NSString *routingInfo;

/// The same after Apple asked to synchronise the identity (Status hsc 434
/// with X-Apple-I-MD-DATA, `data`).
- (nullable NSDictionary<NSString *, NSString *> *)headersAfterResyncWithData:(NSString *)data;

/// Apple refused this identity at sign-in (-29004) and never takes it again:
/// forgets it and provisions another, on the next server.
- (nullable NSDictionary<NSString *, NSString *> *)headersAfterRefusal;

@end

NS_ASSUME_NONNULL_END
