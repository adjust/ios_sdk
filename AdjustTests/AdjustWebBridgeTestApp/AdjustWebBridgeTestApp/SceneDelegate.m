//
//  SceneDelegate.m
//  AdjustWebBridgeTestApp
//
//  Created by Aditi Agrawal on 02.10.26.
//  Copyright © 2026 Adjust GmbH. All rights reserved.
//

#import "SceneDelegate.h"
#import "WKWebViewController.h"

@implementation SceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    if (![scene isKindOfClass:[UIWindowScene class]]) {
        return;
    }
    UITabBarController *tabBarController = [[UITabBarController alloc] init];

    WKWebViewController *wkWebViewExampleController = [[WKWebViewController alloc] init];
    wkWebViewExampleController.tabBarItem.title = @"WKWebView";
    [tabBarController addChildViewController:wkWebViewExampleController];

    UIWindow *window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    window.rootViewController = tabBarController;
    self.window = window;
    [window makeKeyAndVisible];
}

@end
