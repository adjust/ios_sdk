//
//  SceneDelegate.m
//  AdjustTestApp
//
//  Created by Aditi Agrawal on 02.10.26.
//  Copyright © 2026 adjust. All rights reserved.
//

#import "SceneDelegate.h"
#import <AdjustSdk/AdjustSdk.h>

@implementation SceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    if (![scene isKindOfClass:[UIWindowScene class]]) {
        return;
    }
    UIStoryboard *storyboard = [UIStoryboard storyboardWithName:@"Main" bundle:nil];
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    window.rootViewController = [storyboard instantiateInitialViewController];
    self.window = window;
    [window makeKeyAndVisible];

    if (connectionOptions.URLContexts.count > 0) {
        [self scene:scene openURLContexts:connectionOptions.URLContexts];
    }
}

- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)URLContexts {
    NSURL *url = URLContexts.anyObject.URL;
    if (url == nil) {
        return;
    }
    [Adjust processDeeplink:[[ADJDeeplink alloc] initWithDeeplink:url]];
}

@end

