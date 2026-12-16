//
//  SceneDelegate.m
//  AdjustExample-tvOS
//
//  Created by Aditi Agrawal on 15.09.26.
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

    if (connectionOptions.URLContexts.count > 0) {
        [self scene:scene openURLContexts:connectionOptions.URLContexts];
    }
}

- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)URLContexts {
    NSURL *url = URLContexts.anyObject.URL;
 
    NSLog(@"Scheme based deep link opened an app: %@", url);

    // Call the below method to send deep link to Adjust backend
    [Adjust processDeeplink:[[ADJDeeplink alloc] initWithDeeplink:url]];
}

- (void)scene:(UIScene *)scene continueUserActivity:(NSUserActivity *)userActivity {
    if ([userActivity.activityType isEqualToString:NSUserActivityTypeBrowsingWeb]) {
        NSLog(@"continueUserActivity method called with URL: %@", userActivity.webpageURL);
        [Adjust convertUniversalLink:userActivity.webpageURL withScheme:@"adjustExample"];
        [Adjust processDeeplink:[[ADJDeeplink alloc] initWithDeeplink:userActivity.webpageURL]];
    }
}

@end
