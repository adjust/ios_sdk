//
//  AppDelegate.m
//  AdjustExample-FbPixel
//
//  Created by Uglješa Erceg (@uerceg) on 23rd August 2018.
//  Copyright © 2018-Present Adjust GmbH. All rights reserved.
//

#import "AppDelegate.h"
#import "WKWebViewController.h"
#import <AdjustSdk/AdjustSdk.h>

@interface AppDelegate ()

@property WKWebViewController *wkWebViewExampleController;

@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    return YES;
}

- (void)applicationWillTerminate:(UIApplication *)application {
    // Called when the application is about to terminate. Save data if appropriate. See also applicationDidEnterBackground:.
}

#pragma mark - UISceneSession lifecycle

- (UISceneConfiguration *)application:(UIApplication *)application configurationForConnectingSceneSession:(UISceneSession *)connectingSceneSession options:(UISceneConnectionOptions *)options {
    return [[UISceneConfiguration alloc] initWithName:@"Default Configuration" sessionRole:connectingSceneSession.role];
}

- (void)application:(UIApplication *)application didDiscardSceneSessions:(NSSet<UISceneSession *> *)sceneSessions {
}

@end
