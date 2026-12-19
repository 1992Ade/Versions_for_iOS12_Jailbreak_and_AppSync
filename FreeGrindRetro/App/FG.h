// Free Grind Retro — shared declarations.
// Native UIKit client (iOS 12+) on top of fgcore (grindr crate, Open Grind).
#import <UIKit/UIKit.h>
#import <CoreLocation/CoreLocation.h>

// User-facing text: the English string is the key; translations live in
// Resources/<lang>.lproj/Localizable.strings (en fr de es it pt ru zh-Hans).
#define L(s) NSLocalizedString(s, nil)

NS_ASSUME_NONNULL_BEGIN

typedef void (^FGJSONBlock)(id _Nullable json, NSInteger status, NSError *_Nullable error);
typedef void (^FGDoneBlock)(NSError *_Nullable error);

extern NSString *const FGWSEventNotification;      // userInfo: type, payload
extern NSString *const FGSignedOutNotification;
extern NSString *const FGInboxChangedNotification;

#pragma mark - Theme

@interface FGTheme : NSObject
+ (UIColor *)background;   // #0f131a
+ (UIColor *)surface;      // #161d27
+ (UIColor *)surface2;     // #1f2835
+ (UIColor *)border;       // #2b3646
+ (UIColor *)text;         // #f3f5f8
+ (UIColor *)muted;        // #96a2b6
+ (UIColor *)accent;       // #ffcc01
+ (UIColor *)accentText;   // #1a1a1a
+ (UIColor *)online;
+ (UIColor *)danger;
+ (void)apply;
+ (UIButton *)primaryButton:(NSString *)title;
+ (UIButton *)secondaryButton:(NSString *)title;
+ (UITextField *)field:(NSString *)placeholder;
+ (UILabel *)label:(CGFloat)size weight:(UIFontWeight)weight color:(UIColor *)color;
@end

#pragma mark - Utilities

@interface FGUtil : NSObject
+ (NSString *)geohashForLatitude:(double)lat longitude:(double)lon precision:(NSInteger)precision;
+ (CLLocationCoordinate2D)coordinateForGeohash:(NSString *)geohash;
// 12-character geohash snapped to a 0.001° grid, as Open Grind sends it.
+ (NSString *)coarseGeohash:(NSString *)geohash;
+ (NSString *)distanceText:(nullable NSNumber *)meters;
+ (NSString *)agoText:(nullable NSNumber *)timestampMs;
+ (BOOL)isOnline:(nullable NSNumber *)onlineUntilMs;
+ (NSString *)uuid;
+ (NSString *)jsonString:(id)object;
+ (nullable id)parseJSON:(NSString *)text;
+ (NSString *)thumbURL:(NSString *)mediaHash;
+ (NSString *)fullURL:(NSString *)mediaHash;
+ (void)alert:(UIViewController *)vc title:(NSString *)title message:(nullable NSString *)message;
+ (nullable id)value:(id)object path:(NSString *)keyPath;
+ (NSString *)str:(nullable id)value;
@end

#pragma mark - Core bridge

@interface FGCore : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) BOOL hasSession;
@property (nonatomic, readonly) BOOL wsConnected;
@property (nonatomic, readonly, copy) NSString *profileId;
- (void)start;
- (void)signInEmail:(NSString *)email password:(NSString *)password completion:(void (^)(NSDictionary *result))completion;
- (void)signInProvider:(NSString *)provider token:(NSString *)token completion:(void (^)(NSDictionary *result))completion;
- (void)signOut;
- (void)request:(NSString *)method path:(NSString *)path body:(nullable id)body completion:(FGJSONBlock)completion;
- (void)upload:(NSString *)path method:(NSString *)method contentType:(NSString *)type data:(NSData *)data signed:(BOOL)sign completion:(FGJSONBlock)completion;
- (void)fetchMedia:(NSString *)url video:(BOOL)video completion:(void (^)(NSData *_Nullable data))completion;
- (BOOL)sendCommand:(NSString *)type ref:(NSString *)ref payload:(id)payload;
- (void)setActive:(BOOL)active;
- (NSDictionary *)versions;
@end

#pragma mark - Images

@interface FGImageLoader : NSObject
+ (instancetype)shared;
- (void)load:(NSString *)url completion:(void (^)(UIImage *_Nullable image))completion;
- (void)loadData:(NSString *)url completion:(void (^)(NSData *_Nullable data))completion;
- (void)clearMemory;
@end

@interface UIImageView (FGLoad)
- (void)fg_setURL:(nullable NSString *)url placeholder:(nullable UIImage *)placeholder;
@end

#pragma mark - Location

@interface FGLocation : NSObject <CLLocationManagerDelegate>
+ (instancetype)shared;
@property (nonatomic, readonly, nullable) NSString *geohash;
@property (nonatomic) BOOL manual;                 // manual location chosen in settings
- (void)refresh:(nullable void (^)(NSString *_Nullable geohash))completion;
- (void)setManualLatitude:(double)lat longitude:(double)lon name:(NSString *)name;
- (void)clearManual;
- (nullable NSString *)manualName;
@end

#pragma mark - API

@interface FGAPI : NSObject
+ (void)updateLocation:(NSString *)geohash;
+ (void)cascadePage:(NSInteger)page filters:(NSDictionary *)filters completion:(FGJSONBlock)completion;
+ (void)profile:(NSString *)profileId completion:(FGJSONBlock)completion;
+ (void)recordView:(NSString *)profileId;
+ (void)myProfile:(FGJSONBlock)completion;
+ (void)patchMyProfile:(NSDictionary *)patch completion:(FGJSONBlock)completion;
+ (void)inboxPage:(NSInteger)page completion:(FGJSONBlock)completion;
+ (void)inboxPage:(NSInteger)page filters:(nullable NSDictionary *)filters completion:(FGJSONBlock)completion;
+ (void)profiles:(NSArray *)profileIds completion:(FGJSONBlock)completion;
+ (void)drawer:(FGJSONBlock)completion;
+ (void)saveToDrawer:(NSNumber *)mediaId completion:(FGJSONBlock)completion;
+ (void)deleteFromDrawer:(NSNumber *)mediaId completion:(FGJSONBlock)completion;
+ (void)hidden:(FGJSONBlock)completion;
+ (void)hide:(NSString *)profileId on:(BOOL)on completion:(FGJSONBlock)completion;
+ (void)genders:(FGJSONBlock)completion;
+ (void)messages:(NSString *)conversationId pageKey:(nullable NSString *)pageKey completion:(FGJSONBlock)completion;
+ (void)markRead:(NSString *)conversationId messageId:(nullable NSString *)messageId;
+ (void)sendMessage:(NSDictionary *)message to:(NSString *)profileId completion:(FGJSONBlock)completion;
+ (void)deleteConversation:(NSString *)conversationId completion:(FGJSONBlock)completion;
+ (void)pinConversation:(NSString *)conversationId pinned:(BOOL)pinned completion:(FGJSONBlock)completion;
+ (void)muteConversation:(NSString *)conversationId muted:(BOOL)muted completion:(FGJSONBlock)completion;
+ (void)unsendMessage:(NSString *)conversationId messageId:(NSString *)messageId completion:(FGJSONBlock)completion;
+ (void)deleteMessage:(NSString *)conversationId messageId:(NSString *)messageId completion:(FGJSONBlock)completion;
+ (void)react:(NSString *)conversationId messageId:(NSString *)messageId completion:(FGJSONBlock)completion;
+ (void)uploadChatImage:(NSData *)jpeg completion:(FGJSONBlock)completion;
+ (void)taps:(FGJSONBlock)completion;
+ (void)sendTap:(NSString *)profileId type:(NSInteger)tapType completion:(FGJSONBlock)completion;
+ (void)views:(FGJSONBlock)completion;
+ (void)favorite:(NSString *)profileId on:(BOOL)on completion:(FGJSONBlock)completion;
+ (void)block:(NSString *)profileId on:(BOOL)on completion:(FGJSONBlock)completion;
+ (void)blocks:(FGJSONBlock)completion;
+ (void)note:(NSString *)profileId completion:(FGJSONBlock)completion;
+ (void)setNote:(NSString *)profileId text:(NSString *)text completion:(FGJSONBlock)completion;
+ (void)report:(NSString *)profileId reason:(NSString *)reason comment:(NSString *)comment completion:(FGJSONBlock)completion;
+ (void)sharedAlbumsOf:(NSString *)profileId completion:(FGJSONBlock)completion;
+ (void)albumsSharedWithMe:(FGJSONBlock)completion;
+ (void)removeShareFromMe:(NSString *)albumId completion:(FGJSONBlock)completion;
+ (void)openAlbum:(NSString *)albumId completion:(FGJSONBlock)completion;
+ (void)myAlbums:(FGJSONBlock)completion;
+ (void)createAlbum:(NSString *)name completion:(FGJSONBlock)completion;
+ (void)renameAlbum:(NSString *)albumId name:(NSString *)name completion:(FGJSONBlock)completion;
+ (void)deleteAlbum:(NSString *)albumId completion:(FGJSONBlock)completion;
+ (void)deleteAlbumContent:(NSString *)albumId contentId:(NSString *)contentId completion:(FGJSONBlock)completion;
+ (void)addImage:(NSData *)jpeg toAlbum:(NSString *)albumId completion:(FGJSONBlock)completion;
+ (void)shareAlbum:(NSString *)albumId with:(NSString *)profileId completion:(FGJSONBlock)completion;
+ (void)unshareAlbum:(NSString *)albumId with:(NSString *)profileId completion:(FGJSONBlock)completion;
+ (void)uploadProfilePhoto:(NSData *)jpeg completion:(FGJSONBlock)completion;
+ (void)saveProfilePhotos:(NSArray<NSString *> *)hashes completion:(FGJSONBlock)completion;
+ (void)rightNowFeed:(FGJSONBlock)completion;
+ (void)activeRightNowPost:(FGJSONBlock)completion;
+ (void)createRightNowPost:(NSDictionary *)post completion:(FGJSONBlock)completion;
+ (void)updateRightNowPost:(NSString *)postId changes:(NSDictionary *)changes completion:(FGJSONBlock)completion;
+ (void)hideRightNowPost:(NSString *)postId hidden:(BOOL)hidden completion:(FGJSONBlock)completion;
+ (void)uploadRightNowPhoto:(NSData *)jpeg completion:(FGJSONBlock)completion;
+ (void)uploadVoice:(NSData *)m4a completion:(FGJSONBlock)completion;
+ (void)placesSearch:(NSString *)query completion:(FGJSONBlock)completion;
+ (void)settings:(FGJSONBlock)completion;
+ (void)putSettings:(NSDictionary *)settings completion:(FGJSONBlock)completion;
@end

#pragma mark - Notifications (background fetch → local notifications)

@interface FGNotifier : NSObject
+ (instancetype)shared;
@property (nonatomic) BOOL enabled;
// Real time: keeps the app running in the background (silent audio session)
// so the WebSocket stays open and every message is notified at once.
@property (nonatomic) BOOL realtime;
- (void)enterBackground;
- (void)enterForeground;
- (void)rememberName:(NSString *)name forProfile:(NSString *)profileId;
// App icon badge = unread messages + taps received since Interest was last opened.
- (void)setUnreadMessages:(NSInteger)count;
- (void)updateTaps:(NSArray *)taps;
- (void)markTapsSeen;
- (void)requestPermission;
- (void)backgroundFetch:(void (^)(UIBackgroundFetchResult result))completion;
- (void)resetBadge;
@end

#pragma mark - Screens

@interface FGAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
- (void)showMain;
- (void)showSignIn;
@end

@interface FGSignInViewController : UIViewController
@end

@interface FGWebAuthViewController : UIViewController
- (instancetype)initWithProvider:(NSString *)provider completion:(void (^)(NSString *_Nullable token, NSString *_Nullable error))completion;
@end

@interface FGGridViewController : UIViewController
@end

@interface FGProfileViewController : UIViewController
- (instancetype)initWithProfileId:(NSString *)profileId;
@end

@interface FGInboxViewController : UITableViewController
@end

@interface FGChatViewController : UIViewController
- (instancetype)initWithConversationId:(nullable NSString *)conversationId profileId:(NSString *)profileId name:(nullable NSString *)name;
@end

@interface FGInterestViewController : UITableViewController
@end

@interface FGRightNowViewController : UITableViewController
@end

@interface FGMeViewController : UITableViewController
@end

@interface FGEditProfileViewController : UITableViewController
@end

@interface FGMyPhotosViewController : UICollectionViewController
@end

@interface FGAlbumsViewController : UITableViewController
// When shareTarget is set, picking an album shares it in that chat.
@property (nonatomic, copy, nullable) NSString *shareTarget;
@property (nonatomic, copy, nullable) void (^onShared)(void);
@end

@interface FGAlbumViewController : UICollectionViewController
- (instancetype)initWithAlbumId:(NSString *)albumId title:(nullable NSString *)title mine:(BOOL)mine;
@end

// Albums others shared with me (Free Grind feature).
@interface FGReceivedAlbumsViewController : UITableViewController
@end

@interface FGBlockedViewController : UITableViewController
@end

// Map: tap or long-press to place a pin, then use it as your location;
// or go back to GPS. Saved places are kept for quick reuse.
@interface FGLocationViewController : UIViewController
@property (nonatomic, copy, nullable) void (^onChange)(void);
@end

@interface FGFiltersViewController : UITableViewController
@property (nonatomic, copy) void (^onChange)(void);
+ (NSDictionary *)currentFilters;          // cascade query parameters
+ (NSMutableDictionary *)stored;            // raw stored filters
+ (void)store:(NSDictionary *)filters;
@end

// Multi-choice list (genders, positions, tribes…).
@interface FGChecklistViewController : UITableViewController
- (instancetype)initWithTitle:(NSString *)title options:(NSArray<NSArray *> *)options selected:(NSArray *)selected
	onChange:(void (^)(NSArray *selected))onChange;
@end

// Profile search by ID and raw API requests.
@interface FGTerminalViewController : UIViewController
@end

// "Private photos": Grindr's chat media drawer, synced with the account.
// In picker mode, tapping a photo sends it in the chat.
@interface FGPrivatePhotosViewController : UICollectionViewController
@property (nonatomic, copy, nullable) void (^onPick)(NSDictionary *media, BOOL viewOnce);
@end

@interface FGHiddenViewController : UITableViewController
@end

@interface FGDisplaySettingsViewController : UITableViewController
@end

// Small icons drawn in code (no SF Symbols on iOS 12).
@interface FGIcons : NSObject
+ (UIImage *)pin;
+ (UIImage *)sliders;
+ (UIImage *)terminal;
+ (UIImage *)star:(BOOL)filled;
+ (UIImage *)dot:(UIColor *)color;
+ (UIImage *)bolt:(UIColor *)color;
@end

// Optional app lock (Touch ID / passcode) when the app comes back.
@interface FGAppLock : NSObject
+ (BOOL)enabled;
+ (void)setEnabled:(BOOL)enabled;
+ (void)lockIfNeeded:(UIWindow *)window;
@end

@interface FGAccountSettingsViewController : UITableViewController
@end

@interface FGRightNowComposer : UITableViewController
@property (nonatomic, copy, nullable) void (^onDone)(void);
@end

// Chat extras: each calls back with an outbound message {type, body}.
@interface FGGifPicker : UIViewController
- (instancetype)initWithCompletion:(void (^)(NSDictionary *message))completion;
@end

@interface FGGaymojiPicker : UICollectionViewController
- (instancetype)initWithCompletion:(void (^)(NSDictionary *message))completion;
@end

@interface FGVoiceRecorder : UIViewController
- (instancetype)initWithCompletion:(void (^)(NSData *m4a, NSInteger durationMs))completion;
@end

@interface FGPhotoViewer : UIViewController
// allowSave: only for photos the sender did not limit (no view-once, no album).
- (instancetype)initWithURLs:(NSArray<NSString *> *)urls index:(NSInteger)index allowSave:(BOOL)allowSave;
@end

NS_ASSUME_NONNULL_END
