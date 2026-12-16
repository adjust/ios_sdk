//
//  main.m
//  AdjustExample-iWatch WatchKit App
//
//  Created by Aditi Agrawal on 14.09.26.
//  Copyright © 2026 Adjust GmbH. All rights reserved.
//

#import <WatchKit/WatchKit.h>
#import "ExtensionDelegate.h"

int main(int argc, char * argv[]) {
    @autoreleasepool {
        return WKApplicationMain(argc, argv, NSStringFromClass([ExtensionDelegate class]));
    }
}
