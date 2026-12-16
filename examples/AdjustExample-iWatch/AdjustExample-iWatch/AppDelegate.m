//
//  AppDelegate.m
//  AdjustExample-iWatch
//
//  Created by Uglješa Erceg (@uerceg) on 6th April 2016
//  Copyright © 2016-Present Adjust GmbH. All rights reserved.
//

#import "AppDelegate.h"
#import "AdjustLoggingHelper.h"
#import "AdjustTrackingHelper.h"
#import <WatchConnectivity/WatchConnectivity.h>

@interface AppDelegate () <WCSessionDelegate>

@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    [[AdjustTrackingHelper sharedInstance] initialize:self];
    [[AdjustLoggingHelper sharedInstance] logText:@"Method ""didFinishLaunchingWithOptions"" finished!"];
    
    if ([WCSession isSupported]) {
        WCSession *session = [WCSession defaultSession];
        session.delegate = self;
        [session activateSession];
    }
    
    return YES;
}

- (void)adjustAttributionChanged:(ADJAttribution *)attribution {
    NSLog(@"adjust attribution %@", attribution);
}

- (void)session:(WCSession *)session activationDidCompleteWithState:(WCSessionActivationState)activationState error:(nullable NSError *)error {
    if (error != nil) {
        NSLog(@"WCSession activation failed with error: %@", error);
    } else {
        NSLog(@"WCSession activated with state: %ld", (long)activationState);
    }
}

- (void)sessionDidBecomeInactive:(WCSession *)session {
}

- (void)sessionDidDeactivate:(WCSession *)session {
    // Re-activate the session on the new Apple Watch after switching watches.
    [session activateSession];
}

- (void)session:(WCSession *)session didReceiveMessage:(NSDictionary<NSString *,id> *)message replyHandler:(void (^)(NSDictionary<NSString *,id> * _Nonnull))replyHandler {
    if ([[message objectForKey:@"request"] isEqualToString:@"event_simple"]) {
        NSLog(@"Received request from Apple Watch to track simple event.");
        
        [[AdjustTrackingHelper sharedInstance] trackSimpleEvent];
        
        NSDictionary *response = @{@"response" : @"ack"};
        replyHandler(response);
        
        [[AdjustLoggingHelper sharedInstance] logText:@"Simple event tracked!"];
    } else if ([[message objectForKey:@"request"] isEqualToString:@"event_revenue"]) {
        NSLog(@"Received request from Apple Watch to track revenue event.");
        
        [[AdjustTrackingHelper sharedInstance] trackRevenueEvent];
        
        NSDictionary *response = @{@"response" : @"ack"};
        replyHandler(response);
        
        [[AdjustLoggingHelper sharedInstance] logText:@"Revenue event tracked!"];
    } else if ([[message objectForKey:@"request"] isEqualToString:@"event_callback"]) {
        NSLog(@"Received request from Apple Watch to track simple event.");
        
        [[AdjustTrackingHelper sharedInstance] trackCallbackEvent];
        
        NSDictionary *response = @{@"response" : @"ack"};
        replyHandler(response);
        
        [[AdjustLoggingHelper sharedInstance] logText:@"Callback event tracked!"];
    } else if ([[message objectForKey:@"request"] isEqualToString:@"event_partner"]) {
        NSLog(@"Received request from Apple Watch to track simple event.");
        
        [[AdjustTrackingHelper sharedInstance] trackPartnerEvent];
        
        NSDictionary *response = @{@"response" : @"ack"};
        replyHandler(response);
        
        [[AdjustLoggingHelper sharedInstance] logText:@"Partner event tracked!"];
    }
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
