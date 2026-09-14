//
//  SceneDelegate.m
//  AdjustExample-WebView
//
//  Created by Aditi Agrawal on 14.09.26.
//  Copyright © 2026 Adjust GmbH. All rights reserved.
//

#import "SceneDelegate.h"
#import "WKWebViewController.h"
#import <AdjustSdk/AdjustSdk.h>

@interface SceneDelegate ()

@property WKWebViewController *wkWebViewExampleController;

@end

@implementation SceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    if (![scene isKindOfClass:[UIWindowScene class]]) {
        return;
    }
    UIWindowScene *windowScene = (UIWindowScene *)scene;

    self.wkWebViewExampleController = [[WKWebViewController alloc] init];
    self.wkWebViewExampleController.tabBarItem.title = @"WKWebView";

    self.window = [[UIWindow alloc] initWithWindowScene:windowScene];
    self.window.rootViewController = self.wkWebViewExampleController;
    [self.window makeKeyAndVisible];

    NSUserActivity *userActivity = connectionOptions.userActivities.anyObject ?: session.stateRestorationActivity;
    if (userActivity != nil) {
        [self scene:scene continueUserActivity:userActivity];
    }

    NSURL *url = connectionOptions.URLContexts.anyObject.URL;
    if (url != nil) {
        NSLog(@"Scheme based deep link opened an app: %@", url);
        // Call the below method to send deep link to Adjust backend
        [Adjust processDeeplink:[[ADJDeeplink alloc] initWithDeeplink:url]];
    }
}

- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)URLContexts {
    NSURL *url = URLContexts.anyObject.URL;
    if (url == nil) {
        return;
    }
    NSLog(@"Scheme based deep link opened an app: %@", url);
    // add your code below to handle deep link
    // (e.g., open deep link content)
    // url object contains the deep link

    // Call the below method to send deep link to Adjust backend
    [Adjust processDeeplink:[[ADJDeeplink alloc] initWithDeeplink:url]];
}

- (void)scene:(UIScene *)scene continueUserActivity:(NSUserActivity *)userActivity {
    if ([userActivity.activityType isEqualToString:NSUserActivityTypeBrowsingWeb]) {
        [Adjust processDeeplink:[[ADJDeeplink alloc] initWithDeeplink:userActivity.webpageURL]];
    }
}

@end
