#import "FG.h"

static UIColor *FGHex(uint32_t rgb) {
	return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:1];
}

@implementation FGTheme

+ (UIColor *)background { return FGHex(0x0f131a); }
+ (UIColor *)surface { return FGHex(0x161d27); }
+ (UIColor *)surface2 { return FGHex(0x1f2835); }
+ (UIColor *)border { return FGHex(0x2b3646); }
+ (UIColor *)text { return FGHex(0xf3f5f8); }
+ (UIColor *)muted { return FGHex(0x96a2b6); }
+ (UIColor *)accent { return FGHex(0xffcc01); }
+ (UIColor *)accentText { return FGHex(0x1a1a1a); }
+ (UIColor *)online { return FGHex(0x3ddc84); }
+ (UIColor *)danger { return FGHex(0xff5c5c); }

+ (void)apply {
	UINavigationBar *nav = [UINavigationBar appearance];
	nav.barStyle = UIBarStyleBlack;
	nav.translucent = NO;
	nav.barTintColor = [self surface];
	nav.tintColor = [self accent];
	nav.titleTextAttributes = @{NSForegroundColorAttributeName: [self text]};
	if (@available(iOS 11.0, *)) {
		nav.largeTitleTextAttributes = @{NSForegroundColorAttributeName: [self text]};
	}
	UITabBar *tab = [UITabBar appearance];
	tab.barStyle = UIBarStyleBlack;
	tab.translucent = NO;
	tab.barTintColor = [self surface];
	tab.tintColor = [self accent];
	if (@available(iOS 10.0, *)) tab.unselectedItemTintColor = [self muted];
	[UITableView appearance].backgroundColor = [self background];
	[UITableView appearance].separatorColor = [self border];
	[UITableViewCell appearance].backgroundColor = [self surface];
	[UISwitch appearance].onTintColor = [self accent];
	[UISegmentedControl appearance].tintColor = [self accent];
	// keyboardAppearance is set on each field: through UIAppearance it makes
	// UIKit throw on iOS 12 when a UITextView is created.
	[UIRefreshControl appearance].tintColor = [self muted];
	// Alerts and action sheets are white: keep iOS's blue there.
	[UIView appearanceWhenContainedInInstancesOfClasses:@[[UIAlertController class]]].tintColor =
		[UIColor colorWithRed:0 green:122 / 255.0 blue:1 alpha:1];
}

+ (UIButton *)primaryButton:(NSString *)title {
	UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
	[b setTitle:title forState:UIControlStateNormal];
	b.backgroundColor = [self accent];
	[b setTitleColor:[self accentText] forState:UIControlStateNormal];
	b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
	b.layer.cornerRadius = 12;
	b.translatesAutoresizingMaskIntoConstraints = NO;
	[b.heightAnchor constraintEqualToConstant:48].active = YES;
	return b;
}

+ (UIButton *)secondaryButton:(NSString *)title {
	UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
	[b setTitle:title forState:UIControlStateNormal];
	b.backgroundColor = [self surface2];
	[b setTitleColor:[self text] forState:UIControlStateNormal];
	b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
	b.layer.cornerRadius = 12;
	b.layer.borderWidth = 1;
	b.layer.borderColor = [self border].CGColor;
	b.translatesAutoresizingMaskIntoConstraints = NO;
	[b.heightAnchor constraintEqualToConstant:48].active = YES;
	return b;
}

+ (UITextField *)field:(NSString *)placeholder {
	UITextField *f = [UITextField new];
	f.translatesAutoresizingMaskIntoConstraints = NO;
	f.backgroundColor = [self surface2];
	f.textColor = [self text];
	f.tintColor = [self accent];
	f.layer.cornerRadius = 12;
	f.layer.borderWidth = 1;
	f.layer.borderColor = [self border].CGColor;
	f.attributedPlaceholder = [[NSAttributedString alloc] initWithString:placeholder attributes:@{NSForegroundColorAttributeName: [self muted]}];
	f.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 14, 10)];
	f.leftViewMode = UITextFieldViewModeAlways;
	f.autocorrectionType = UITextAutocorrectionTypeNo;
	f.autocapitalizationType = UITextAutocapitalizationTypeNone;
	f.keyboardAppearance = UIKeyboardAppearanceDark;
	[f.heightAnchor constraintEqualToConstant:48].active = YES;
	return f;
}

+ (UILabel *)label:(CGFloat)size weight:(UIFontWeight)weight color:(UIColor *)color {
	UILabel *l = [UILabel new];
	l.translatesAutoresizingMaskIntoConstraints = NO;
	l.font = [UIFont systemFontOfSize:size weight:weight];
	l.textColor = color;
	return l;
}

@end

@implementation FGUtil

+ (NSString *)geohashForLatitude:(double)lat longitude:(double)lon precision:(NSInteger)precision {
	static const char base32[] = "0123456789bcdefghjkmnpqrstuvwxyz";
	double latR[2] = {-90, 90}, lonR[2] = {-180, 180};
	NSMutableString *hash = [NSMutableString string];
	BOOL even = YES;
	int bit = 0, ch = 0;
	while ((NSInteger)hash.length < precision) {
		double *r = even ? lonR : latR;
		double v = even ? lon : lat;
		double mid = (r[0] + r[1]) / 2;
		if (v > mid) { ch |= (1 << (4 - bit)); r[0] = mid; } else { r[1] = mid; }
		even = !even;
		if (bit < 4) bit++;
		else { [hash appendFormat:@"%c", base32[ch]]; bit = 0; ch = 0; }
	}
	return hash;
}

+ (CLLocationCoordinate2D)coordinateForGeohash:(NSString *)geohash {
	static const char base32[] = "0123456789bcdefghjkmnpqrstuvwxyz";
	double latR[2] = {-90, 90}, lonR[2] = {-180, 180};
	BOOL even = YES;
	for (NSUInteger i = 0; i < geohash.length; i++) {
		const char *pos = strchr(base32, tolower([geohash characterAtIndex:i]));
		if (!pos) break;
		int idx = (int)(pos - base32);
		for (int b = 4; b >= 0; b--) {
			int bit = (idx >> b) & 1;
			double *r = even ? lonR : latR;
			double mid = (r[0] + r[1]) / 2;
			if (bit) r[0] = mid; else r[1] = mid;
			even = !even;
		}
	}
	return CLLocationCoordinate2DMake((latR[0] + latR[1]) / 2, (lonR[0] + lonR[1]) / 2);
}

+ (NSString *)coarseGeohash:(NSString *)geohash {
	if (!geohash.length) return @"";
	CLLocationCoordinate2D c = [self coordinateForGeohash:geohash];
	double lat = round(c.latitude * 1000) / 1000, lon = round(c.longitude * 1000) / 1000;
	return [self geohashForLatitude:lat longitude:lon precision:12];
}

+ (NSString *)distanceText:(NSNumber *)meters {
	if (![meters isKindOfClass:[NSNumber class]]) return @"";
	double m = meters.doubleValue;
	if (m < 1000) return [NSString stringWithFormat:@"%.0f m", m];
	return [NSString stringWithFormat:@"%.1f km", m / 1000.0];
}

+ (NSString *)agoText:(NSNumber *)ts {
	if (![ts isKindOfClass:[NSNumber class]]) return @"";
	NSTimeInterval s = [[NSDate date] timeIntervalSince1970] - ts.doubleValue / 1000.0;
	if (s < 60) return @"now";
	if (s < 3600) return [NSString stringWithFormat:L(@"%.0f min"), s / 60];
	if (s < 86400) return [NSString stringWithFormat:L(@"%.0f h"), s / 3600];
	return [NSString stringWithFormat:L(@"%.0f d"), s / 86400];
}

+ (BOOL)isOnline:(NSNumber *)until {
	if (![until isKindOfClass:[NSNumber class]]) return NO;
	return until.doubleValue / 1000.0 > [[NSDate date] timeIntervalSince1970];
}

+ (NSString *)uuid { return [NSUUID UUID].UUIDString.lowercaseString; }

+ (NSString *)jsonString:(id)object {
	NSData *data = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
	return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"null";
}

// JSON null becomes "absent": calling boolValue/integerValue on NSNull crashes.
static id FGStripNulls(id object) {
	if ([object isKindOfClass:[NSDictionary class]]) {
		NSMutableDictionary *d = [NSMutableDictionary dictionaryWithCapacity:[object count]];
		[(NSDictionary *)object enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *stop) {
			if (value != [NSNull null]) d[key] = FGStripNulls(value);
		}];
		return d;
	}
	if ([object isKindOfClass:[NSArray class]]) {
		NSMutableArray *a = [NSMutableArray arrayWithCapacity:[object count]];
		for (id value in (NSArray *)object) if (value != [NSNull null]) [a addObject:FGStripNulls(value)];
		return a;
	}
	return object;
}

+ (id)parseJSON:(NSString *)text {
	NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
	if (!data) return nil;
	id json = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingAllowFragments error:nil];
	return json ? FGStripNulls(json) : nil;
}

+ (NSString *)thumbURL:(NSString *)hash {
	return [NSString stringWithFormat:@"https://cdns.grindr.com/images/thumb/320x320/%@", hash];
}

+ (NSString *)fullURL:(NSString *)hash {
	return [NSString stringWithFormat:@"https://cdns.grindr.com/images/profile/1024x1024/%@", hash];
}

+ (void)alert:(UIViewController *)vc title:(NSString *)title message:(NSString *)message {
	UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
	[a addAction:[UIAlertAction actionWithTitle:L(@"OK") style:UIAlertActionStyleCancel handler:nil]];
	[vc presentViewController:a animated:YES completion:nil];
}

+ (id)value:(id)object path:(NSString *)keyPath {
	if (!keyPath.length) return object;
	id cur = object;
	for (NSString *key in [keyPath componentsSeparatedByString:@"."]) {
		if (![cur isKindOfClass:[NSDictionary class]]) return nil;
		cur = cur[key];
		if (cur == [NSNull null]) return nil;
	}
	return cur;
}

+ (NSString *)str:(id)value {
	if (!value || value == [NSNull null]) return @"";
	if ([value isKindOfClass:[NSString class]]) return value;
	if ([value respondsToSelector:@selector(stringValue)]) return [value stringValue];
	return [value description];
}

@end
