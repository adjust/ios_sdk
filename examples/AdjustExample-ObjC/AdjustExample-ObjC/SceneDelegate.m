//
//  SceneDelegate.m
//  AdjustExample-ObjC
//
//  Created by Aditi Agrawal on 14.09.26.
//  Copyright © 2026 Adjust GmbH. All rights reserved.
//

#import "SceneDelegate.h"
#import <AdjustSdk/AdjustSdk.h>

@interface SceneDelegate ()

@end

@implementation SceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    if (![scene isKindOfClass:[UIWindowScene class]]) {
        return;
    }
    UIWindowScene *windowScene = (UIWindowScene *)scene;

    UIStoryboard *storyboard = [UIStoryboard storyboardWithName:@"Main" bundle:nil];
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:windowScene];
    window.rootViewController = [storyboard instantiateInitialViewController];
    self.window = window;
    [window makeKeyAndVisible];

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

    // Call the below method to send deep link to Adjust backend
    [Adjust processDeeplink:[[ADJDeeplink alloc] initWithDeeplink:url]];
}

- (void)scene:(UIScene *)scene continueUserActivity:(NSUserActivity *)userActivity {
    if ([userActivity.activityType isEqualToString:NSUserActivityTypeBrowsingWeb]) {
        NSLog(@"Universal link opened an app: %@", userActivity.webpageURL);
        // Pass deep link to Adjust in order to potentially reattribute user.
        [Adjust processDeeplink:[[ADJDeeplink alloc] initWithDeeplink:userActivity.webpageURL]];
    }
}

- (void)sceneDidBecomeActive:(UIScene *)scene {
    // Show ATT dialog.
    dispatch_async(dispatch_get_main_queue(), ^{
        [Adjust requestAppTrackingAuthorizationWithCompletionHandler:^(NSUInteger status) {
            // Process user's response.
        }];
    });
}

@end
