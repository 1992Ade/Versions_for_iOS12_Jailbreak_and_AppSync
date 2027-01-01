//
//  RPVAccountViewController.m
//  iOS
//
//  Created by Matt Clarke on 07/03/2018.
//  Copyright © 2018 Matt Clarke. All rights reserved.
//

#import "RPVAccountViewController.h"
#import "RPVAccount2FAViewController.h"
#import "RPVAccountTeamIDViewController.h"
#import "RPVAccountFinalController.h"
#import "RPVAccountChecker.h"
#import "EEAppleServices.h"

@interface RPVAccountViewController () <UITextFieldDelegate>

@property (nonatomic, strong) NSArray *_interimTeamIDArray;
@property (nonatomic, strong) NSURLCredential *credentials;
@property (nonatomic, strong) UIButton *signInButton;
@property (nonatomic, strong) UITextField *accountField;
@property (nonatomic, strong) UITextField *secretField;
@end

@implementation RPVAccountViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    // Do any additional setup after loading the view.
    
    self.confirmButtonItem.enabled = NO;
    [self.passwordTextField addTarget:self action:@selector(textFieldDidChange:) forControlEvents:UIControlEventEditingChanged];
    [self.emailTextField addTarget:self action:@selector(textFieldDidChange:) forControlEvents:UIControlEventEditingChanged];

    [self addSignInForm];
    
    // Handle colour
    
    if (@available(iOS 13.0, *)) {
        self.view.backgroundColor = [UIColor systemBackgroundColor];
        self.titleLabel.textColor = [UIColor labelColor];
        self.subtitleLabel.textColor = [UIColor labelColor];
    } else {
        self.view.backgroundColor = [UIColor whiteColor];
        self.titleLabel.textColor = [UIColor blackColor];
        self.subtitleLabel.textColor = [UIColor blackColor];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    
    [self.navigationController.navigationBar setBackgroundImage:[UIImage new] forBarMetrics:UIBarMetricsDefault];
    [self.navigationController.navigationBar setShadowImage:[UIImage new]];
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    // Dispose of any resources that can be recreated.
}

- (void)presentTeamIDViewControllerIfNecessaryWithTeamIDs:(NSArray*)teamids credentials:(NSURLCredential*)credential {
    self._interimTeamIDArray = teamids;
    self.credentials = credential;
    if ([teamids count] == 1) {
        [self presentFinalController];
    } else {
        [self performSegueWithIdentifier:@"presentTeamIDController" sender:nil];
    }
}

- (void)presentFinalController {
    [self performSegueWithIdentifier:@"presentFinalController" sender:nil];
}

////////////////////////////////////////////////////////
// Sign-in form
////////////////////////////////////////////////////////

// One sign-in only. The previous version first had iOS sign in with this
// iPhone's Apple ID, then signed in again as a Mac a few seconds later: Apple
// may lock an account for less (a tester's was).

static NSString *const kSignInDatesKey = @"RPVSignInDates";
static const NSUInteger kSignInsPerDay = 3;

- (void)addSignInForm {
    [self hideLegacyLoginViewsIn:self.view];
    self.navigationItem.title = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    [self showTopButton];

    self.titleLabel.textAlignment = NSTextAlignmentCenter;
    self.subtitleLabel.numberOfLines = 0;
    self.subtitleLabel.textAlignment = NSTextAlignmentCenter;
    [self showFormTexts];

    self.accountField = [self fieldWithPlaceholder:@"Apple ID (email)" secure:NO];
    self.secretField = [self fieldWithPlaceholder:@"Password" secure:YES];

    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.titleLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    button.layer.cornerRadius = 10;
    button.backgroundColor = [UIColor colorWithRed:0.0 green:0.48 blue:1.0 alpha:1.0];
    [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [button setTitle:@"Sign In" forState:UIControlStateNormal];
    [button addTarget:self action:@selector(didTapSignIn:) forControlEvents:UIControlEventTouchUpInside];
    self.signInButton = button;

    UIStackView *form = [[UIStackView alloc] initWithArrangedSubviews:@[self.accountField, self.secretField, button]];
    form.axis = UILayoutConstraintAxisVertical;
    form.spacing = 12;
    form.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:form];
    [NSLayoutConstraint activateConstraints:@[
        [form.topAnchor constraintEqualToAnchor:self.subtitleLabel.bottomAnchor constant:20],
        [form.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [form.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24],
        [self.accountField.heightAnchor constraintEqualToConstant:44],
        [self.secretField.heightAnchor constraintEqualToConstant:44],
        [button.heightAnchor constraintEqualToConstant:46],
    ]];

    // On a small screen (iPhone 5s) the keyboard covers the button: it can also
    // be sent from the keyboard, which a tap elsewhere puts away.
    self.accountField.returnKeyType = UIReturnKeyNext;
    self.secretField.returnKeyType = UIReturnKeyGo;
    UIToolbar *bar = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
    bar.items = @[
        [[UIBarButtonItem alloc] initWithTitle:@"Hide Keyboard" style:UIBarButtonItemStylePlain target:self action:@selector(hideKeyboard)],
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil],
        [[UIBarButtonItem alloc] initWithTitle:@"Sign In" style:UIBarButtonItemStyleDone target:self action:@selector(didTapSignIn:)],
    ];
    [bar sizeToFit];
    for (UITextField *field in @[self.accountField, self.secretField]) {
        field.delegate = self;
        field.inputAccessoryView = bar;
    }
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(hideKeyboard)];
    tap.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:tap];
}

/// Sign In at the top as well, where no keyboard covers it.
- (void)showTopButton {
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Sign In" style:UIBarButtonItemStyleDone target:self action:@selector(didTapSignIn:)];
}

- (void)hideKeyboard {
    [self.view endEditing:YES];
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    if (field == self.accountField) {
        [self.secretField becomeFirstResponder];
    } else if (self.signInButton.enabled) {
        [self didTapSignIn:field];
    }
    return NO;
}

- (void)showFormTexts {
    self.titleLabel.text = @"Sign In";
    if (@available(iOS 13.0, *)) {
        self.titleLabel.textColor = UIColor.labelColor;
    } else {
        self.titleLabel.textColor = UIColor.blackColor;
    }
    self.subtitleLabel.text = @"Use a secondary Apple ID made for signing apps, not your main one: Apple can lock an account that signs in this way.";
}

- (UITextField *)fieldWithPlaceholder:(NSString *)placeholder secure:(BOOL)secure {
    UITextField *field = [UITextField new];
    field.placeholder = placeholder;
    field.secureTextEntry = secure;
    field.borderStyle = UITextBorderStyleRoundedRect;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    field.spellCheckingType = UITextSpellCheckingTypeNo;
    field.keyboardType = secure ? UIKeyboardTypeDefault : UIKeyboardTypeEmailAddress;
    return field;
}

// Hides the storyboard's old login views, keeping the title and subtitle.
- (void)hideLegacyLoginViewsIn:(UIView *)view {
    for (UIView *sub in view.subviews) {
        if (sub == self.titleLabel || sub == self.subtitleLabel) continue;
        if ([sub isKindOfClass:[UILabel class]] ||
            [sub isKindOfClass:[UITextField class]] ||
            [sub isKindOfClass:[UIButton class]]) {
            sub.hidden = YES;
        } else {
            [self hideLegacyLoginViewsIn:sub];
        }
    }
}

/// The sign-ins of the last 24 hours.
- (NSArray<NSDate *> *)recentSignIns {
    NSArray *dates = [NSUserDefaults.standardUserDefaults arrayForKey:kSignInDatesKey] ?: @[];
    return [dates filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDate *date, NSDictionary *bindings) {
        return -date.timeIntervalSinceNow < 24 * 3600;
    }]];
}

- (void)didTapSignIn:(id)sender {
    NSString *account = [self.accountField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *password = self.secretField.text;
    if (!account.length || !password.length || !self.signInButton.enabled) return;
    [self.view endEditing:YES];

    if ([self recentSignIns].count >= kSignInsPerDay) {
        [self changeUIToIncorrectStatus:@"3 sign-ins in the last 24 hours. Wait until tomorrow: more attempts could make Apple lock this account."];
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Is this a secondary Apple ID?"
        message:[NSString stringWithFormat:@"%@\n\nReProvision signs in as a Mac, with an identity made by a public server. Apple can lock the account and ask for a new password. Don't use the account of your iCloud, purchases or devices.", account]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Sign In" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self signInWithAccount:account password:password];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)signInWithAccount:(NSString *)account password:(NSString *)password {
    [NSUserDefaults.standardUserDefaults setObject:[[self recentSignIns] arrayByAddingObject:NSDate.date] forKey:kSignInDatesKey];
    [self showFormTexts];
    [self setWaiting:YES];
    [[RPVAccountChecker sharedInstance] checkUsername:account withPassword:password andCompletionHandler:^(NSString *failureReason, NSString *resultCode, NSArray *teamIDArray, NSURLCredential *credentials) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self setWaiting:NO];
            if (teamIDArray && credentials) {
                [self presentTeamIDViewControllerIfNecessaryWithTeamIDs:teamIDArray credentials:credentials];
            } else if ([resultCode isEqualToString:@"appSpecificRequired"]) {
                [self requestCodeByTextMessage:NO];
            } else {
                [self changeUIToIncorrectStatus:failureReason];
            }
        });
    }];
}

////////////////////////////////////////////////////////
// Verification code (two-factor authentication)
////////////////////////////////////////////////////////

- (void)setWaiting:(BOOL)waiting {
    self.signInButton.enabled = !waiting;
    if (!waiting) {
        [self showTopButton];
        return;
    }
    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    [spinner startAnimating];
    [self.navigationItem setRightBarButtonItem:[[UIBarButtonItem alloc] initWithCustomView:spinner]];
}

- (void)requestCodeByTextMessage:(BOOL)textMessage {
    [self setWaiting:YES];
    void (^sent)(NSError *) = ^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self setWaiting:NO];
            // Even if Apple didn't confirm: a code may be on another device.
            [self askForCodeWithMessage:error ? error.localizedDescription
                : (textMessage ? @"Enter the code Apple sent by text message." : @"Enter the code shown on your Apple devices.")];
        });
    };
    if (textMessage) {
        [[RPVAccountChecker sharedInstance] requestTextMessageCodeWithCompletionHandler:sent];
    } else {
        [[RPVAccountChecker sharedInstance] requestLoginCodeWithCompletionHandler:sent];
    }
}

- (void)askForCodeWithMessage:(NSString *)message {
    // On a trusted device, iOS shows its own alert with the code over this one.
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Verification Code" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"6 digits";
        field.keyboardType = UIKeyboardTypeNumberPad;
        field.textAlignment = NSTextAlignmentCenter;
        if (@available(iOS 12.0, *)) field.textContentType = UITextContentTypeOneTimeCode;
    }];
    __weak UIAlertController *weakAlert = alert;
    UIAlertAction *confirm = [UIAlertAction actionWithTitle:@"Sign In" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSCharacterSet *others = NSCharacterSet.decimalDigitCharacterSet.invertedSet;
        NSString *code = [[weakAlert.textFields.firstObject.text componentsSeparatedByCharactersInSet:others] componentsJoinedByString:@""];
        if (code.length != 6) {
            [self askForCodeWithMessage:@"The code has 6 digits."];
        } else {
            [self checkCode:code];
        }
    }];
    [alert addAction:confirm];
    [alert addAction:[UIAlertAction actionWithTitle:@"Send It by Text Message" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self requestCodeByTextMessage:YES];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    alert.preferredAction = confirm;
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)checkCode:(NSString *)code {
    [self setWaiting:YES];
    [[RPVAccountChecker sharedInstance] validateLoginCode:code withCompletionHandler:^(NSString *failureReason, NSString *resultCode, NSArray *teamIDArray, NSURLCredential *credentials) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self setWaiting:NO];
            if (teamIDArray && credentials) {
                [self presentTeamIDViewControllerIfNecessaryWithTeamIDs:teamIDArray credentials:credentials];
            } else if ([failureReason isEqualToString:@"2FA code is incorrect"]) {
                [self askForCodeWithMessage:@"This code is not right. Try again."];
            } else {
                [self changeUIToIncorrectStatus:failureReason];
            }
        });
    }];
}

// The storyboard's old button, no longer shown.
- (IBAction)didTapConfirmButton:(id)sender {}

- (void)changeUIToIncorrectStatus:(NSString*)statusString {
    self.titleLabel.text = @"Failure";
    self.titleLabel.textColor = [UIColor redColor];
    
    self.subtitleLabel.text = statusString != nil ? statusString : @"Unknown error";
    
    self.secretField.text = @"";
    
    // And disable button
    self.confirmButtonItem.enabled = NO;
}

////////////////////////////////////////////////////////
// UITextFieldDelegate
////////////////////////////////////////////////////////

- (void)textFieldDidChange:(id)sender {
    if (self.passwordTextField.text.length > 0) {
        self.confirmButtonItem.enabled = YES;
    } else {
        self.confirmButtonItem.enabled = NO;
    }
}

////////////////////////////////////////////////////////
// Segue Navigation
////////////////////////////////////////////////////////

// In a storyboard-based application, you will often want to do a little preparation before navigation
- (void)prepareForSegue:(UIStoryboardSegue *)segue sender:(id)sender {
    if ([[[segue destinationViewController] class] isEqual:[RPVAccount2FAViewController class]]) {
        
        // Setup 2FA controller with the current email address
        // TODO: 2FA support as required
        
        //RPVAccount2FAViewController *twofaController = (RPVAccount2FAViewController*)[segue destinationViewController];
        //[twofaController setupWithEmailAddress:self.emailTextField.text];
        
    } else if ([[[segue destinationViewController] class] isEqual:[RPVAccountTeamIDViewController class]]) {
        // If Team ID controller, pass through the interim team ID array.
        RPVAccountTeamIDViewController *teamidController = (RPVAccountTeamIDViewController*)[segue destinationViewController];
        
        [teamidController setupWithDataSource:self._interimTeamIDArray username:self.credentials.user andPassword:self.credentials.password];
        
    } else if ([[[segue destinationViewController] class] isEqual:[RPVAccountFinalController class]]) {
        // or if the final controller, send everything through!
        
        NSString *teamID = [[self._interimTeamIDArray firstObject] objectForKey:@"teamId"];
        NSString *username = self.credentials.user;
        NSString *password = self.credentials.password;
        
        RPVAccountFinalController *finalController = (RPVAccountFinalController*)[segue destinationViewController];
        
        [finalController setupWithUsername:username password:password andTeamID:teamID];
    }
}

@end
