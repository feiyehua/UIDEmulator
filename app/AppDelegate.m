#import "AppDelegate.h"
#import "UIDEmulator-Swift.h"

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    (void)application;

    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [WalletRoot makeController];
    [self.window makeKeyAndVisible];
    UIApplicationShortcutItem *shortcut = launchOptions[UIApplicationLaunchOptionsShortcutItemKey];
    if (shortcut) {
        (void)[WalletRoot openShortcut:shortcut];
        return NO; // The launch shortcut has already been handled.
    }
    return YES;
}

- (BOOL)application:(UIApplication *)application openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    return [WalletRoot openURL:url];
}

- (void)application:(UIApplication *)application performActionForShortcutItem:(UIApplicationShortcutItem *)item
  completionHandler:(void (^)(BOOL))completionHandler {
    completionHandler([WalletRoot openShortcut:item]);
}

@end

