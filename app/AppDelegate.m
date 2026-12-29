#import "AppDelegate.h"
#import "UIDEmulator-Swift.h"

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    (void)application;
    (void)launchOptions;

    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [WalletRoot makeController];
    [self.window makeKeyAndVisible];
    return YES;
}

@end

