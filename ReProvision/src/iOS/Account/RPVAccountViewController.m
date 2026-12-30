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
#import "RPVLoginFallbackImpl.h"

@interface RPVAccountViewController ()

@property (nonatomic, strong) NSArray *_interimTeamIDArray;
@property (nonatomic, strong) NSURLCredential *credentials;
@property (nonatomic, strong) UIButton *deviceAccountButton;
@end

@implementation RPVAccountViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    // Do any additional setup after loading the view.
    
    self.confirmButtonItem.enabled = NO;
    [self.passwordTextField addTarget:self action:@selector(textFieldDidChange:) forControlEvents:UIControlEventEditingChanged];
    [self.emailTextField addTarget:self action:@selector(textFieldDidChange:) forControlEvents:UIControlEventEditingChanged];

    [self addDeviceAccountButton];
    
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

- (void)present2FAViewController {
    [self performSegueWithIdentifier:@"present2FA" sender:nil];
    
    // Reset in case of a previous failure
    self.titleLabel.text = @"Apple ID";
    
    if (@available(iOS 13.0, *)) {
        self.titleLabel.textColor = [UIColor labelColor];
    } else {
        self.titleLabel.textColor = [UIColor blackColor];
    }
    
    self.subtitleLabel.text = @"Sign in with your Apple ID";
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
// Apple ID of this device
////////////////////////////////////////////////////////

- (void)addDeviceAccountButton {
    NSString *deviceUsername = [RPVLoginFallbackImpl deviceAccountUsername];
    BOOL hasAccount = deviceUsername.length > 0;

    // The only way in is this device's Apple ID. The storyboard's old form has
    // more than the two fields (their "Apple ID"/"Password" labels, a privacy
    // note, a helper button) and none of those have outlets, so hide every
    // label / text field / button already on screen, keeping only the title and
    // subtitle, then build the device-account UI on top.
    [self hideLegacyLoginViewsIn:self.view];
    self.navigationItem.rightBarButtonItem = nil;

    self.titleLabel.text = @"Sign in to ReProvision";
    self.titleLabel.textAlignment = NSTextAlignmentCenter;
    self.subtitleLabel.numberOfLines = 0;
    self.subtitleLabel.textAlignment = NSTextAlignmentCenter;
    self.subtitleLabel.text = hasAccount
        ? [NSString stringWithFormat:@"ReProvision uses the Apple ID already signed in on this iPhone:\n%@\n\nTap below and confirm in Apple's own sign-in sheet. ReProvision never sees your password.", deviceUsername]
        : @"No Apple ID is signed in on this iPhone.\n\nOpen Settings, sign in to iCloud with your Apple ID, then come back here.";

    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.titleLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    button.titleLabel.numberOfLines = 0;
    button.titleLabel.textAlignment = NSTextAlignmentCenter;
    button.layer.cornerRadius = 10;
    button.contentEdgeInsets = UIEdgeInsetsMake(12, 20, 12, 20);
    if (@available(iOS 13.0, *)) {
        button.backgroundColor = [UIColor systemBlueColor];
        [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    } else {
        button.backgroundColor = [UIColor colorWithRed:0.0 green:0.48 blue:1.0 alpha:1.0];
        [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    }
    [button setTitle:(hasAccount ? @"Use this iPhone's Apple ID" : @"Open Settings") forState:UIControlStateNormal];
    [button addTarget:self
              action:(hasAccount ? @selector(didTapDeviceAccountButton:) : @selector(openSettings))
    forControlEvents:UIControlEventTouchUpInside];

    [self.view addSubview:button];
    [NSLayoutConstraint activateConstraints:@[
        [button.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [button.topAnchor constraintEqualToAnchor:self.subtitleLabel.bottomAnchor constant:28],
        [button.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.leadingAnchor constant:32],
        [button.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor constant:-32]
    ]];
    self.deviceAccountButton = button;
}

// Hides the storyboard's old login views (field labels, text fields, the
// privacy note, helper buttons), keeping only titleLabel and subtitleLabel.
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

- (void)openSettings {
    NSURL *url = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
    if ([[UIApplication sharedApplication] canOpenURL:url]) {
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    }
}

- (void)didTapDeviceAccountButton:(id)sender {
    // iOS shows its own sign-in sheet (password, 2FA) with the account
    // prefilled, then hands the result to the normal login. ReProvision's own
    // screen never asks for the password.
    [self.view endEditing:YES];
    self.deviceAccountButton.enabled = NO;

    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    spinner.hidesWhenStopped = YES;
    [spinner startAnimating];
    [self.navigationItem setRightBarButtonItem:[[UIBarButtonItem alloc] initWithCustomView:spinner]];

    [[RPVAccountChecker sharedInstance] checkDeviceAccountPresentingViewController:self withCompletionHandler:^(NSString *failureReason, NSString *resultCode, NSArray *teamIDArray, NSURLCredential *credentials) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.deviceAccountButton.enabled = YES;
            [self.navigationItem setRightBarButtonItem:nil];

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
    self.deviceAccountButton.enabled = !waiting;
    if (!waiting) {
        [self.navigationItem setRightBarButtonItem:nil];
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

- (IBAction)didTapConfirmButton:(id)sender {
    // Check with Apple whether this email/password combo is correct.
    //  -- from output status, handle. i.e., segue to 2FA, show incorrect, or success handler.
    
    // Set right bar item to a spinning wheel
    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    spinner.hidesWhenStopped = YES;
    if (@available(iOS 13.0, *)) {
        spinner.color = [UIColor labelColor];
    }
    [spinner startAnimating];
    
    [self.navigationItem setRightBarButtonItem:[[UIBarButtonItem alloc] initWithCustomView:spinner]];
    
    [[RPVAccountChecker sharedInstance] checkUsername:self.emailTextField.text withPassword:self.passwordTextField.text andCompletionHandler:^(NSString *failureReason, NSString *resultCode, NSArray *teamIDArray, NSURLCredential* credentials) {
       
        if (teamIDArray) {
            // Handle the Team ID array. If one element, no worries. Otherwise we need to ask the user
            // which team to use.
            
            dispatch_async(dispatch_get_main_queue(), ^{
                [self presentTeamIDViewControllerIfNecessaryWithTeamIDs:teamIDArray credentials:credentials];
            });
            
        } else if ([resultCode isEqualToString:@"appSpecificRequired"]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self present2FAViewController];
            });
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self changeUIToIncorrectStatus:failureReason];
            });
        }
        
        // Stop using a spinner.
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.navigationItem setRightBarButtonItem:self.confirmButtonItem];
        });
    }];
}

- (void)changeUIToIncorrectStatus:(NSString*)statusString {
    self.titleLabel.text = @"Failure";
    self.titleLabel.textColor = [UIColor redColor];
    
    self.subtitleLabel.text = statusString != nil ? statusString : @"Unknown error";
    
    // Reset password field
    self.passwordTextField.text = @"";
    [self.passwordTextField becomeFirstResponder];
    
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
