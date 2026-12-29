#import "ViewController.h"
#import "UIDNFCDClient.h"
#import "UIDNearFieldSession.h"
#import <spawn.h>
#import <sys/wait.h>

@interface ViewController () <UITextFieldDelegate>
@property(nonatomic, strong) UITextField *uidField;
@property(nonatomic, strong) UISegmentedControl *lengthControl;
@property(nonatomic, strong) UITextView *statusLabel;
@property(nonatomic, strong) UIButton *startButton;
@property(nonatomic, strong) UIButton *stopButton;
@property(nonatomic, strong) UIButton *restartButton;
@end

@implementation ViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"UID Emulator";
    self.view.backgroundColor = UIColor.systemBackgroundColor;

    UILabel *description = [UILabel new];
    description.numberOfLines = 0;
    description.text = @"ISO 14443-A NFCID1 research tool. Enter exactly 4, 7, or 10 bytes of hexadecimal UID data.";

    self.lengthControl = [[UISegmentedControl alloc] initWithItems:@[@"4 bytes", @"7 bytes", @"10 bytes"]];
    self.lengthControl.selectedSegmentIndex = 1;
    [self.lengthControl addTarget:self action:@selector(lengthChanged) forControlEvents:UIControlEventValueChanged];

    self.uidField = [UITextField new];
    self.uidField.borderStyle = UITextBorderStyleRoundedRect;
    self.uidField.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    self.uidField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.uidField.keyboardType = UIKeyboardTypeASCIICapable;
    self.uidField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.uidField.placeholder = @"04 A1 B2 C3 D4 E5 F6";
    self.uidField.text = @"04A1B2C3D4E5F6";
    self.uidField.delegate = self;

    self.startButton = [self buttonWithTitle:@"Start UID emulation" color:UIColor.systemBlueColor action:@selector(startTapped)];
    self.stopButton = [self buttonWithTitle:@"Stop" color:UIColor.systemRedColor action:@selector(stopTapped)];

    UIButton *pingButton = [self buttonWithTitle:@"Test nfcd injection" color:UIColor.systemGrayColor action:@selector(pingTapped)];
    UIButton *diagnosticsButton = [self buttonWithTitle:@"Show diagnostics" color:UIColor.systemGrayColor action:@selector(diagnosticsTapped)];
    self.restartButton = [self buttonWithTitle:@"Restart nfcd" color:UIColor.systemIndigoColor action:@selector(restartTapped)];

    self.statusLabel = [UITextView new];
    self.statusLabel.editable = NO;
    self.statusLabel.selectable = YES;
    self.statusLabel.scrollEnabled = YES;
    self.statusLabel.backgroundColor = UIColor.secondarySystemBackgroundColor;
    self.statusLabel.layer.cornerRadius = 8;
    self.statusLabel.textContainerInset = UIEdgeInsetsMake(10, 10, 10, 10);
    self.statusLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    self.statusLabel.textColor = UIColor.secondaryLabelColor;
    self.statusLabel.text = @"Not connected";

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        description, self.lengthControl, self.uidField, self.startButton, self.stopButton, pingButton, diagnosticsButton, self.restartButton, self.statusLabel
    ]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:scroll];
    [scroll addSubview:stack];

    UILayoutGuide *guide = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40],
        [stack.bottomAnchor constraintEqualToAnchor:guide.bottomAnchor constant:-20],
        [stack.leadingAnchor constraintEqualToAnchor:guide.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:guide.trailingAnchor constant:-20],
        [stack.topAnchor constraintEqualToAnchor:guide.topAnchor constant:24],
        [self.statusLabel.heightAnchor constraintEqualToConstant:220]
    ]];
}

- (UIButton *)buttonWithTitle:(NSString *)title color:(UIColor *)color action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    button.backgroundColor = color;
    [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    button.layer.cornerRadius = 10;
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (NSUInteger)selectedLength {
    static const NSUInteger lengths[] = {4, 7, 10};
    NSInteger index = self.lengthControl.selectedSegmentIndex;
    return lengths[MAX(0, MIN(index, 2))];
}

- (void)lengthChanged {
    NSUInteger length = self.selectedLength;
    if (length == 4) self.uidField.placeholder = @"DE AD BE EF";
    if (length == 7) self.uidField.placeholder = @"04 A1 B2 C3 D4 E5 F6";
    if (length == 10) self.uidField.placeholder = @"01 02 03 04 05 06 07 08 09 0A";
}

- (NSData *)validatedUIDWithError:(NSString **)error {
    NSString *value = self.uidField.text ?: @"";
    NSCharacterSet *separators = [NSCharacterSet characterSetWithCharactersInString:@" :-_"];
    value = [[value componentsSeparatedByCharactersInSet:separators] componentsJoinedByString:@""];
    if ([value hasPrefix:@"0x"] || [value hasPrefix:@"0X"]) value = [value substringFromIndex:2];

    NSUInteger expected = self.selectedLength * 2;
    if (value.length != expected) {
        if (error) *error = [NSString stringWithFormat:@"Expected %lu hex digits, got %lu", (unsigned long)expected, (unsigned long)value.length];
        return nil;
    }

    NSCharacterSet *invalid = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"] invertedSet];
    if ([value rangeOfCharacterFromSet:invalid].location != NSNotFound) {
        if (error) *error = @"UID contains a non-hexadecimal character";
        return nil;
    }

    NSMutableData *data = [NSMutableData dataWithCapacity:self.selectedLength];
    for (NSUInteger index = 0; index < value.length; index += 2) {
        NSString *pair = [value substringWithRange:NSMakeRange(index, 2)];
        unsigned int byte = 0;
        [[NSScanner scannerWithString:pair] scanHexInt:&byte];
        uint8_t valueByte = (uint8_t)byte;
        [data appendBytes:&valueByte length:1];
    }
    return data;
}

- (void)startTapped {
    NSString *error = nil;
    NSData *uid = [self validatedUIDWithError:&error];
    if (!uid) {
        [self setStatus:error success:NO];
        return;
    }

    [self setBusy:YES text:@"Configuring NFC controller…"];
    [[UIDNFCDClient sharedClient] startWithUID:uid completion:^(BOOL success, NSString *message) {
        [self setBusy:NO text:message];
        [self setStatus:message success:success];
    }];
}

- (void)stopTapped {
    [self setBusy:YES text:@"Stopping emulation…"];
    [[UIDNFCDClient sharedClient] stop:^(BOOL success, NSString *message) {
        [self setBusy:NO text:message];
        [self setStatus:message success:success];
    }];
}

- (void)pingTapped {
    [self setBusy:YES text:@"Pinging injected service…"];
    [[UIDNFCDClient sharedClient] ping:^(BOOL success, NSString *message) {
        [self setBusy:NO text:message];
        [self setStatus:message success:success];
    }];
}

- (void)diagnosticsTapped {
    [self setBusy:YES text:@"Reading diagnostics from nfcd…"];
    [[UIDNFCDClient sharedClient] diagnostics:^(BOOL success, NSString *message) {
        [self setBusy:NO text:message];
        [self setStatus:message success:success];
    }];
}

- (void)restartTapped {
    [self.view endEditing:YES];
    [self setBusy:YES text:@"Restarting nfcd…"];
    [[UIDNearFieldSession sharedSession] end];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        const char *path = "/bin/launchctl";
        if (access("/var/jb/bin/launchctl", X_OK) == 0) path = "/var/jb/bin/launchctl";
        else if (access("/var/jb/usr/bin/launchctl", X_OK) == 0) path = "/var/jb/usr/bin/launchctl";
        char *args[] = {"launchctl", "kickstart", "-k", "system/com.apple.nfcd", NULL};
        char *env[] = {NULL};
        pid_t pid;
        int result = posix_spawn(&pid, path, NULL, NULL, args, env);
        int status = 0;
        if (!result) {
            while (waitpid(pid, &status, 0) < 0) {
                if (errno == EINTR) continue;
                result = errno;
                break;
            }
        }
        BOOL success = !result && WIFEXITED(status) && WEXITSTATUS(status) == 0;
        NSString *message = @"nfcd restarted.";
        if (result) message = [NSString stringWithFormat:@"Could not run launchctl: %s", strerror(result)];
        else if (!success) message = [NSString stringWithFormat:@"Restart failed (launchctl status %d). Check service permissions.", WIFEXITED(status) ? WEXITSTATUS(status) : -1];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self setBusy:NO text:message];
            [self setStatus:message success:success];
        });
    });
}

- (void)setBusy:(BOOL)busy text:(NSString *)text {
    self.startButton.enabled = !busy;
    self.stopButton.enabled = !busy;
    self.restartButton.enabled = !busy;
    self.statusLabel.text = text;
}

- (void)setStatus:(NSString *)message success:(BOOL)success {
    self.statusLabel.text = message;
    self.statusLabel.textColor = success ? UIColor.systemGreenColor : UIColor.systemRedColor;
    [self.statusLabel scrollRangeToVisible:NSMakeRange(0, 0)];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

@end
