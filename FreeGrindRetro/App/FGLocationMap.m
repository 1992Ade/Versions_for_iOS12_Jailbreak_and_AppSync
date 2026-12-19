#import "FG.h"
#import <MapKit/MapKit.h>

// Location screen: a map where you drop a pin (tap or long press) and move
// there, or go back to the iPhone's GPS. Saved places are kept locally.

@interface FGLocationViewController () <MKMapViewDelegate, UISearchBarDelegate>
@property (nonatomic, strong) MKMapView *map;
@property (nonatomic, strong) MKPointAnnotation *pin;
@property (nonatomic, strong) UISearchBar *search;
@property (nonatomic, strong) UILabel *status;
@property (nonatomic, strong) UIButton *useHere;
@property (nonatomic, copy) NSString *pinName;
@end

@implementation FGLocationViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = L(@"Location");
	self.view.backgroundColor = [FGTheme background];
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:L(@"Saved") style:UIBarButtonItemStylePlain target:self action:@selector(saved)];

	self.map = [MKMapView new];
	self.map.translatesAutoresizingMaskIntoConstraints = NO;
	self.map.delegate = self;
	self.map.showsUserLocation = YES;
	[self.map addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(pressed:)]];
	UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped:)];
	tap.numberOfTapsRequired = 1;
	for (UIGestureRecognizer *g in self.map.gestureRecognizers) {
		if ([g isKindOfClass:[UITapGestureRecognizer class]] && ((UITapGestureRecognizer *)g).numberOfTapsRequired == 2) [tap requireGestureRecognizerToFail:g];
	}
	[self.map addGestureRecognizer:tap];
	[self.view addSubview:self.map];

	self.search = [UISearchBar new];
	self.search.translatesAutoresizingMaskIntoConstraints = NO;
	self.search.barStyle = UIBarStyleBlack;
	self.search.placeholder = L(@"Search a city or place");
	self.search.keyboardAppearance = UIKeyboardAppearanceDark;
	self.search.delegate = self;
	[self.view addSubview:self.search];

	UIView *panel = [UIView new];
	panel.translatesAutoresizingMaskIntoConstraints = NO;
	panel.backgroundColor = [FGTheme surface];
	panel.layer.cornerRadius = 16;
	[self.view addSubview:panel];

	self.status = [FGTheme label:13 weight:UIFontWeightRegular color:[FGTheme muted]];
	self.status.numberOfLines = 2;
	self.useHere = [FGTheme primaryButton:L(@"Move here")];
	[self.useHere addTarget:self action:@selector(moveHere) forControlEvents:UIControlEventTouchUpInside];
	UIButton *gps = [FGTheme secondaryButton:L(@"Use my GPS")];
	[gps addTarget:self action:@selector(useGPS) forControlEvents:UIControlEventTouchUpInside];
	UIStackView *buttons = [[UIStackView alloc] initWithArrangedSubviews:@[gps, self.useHere]];
	buttons.spacing = 10;
	buttons.distribution = UIStackViewDistributionFillEqually;
	UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.status, buttons]];
	stack.axis = UILayoutConstraintAxisVertical;
	stack.spacing = 10;
	stack.translatesAutoresizingMaskIntoConstraints = NO;
	[panel addSubview:stack];

	UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
	[NSLayoutConstraint activateConstraints:@[
		[self.search.topAnchor constraintEqualToAnchor:safe.topAnchor],
		[self.search.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
		[self.search.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
		[self.map.topAnchor constraintEqualToAnchor:self.search.bottomAnchor],
		[self.map.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
		[self.map.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
		[self.map.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
		[panel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
		[panel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
		[panel.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
		[stack.topAnchor constraintEqualToAnchor:panel.topAnchor constant:12],
		[stack.bottomAnchor constraintEqualToAnchor:panel.bottomAnchor constant:-12],
		[stack.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor constant:12],
		[stack.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor constant:-12],
	]];

	FGLocation *loc = [FGLocation shared];
	if (loc.geohash.length) {
		CLLocationCoordinate2D c = [FGUtil coordinateForGeohash:loc.geohash];
		[self.map setRegion:MKCoordinateRegionMakeWithDistance(c, 8000, 8000) animated:NO];
		if (loc.manual) [self placePin:c name:[loc manualName]];
	}
	[self updateStatus];
}

- (void)updateStatus {
	FGLocation *loc = [FGLocation shared];
	NSString *now = loc.manual ? [NSString stringWithFormat:L(@"Now: %@ (moved)"), [loc manualName] ?: @"pin"] : L(@"Now: your GPS position");
	self.status.text = self.pin ? [NSString stringWithFormat:L(@"%@\nPin: %@"), now, self.pinName ?: L(@"dropped pin")]
		: [now stringByAppendingString:@"\nTap or long-press the map to drop a pin."];
	self.useHere.enabled = self.pin != nil;
	self.useHere.alpha = self.pin ? 1 : 0.4;
}

- (void)placePin:(CLLocationCoordinate2D)c name:(NSString *)name {
	if (!self.pin) {
		self.pin = [MKPointAnnotation new];
		[self.map addAnnotation:self.pin];
	}
	self.pin.coordinate = c;
	self.pinName = name.length ? name : [NSString stringWithFormat:@"%.4f, %.4f", c.latitude, c.longitude];
	self.pin.title = self.pinName;
	[self updateStatus];
}

- (void)dropAt:(CGPoint)point {
	CLLocationCoordinate2D c = [self.map convertPoint:point toCoordinateFromView:self.map];
	[self placePin:c name:nil];
	// Name the pin from the nearest address, when available.
	CLGeocoder *geo = [CLGeocoder new];
	[geo reverseGeocodeLocation:[[CLLocation alloc] initWithLatitude:c.latitude longitude:c.longitude]
		completionHandler:^(NSArray<CLPlacemark *> *marks, NSError *error) {
		CLPlacemark *m = marks.firstObject;
		NSString *name = m.locality ?: m.name;
		if (name.length && self.pin.coordinate.latitude == c.latitude) [self placePin:c name:name];
	}];
}

- (void)tapped:(UITapGestureRecognizer *)g {
	[self.search resignFirstResponder];
	[self dropAt:[g locationInView:self.map]];
}

- (void)pressed:(UILongPressGestureRecognizer *)g {
	if (g.state == UIGestureRecognizerStateBegan) [self dropAt:[g locationInView:self.map]];
}

- (MKAnnotationView *)mapView:(MKMapView *)mapView viewForAnnotation:(id<MKAnnotation>)annotation {
	if (annotation != self.pin) return nil;
	MKPinAnnotationView *v = (MKPinAnnotationView *)[mapView dequeueReusableAnnotationViewWithIdentifier:@"pin"];
	if (!v) v = [[MKPinAnnotationView alloc] initWithAnnotation:annotation reuseIdentifier:@"pin"];
	v.annotation = annotation;
	v.pinTintColor = [FGTheme accent];
	v.canShowCallout = YES;
	v.draggable = YES;
	return v;
}

- (void)mapView:(MKMapView *)mapView annotationView:(MKAnnotationView *)view didChangeDragState:(MKAnnotationViewDragState)newState fromOldState:(MKAnnotationViewDragState)oldState {
	if (newState == MKAnnotationViewDragStateEnding) [self placePin:view.annotation.coordinate name:nil];
}

- (void)moveHere {
	if (!self.pin) return;
	CLLocationCoordinate2D c = self.pin.coordinate;
	[[FGLocation shared] setManualLatitude:c.latitude longitude:c.longitude name:self.pinName ?: @"Pin"];
	[self rememberPlace:c name:self.pinName];
	if (self.onChange) self.onChange();
	[self.navigationController popViewControllerAnimated:YES];
}

- (void)useGPS {
	[[FGLocation shared] clearManual];
	[[FGLocation shared] refresh:^(NSString *geohash) {
		if (self.onChange) self.onChange();
	}];
	[self.navigationController popViewControllerAnimated:YES];
}

#pragma mark Search

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
	[searchBar resignFirstResponder];
	if (!searchBar.text.length) return;
	MKLocalSearchRequest *req = [MKLocalSearchRequest new];
	req.naturalLanguageQuery = searchBar.text;
	req.region = self.map.region;
	[[[MKLocalSearch alloc] initWithRequest:req] startWithCompletionHandler:^(MKLocalSearchResponse *res, NSError *error) {
		MKMapItem *item = res.mapItems.firstObject;
		if (item) {
			[self showPlace:item.placemark.coordinate name:item.name];
			return;
		}
		// Fall back on Grindr's own place search.
		[FGAPI placesSearch:searchBar.text completion:^(id json, NSInteger s, NSError *e) {
			NSDictionary *p = [[FGUtil value:json path:@"places"] firstObject];
			if (![p isKindOfClass:[NSDictionary class]]) { [FGUtil alert:self title:L(@"Nothing found") message:nil]; return; }
			[self showPlace:CLLocationCoordinate2DMake([p[@"lat"] doubleValue], [p[@"lon"] doubleValue]) name:[FGUtil str:p[@"name"]]];
		}];
	}];
}

- (void)showPlace:(CLLocationCoordinate2D)c name:(NSString *)name {
	[self.map setRegion:MKCoordinateRegionMakeWithDistance(c, 6000, 6000) animated:YES];
	[self placePin:c name:name];
}

#pragma mark Saved places

- (NSArray *)places { return [[NSUserDefaults standardUserDefaults] arrayForKey:@"fg.loc.places"] ?: @[]; }

- (void)rememberPlace:(CLLocationCoordinate2D)c name:(NSString *)name {
	NSMutableArray *list = [self.places mutableCopy];
	NSDictionary *entry = @{@"name": name ?: @"Pin", @"lat": @(c.latitude), @"lon": @(c.longitude)};
	[list filterUsingPredicate:[NSPredicate predicateWithFormat:@"name != %@", entry[@"name"]]];
	[list insertObject:entry atIndex:0];
	if (list.count > 12) [list removeLastObject];
	[[NSUserDefaults standardUserDefaults] setObject:list forKey:@"fg.loc.places"];
}

- (void)saved {
	NSArray *places = self.places;
	UIAlertController *a = [UIAlertController alertControllerWithTitle:L(@"Saved places")
		message:places.count ? nil : L(@"Places you move to are saved here.") preferredStyle:UIAlertControllerStyleActionSheet];
	for (NSDictionary *p in places) {
		[a addAction:[UIAlertAction actionWithTitle:p[@"name"] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
			[self showPlace:CLLocationCoordinate2DMake([p[@"lat"] doubleValue], [p[@"lon"] doubleValue]) name:p[@"name"]];
		}]];
	}
	if (places.count) {
		[a addAction:[UIAlertAction actionWithTitle:L(@"Clear saved places") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
			[[NSUserDefaults standardUserDefaults] removeObjectForKey:@"fg.loc.places"];
		}]];
	}
	[a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
	a.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
	[self presentViewController:a animated:YES completion:nil];
}

@end
