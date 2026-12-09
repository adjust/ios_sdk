//
//  ADJActivityHandler.m
//  Adjust
//
//  Created by Christian Wellenbrock on 2013-07-01.
//  Copyright (c) 2013 adjust GmbH. All rights reserved.
//

#import <UIKit/UIKit.h>

#import "ADJActivityPackage.h"
#import "ADJActivityHandler.h"
#import "ADJPackageBuilder.h"
#import "ADJPackageHandler.h"
#import "ADJLogger.h"
#import "ADJTimerCycle.h"
#import "ADJTimerOnce.h"
#import "ADJUtil.h"
#import "ADJAdjustFactory.h"
#import "ADJAttributionHandler.h"
#import "ADJAdditions.h"
#import "ADJSdkClickHandler.h"
#import "ADJUserDefaults.h"
#import "ADJUrlStrategy.h"
#import "ADJSKAdNetwork.h"
#import "ADJPurchaseVerificationHandler.h"
#import "ADJPurchaseVerificationResult.h"
#import "ADJAdRevenue.h"
#import "ADJAppStorePurchase.h"
#import "ADJAppStoreSubscription.h"
#import "ADJDeeplink.h"
#import <stdatomic.h>
#import <stdbool.h>
#import "ADJOdmManager.h"
#import "ADJEventMetadata.h"
#import "ADJRemoteTrigger.h"

NSString * const ADJClickSourceAdServices = @"apple_ads";
NSString * const ADJClickSourceDeepLink = @"deeplink";
NSString * const ADJClickSourceLinkMe = @"linkme";
NSString * const ADJClickSourceGoogleOdm = @"google_odm";

typedef void (^activityHandlerBlockI)(ADJActivityHandler * activityHandler);

static NSString   * const kActivityStateFilename                = @"AdjustIoActivityState";
static NSString   * const kAttributionFilename                  = @"AdjustIoAttribution";
static NSString   * const kEventMetadataFilename                = @"AdjustEventMetadata";
static NSString   * const kGlobalCallbackParametersFilename     = @"AdjustSessionCallbackParameters";
static NSString   * const kGlobalPartnerParametersFilename      = @"AdjustSessionPartnerParameters";
static NSString   * const kAdjustPrefix                         = @"adjust_";
static const char * const kInternalQueueName                    = "io.adjust.ActivityQueue";
static const void * const kInternalQueueKey                     = &kInternalQueueKey;
static const char * const kWaitingForAttQueueName               = "io.adjust.WaitingForAttQueue";
static NSString   * const kForegroundTimerName                  = @"Foreground timer";
static NSString   * const kBackgroundTimerName                  = @"Background timer";
static NSString   * const kSkanConversionValueResponseKey       = @"skadn_conv_value";
static NSString   * const kSkanCoarseValueResponseKey           = @"skadn_coarse_value";
static NSString   * const kSkanLockWindowResponseKey            = @"skadn_lock_window";

static NSTimeInterval kForegroundTimerInterval;
static NSTimeInterval kForegroundTimerStart;
static NSTimeInterval kBackgroundTimerInterval;
static double kSessionInterval;
static double kSubSessionInterval;
static const int kAdServicesdRetriesCount = 1;
const NSUInteger kWaitingForAttStatusLimitSeconds = 360;

// SKAN constants
const NSInteger kSkanRegisterConversionValue = 0;
static NSString * const kSkanRegisterCoarseValue = @"low";
const BOOL kSkanRegisterLockWindow = NO;

@implementation ADJInternalState

- (BOOL)isEnabled { return self.enabled; }
- (BOOL)isDisabled { return !self.enabled; }
- (BOOL)isOffline { return self.offline; }
- (BOOL)isOnline { return !self.offline; }
- (BOOL)isInBackground { return self.background; }
- (BOOL)isInForeground { return !self.background; }
- (BOOL)itHasToUpdatePackagesAttData { return self.updatePackagesAttData; }
- (BOOL)isFirstLaunch { return self.firstLaunch; }
- (BOOL)hasSessionResponseNotBeenProcessed { return !self.sessionResponseProcessed; }
- (BOOL)isWaitingForAttStatus { return self.waitingForAttStatus;}

@end

@implementation ADJSavedPreLaunch

- (id)init {
    self = [super init];
    if (self) {
        // online by default
        self.offline = NO;

        self.preLaunchActionsArray = [[NSMutableArray alloc] init];
        self.cachedAttributionReadCallbacksArray = [[NSMutableArray alloc] init];
        self.cachedAdidReadCallbacksArray = [[NSMutableArray alloc] init];
        self.cachedAttributionTimeoutCallbacksArray = [[NSMutableArray alloc] init];
        self.cachedAdidTimeoutCallbacksArray = [[NSMutableArray alloc] init];
        self.cachedThirdPartySharingTimeoutCallbacksArray = [[NSMutableArray alloc] init];

    }
    return self;
}

@end

#pragma mark -
@interface ADJActivityHandler()

@property (nonatomic, strong) dispatch_queue_t internalQueue;
@property (nonatomic, strong) ADJPackageHandler *packageHandler;
@property (nonatomic, strong) ADJAttributionHandler *attributionHandler;
@property (nonatomic, strong) ADJSdkClickHandler *sdkClickHandler;
@property (nonatomic, strong) ADJPurchaseVerificationHandler *purchaseVerificationHandler;
@property (nonatomic, strong) ADJActivityState *activityState;
@property (nonatomic, strong) ADJEventMetadata *eventsMetadata;
@property (nonatomic, strong) ADJTimerCycle *foregroundTimer;
@property (nonatomic, strong) ADJTimerOnce *backgroundTimer;
@property (nonatomic, strong) ADJInternalState *internalState;
@property (nonatomic, strong) ADJPackageParams *packageParams;
@property (nonatomic, strong) ADJGlobalParameters *globalParameters;
@property (nonatomic, strong) ADJFirstSessionDelayManager *firstSessionDelayManager;
@property (nonatomic, strong) NSMutableArray<activityHandlerBlockI> *cachedAdjustThirdPartySharingArray;
@property (nonatomic, copy) activityHandlerBlockI _Nullable cachedLastMeasurementConsentAction;


// weak for object that Activity Handler does not "own"
@property (nonatomic, weak) id<ADJLogger> logger;
@property (nonatomic, weak) NSObject<AdjustDelegate> *adjustDelegate;
// copy for objects shared with the user
@property (nonatomic, copy) ADJConfig *adjustConfig;
@property (nonatomic, weak) ADJSavedPreLaunch *savedPreLaunch;
@property (nonatomic, copy) NSString* basePath;
@property (nonatomic, copy) NSString* gdprPath;
@property (nonatomic, copy) NSString* subscriptionPath;
@property (nonatomic, copy) NSString* purchaseVerificationPath;
@property (nonatomic, copy) ADJResolvedDeeplinkBlock cachedDeeplinkResolutionCallback;
@property (nonatomic, copy) ADJAttribution *attribution;
@property (nonatomic, copy) ADJThirdPartySharingResult *thirdPartySharingResult;
@property (nonatomic, strong) ADJOdmManager *odmManager;

- (void)prepareDeeplinkI:(ADJActivityHandler *_Nullable)selfI
            deeplink:(NSURL *_Nullable)deeplink NS_EXTENSION_UNAVAILABLE_IOS("");
- (BOOL)isInternalQueue;
- (ADJActivityState *_Nullable)activityStateCopy;
- (ADJGlobalParameters *_Nullable)globalParametersCopy;
- (ADJPackageParams *_Nullable)packageParamsCopy;
- (ADJConfig *_Nullable)adjustConfigCopy;
- (void)updateActivityStateWithBlock:(void (^_Nonnull)(ADJActivityState * _Nonnull activityState))block;

@end

#pragma mark -
@implementation ADJTimeoutCallback

- (instancetype)initWithAttributionCallback:(ADJAttributionGetterBlock)attributionCallback
                                  timeoutMs:(NSInteger)timeoutMs {
    self = [super init];
    if (self) {
        _attributionCallback = attributionCallback;
        _adidCallback = nil;
        _thirdPartySharingCallback = nil;
        _timeoutMs = timeoutMs;
        _timeoutBlock = nil;
    }
    return self;
}

- (instancetype)initWithAdidCallback:(ADJAdidGetterBlock)adidCallback
                           timeoutMs:(NSInteger)timeoutMs {
    self = [super init];
    if (self) {
        _attributionCallback = nil;
        _adidCallback = adidCallback;
        _thirdPartySharingCallback = nil;
        _timeoutMs = timeoutMs;
        _timeoutBlock = nil;
    }
    return self;
}

- (instancetype)initWithThirdPartySharingCallback:(ADJThirdPartySharingGetterBlock)thirdPartySharingCallback
                                        timeoutMs:(NSInteger)timeoutMs {
    self = [super init];
    if (self) {
        _attributionCallback = nil;
        _adidCallback = nil;
        _thirdPartySharingCallback = thirdPartySharingCallback;
        _timeoutMs = timeoutMs;
        _timeoutBlock = nil;
    }
    return self;
}

@end

@implementation ADJActivityHandler

@synthesize trackingStatusManager = _trackingStatusManager;
@synthesize adServicesManager = _adServicesManager;

- (id)initWithConfig:(ADJConfig *_Nullable)adjustConfig
      savedPreLaunch:(ADJSavedPreLaunch * _Nullable)savedPreLaunch
      deeplinkResolutionCallback:(ADJResolvedDeeplinkBlock _Nullable)deepLinkResolutionCallback
{
    self = [super init];
    if (self == nil) return nil;

    if (adjustConfig == nil) {
        [ADJAdjustFactory.logger error:@"AdjustConfig missing"];
        return nil;
    }

    if (![adjustConfig isValid]) {
        [ADJAdjustFactory.logger error:@"AdjustConfig not initialized correctly"];
        return nil;
    }
    
    // check if ASA and IDFA/IDFV tracking were disabled by config and warn just in case
    if (adjustConfig.isIdfaReadingEnabled == NO) {
        [ADJAdjustFactory.logger warn:@"IDFA reading has been disabled"];
    }
    if (adjustConfig.isIdfvReadingEnabled == NO) {
        [ADJAdjustFactory.logger warn:@"IDFV reading has been disabled"];
    }
    if (adjustConfig.isAdServicesEnabled == NO) {
        [ADJAdjustFactory.logger warn:@"AdServices info reading has been disabled"];
    }

    // check if ATT consent delay has been configured
    if (adjustConfig.attConsentWaitingInterval > 0) {
        if (adjustConfig.isFirstSessionDelayEnabled) {
            [ADJAdjustFactory.logger info:
             @"Configured ATT consent waiting interval ignored becase first session delay has been configured"];
        } else {
            [ADJAdjustFactory.logger info:@"ATT consent waiting interval has been configured to %d",
             adjustConfig.attConsentWaitingInterval];
        }
    }

    if (adjustConfig.isAppTrackingTransparencyUsageEnabled == NO) {
        [ADJAdjustFactory.logger warn:@"App Tracking Transparency framework usage has been disabled"];
    }

    self.adjustConfig = [adjustConfig copy];
    self.savedPreLaunch = savedPreLaunch;
    self.adjustDelegate = adjustConfig.delegate;
    self.cachedDeeplinkResolutionCallback = deepLinkResolutionCallback;

    // init logger to be available everywhere
    self.logger = ADJAdjustFactory.logger;

    [self.logger lockLogLevel];

    // inject app token be available in activity state
    [ADJActivityState saveAppToken:self.adjustConfig.appToken];
    [ADJActivityState setEventDeduplicationIdsArraySize:self.adjustConfig.eventDeduplicationIdsMaxSize];

    // read files to have sync values available
    [self readAttribution];
    [self readThirdPartySharingResult];
    [self readActivityState];
    [self readEventsMetadata];

    // register SKAdNetwork attribution if we haven't already
    if (self.adjustConfig.isSkanAttributionEnabled) {
        NSNumber *numConversionValue = [NSNumber numberWithInteger:kSkanRegisterConversionValue];
        NSNumber *numLockWindow = [NSNumber numberWithBool:kSkanRegisterLockWindow];

        [[ADJSKAdNetwork getInstance] registerWithConversionValue:numConversionValue
                                                      coarseValue:kSkanRegisterCoarseValue
                                                       lockWindow:numLockWindow
                                            withCompletionHandler:^(NSDictionary * _Nonnull result) {
            [self invokeClientSkanUpdateCallbackWithResult:result];
        }];
    }

    self.odmManager = [[ADJOdmManager alloc] initIfPluginAvailbleAndFetchOdmData];
    if (self.odmManager != nil) {
        [ADJAdjustFactory.logger info:@"GoogleAdsOnDeviceConversion has been enabled"];
    }

    self.internalState = [[ADJInternalState alloc] init];
    self.internalState.externalUserId = [ADJUserDefaults getExternalUserId];

    if (savedPreLaunch.enabled != nil) {
        BOOL newEnabled = [savedPreLaunch.enabled boolValue];
        [savedPreLaunch.preLaunchActionsArray addObject:^(ADJActivityHandler * activityHandler){
            [activityHandler setEnabledI:activityHandler enabled:newEnabled];
        }];
    }

    // check if SDK is enabled/disabled
    self.internalState.enabled = savedPreLaunch.enabled != nil ? [savedPreLaunch.enabled boolValue] : YES;
    // reads offline mode from pre launch
    self.internalState.offline = savedPreLaunch.offline;
    // in the background by default
    self.internalState.background = YES;
    // does not need to update packages by default
    if (self.activityState == nil) {
        self.internalState.updatePackagesAttData = NO;
    } else {
        self.internalState.updatePackagesAttData = self.activityState.updatePackagesAttData;
    }
    if (self.activityState == nil) {
        self.internalState.firstLaunch = YES;
    } else {
        self.internalState.firstLaunch = NO;
    }
    // does not have the session response by default
    self.internalState.sessionResponseProcessed = NO;

    self.trackingStatusManager = [[ADJTrackingStatusManager alloc] initWithActivityHandler:self];
    self.adServicesManager = [[ADJAdServicesManager alloc] initWithActivityHandler:self];

    self.internalQueue = dispatch_queue_create(kInternalQueueName, DISPATCH_QUEUE_SERIAL);
    dispatch_queue_set_specific(self.internalQueue, kInternalQueueKey, (void *)kInternalQueueKey, NULL);

    self.firstSessionDelayManager =
        [[ADJFirstSessionDelayManager alloc] initWithActivityHandler:self];

    [self.firstSessionDelayManager delayOrInitWithBlock:
     ^(ADJActivityHandler * _Nonnull selfI, BOOL isInactive) {
        [selfI initI:selfI isInactive:isInactive];
    }];

    [self addNotificationObserver];

    return self;
}

- (BOOL)isInternalQueue {
    return dispatch_get_specific(kInternalQueueKey) == kInternalQueueKey;
}

- (ADJActivityState *)activityStateCopy {
    if (self.activityState == nil) {
        return nil;
    }
    if (self.internalQueue == nil || [self isInternalQueue]) {
        return [self.activityState deepCopy];
    }

    __block ADJActivityState *snapshot = nil;
    dispatch_sync(self.internalQueue, ^{
        if (self.activityState != nil) {
            snapshot = [self.activityState deepCopy];
        }
    });
    return snapshot;
}

- (ADJGlobalParameters *)globalParametersCopy {
    if (self.globalParameters == nil) {
        return nil;
    }
    if (self.internalQueue == nil || [self isInternalQueue]) {
        return [self.globalParameters deepCopy];
    }

    __block ADJGlobalParameters *snapshot = nil;
    dispatch_sync(self.internalQueue, ^{
        if (self.globalParameters != nil) {
            snapshot = [self.globalParameters deepCopy];
        }
    });
    return snapshot;
}

- (ADJPackageParams *)packageParamsCopy {
    if (self.packageParams == nil) {
        return nil;
    }
    if (self.internalQueue == nil || [self isInternalQueue]) {
        return [self.packageParams copy];
    }

    __block ADJPackageParams *snapshot = nil;
    dispatch_sync(self.internalQueue, ^{
        if (self.packageParams != nil) {
            snapshot = [self.packageParams copy];
        }
    });
    return snapshot;
}

- (ADJPackageParams *)packageParamsForIdfaCache {
    if (self.packageParams == nil) {
        return nil;
    }
    if (self.internalQueue == nil || [self isInternalQueue]) {
        return self.packageParams;
    }

    __block ADJPackageParams *params = nil;
    dispatch_sync(self.internalQueue, ^{
        params = self.packageParams;
    });
    return params;
}

- (ADJConfig *)adjustConfigCopy {
    if (self.adjustConfig == nil) {
        return nil;
    }
    if (self.internalQueue == nil || [self isInternalQueue]) {
        return [self.adjustConfig copy];
    }

    __block ADJConfig *snapshot = nil;
    dispatch_sync(self.internalQueue, ^{
        if (self.adjustConfig != nil) {
            snapshot = [self.adjustConfig copy];
        }
    });
    return snapshot;
}

- (void)updateActivityStateWithBlock:(void (^)(ADJActivityState *activityState))block {
    if (block == nil) {
        return;
    }
    if (self.internalQueue == nil || [self isInternalQueue]) {
        if (self.activityState != nil) {
            block(self.activityState);
        }
        return;
    }

    dispatch_sync(self.internalQueue, ^{
        if (self.activityState != nil) {
            block(self.activityState);
        }
    });
}

- (void)applicationDidBecomeActive {
    @synchronized ([Adjust class]) {
        [self.firstSessionDelayManager processApiAction:@"application became active"
                                            isPreLaunch:NO
                                              withBlock:^(ADJActivityHandler * selfI) {
            [selfI handleAppForegroundI:selfI];
        }];
    }
}

- (void)applicationWillResignActive {
    @synchronized ([Adjust class]) {
        [self.firstSessionDelayManager processApiAction:@"application became inactive"
                                            isPreLaunch:NO
                                              withBlock:^(ADJActivityHandler * selfI) {
            [selfI handleAppBackgroundI:selfI];
        }];
    }
}

- (void)trackEvent:(ADJEvent *)event {
    ADJEvent *eventSnapshot = [event copy];
    [self.firstSessionDelayManager processApiAction:@"track event"
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        // track event called before app started
        if (selfI.activityState == nil) {
            [selfI startI:selfI];
        }
        [selfI eventI:selfI event:eventSnapshot];
    }];
}

- (void)finishedTracking:(ADJResponseData *)responseData {
    [self checkConversionValue:responseData];

    // process remote triggers from any response
    [self processRemoteTriggers:responseData];

    // redirect session responses to attribution handler to check for attribution information
    if ([responseData isKindOfClass:[ADJSessionResponseData class]]) {
        [self.attributionHandler checkSessionResponse:(ADJSessionResponseData*)responseData];
        return;
    }

    // check if it's a sdk click response
    if ([responseData isKindOfClass:[ADJSdkClickResponseData class]]) {
        // redirect sdk_click responses to attribution handler to check for attribution information
        [self.attributionHandler checkSdkClickResponse:(ADJSdkClickResponseData*)responseData];

        // Update Google Odm Info processing state
        [self updateGoogleOdmInfoProcessedState:responseData];
        return;
    }

    // check if it's an event response
    if ([responseData isKindOfClass:[ADJEventResponseData class]]) {
        [self launchEventResponseTasks:(ADJEventResponseData*)responseData];
        return;
    }

    // check if it's a third party sharing response
    if ([responseData isKindOfClass:[ADJThirdPartySharingResponseData class]]) {
        [self launchThirdPartySharingResponseTasks:(ADJThirdPartySharingResponseData *)responseData];
        return;
    }

    // check if it's a purchase verification response
    if ([responseData isKindOfClass:[ADJPurchaseVerificationResponseData class]]) {
        [self launchPurchaseVerificationResponseTasks:(ADJPurchaseVerificationResponseData *)responseData];
        return;
    }
}

- (void)launchEventResponseTasks:(ADJEventResponseData *)eventResponseData {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
                         [selfI launchEventResponseTasksI:selfI eventResponseData:eventResponseData];
                     }];
}

- (void)launchSessionResponseTasks:(ADJSessionResponseData *)sessionResponseData {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
                         [selfI launchSessionResponseTasksI:selfI sessionResponseData:sessionResponseData];
                     }];
}

- (void)launchSdkClickResponseTasks:(ADJSdkClickResponseData *)sdkClickResponseData {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
                         [selfI launchSdkClickResponseTasksI:selfI sdkClickResponseData:sdkClickResponseData];
                     }];
}

- (void)launchAttributionResponseTasks:(ADJAttributionResponseData *)attributionResponseData {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
                         [selfI launchAttributionResponseTasksI:selfI attributionResponseData:attributionResponseData];
                     }];
}

- (void)launchThirdPartySharingResponseTasks:(ADJThirdPartySharingResponseData *)thirdPartySharingResponseData {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
                         [selfI launchThirdPartySharingResponseTasksI:selfI
                                          thirdPartySharingResponseData:thirdPartySharingResponseData];
                     }];
}

- (void)launchPurchaseVerificationResponseTasks:(ADJPurchaseVerificationResponseData *)purchaseVerificationResponseData {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
                         [selfI launchPurchaseVerificationResponseTasksI:selfI
                                        purchaseVerificationResponseData:purchaseVerificationResponseData];
                     }];
}

- (void)setEnabled:(BOOL)enabled {
    [self.firstSessionDelayManager processApiAction:(enabled ? @"enable SDK" : @"disable SDK")
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI setEnabledI:selfI enabled:enabled];
    }];
}

- (void)setOfflineMode:(BOOL)offline {
    [self.firstSessionDelayManager processApiAction:(offline ?
                                                     @"put SDK to offline mode" :
                                                     @"put SDK back to online mode")
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI setOfflineModeI:selfI offline:offline];
    }];
}

- (void)isEnabledWithCompletionHandler:(nonnull ADJIsEnabledGetterBlock)completion {
    [self.firstSessionDelayManager processApiAction:@"is SDK enabled"
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI isEnabledI:selfI withCompletionHandler:completion];
    }];
}

- (BOOL)isGdprForgotten {
    return [self isGdprForgottenI:self];
}

- (void)processDeeplink:(ADJDeeplink *)deeplink withClickTime:(NSDate *)clickTime {
    ADJDeeplink *deeplinkSnapshot = [deeplink copy];
    NSDate *clickTimeSnapshot = [clickTime copy];
    [self.firstSessionDelayManager processApiAction:@"process deeplink"
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI processDeeplinkI:selfI deeplink:deeplinkSnapshot clickTime:clickTimeSnapshot];
    }];
}

- (void)processAndResolveDeeplink:(ADJDeeplink * _Nullable)deeplink
                        clickTime:(NSDate * _Nullable)clickTime
            withCompletionHandler:(ADJResolvedDeeplinkBlock _Nullable)completion {
    ADJDeeplink *deeplinkSnapshot = [deeplink copy];
    NSDate *clickTimeSnapshot = [clickTime copy];
    [self.firstSessionDelayManager processApiAction:@"process and resolve deeplink"
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        selfI.cachedDeeplinkResolutionCallback = completion;
        [selfI processDeeplinkI:selfI
                       deeplink:deeplinkSnapshot
                      clickTime:clickTimeSnapshot];
    }];
}

- (void)setPushTokenData:(NSData *)pushTokenData {
    NSData *pushTokenDataSnapshot = [pushTokenData copy];
    [self.firstSessionDelayManager processApiAction:@"set push token"
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI setPushTokenI:selfI pushTokenData:pushTokenDataSnapshot];
    }];
}

- (void)setPushTokenString:(NSString *)pushTokenString {
    NSString *pushTokenStringSnapshot = [pushTokenString copy];
    [self.firstSessionDelayManager processApiAction:@"set push token"
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI setPushTokenI:selfI pushTokenString:pushTokenStringSnapshot];
    }];
}

- (void)setGdprForgetMe {
    [self.firstSessionDelayManager processApiAction:@"GDPR forget device"
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI setGdprForgetMeI:selfI];
    }];
}

- (void)setTrackingStateOptedOut {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
                         [selfI setTrackingStateOptedOutI:selfI];
                     }];
}


- (void)forceRecheckAdServicesAttribution {
    [self.adServicesManager forceRecheckAdServicesAttribution];
}

- (void)sendAdServicesClickPackageI:(ADJActivityHandler *)selfI
                              token:(NSString *)token
                    errorCodeNumber:(NSNumber *)errorCodeNumber {

    if (![selfI isEnabledI:selfI]) {
        return;
    }

    if (ADJAdjustFactory.adServicesFrameworkEnabled == NO) {
        [self.logger verbose:@"Sending AdServices attribution to server suppressed."];
        return;
    }

    double now = [NSDate.date timeIntervalSince1970];
    if (selfI.activityState != nil) {
        double lastInterval = now - selfI.activityState.lastActivity;
        selfI.activityState.lastInterval = lastInterval;
    }
    ADJPackageBuilder *clickBuilder =
    [[ADJPackageBuilder alloc] initWithPackageParams:selfI.packageParams
                                       activityState:selfI.activityState
                                              config:selfI.adjustConfig
                                    globalParameters:selfI.globalParameters
                               trackingStatusManager:selfI.trackingStatusManager
                            firstSessionDelayManager:selfI.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:selfI.isOdmEnabled
                    remoteTriggerCallbackImplemented:[selfI.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    clickBuilder.internalState = selfI.internalState;

    ADJActivityPackage *clickPackage =
    [clickBuilder buildClickPackage:ADJClickSourceAdServices
                              token:token
                    errorCodeNumber:errorCodeNumber];
    [selfI.sdkClickHandler sendSdkClick:clickPackage];
}

- (void)sendGoogleOdmInfo:(NSString *)odmInfo
                    error:(NSError *)error {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
        [selfI sendGoogleOdmInfoI:selfI
                          odmInfo:odmInfo
                            error:error];
    }];
}

- (void)setAskingAttribution:(BOOL)askingAttribution {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
                         [selfI setAskingAttributionI:selfI
                                   askingAttribution:askingAttribution];
                     }];
}

- (void)foregroundTimerFired {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
                         [selfI foregroundTimerFiredI:selfI];
                     }];
}

- (void)backgroundTimerFired {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
                         [selfI backgroundTimerFiredI:selfI];
                     }];
}

- (void)resumeActivityFromWaitingForAttStatus {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
        [selfI resumeActivityFromWaitingForAttStatusI:selfI];
    }];
}

- (void)addGlobalCallbackParameter:(NSString *)param
                            forKey:(NSString *)key {
    NSString *paramSnapshot = [param copy];
    NSString *keySnapshot = [key copy];
    [self.firstSessionDelayManager processApiAction:@"add global callback parameter"
                                        isPreLaunch:YES
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI addGlobalCallbackParameterI:selfI param:paramSnapshot forKey:keySnapshot];
    }];
}

- (void)addGlobalPartnerParameter:(NSString *)param
                           forKey:(NSString *)key {
    NSString *paramSnapshot = [param copy];
    NSString *keySnapshot = [key copy];
    [self.firstSessionDelayManager processApiAction:@"add global partner parameter"
                                        isPreLaunch:YES
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI addGlobalPartnerParameterI:selfI param:paramSnapshot forKey:keySnapshot];
    }];
}

- (void)removeGlobalCallbackParameterForKey:(NSString *)key {
    NSString *keySnapshot = [key copy];
    [self.firstSessionDelayManager processApiAction:@"remove global callback parameter"
                                        isPreLaunch:YES
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI removeGlobalCallbackParameterI:selfI forKey:keySnapshot];
    }];
}

- (void)removeGlobalPartnerParameterForKey:(NSString *)key {
    NSString *keySnapshot = [key copy];
    [self.firstSessionDelayManager processApiAction:@"remove global partner parameter"
                                        isPreLaunch:YES
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI removeGlobalPartnerParameterI:selfI forKey:keySnapshot];
    }];
}

- (void)removeGlobalCallbackParameters {
    [self.firstSessionDelayManager processApiAction:@"remove global callback parameters"
                                        isPreLaunch:YES
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI removeGlobalCallbackParametersI:selfI];
    }];
}

- (void)removeGlobalPartnerParameters {
    [self.firstSessionDelayManager processApiAction:@"remove global partner parameters"
                                        isPreLaunch:YES
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI removeGlobalPartnerParametersI:selfI];
    }];
}

- (void)setExternalUserId:(NSString *)externalUserId {
    NSString *externalUserIdSnapshot = [externalUserId copy];
    [self.firstSessionDelayManager processApiAction:@"set external user id"
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI setExternalUserIdI:selfI externalUserId:externalUserIdSnapshot];
    }];
}

- (void)removeExternalUserId {
    [self.firstSessionDelayManager processApiAction:@"remove external user id"
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI removeExternalUserIdI:selfI];
    }];
}

- (void)trackAppStoreSubscription:(ADJAppStoreSubscription *)subscription {
    ADJAppStoreSubscription *subscriptionSnapshot = [subscription copy];
    [self.firstSessionDelayManager processApiAction:@"track app store subscription"
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI trackAppStoreSubscriptionI:selfI subscription:subscriptionSnapshot];
    }];
}

- (void)trackThirdPartySharing:(nonnull ADJThirdPartySharing *)thirdPartySharing
                externalUserId:(nullable NSString *)externalUserId {
    ADJThirdPartySharing *thirdPartySharingSnapshot = [thirdPartySharing copy];
    [self.firstSessionDelayManager processApiAction:@"track third party sharing"
                                        isPreLaunch:YES
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI tryTrackThirdPartySharingI:thirdPartySharingSnapshot
                           externalUserId:externalUserId];
    }];
}

- (void)trackMeasurementConsent:(BOOL)enabled
                 externalUserId:(nullable NSString *)externalUserId {
    [self.firstSessionDelayManager processApiAction:@"track measurement consent"
                                        isPreLaunch:YES
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI tryTrackMeasurementConsentI:enabled
                            externalUserId:externalUserId];
    }];
}

- (void)trackAdRevenue:(ADJAdRevenue *)adRevenue {
    ADJAdRevenue *adRevenueSnapshot = [adRevenue copy];
    [self.firstSessionDelayManager processApiAction:@"track ad revenue"
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI trackAdRevenueI:selfI adRevenue:adRevenueSnapshot];
    }];
}

- (void)verifyAppStorePurchase:(nonnull ADJAppStorePurchase *)purchase
         withCompletionHandler:(nonnull ADJVerificationResultBlock)completion {
    ADJAppStorePurchase *purchaseSnapshot = [purchase copy];
    [self.firstSessionDelayManager processApiAction:@"verify app store purchase"
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI verifyAppStorePurchaseI:selfI purchase:purchaseSnapshot withCompletionHandler:completion];
    }];
}

- (void)attributionWithCompletionHandler:(nonnull ADJAttributionGetterBlock)completion {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
        if (selfI.attribution != nil) {
            ADJAttribution *attributionSnapshot = [selfI.attribution copy];
            [ADJUtil launchInMainThread:^{
                completion(attributionSnapshot);
            }];
        } else {
            // we don't have to sync the access to this array - once ActivityHandler is created, this array
            // is accessed from the internal queue only.
            [selfI.savedPreLaunch.cachedAttributionReadCallbacksArray addObject:completion];
        }
    }];
}

- (void)attributionWithTimeoutCallback:(nonnull ADJTimeoutCallback *)timeoutCallback {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
        if (selfI.attribution != nil) {
            ADJAttribution *attributionSnapshot = [selfI.attribution copy];
            [ADJUtil launchInMainThread:^{
                // calling cllback block (client's completion handler) immediately.
                // attributionCallback should be nonnull here.
                timeoutCallback.attributionCallback(attributionSnapshot);
                timeoutCallback.attributionCallback = nil;
                timeoutCallback.timeoutBlock = nil;
            }];
        } else {
            // we should sync the addObject call below, because this array is accessed and altered
            // from ActivityHandler's internal queue and from the main queue (where timeout block is scheduled to run).
            @synchronized (selfI.savedPreLaunch.cachedAttributionTimeoutCallbacksArray) {
                [selfI.savedPreLaunch.cachedAttributionTimeoutCallbacksArray addObject:timeoutCallback];
            }
            // dispatch callback's timeout block
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeoutCallback.timeoutMs * NSEC_PER_MSEC)),
                           dispatch_get_main_queue(),
                           timeoutCallback.timeoutBlock);
        }
    }];
}

- (void)adidWithCompletionHandler:(nonnull ADJAdidGetterBlock)completion {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
        NSString *adid = (selfI.activityState == nil) ? nil : selfI.activityState.adid;
        if (adid != nil) {
            [ADJUtil launchInMainThread:^{
                completion(adid);
            }];
        } else {
            // we don't have to sync the access to this array - once ActivityHandler is created, this array
            // is accessed from the internal queue only.
            [selfI.savedPreLaunch.cachedAdidReadCallbacksArray addObject:completion];
        }
    }];
}

- (void)adidWithTimeoutCallback:(nonnull ADJTimeoutCallback *)timeoutCallback {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
        NSString *localAdid = (selfI.activityState == nil) ? nil : selfI.activityState.adid;
        if (localAdid != nil) {
            [ADJUtil launchInMainThread:^{
                // calling cllback block (client's completion handler) immediately.
                // adidCallback should be nonnull here.
                timeoutCallback.adidCallback(localAdid);
                timeoutCallback.adidCallback = nil;
                timeoutCallback.timeoutBlock = nil;
            }];
        } else {
            // we should sync the addObject call below, because this array is accessed and altered
            // from ActivityHandler's internal queue and from the main queue (where timeout block is scheduled to run).
            @synchronized (selfI.savedPreLaunch.cachedAdidTimeoutCallbacksArray) {
                [selfI.savedPreLaunch.cachedAdidTimeoutCallbacksArray addObject:timeoutCallback];
            }
            // dispatch callback's timeout block
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeoutCallback.timeoutMs * NSEC_PER_MSEC)),
                           dispatch_get_main_queue(),
                           timeoutCallback.timeoutBlock);
        }
    }];
}

- (void)thirdPartySharingWithTimeoutCallback:(nonnull ADJTimeoutCallback *)timeoutCallback {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
        if (selfI.thirdPartySharingResult != nil) {
            ADJThirdPartySharingResult *thirdPartySharingResultSnapshot = [selfI.thirdPartySharingResult copy];
            [ADJUtil launchInMainThread:^{
                // calling cllback block (client's completion handler) immediately.
                // thirdPartySharingCallback should be nonnull here.
                timeoutCallback.thirdPartySharingCallback(thirdPartySharingResultSnapshot);
                timeoutCallback.thirdPartySharingCallback = nil;
                timeoutCallback.timeoutBlock = nil;
            }];
        } else {
            // we should sync the addObject call below, because this array is accessed and altered
            // from ActivityHandler's internal queue and from the main queue (where timeout block is scheduled to run).
            @synchronized (selfI.savedPreLaunch.cachedThirdPartySharingTimeoutCallbacksArray) {
                [selfI.savedPreLaunch.cachedThirdPartySharingTimeoutCallbacksArray addObject:timeoutCallback];
            }
            // dispatch callback's timeout block
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeoutCallback.timeoutMs * NSEC_PER_MSEC)),
                           dispatch_get_main_queue(),
                           timeoutCallback.timeoutBlock);
        }
    }];
}

- (void)setCoppaComplianceInDelay:(BOOL)isCoppaComplianceEnabled {
    [self.firstSessionDelayManager setCoppaComplianceInDelay:isCoppaComplianceEnabled];
}

- (void)setExternalDeviceIdInDelay:(nullable NSString *)externalDeviceId {
    [self.firstSessionDelayManager setExternalDeviceIdInDelay:[externalDeviceId copy]];
}

- (void)verifyAndTrackAppStorePurchase:(nonnull ADJEvent *)event
                 withCompletionHandler:(nonnull ADJVerificationResultBlock)completion {
    ADJEvent *eventSnapshot = [event copy];
    [self.firstSessionDelayManager processApiAction:@"verify and track app store purchase"
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI verifyAndTrackAppStorePurchaseI:selfI event:eventSnapshot withCompletionHandler:completion];
    }];
}

- (void)writeActivityState {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
                         [selfI writeActivityStateI:selfI];
                     }];
}

- (void)trackAttStatusUpdate {
    [ADJUtil launchInQueue:self.internalQueue
                selfInject:self
                     block:^(ADJActivityHandler * selfI) {
                        [selfI trackAttStatusUpdateI:selfI];
                     }];
}

- (NSString *)getBasePath {
    return _basePath;
}

- (NSString *)getGdprPath {
    return _gdprPath;
}

- (NSString *)getSubscriptionPath {
    return _subscriptionPath;
}

- (NSString *)getPurchaseVerificationPath {
    return _purchaseVerificationPath;
}

- (void)teardown
{
    [ADJAdjustFactory.logger verbose:@"ADJActivityHandler teardown"];
    [self removeNotificationObserver];
    if (self.backgroundTimer != nil) {
        [self.backgroundTimer cancel];
    }
    if (self.foregroundTimer != nil) {
        [self.foregroundTimer cancel];
    }
    if (self.attributionHandler != nil) {
        [self.attributionHandler teardown];
    }
    if (self.packageHandler != nil) {
        [self.packageHandler teardown];
    }
    if (self.sdkClickHandler != nil) {
        [self.sdkClickHandler teardown];
    }
    if (self.purchaseVerificationHandler != nil) {
        [self.purchaseVerificationHandler teardown];
    }
    [self teardownActivityStateS];
    [self teardownAttributionS];
    [self teardownEventsMetadataS];
    [self teardownAllGlobalParametersS];

    [ADJUtil teardown];

    self.internalQueue = nil;
    self.packageHandler = nil;
    self.attributionHandler = nil;
    self.sdkClickHandler = nil;
    self.purchaseVerificationHandler = nil;
    self.foregroundTimer = nil;
    self.backgroundTimer = nil;
    self.adjustDelegate = nil;
    self.adjustConfig = nil;
    self.internalState = nil;
    self.packageParams = nil;
    self.logger = nil;
}

+ (void)deleteState {
    [ADJActivityHandler deleteActivityState];
    [ADJActivityHandler deleteAttribution];
    [ADJActivityHandler deleteEventsMetadata];
    [ADJActivityHandler deleteGlobalCallbackParameters];
    [ADJActivityHandler deleteGlobalPartnerParameters];
    [ADJUserDefaults clearAdjustStuff];
}

+ (void)deleteActivityState {
    [ADJUtil deleteFileWithName:kActivityStateFilename];
}

+ (void)deleteAttribution {
    [ADJUtil deleteFileWithName:kAttributionFilename];
}

+ (void)deleteEventsMetadata {
    [ADJUtil deleteFileWithName:kEventMetadataFilename];
}

+ (void)deleteGlobalCallbackParameters {
    [ADJUtil deleteFileWithName:kGlobalCallbackParametersFilename];
}

+ (void)deleteGlobalPartnerParameters {
    [ADJUtil deleteFileWithName:kGlobalPartnerParametersFilename];
}

#pragma mark - internal
- (void)initI:(ADJActivityHandler *)selfI
   isInactive:(BOOL)isInactive
{
    // get session values
    kSessionInterval = ADJAdjustFactory.sessionInterval;
    kSubSessionInterval = ADJAdjustFactory.subsessionInterval;
    // get timer values
    kForegroundTimerStart = ADJAdjustFactory.timerStart;
    kForegroundTimerInterval = ADJAdjustFactory.timerInterval;
    kBackgroundTimerInterval = ADJAdjustFactory.timerInterval;

    BOOL canReadFbId = selfI.adjustConfig.isFbIdReadingEnabled
        && !selfI.adjustConfig.isCoppaComplianceEnabled;
    selfI.packageParams = [ADJPackageParams packageParamsWithSdkPrefix:selfI.adjustConfig.sdkPrefix
                                                    fbIdReadingEnabled:canReadFbId];

    // read files that are accessed only in Internal sections
    selfI.globalParameters = [[ADJGlobalParameters alloc] init];
    [selfI readGlobalCallbackParametersI:selfI];
    [selfI readGlobalPartnerParametersI:selfI];

    if (selfI.adjustConfig.defaultTracker != nil) {
        [selfI.logger info:@"Default tracker: '%@'", selfI.adjustConfig.defaultTracker];
    }

    if (selfI.activityState != nil) {
        NSData *pushTokenData = [ADJUserDefaults getPushTokenData];
        [selfI setPushTokenData:pushTokenData];
        NSString *pushTokenString = [ADJUserDefaults getPushTokenString];
        [selfI setPushTokenString:pushTokenString];
    }

    if (selfI.activityState != nil) {
        if ([ADJUserDefaults getGdprForgetMe]) {
            [selfI setGdprForgetMe];
        }
    }

    selfI.foregroundTimer = [ADJTimerCycle timerWithBlock:^{
        [selfI foregroundTimerFired];
    }
                                                    queue:selfI.internalQueue
                                                startTime:kForegroundTimerStart
                                             intervalTime:kForegroundTimerInterval
                                                     name:kForegroundTimerName
    ];

    if (selfI.adjustConfig.isSendingInBackgroundEnabled) {
        [selfI.logger info:@"Send in background configured"];
        selfI.backgroundTimer = [ADJTimerOnce timerWithBlock:^{ [selfI backgroundTimerFired]; }
                                                      queue:selfI.internalQueue
                                                        name:kBackgroundTimerName];
    }

    // Update Waiting for ATT status state - should be done before the package handler is created.
    selfI.internalState.waitingForAttStatus = [selfI.trackingStatusManager shouldWaitForAttStatus];

    [ADJUtil updateUrlSessionConfiguration:selfI.adjustConfig];

    ADJUrlStrategy *packageHandlerUrlStrategy =
    [[ADJUrlStrategy alloc] initWithUrlStrategyDomains:selfI.adjustConfig.urlStrategyDomains
                                             extraPath:selfI.savedPreLaunch.extraPath
                                         useSubdomains:selfI.adjustConfig.useSubdomains];

    selfI.packageHandler = [[ADJPackageHandler alloc]
                                initWithActivityHandler:selfI
                                startsSending:[selfI toSendI:selfI]
                                urlStrategy:packageHandlerUrlStrategy];

    ADJUrlStrategy *attributionHandlerUrlStrategy =
    [[ADJUrlStrategy alloc] initWithUrlStrategyDomains:selfI.adjustConfig.urlStrategyDomains
                                             extraPath:selfI.savedPreLaunch.extraPath
                                         useSubdomains:selfI.adjustConfig.useSubdomains];

    selfI.attributionHandler = [[ADJAttributionHandler alloc]
                                    initWithActivityHandler:selfI
                                    startsSending:[selfI toSendI:selfI]
                                    urlStrategy:attributionHandlerUrlStrategy];

    ADJUrlStrategy *sdkClickHandlerUrlStrategy =
    [[ADJUrlStrategy alloc] initWithUrlStrategyDomains:selfI.adjustConfig.urlStrategyDomains
                                             extraPath:selfI.savedPreLaunch.extraPath
                                         useSubdomains:selfI.adjustConfig.useSubdomains];

    selfI.sdkClickHandler = [[ADJSdkClickHandler alloc]
                             initWithActivityHandler:selfI
                             startsSending:[selfI toSendI:selfI]
                             urlStrategy:sdkClickHandlerUrlStrategy];
    selfI.purchaseVerificationHandler = [[ADJPurchaseVerificationHandler alloc]
                                         initWithActivityHandler:selfI
                                         startsSending:[selfI toSendI:selfI]
                                         urlStrategy:sdkClickHandlerUrlStrategy];

    // Update ATT status and IDFA, if necessary, in packages and sdk_click/verify packages queues.
    // This should be done after packageHandler, sdkClickHandler and purchaseVerificationHandler are created.
    if (selfI.internalState.waitingForAttStatus) {
        selfI.internalState.updatePackagesAttData = YES;
        if (selfI.activityState != nil) {
            selfI.activityState.updatePackagesAttData = YES;
            [selfI writeActivityStateI:selfI];
        }
    } else {
        // update ATT Data in package queue
        if ([selfI itHasToUpdatePackagesAttDataI:selfI]) {
            [selfI updatePackagesAttStatusAndIdfaI:selfI];
        }
    }

    [selfI checkLinkMeI:selfI];

    [selfI.trackingStatusManager updateAndTrackAttStatus];

    [selfI preLaunchActionsI:selfI
       preLaunchActionsArray:selfI.savedPreLaunch.preLaunchActionsArray];

    [selfI processCachedAttributionReadCallbackI:selfI];
    [selfI processCachedAdidReadCallbackI:selfI];
    [selfI processCachedThirdPartySharingReadCallbackI:selfI];

    if (!isInactive) {
        [selfI.logger debug:@"Start sdk, since the app is already in the foreground"];
        [selfI handleAppForegroundI:selfI];
    } else {
        [selfI.logger debug:@"Wait for the app to go to the foreground to start the sdk"];
    }
}

- (void)handleAppForegroundI:(ADJActivityHandler *)selfI {
    if (selfI.internalState.background == NO)
        return;

    selfI.internalState.background = NO;
    [selfI activateWaitingForAttStatusI:selfI];
    [selfI stopBackgroundTimerI:selfI];
    [selfI startForegroundTimerI:selfI];
    [selfI.logger verbose:@"Subsession start"];
    [selfI startI:selfI];
}

- (void)handleAppBackgroundI:(ADJActivityHandler *)selfI {

    selfI.internalState.background = YES;
    [selfI pauseWaitingForAttStatusI:selfI];
    [selfI stopForegroundTimerI:selfI];
    [selfI startBackgroundTimerI:selfI];
    [selfI.logger verbose:@"Subsession end"];
    [selfI endI:selfI];
}

- (void)startI:(ADJActivityHandler *)selfI {
    // it shouldn't start if it was disabled after a first session
    if (selfI.activityState != nil
        && !selfI.activityState.enabled) {
        return;
    }

    [selfI updateHandlersStatusAndSendI:selfI];

    [selfI processCoppaComplianceI:selfI];

    [selfI processSessionI:selfI];

    [selfI fetchAndProcessGoogleOdmInfoI:selfI];

    [selfI checkAttributionStateI:selfI];

    [selfI processCachedDeeplinkI:selfI];
}

- (void)processSessionI:(ADJActivityHandler *)selfI {
    double now = [NSDate.date timeIntervalSince1970];

    // very first session
    if (selfI.activityState == nil) {
        selfI.activityState = [[ADJActivityState alloc] init];

        NSData *pushTokenData = [ADJUserDefaults getPushTokenData];
        NSString *pushTokenDataAsString = [ADJUtil pushTokenDataAsString:pushTokenData];
        NSString *pushTokenString = [ADJUserDefaults getPushTokenString];
        selfI.activityState.pushToken = pushTokenDataAsString != nil ? pushTokenDataAsString : pushTokenString;

        // track the first session package only if it's enabled
        if ([selfI.internalState isEnabled]) {
            // If user chose to be forgotten before install has ever tracked, don't track it.
            if ([ADJUserDefaults getGdprForgetMe]) {
                [selfI setGdprForgetMeI:selfI];
            } else {
                [selfI processCoppaComplianceI:selfI];

                [selfI processPreLaunchArraysI:selfI];

                selfI.activityState.sessionCount = 1; // this is the first session

                [selfI transferSessionPackageI:selfI now:now];
            }
        }

        [selfI.activityState resetSessionAttributes:now];
        selfI.activityState.enabled = [selfI.internalState isEnabled];
        selfI.activityState.updatePackagesAttData = [selfI.internalState itHasToUpdatePackagesAttData];

        if (selfI.adjustConfig.isAdServicesEnabled == YES) {
            [selfI.adServicesManager checkForAdServicesAttribution];
        }

        [selfI writeActivityStateI:selfI];
        [ADJUserDefaults removePushToken];

        return;
    } else {
        [selfI processPreLaunchArraysI:selfI];
    }

    double lastInterval = now - selfI.activityState.lastActivity;
    if (lastInterval < 0) {
        [selfI.logger error:@"Time travel!"];
        selfI.activityState.lastActivity = now;
        [selfI writeActivityStateI:selfI];
        return;
    }

    // new session
    if (lastInterval > kSessionInterval) {
        [selfI trackNewSessionI:now withActivityHandler:selfI];
        return;
    }

    // new subsession
    if (lastInterval > kSubSessionInterval) {
        selfI.activityState.subsessionCount++;
        selfI.activityState.sessionLength += lastInterval;
        selfI.activityState.lastActivity = now;
        [selfI.logger verbose:@"Started subsession %d of session %d",
         selfI.activityState.subsessionCount,
         selfI.activityState.sessionCount];
        [selfI writeActivityStateI:selfI];
        return;
    }

    [selfI.logger verbose:@"Time span since last activity too short for a new subsession"];
}

- (void)trackNewSessionI:(double)now withActivityHandler:(ADJActivityHandler *)selfI {
    if (selfI.activityState.isGdprForgotten) {
        return;
    }

    [selfI.adServicesManager checkForAdServicesAttribution];

    double lastInterval = now - selfI.activityState.lastActivity;
    selfI.activityState.sessionCount++;
    selfI.activityState.lastInterval = lastInterval;
    [selfI transferSessionPackageI:selfI now:now];
    [selfI.activityState resetSessionAttributes:now];
    [selfI writeActivityStateI:selfI];
}

- (void)transferSessionPackageI:(ADJActivityHandler *)selfI
                            now:(double)now {
    ADJPackageBuilder *sessionBuilder =
    [[ADJPackageBuilder alloc] initWithPackageParams:selfI.packageParams
                                       activityState:selfI.activityState
                                              config:selfI.adjustConfig
                                    globalParameters:selfI.globalParameters
                               trackingStatusManager:selfI.trackingStatusManager
                            firstSessionDelayManager:selfI.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:selfI.isOdmEnabled
                    remoteTriggerCallbackImplemented:[selfI.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    sessionBuilder.internalState = selfI.internalState;
    ADJActivityPackage *sessionPackage = [sessionBuilder buildSessionPackage];
    [selfI.packageHandler addPackage:sessionPackage];
    [selfI.packageHandler sendFirstPackage];
}

- (void)checkAttributionStateI:(ADJActivityHandler *)selfI {
    if (![selfI checkActivityStateI:selfI]) return;

    // if it's the first launch
    if ([selfI.internalState isFirstLaunch]) {
        // and it hasn't received the session response
        if ([selfI.internalState hasSessionResponseNotBeenProcessed]) {
            return;
        }
    }

    // if there is already an attribution saved and there was no attribution being asked
    if (selfI.attribution != nil && !selfI.activityState.askingAttribution) {
        return;
    }

    [selfI.attributionHandler getAttribution];
}

- (void)trackAttStatusUpdateI:(ADJActivityHandler *)selfI {
    double now = [NSDate.date timeIntervalSince1970];

    ADJPackageBuilder *infoBuilder =
    [[ADJPackageBuilder alloc] initWithPackageParams:selfI.packageParams
                                       activityState:selfI.activityState
                                              config:selfI.adjustConfig
                                    globalParameters:selfI.globalParameters
                               trackingStatusManager:selfI.trackingStatusManager
                            firstSessionDelayManager:selfI.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:selfI.isOdmEnabled
                    remoteTriggerCallbackImplemented:[selfI.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    infoBuilder.internalState = selfI.internalState;

    ADJActivityPackage *infoPackage = [infoBuilder buildInfoPackage:@"att"];
    [selfI.packageHandler addPackage:infoPackage];
    [selfI.packageHandler sendFirstPackage];
}

- (void)processCachedDeeplinkI:(ADJActivityHandler *)selfI {
    if (![selfI checkActivityStateI:selfI]) {
        return;
    }
    NSURL *cachedDeeplinkUrl = [ADJUserDefaults getDeeplinkUrl];
    if (cachedDeeplinkUrl == nil) {
        return;
    }
    NSDate *cachedDeeplinkClickTime = [ADJUserDefaults getDeeplinkClickTime];
    if (cachedDeeplinkClickTime == nil) {
        return;
    }

    NSURL *cachedDeeplinkReferrer = [ADJUserDefaults getDeeplinkReferrer];
    ADJDeeplink *deeplink = [[ADJDeeplink alloc] initWithDeeplink:cachedDeeplinkUrl];
    if (cachedDeeplinkReferrer != nil) {
        [deeplink setReferrer:cachedDeeplinkReferrer];
    }

    [selfI processDeeplinkI:selfI
                   deeplink:deeplink
                  clickTime:cachedDeeplinkClickTime];
    [ADJUserDefaults removeDeeplink];
}

- (void)endI:(ADJActivityHandler *)selfI {
    // pause sending if it's not allowed to send
    if (![selfI toSendI:selfI]) {
        [selfI pauseSendingI:selfI];
    }

    double now = [NSDate.date timeIntervalSince1970];
    if ([selfI updateActivityStateI:selfI now:now]) {
        [selfI writeActivityStateI:selfI];
    }
}

- (void)eventI:(ADJActivityHandler *)selfI
         event:(ADJEvent *)event {
    if (![selfI isEnabledI:selfI]) return;
    if (![selfI checkEventI:selfI event:event]) return;
    if (selfI.activityState.isGdprForgotten) return;
    if (![self shouldProcessEventI:selfI withDeduplicationId:event.deduplicationId]) return;

    double now = [NSDate.date timeIntervalSince1970];

    selfI.activityState.eventCount++;
    [selfI updateActivityStateI:selfI now:now];

    NSUInteger eventSequence = [selfI.eventsMetadata incrementedSequenceForEventToken:event.eventToken];
    // create and populate event package
    ADJPackageBuilder *eventBuilder =
    [[ADJPackageBuilder alloc] initWithPackageParams:selfI.packageParams
                                       activityState:selfI.activityState
                                              config:selfI.adjustConfig
                                    globalParameters:selfI.globalParameters
                               trackingStatusManager:selfI.trackingStatusManager
                            firstSessionDelayManager:selfI.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:selfI.isOdmEnabled
                    remoteTriggerCallbackImplemented:[selfI.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    eventBuilder.internalState = selfI.internalState;
    ADJActivityPackage *eventPackage = [eventBuilder buildEventPackage:event
                                                     withEventSequence:eventSequence];
    [selfI.packageHandler addPackage:eventPackage];
    [selfI.packageHandler sendFirstPackage];

    // if it is in the background and it can send, start the background timer
    if (selfI.adjustConfig.isSendingInBackgroundEnabled && [selfI.internalState isInBackground]) {
        [selfI startBackgroundTimerI:selfI];
    }

    [selfI writeActivityStateI:selfI];
    [selfI writeEventsMetadataI:selfI];
}

- (void)trackAppStoreSubscriptionI:(ADJActivityHandler *)selfI
                      subscription:(ADJAppStoreSubscription *)subscription {
    if (!selfI.activityState) {
        return;
    }
    if (![selfI isEnabledI:selfI]) {
        return;
    }
    if (selfI.activityState.isGdprForgotten) {
        return;
    }

    double now = [NSDate.date timeIntervalSince1970];

    // Create and submit ad revenue package.
    ADJPackageBuilder *subscriptionBuilder =
    [[ADJPackageBuilder alloc] initWithPackageParams:selfI.packageParams
                                       activityState:selfI.activityState
                                              config:selfI.adjustConfig
                                    globalParameters:selfI.globalParameters
                               trackingStatusManager:selfI.trackingStatusManager
                            firstSessionDelayManager:selfI.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:selfI.isOdmEnabled
                    remoteTriggerCallbackImplemented:[selfI.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    subscriptionBuilder.internalState = selfI.internalState;

    ADJActivityPackage *subscriptionPackage = [subscriptionBuilder buildSubscriptionPackage:subscription];
    [selfI.packageHandler addPackage:subscriptionPackage];
    [selfI.packageHandler sendFirstPackage];
}

- (void)tryTrackThirdPartySharingI:(nonnull ADJThirdPartySharing *)thirdPartySharing
                    externalUserId:(nullable NSString *)externalUserId {
    if ([self canTrackThirdPartySharing]) {
        [self trackThirdPartySharingI:thirdPartySharing externalUserId:externalUserId];
        return;
    }

    if (self.cachedAdjustThirdPartySharingArray == nil) {
        self.cachedAdjustThirdPartySharingArray = [[NSMutableArray alloc] init];
    }

    [self.cachedAdjustThirdPartySharingArray addObject:^(ADJActivityHandler *selfI) {
        [selfI trackThirdPartySharingI:thirdPartySharing externalUserId:externalUserId];
    }];
}

- (void)trackThirdPartySharingI:(nonnull ADJThirdPartySharing *)thirdPartySharing
                 externalUserId:(nullable NSString *)externalUserId {
    double now = [NSDate.date timeIntervalSince1970];

    // build package
    ADJPackageBuilder *tpsBuilder =
    [[ADJPackageBuilder alloc] initWithPackageParams:self.packageParams
                                       activityState:self.activityState
                                              config:self.adjustConfig
                                    globalParameters:self.globalParameters
                               trackingStatusManager:self.trackingStatusManager
                            firstSessionDelayManager:self.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:self.isOdmEnabled
                    remoteTriggerCallbackImplemented:[self.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    tpsBuilder.internalState = self.internalState;
    ADJActivityPackage *dtpsPackage = [tpsBuilder buildThirdPartySharingPackage:thirdPartySharing
                                                                 externalUserId:externalUserId];

    [self.packageHandler addPackage:dtpsPackage];
    [self.packageHandler sendFirstPackage];
}

- (BOOL)canTrackThirdPartySharing {
    if (!self.activityState) {
        return NO;
    }
    if (![self isEnabledI:self]) {
        return NO;
    }
    if (self.activityState.isGdprForgotten) {
        return NO;
    }
    if (self.adjustConfig.isCoppaComplianceEnabled) {
        [self.logger warn:@"Calling third party sharing API not allowed when COPPA compliance is enabled"];
        return NO;
    }

    return YES;
}

- (void)tryTrackMeasurementConsentI:(BOOL)enabled
                     externalUserId:(nullable NSString *)externalUserId {
    if (![self canTrackMeasurementConsent]) {
        self.cachedLastMeasurementConsentAction = ^(ADJActivityHandler *selfI) {
            [selfI trackMeasurementConsentI:enabled externalUserId:externalUserId];
        };
        return;
    }

    [self trackMeasurementConsentI:enabled externalUserId:externalUserId];
}

- (void)trackMeasurementConsentI:(BOOL)enabled
                  externalUserId:(nullable NSString *)externalUserId {
    double now = [NSDate.date timeIntervalSince1970];

    // build package
    ADJPackageBuilder *mcBuilder =
    [[ADJPackageBuilder alloc] initWithPackageParams:self.packageParams
                                       activityState:self.activityState
                                              config:self.adjustConfig
                                    globalParameters:self.globalParameters
                               trackingStatusManager:self.trackingStatusManager
                            firstSessionDelayManager:self.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:self.isOdmEnabled
                    remoteTriggerCallbackImplemented:[self.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    mcBuilder.internalState = self.internalState;
    ADJActivityPackage *mcPackage = [mcBuilder buildMeasurementConsentPackage:enabled
                                                               externalUserId:externalUserId];

    [self.packageHandler addPackage:mcPackage];
    [self.packageHandler sendFirstPackage];
}

- (BOOL)isRemoteTriggerCallbackImplemented {
    return [self.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)];
}

-(BOOL)canTrackMeasurementConsent{
    if (!self.activityState) {
        return NO;
    }
    if (![self isEnabledI:self]) {
        return NO;
    }
    if (self.activityState.isGdprForgotten) {
        return NO;
    }

    return YES;
}
- (void)trackAdRevenueI:(ADJActivityHandler *)selfI
              adRevenue:(ADJAdRevenue *)adRevenue
{
    if (!selfI.activityState) {
        return;
    }
    if (![selfI isEnabledI:selfI]) {
        return;
    }
    if (selfI.activityState.isGdprForgotten) {
        return;
    }
    if (![selfI checkAdRevenueI:selfI adRevenue:adRevenue]) {
        return;
    }

    double now = [NSDate.date timeIntervalSince1970];

    // Create and submit ad revenue package.
    ADJPackageBuilder *adRevenueBuilder =
    [[ADJPackageBuilder alloc] initWithPackageParams:selfI.packageParams
                                       activityState:selfI.activityState
                                              config:selfI.adjustConfig
                                    globalParameters:selfI.globalParameters
                               trackingStatusManager:selfI.trackingStatusManager
                            firstSessionDelayManager:selfI.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:selfI.isOdmEnabled
                    remoteTriggerCallbackImplemented:[selfI.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    adRevenueBuilder.internalState = selfI.internalState;

    ADJActivityPackage *adRevenuePackage = [adRevenueBuilder buildAdRevenuePackage:adRevenue];
    [selfI.packageHandler addPackage:adRevenuePackage];
    [selfI.packageHandler sendFirstPackage];
}

- (void)verifyAppStorePurchaseI:(ADJActivityHandler *)selfI
                       purchase:(nonnull ADJAppStorePurchase *)purchase
          withCompletionHandler:(nonnull ADJVerificationResultBlock)completion {
    if ([ADJUtil isNull:completion]) {
        [selfI.logger warn:@"Purchase verification aborted because completion handler is null"];
        return;
    }
    if (selfI.adjustConfig.isDataResidency) {
        [selfI.logger warn:@"Purchase verification not available for data residency users right now"];
        ADJPurchaseVerificationResult *verificationResult = [[ADJPurchaseVerificationResult alloc] init];
        verificationResult.verificationStatus = @"not_verified";
        verificationResult.code = 109;
        verificationResult.message = @"Purchase verification not available for data residency users right now";
        completion(verificationResult);
        return;
    }
    if (![selfI isEnabledI:selfI]) {
        [selfI.logger warn:@"Purchase verification aborted because SDK is disabled"];
        return;
    }
    if ([ADJUtil isNull:purchase]) {
        [selfI.logger warn:@"Purchase verification aborted because purchase instance is null"];
        ADJPurchaseVerificationResult *verificationResult = [[ADJPurchaseVerificationResult alloc] init];
        verificationResult.verificationStatus = @"not_verified";
        verificationResult.code = 101;
        verificationResult.message = @"Purchase verification aborted because purchase instance is null";
        completion(verificationResult);
        return;
    }

    double now = [NSDate.date timeIntervalSince1970];
    double lastInterval = now - selfI.activityState.lastActivity;
    selfI.activityState.lastInterval = lastInterval;

    ADJPackageBuilder *purchaseVerificationBuilder =
    [[ADJPackageBuilder alloc] initWithPackageParams:selfI.packageParams
                                       activityState:selfI.activityState
                                              config:selfI.adjustConfig
                                    globalParameters:selfI.globalParameters
                               trackingStatusManager:selfI.trackingStatusManager
                            firstSessionDelayManager:selfI.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:selfI.isOdmEnabled
                    remoteTriggerCallbackImplemented:[selfI.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    purchaseVerificationBuilder.internalState = selfI.internalState;

    ADJActivityPackage *purchaseVerificationPackage = 
    [purchaseVerificationBuilder buildPurchaseVerificationPackageWithPurchase:purchase];
    purchaseVerificationPackage.purchaseVerificationCallback = completion;
    [selfI.purchaseVerificationHandler sendPurchaseVerificationPackage:purchaseVerificationPackage];
}

- (void)verifyAndTrackAppStorePurchaseI:(ADJActivityHandler *)selfI
                                  event:(nonnull ADJEvent *)event
                  withCompletionHandler:(nonnull ADJVerificationResultBlock)completion {
    if ([ADJUtil isNull:completion]) {
        [selfI.logger warn:@"Purchase verification aborted because completion handler is null"];
        return;
    }
    if (selfI.adjustConfig.isDataResidency) {
        [selfI.logger warn:@"Purchase verification not available for data residency users right now"];
        ADJPurchaseVerificationResult *verificationResult = [[ADJPurchaseVerificationResult alloc] init];
        verificationResult.verificationStatus = @"not_verified";
        verificationResult.code = 109;
        verificationResult.message = @"Purchase verification not available for data residency users right now";
        completion(verificationResult);
        return;
    }
    if (![selfI isEnabledI:selfI]) {
        [selfI.logger warn:@"Purchase verification aborted because SDK is disabled"];
        return;
    }
    if ([ADJUtil isNull:event]) {
        [selfI.logger warn:@"Purchase verification aborted because event instance is null"];
        ADJPurchaseVerificationResult *verificationResult = [[ADJPurchaseVerificationResult alloc] init];
        verificationResult.verificationStatus = @"not_verified";
        verificationResult.code = 101;
        verificationResult.message = @"Purchase verification aborted because purchase instance is null";
        completion(verificationResult);
        return;
    }

    double now = [NSDate.date timeIntervalSince1970];
    double lastInterval = now - selfI.activityState.lastActivity;
    selfI.activityState.lastInterval = lastInterval;
    ADJPackageBuilder *purchaseVerificationBuilder =
    [[ADJPackageBuilder alloc] initWithPackageParams:selfI.packageParams
                                       activityState:selfI.activityState
                                              config:selfI.adjustConfig
                                    globalParameters:selfI.globalParameters
                               trackingStatusManager:selfI.trackingStatusManager
                            firstSessionDelayManager:selfI.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:selfI.isOdmEnabled
                    remoteTriggerCallbackImplemented:[selfI.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    purchaseVerificationBuilder.internalState = selfI.internalState;

    ADJActivityPackage *purchaseVerificationPackage =
    [purchaseVerificationBuilder buildPurchaseVerificationPackageWithEvent:event];
    purchaseVerificationPackage.purchaseVerificationCallback = completion;
    purchaseVerificationPackage.event = event;
    [selfI.purchaseVerificationHandler sendPurchaseVerificationPackage:purchaseVerificationPackage];
}

- (void)launchEventResponseTasksI:(ADJActivityHandler *)selfI
                eventResponseData:(ADJEventResponseData *)eventResponseData {
    [selfI updateAdidI:selfI adid:eventResponseData.adid];

    // event success callback
    if (eventResponseData.success
        && [selfI.adjustDelegate respondsToSelector:@selector(adjustEventTrackingSucceeded:)])
    {
        [selfI.logger debug:@"Launching success event tracking delegate"];
        [ADJUtil launchInMainThread:selfI.adjustDelegate
                           selector:@selector(adjustEventTrackingSucceeded:)
                         withObject:[eventResponseData successResponseData]];
        return;
    }
    // event failure callback
    if (!eventResponseData.success
        && [selfI.adjustDelegate respondsToSelector:@selector(adjustEventTrackingFailed:)])
    {
        [selfI.logger debug:@"Launching failed event tracking delegate"];
        [ADJUtil launchInMainThread:selfI.adjustDelegate
                           selector:@selector(adjustEventTrackingFailed:)
                         withObject:[eventResponseData failureResponseData]];
        return;
    }
}

- (void)launchSessionResponseTasksI:(ADJActivityHandler *)selfI
                sessionResponseData:(ADJSessionResponseData *)sessionResponseData {
    [selfI updateAdidI:selfI adid:sessionResponseData.adid];

    BOOL toLaunchAttributionDelegate = [selfI updateAttributionI:selfI attribution:sessionResponseData.attribution];

    // mark install as tracked on success
    if (sessionResponseData.success) {
        [ADJUserDefaults setInstallTracked];
    }

    // session success callback
    if (sessionResponseData.success
        && [selfI.adjustDelegate respondsToSelector:@selector(adjustSessionTrackingSucceeded:)])
    {
        [selfI.logger debug:@"Launching success session tracking delegate"];
        [ADJUtil launchInMainThread:selfI.adjustDelegate
                           selector:@selector(adjustSessionTrackingSucceeded:)
                         withObject:[sessionResponseData successResponseData]];
    }
    // session failure callback
    if (!sessionResponseData.success
        && [selfI.adjustDelegate respondsToSelector:@selector(adjustSessionTrackingFailed:)])
    {
        [selfI.logger debug:@"Launching failed session tracking delegate"];
        [ADJUtil launchInMainThread:selfI.adjustDelegate
                           selector:@selector(adjustSessionTrackingFailed:)
                         withObject:[sessionResponseData failureResponseData]];
    }

    // try to update and launch the attribution changed delegate
    if (toLaunchAttributionDelegate) {
        [selfI.logger debug:@"Launching attribution changed delegate"];
        [ADJUtil launchInMainThread:selfI.adjustDelegate
                           selector:@selector(adjustAttributionChanged:)
                         withObject:sessionResponseData.attribution];
    }

    // if attribution didn't update and it's still null -> ask for attribution
    if (selfI.attribution == nil && selfI.activityState.askingAttribution == NO) {
        [selfI.attributionHandler getAttribution];
    }

    if (sessionResponseData) {
        [selfI prepareDeeplinkI:selfI deeplink:sessionResponseData.deeplink];
    }

    selfI.internalState.sessionResponseProcessed = YES;
}

- (void)launchSdkClickResponseTasksI:(ADJActivityHandler *)selfI
                sdkClickResponseData:(ADJSdkClickResponseData *)sdkClickResponseData {
    [selfI updateAdidI:selfI adid:sdkClickResponseData.adid];

    BOOL toLaunchAttributionDelegate = [selfI updateAttributionI:selfI attribution:sdkClickResponseData.attribution];

    // try to update and launch the attribution changed delegate
    if (toLaunchAttributionDelegate) {
        [selfI.logger debug:@"Launching attribution changed delegate"];
        [ADJUtil launchInMainThread:selfI.adjustDelegate
                           selector:@selector(adjustAttributionChanged:)
                         withObject:sdkClickResponseData.attribution];
    }

    // check if we got resolved deep link in the response
    if (sdkClickResponseData.resolvedDeeplink != nil) {
        if (selfI.cachedDeeplinkResolutionCallback != nil) {
            NSString *resolvedDeepLink = sdkClickResponseData.resolvedDeeplink;
            ADJResolvedDeeplinkBlock callback = selfI.cachedDeeplinkResolutionCallback;
            [ADJUtil launchInMainThread:^{
                callback(resolvedDeepLink);
            }];
            selfI.cachedDeeplinkResolutionCallback = nil;
        }
    }
}

- (void)launchAttributionResponseTasksI:(ADJActivityHandler *)selfI
                attributionResponseData:(ADJAttributionResponseData *)attributionResponseData {
    [selfI checkConversionValue:attributionResponseData];

    // process remote triggers from attribution responses
    [selfI processRemoteTriggers:attributionResponseData];

    [selfI updateAdidI:selfI adid:attributionResponseData.adid];

    BOOL toLaunchAttributionDelegate = [selfI updateAttributionI:selfI
                                                     attribution:attributionResponseData.attribution];

    // try to update and launch the attribution changed delegate non-blocking
    if (toLaunchAttributionDelegate) {
        [selfI.logger debug:@"Launching attribution changed delegate"];
        [ADJUtil launchInMainThread:selfI.adjustDelegate
                           selector:@selector(adjustAttributionChanged:)
                         withObject:attributionResponseData.attribution];
    }

    if (attributionResponseData) {
        [selfI prepareDeeplinkI:selfI deeplink:attributionResponseData.deeplink];
    }

}

- (void)launchThirdPartySharingResponseTasksI:(ADJActivityHandler *)selfI
                thirdPartySharingResponseData:(ADJThirdPartySharingResponseData *)thirdPartySharingResponseData {
    if (thirdPartySharingResponseData.jsonResponse == nil) {
        return;
    }

    NSDictionary *thirdPartySharingSettings = [thirdPartySharingResponseData.jsonResponse
                                               objectForKey:@"third_party_sharing"];

    if (thirdPartySharingSettings == nil || ![thirdPartySharingSettings isKindOfClass:[NSDictionary class]]) {
        // nothing to update
        return;
    }

    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:thirdPartySharingSettings
                                                       options:0
                                                         error:nil];
    NSString *jsonString = [[NSString alloc] initWithData:jsonData encoding:NSUTF8StringEncoding];
    if (jsonString == nil) {
        return;
    }

    ADJThirdPartySharingResult *thirdPartySharingResult =
    [[ADJThirdPartySharingResult alloc] initWithThirdPartySharingSettings:jsonString];
    BOOL toLaunchThirdPartySharingSettingsChangedDelegate =
        [selfI updateThirdPartySharingResultI:selfI thirdPartySharingResult:thirdPartySharingResult];

    if (toLaunchThirdPartySharingSettingsChangedDelegate) {
        [selfI.logger debug:@"Launching third party sharing settings changed delegate"];
        [ADJUtil launchInMainThread:selfI.adjustDelegate
                           selector:@selector(adjustThirdPartySharingSettingsChanged:)
                         withObject:thirdPartySharingResult];
    }
}

- (void)launchPurchaseVerificationResponseTasksI:(ADJActivityHandler *)selfI
                purchaseVerificationResponseData:(ADJPurchaseVerificationResponseData *)responseData {
    [selfI.logger debug:
        @"Got purchase_verification JSON response with message: %@", responseData.message];
    if (responseData.error == nil) {
        ADJPurchaseVerificationResult *verificationResult = [[ADJPurchaseVerificationResult alloc] init];
        verificationResult.verificationStatus = responseData.jsonResponse[@"verification_status"];
        verificationResult.code = [(NSNumber *)responseData.jsonResponse[@"code"] intValue];
        verificationResult.message = responseData.jsonResponse[@"message"];
        responseData.purchaseVerificationPackage.purchaseVerificationCallback(verificationResult);
    } else {
        responseData.purchaseVerificationPackage.purchaseVerificationCallback(responseData.error);
    }

    if (responseData.purchaseVerificationPackage && responseData.purchaseVerificationPackage.event) {
        [self trackEvent:responseData.purchaseVerificationPackage.event];
    }
}

- (void)processRemoteTriggers:(ADJResponseData *)responseData {
    // process remote triggers independently from other response processing
    if (responseData.jsonResponse == nil) {
        return;
    }
    
    NSArray *remoteTriggerss = [responseData.jsonResponse objectForKey:@"remote_triggers"];
    if (remoteTriggerss == nil || ![remoteTriggerss isKindOfClass:[NSArray class]]) {
        return;
    }
    
    if (remoteTriggerss.count == 0) {
        return;
    }
    
    // check if the delegate implements remote trigger callback
    if (self.adjustDelegate == nil) {
        return;
    }
    
    if (![self.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]) {
        return;
    }
    
    // process each remote trigger in order
    for (NSDictionary *callbackDict in remoteTriggerss) {
        if (![callbackDict isKindOfClass:[NSDictionary class]]) {
            [self.logger warn:@"Invalid remote trigger item, skipping"];
            continue;
        }
        
        NSString *label = [callbackDict objectForKey:@"label"];
        NSDictionary *payload = [callbackDict objectForKey:@"payload"];
        
        if (label == nil || ![label isKindOfClass:[NSString class]]) {
            [self.logger warn:@"Remote trigger missing or invalid label, skipping"];
            continue;
        }
        
        if (payload == nil || ![payload isKindOfClass:[NSDictionary class]]) {
            [self.logger warn:@"Remote trigger missing or invalid payload, skipping"];
            continue;
        }
        
        ADJRemoteTrigger *remoteTrigger = [[ADJRemoteTrigger alloc] initWithLabel:label
                                                                          payload:payload];
        [ADJUtil launchInMainThread:self.adjustDelegate
                           selector:@selector(adjustRemoteTriggerReceived:)
                         withObject:remoteTrigger];
    }
}

- (void)prepareDeeplinkI:(ADJActivityHandler *)selfI
                deeplink:(NSURL *)deeplink {

    if (deeplink == nil) {
        return;
    }

    [selfI.logger info:@"Open deep link (%@)", deeplink.absoluteString];

    [ADJUtil launchInMainThread:^{
        BOOL toLaunchDeeplink = YES;

        if ([selfI.adjustDelegate respondsToSelector:@selector(adjustDeferredDeeplinkReceived:)]) {
            toLaunchDeeplink = [selfI.adjustDelegate
                                adjustDeferredDeeplinkReceived:deeplink];
        }

        if (toLaunchDeeplink) {
            [ADJUtil launchDeepLinkMain:deeplink];
        }
    }];
}

- (void)updateAdidI:(ADJActivityHandler *)selfI
               adid:(NSString *)adid {
    if (adid == nil) {
        return;
    }

    if ([adid isEqualToString:selfI.activityState.adid]) {
        return;
    }

    selfI.activityState.adid = adid;
    [selfI writeActivityStateI:selfI];
    [selfI processCachedAdidReadCallbackI:selfI];
}

- (BOOL)updateAttributionI:(ADJActivityHandler *)selfI
               attribution:(ADJAttribution *)attribution {
    if (attribution == nil) {
        return NO;
    }
    if ([attribution isEqual:selfI.attribution]) {
        return NO;
    }
    // copy attribution property
    //  to avoid using the same object for the delegate
    selfI.attribution = [attribution copy];
    [selfI writeAttributionI:selfI];

    [selfI processCachedAttributionReadCallbackI:selfI];

    if (selfI.adjustDelegate == nil) {
        return NO;
    }

    if (![selfI.adjustDelegate respondsToSelector:@selector(adjustAttributionChanged:)]) {
        return NO;
    }

    return YES;
}

- (void)processCachedAttributionReadCallbackI:(ADJActivityHandler *)selfI {
    if (selfI.attribution == nil) {
        return;
    }
    
    // get attribution copy
    ADJAttribution *attributionSnapshot = [selfI.attribution copy];

    // we don't have to sync the access to this array - once ActivityHandler is created, this array
    // is accessed from the internal queue only.
    NSArray *attributionCallbacksCopy = [selfI.savedPreLaunch.cachedAttributionReadCallbacksArray copy];
    [selfI.savedPreLaunch.cachedAttributionReadCallbacksArray removeAllObjects];

    // process regular attribution callbacks
    for (ADJAttributionGetterBlock attributionCallback in attributionCallbacksCopy) {
        [ADJUtil launchInMainThread:^{
            attributionCallback(attributionSnapshot);
        }];
    }

    // process timeout attribution callbacks
    NSArray *attributionTimeoutCallbacksCopy = nil;
    // we have to sync the array altering here due to the fact it's accessed from different queues
    @synchronized (selfI.savedPreLaunch.cachedAttributionTimeoutCallbacksArray) {
        attributionTimeoutCallbacksCopy = [selfI.savedPreLaunch.cachedAttributionTimeoutCallbacksArray copy];
        [selfI.savedPreLaunch.cachedAttributionTimeoutCallbacksArray removeAllObjects];
    }

    for (ADJTimeoutCallback *timeoutCallback in attributionTimeoutCallbacksCopy) {
        [ADJUtil launchInMainThread:^{
            // cancel any pending timeout
            if (timeoutCallback.timeoutBlock != nil) {
                dispatch_block_cancel(timeoutCallback.timeoutBlock);
            }

            if (timeoutCallback.attributionCallback != nil) {
                timeoutCallback.attributionCallback(attributionSnapshot);
                // null callback to call it only once
                timeoutCallback.attributionCallback = nil;
                timeoutCallback.timeoutBlock = nil;
            }
        }];
    }
}

- (void)processCachedAdidReadCallbackI:(ADJActivityHandler *)selfI {
    NSString *localAdid = (selfI.activityState == nil) ? nil : selfI.activityState.adid;
    if (localAdid == nil) {
        return;
    }

    // we don't have to sync the access to this array - once ActivityHandler is created, this array
    // is accessed from the internal queue only.
    NSArray *adidCallbacksCopy = [selfI.savedPreLaunch.cachedAdidReadCallbacksArray copy];
    [selfI.savedPreLaunch.cachedAdidReadCallbacksArray removeAllObjects];

    // process regular adid callbacks
    for (ADJAdidGetterBlock adidCallback in adidCallbacksCopy) {
        [ADJUtil launchInMainThread:^{
            adidCallback(localAdid);
        }];
    }

    // process timeout adid callbacks
    NSArray *adidTimeoutCallbacksCopy = nil;
    // we have to sync the array altering here due to the fact it's accessed from different queues
    @synchronized (selfI.savedPreLaunch.cachedAdidTimeoutCallbacksArray) {
        adidTimeoutCallbacksCopy = [selfI.savedPreLaunch.cachedAdidTimeoutCallbacksArray copy];
        [selfI.savedPreLaunch.cachedAdidTimeoutCallbacksArray removeAllObjects];
    }

    for (ADJTimeoutCallback *timeoutCallback in adidTimeoutCallbacksCopy) {
        [ADJUtil launchInMainThread:^{
            // cancel any pending timeout
            if (timeoutCallback.timeoutBlock != nil) {
                dispatch_block_cancel(timeoutCallback.timeoutBlock);
            }

            if (timeoutCallback.adidCallback != nil) {
                timeoutCallback.adidCallback(localAdid);
                // null callback to call it only once
                timeoutCallback.adidCallback = nil;
                timeoutCallback.timeoutBlock = nil;
            }
        }];
    }
}

- (BOOL)updateThirdPartySharingResultI:(ADJActivityHandler *)selfI
               thirdPartySharingResult:(ADJThirdPartySharingResult *)thirdPartySharingResult {
    if (thirdPartySharingResult == nil) {
        return NO;
    }

    if ([thirdPartySharingResult isEqual:selfI.thirdPartySharingResult]) {
        return NO;
    }

    // copy third party sharing result property
    // to avoid using the same object for the callback
    selfI.thirdPartySharingResult = [thirdPartySharingResult copy];
    [ADJUserDefaults saveThirdPartySharingResult:selfI.thirdPartySharingResult];

    [selfI processCachedThirdPartySharingReadCallbackI:selfI];

    if (selfI.adjustDelegate == nil) {
        return NO;
    }

    if (![selfI.adjustDelegate respondsToSelector:@selector(adjustThirdPartySharingSettingsChanged:)]) {
        return NO;
    }

    return YES;
}

- (void)processCachedThirdPartySharingReadCallbackI:(ADJActivityHandler *)selfI {
    if (selfI.thirdPartySharingResult == nil) {
        return;
    }

    // process timeout third party sharing callbacks
    NSArray *thirdPartySharingTimeoutCallbacksCopy = nil;
    // we have to sync the array altering here due to the fact it's accessed from different queues
    @synchronized (selfI.savedPreLaunch.cachedThirdPartySharingTimeoutCallbacksArray) {
        thirdPartySharingTimeoutCallbacksCopy = [selfI.savedPreLaunch.cachedThirdPartySharingTimeoutCallbacksArray copy];
        [selfI.savedPreLaunch.cachedThirdPartySharingTimeoutCallbacksArray removeAllObjects];
    }

    ADJThirdPartySharingResult *thirdPartySharingResultSnapshot = [selfI.thirdPartySharingResult copy];
    for (ADJTimeoutCallback *timeoutCallback in thirdPartySharingTimeoutCallbacksCopy) {
        [ADJUtil launchInMainThread:^{
            // cancel any pending timeout
            if (timeoutCallback.timeoutBlock != nil) {
                dispatch_block_cancel(timeoutCallback.timeoutBlock);
            }

            if (timeoutCallback.thirdPartySharingCallback != nil) {
                timeoutCallback.thirdPartySharingCallback(thirdPartySharingResultSnapshot);
                // null callback to call it only once
                timeoutCallback.thirdPartySharingCallback = nil;
                timeoutCallback.timeoutBlock = nil;
            }
        }];
    }
}

- (void)setEnabledI:(ADJActivityHandler *)selfI enabled:(BOOL)enabled {
    // compare with the saved or internal state
    if (![selfI hasChangedStateI:selfI
                   previousState:[selfI isEnabledI:selfI]
                       nextState:enabled
                     trueMessage:@"Adjust already enabled"
                    falseMessage:@"Adjust already disabled"]) {
        return;
    }

    // If user is forgotten, forbid re-enabling.
    if (enabled) {
        if ([selfI isGdprForgottenI:selfI]) {
            [selfI.logger debug:@"Re-enabling SDK for forgotten user not allowed"];
            return;
        }
    }

    // save new enabled state in internal state
    selfI.internalState.enabled = enabled;

    if (selfI.activityState == nil) {
        [selfI checkStatusI:selfI
               pausingState:!enabled
              pausingMessage:@"Handlers will start as paused due to the SDK being disabled"
        remainsPausedMessage:@"Handlers will still start as paused"
            unPausingMessage:@"Handlers will start as active due to the SDK being enabled"];
        return;
    }

    // Save new enabled state in activity state.
    selfI.activityState.enabled = enabled;
    [selfI writeActivityStateI:selfI];

    // Check if upon enabling install has been tracked.
    if (enabled) {
        if ([ADJUserDefaults getGdprForgetMe]) {
            [selfI setGdprForgetMe];
        } else {
            [selfI processCoppaComplianceI:selfI];

            [selfI processPreLaunchArraysI:selfI];

            [selfI checkLinkMeI:selfI];

            [selfI fetchAndProcessGoogleOdmInfoI:selfI];
        }

        if (![ADJUserDefaults getInstallTracked]) {
            double now = [NSDate.date timeIntervalSince1970];
            [self trackNewSessionI:now withActivityHandler:selfI];
        }
        NSData *pushTokenData = [ADJUserDefaults getPushTokenData];
        if (pushTokenData != nil && ![selfI.activityState.pushToken isEqualToString:[ADJUtil pushTokenDataAsString:pushTokenData]]) {
            [self setPushTokenData:pushTokenData];
        }
        NSString *pushTokenString = [ADJUserDefaults getPushTokenString];
        if (pushTokenString != nil && ![selfI.activityState.pushToken isEqualToString:pushTokenString]) {
            [self setPushTokenString:pushTokenString];
        }
        if (selfI.adjustConfig.isAdServicesEnabled == YES) {
            [selfI.adServicesManager checkForAdServicesAttribution];
        }
    }

    [selfI checkStatusI:selfI
           pausingState:!enabled
          pausingMessage:@"Pausing handlers due to SDK being disabled"
    remainsPausedMessage:@"Handlers remain paused"
        unPausingMessage:@"Resuming handlers due to SDK being enabled"];
}

- (void)processPreLaunchArraysI:(ADJActivityHandler *)selfI {
    if (selfI.cachedAdjustThirdPartySharingArray != nil
        && [selfI canTrackThirdPartySharing])
    {
        for (activityHandlerBlockI trackThirdPartySharingActionI
             in selfI.cachedAdjustThirdPartySharingArray)
        {
            trackThirdPartySharingActionI(selfI);
        }
    }
    selfI.cachedAdjustThirdPartySharingArray = nil;

    activityHandlerBlockI trackMeasurementConsentActionI = selfI.cachedLastMeasurementConsentAction;
    if (trackMeasurementConsentActionI != nil && [selfI canTrackMeasurementConsent]) {
        trackMeasurementConsentActionI(selfI);
    }
    selfI.cachedLastMeasurementConsentAction = nil;
}


- (void)setOfflineModeI:(ADJActivityHandler *)selfI
                offline:(BOOL)offline {
    // compare with the internal state
    if (![selfI hasChangedStateI:selfI
                   previousState:[selfI.internalState isOffline]
                       nextState:offline
                     trueMessage:@"Adjust already in offline mode"
                    falseMessage:@"Adjust already in online mode"])
    {
        return;
    }

    // save new offline state in internal state
    selfI.internalState.offline = offline;

    if (selfI.activityState == nil) {
        [selfI checkStatusI:selfI
               pausingState:offline
             pausingMessage:@"Handlers will start paused due to SDK being offline"
       remainsPausedMessage:@"Handlers will still start as paused"
           unPausingMessage:@"Handlers will start as active due to SDK being online"];
        return;
    }

    [selfI checkStatusI:selfI
           pausingState:offline
         pausingMessage:@"Pausing handlers to put SDK offline mode"
   remainsPausedMessage:@"Handlers remain paused"
       unPausingMessage:@"Resuming handlers to put SDK in online mode"];
}

- (void)isEnabledI:(ADJActivityHandler *)selfI withCompletionHandler:(ADJIsEnabledGetterBlock)completion {
    __block ADJIsEnabledGetterBlock localIsEnabledCallback = completion;
    [ADJUtil launchInMainThread:^{
        localIsEnabledCallback([selfI isEnabledI:selfI]);
    }];
}

- (BOOL)hasChangedStateI:(ADJActivityHandler *)selfI
           previousState:(BOOL)previousState
               nextState:(BOOL)nextState
             trueMessage:(NSString *)trueMessage
            falseMessage:(NSString *)falseMessage
{
    if (previousState != nextState) {
        return YES;
    }

    if (previousState) {
        [selfI.logger debug:trueMessage];
    } else {
        [selfI.logger debug:falseMessage];
    }

    return NO;
}

- (void)checkStatusI:(ADJActivityHandler *)selfI
        pausingState:(BOOL)pausingState
      pausingMessage:(NSString *)pausingMessage
remainsPausedMessage:(NSString *)remainsPausedMessage
    unPausingMessage:(NSString *)unPausingMessage
{
    // it is changing from an active state to a pause state
    if (pausingState) {
        [selfI.logger info:pausingMessage];
    }
    // check if it's remaining in a pause state
    else if ([selfI pausedI:selfI]) {
        [selfI.logger info:remainsPausedMessage];
    } else {
        // it is changing from a pause state to an active state
        [selfI.logger info:unPausingMessage];
    }

    [selfI updateHandlersStatusAndSendI:selfI];
}

- (void)processDeeplinkI:(ADJActivityHandler *)selfI
                deeplink:(ADJDeeplink *)deeplink
               clickTime:(NSDate *)clickTime {
    if (![selfI isEnabledI:selfI]) {
        return;
    }
    if ([ADJUtil isNull:deeplink]) {
        return;
    }
    if (![ADJUtil isDeeplinkValid:deeplink.deeplink]) {
        return;
    }

    NSArray *queryArray = [deeplink.deeplink.query componentsSeparatedByString:@"&"];
    if (queryArray == nil) {
        queryArray = @[];
    }

    NSMutableDictionary *adjustDeepLinks = [NSMutableDictionary dictionary];
    ADJAttribution *deeplinkAttribution = [[ADJAttribution alloc] init];
    BOOL isLinkAlreadyResolved = NO;
    for (NSString *fieldValuePair in queryArray) {
        [selfI readDeeplinkQueryStringI:selfI
                            queryString:fieldValuePair
                        adjustDeepLinks:adjustDeepLinks
                            attribution:deeplinkAttribution
                   isAdjustTrackerParam:&isLinkAlreadyResolved];
    }

    double now = [NSDate.date timeIntervalSince1970];
    double lastInterval = now - selfI.activityState.lastActivity;
    selfI.activityState.lastInterval = lastInterval;
    ADJPackageBuilder *clickBuilder =
    [[ADJPackageBuilder alloc] initWithPackageParams:selfI.packageParams
                                       activityState:selfI.activityState
                                              config:selfI.adjustConfig
                                    globalParameters:selfI.globalParameters
                               trackingStatusManager:selfI.trackingStatusManager
                            firstSessionDelayManager:selfI.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:selfI.isOdmEnabled
                    remoteTriggerCallbackImplemented:[selfI.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    clickBuilder.internalState = selfI.internalState;
    clickBuilder.deeplinkParameters = [adjustDeepLinks copy];
    clickBuilder.attribution = deeplinkAttribution;
    clickBuilder.clickTime = clickTime;
    clickBuilder.deeplink = [deeplink.deeplink absoluteString];
    clickBuilder.referrer = [deeplink.referrer absoluteString];

    ADJActivityPackage *clickPackage = [clickBuilder buildClickPackage:ADJClickSourceDeepLink];
    [selfI.sdkClickHandler sendSdkClick:clickPackage];

    if (isLinkAlreadyResolved && selfI.cachedDeeplinkResolutionCallback != nil) {
        ADJResolvedDeeplinkBlock callback = selfI.cachedDeeplinkResolutionCallback;
        [ADJUtil launchInMainThread:^{
            callback(deeplink.deeplink.absoluteString);
        }];
        selfI.cachedDeeplinkResolutionCallback = nil;
    }
}

- (BOOL)readDeeplinkQueryStringI:(ADJActivityHandler *)selfI
                     queryString:(NSString *)queryString
                 adjustDeepLinks:(NSMutableDictionary*)adjustDeepLinks
                     attribution:(ADJAttribution *)deeplinkAttribution
            isAdjustTrackerParam:(BOOL *)isAdjustTrackerParam
{
    NSArray* pairComponents = [queryString componentsSeparatedByString:@"="];
    if (pairComponents.count != 2) return NO;

    NSString* key = [pairComponents objectAtIndex:0];
    if ([key isEqualToString:@"adjust_t"] ||
        [key isEqualToString:@"adj_t"]) {
        *isAdjustTrackerParam = YES;
    }

    if (![key hasPrefix:kAdjustPrefix]) return NO;

    NSString *keyDecoded = [ADJAdditions adjUrlDecode:key];

    NSString* value = [pairComponents objectAtIndex:1];
    if (value.length == 0) return NO;

    NSString *valueDecoded = [ADJAdditions adjUrlDecode:value];
    if (!valueDecoded) return NO;

    NSString* keyWOutPrefix = [keyDecoded substringFromIndex:kAdjustPrefix.length];
    if (keyWOutPrefix.length == 0) return NO;

    if (![selfI trySetAttributionDeeplink:deeplinkAttribution withKey:keyWOutPrefix withValue:valueDecoded]) {
        [adjustDeepLinks setObject:valueDecoded forKey:keyWOutPrefix];
    }

    return YES;
}

- (BOOL)trySetAttributionDeeplink:(ADJAttribution *)deeplinkAttribution
                          withKey:(NSString *)key
                        withValue:(NSString*)value
{
    if ([key isEqualToString:@"tracker"]) {
        deeplinkAttribution.trackerName = value;
        return YES;
    }

    if ([key isEqualToString:@"campaign"]) {
        deeplinkAttribution.campaign = value;
        return YES;
    }

    if ([key isEqualToString:@"adgroup"]) {
        deeplinkAttribution.adgroup = value;
        return YES;
    }

    if ([key isEqualToString:@"creative"]) {
        deeplinkAttribution.creative = value;
        return YES;
    }

    return NO;
}

- (void)setPushTokenI:(ADJActivityHandler *)selfI
        pushTokenData:(NSData *)pushTokenData {
    if (![selfI isEnabledI:selfI]) {
        return;
    }
    if (!selfI.activityState) {
        return;
    }
    if (selfI.activityState.isGdprForgotten) {
        return;
    }

    NSString *pushTokenDataAsString = [ADJUtil pushTokenDataAsString:pushTokenData];

    if (pushTokenDataAsString == nil) {
        return;
    }
    if ([pushTokenDataAsString isEqualToString:selfI.activityState.pushToken]) {
        return;
    }

    // save new push token
    selfI.activityState.pushToken = pushTokenDataAsString;
    [selfI writeActivityStateI:selfI];

    // send info package
    double now = [NSDate.date timeIntervalSince1970];
    ADJPackageBuilder *infoBuilder =
    [[ADJPackageBuilder alloc] initWithPackageParams:selfI.packageParams
                                       activityState:selfI.activityState
                                              config:selfI.adjustConfig
                                    globalParameters:selfI.globalParameters
                               trackingStatusManager:selfI.trackingStatusManager
                            firstSessionDelayManager:selfI.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:selfI.isOdmEnabled
                    remoteTriggerCallbackImplemented:[selfI.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    infoBuilder.internalState = selfI.internalState;
    ADJActivityPackage *infoPackage = [infoBuilder buildInfoPackage:@"push"];
    [selfI.packageHandler addPackage:infoPackage];
    [selfI.packageHandler sendFirstPackage];

    // if push token was cached, remove it
    [ADJUserDefaults removePushToken];
}

- (void)setPushTokenI:(ADJActivityHandler *)selfI
      pushTokenString:(NSString *)pushTokenString {
    if (![selfI isEnabledI:selfI]) {
        return;
    }
    if (!selfI.activityState) {
        return;
    }
    if (selfI.activityState.isGdprForgotten) {
        return;
    }
    if (pushTokenString == nil) {
        return;
    }
    if ([pushTokenString isEqualToString:selfI.activityState.pushToken]) {
        return;
    }

    // save new push token
    selfI.activityState.pushToken = pushTokenString;
    [selfI writeActivityStateI:selfI];

    // send info package
    double now = [NSDate.date timeIntervalSince1970];
    ADJPackageBuilder *infoBuilder =
    [[ADJPackageBuilder alloc] initWithPackageParams:selfI.packageParams
                                       activityState:selfI.activityState
                                              config:selfI.adjustConfig
                                    globalParameters:selfI.globalParameters
                               trackingStatusManager:selfI.trackingStatusManager
                            firstSessionDelayManager:selfI.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:selfI.isOdmEnabled
                    remoteTriggerCallbackImplemented:[selfI.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    infoBuilder.internalState = selfI.internalState;
    ADJActivityPackage *infoPackage = [infoBuilder buildInfoPackage:@"push"];
    [selfI.packageHandler addPackage:infoPackage];
    [selfI.packageHandler sendFirstPackage];

    // if push token was cached, remove it
    [ADJUserDefaults removePushToken];
}

- (void)setGdprForgetMeI:(ADJActivityHandler *)selfI {
    if (![selfI isEnabledI:selfI]) {
        return;
    }
    if (!selfI.activityState) {
        return;
    }
    if (selfI.activityState.isGdprForgotten == YES) {
        [ADJUserDefaults removeGdprForgetMe];
        return;
    }

    selfI.activityState.isGdprForgotten = YES;
    [selfI writeActivityStateI:selfI];

    // Send GDPR package
    double now = [NSDate.date timeIntervalSince1970];
    ADJPackageBuilder *gdprBuilder =
    [[ADJPackageBuilder alloc] initWithPackageParams:selfI.packageParams
                                       activityState:selfI.activityState
                                              config:selfI.adjustConfig
                                    globalParameters:selfI.globalParameters
                               trackingStatusManager:selfI.trackingStatusManager
                            firstSessionDelayManager:selfI.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:selfI.isOdmEnabled
                    remoteTriggerCallbackImplemented:[selfI.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    gdprBuilder.internalState = selfI.internalState;
    ADJActivityPackage *gdprPackage = [gdprBuilder buildGdprPackage];
    [selfI.packageHandler addPackage:gdprPackage];
    [selfI.packageHandler sendFirstPackage];

    [ADJUserDefaults removeGdprForgetMe];
}

- (void)setTrackingStateOptedOutI:(ADJActivityHandler *)selfI {
    // In case of web opt out, once response from backend arrives isGdprForgotten field in this moment defaults to NO.
    // Set it to YES regardless of state, since at this moment it should be YES.
    selfI.activityState.isGdprForgotten = YES;
    [selfI writeActivityStateI:selfI];

    [selfI setEnabled:NO];
    [selfI.packageHandler flush];
}

- (void)checkLinkMeI:(ADJActivityHandler *)selfI {
#if TARGET_OS_IOS
    if (@available(iOS 15.0, *)) {
        if (selfI.adjustConfig.isLinkMeEnabled == NO) {
            [self.logger debug:@"LinkMe not allowed by client"];
            return;
        }
        if ([ADJUserDefaults getLinkMeChecked] == YES) {
            [self.logger debug:@"LinkMe already checked"];
            return;
        }
        if (selfI.internalState.isFirstLaunch == NO) {
            [self.logger debug:@"LinkMe only valid for install"];
            return;
        }
        if ([ADJUserDefaults getGdprForgetMe]) {
            [self.logger debug:@"LinkMe not happening for GDPR forgotten user"];
            return;
        }
        
        UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
        if ([pasteboard hasURLs] == NO) {
            [self.logger debug:@"LinkMe general board not found"];
            return;
        }
        
        NSURL *pasteboardUrl = [pasteboard URL];
        if (pasteboardUrl == nil) {
            [self.logger debug:@"LinkMe content not found"];
            return;
        }
        
        NSString *pasteboardUrlString = [pasteboardUrl absoluteString];
        if (pasteboardUrlString == nil) {
            [self.logger debug:@"LinkMe content could not be converted to string"];
            return;
        }
        
        // send sdk_click
        double now = [NSDate.date timeIntervalSince1970];
        ADJPackageBuilder *clickBuilder =
        [[ADJPackageBuilder alloc] initWithPackageParams:selfI.packageParams
                                           activityState:selfI.activityState
                                                  config:selfI.adjustConfig
                                        globalParameters:selfI.globalParameters
                                   trackingStatusManager:selfI.trackingStatusManager
                                firstSessionDelayManager:selfI.firstSessionDelayManager
                                               createdAt:now
                                              odmEnabled:selfI.isOdmEnabled
                        remoteTriggerCallbackImplemented:[selfI.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
        clickBuilder.internalState = selfI.internalState;
        clickBuilder.clickTime = [NSDate dateWithTimeIntervalSince1970:now];
        ADJActivityPackage *clickPackage = [clickBuilder buildClickPackage:ADJClickSourceLinkMe
                                                                 linkMeUrl:pasteboardUrlString];
        [selfI.sdkClickHandler sendSdkClick:clickPackage];
        
        [ADJUserDefaults setLinkMeChecked];
    } else {
        [self.logger warn:@"LinkMe feature is supported on iOS 15.0 and above"];
    }
#endif
}

- (void)sendGoogleOdmInfoI:(ADJActivityHandler *)selfI
                   odmInfo:(NSString *)odmInfo
                     error:(NSError *)error {

    BOOL bContinue = YES;

    if (![selfI isEnabledI:selfI]) {
        bContinue = NO;
    }
    if (!selfI.activityState) {
        bContinue = NO;
    }
    if (selfI.activityState.isGdprForgotten) {
        bContinue = NO;
    }

    if (!bContinue) {
        [selfI.odmManager completeProcessingOdmInfoWithSuccess:NO];
        return;
    }

    double now = [NSDate.date timeIntervalSince1970];
    ADJPackageBuilder *cb =
    [[ADJPackageBuilder alloc] initWithPackageParams:selfI.packageParams
                                       activityState:selfI.activityState
                                              config:selfI.adjustConfig
                                    globalParameters:selfI.globalParameters
                               trackingStatusManager:selfI.trackingStatusManager
                            firstSessionDelayManager:selfI.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:selfI.isOdmEnabled
                    remoteTriggerCallbackImplemented:[selfI.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    cb.internalState = selfI.internalState;
    ADJActivityPackage *clickPackage = [cb buildClickPackage:ADJClickSourceGoogleOdm
                                                     odmInfo:odmInfo
                                                       error:error];
    [selfI.sdkClickHandler sendSdkClick:clickPackage];
}


#pragma mark - private

- (BOOL)isEnabledI:(ADJActivityHandler *)selfI {
    if (selfI.activityState != nil) {
        return selfI.activityState.enabled;
    } else {
        return [selfI.internalState isEnabled];
    }
}

- (BOOL)isGdprForgottenI:(ADJActivityHandler *)selfI {
    if (selfI.activityState != nil) {
        return selfI.activityState.isGdprForgotten;
    } else {
        return NO;
    }
}

- (BOOL)itHasToUpdatePackagesAttDataI:(ADJActivityHandler *)selfI {
    if (selfI.activityState != nil) {
        return selfI.activityState.updatePackagesAttData;
    } else {
        return [selfI.internalState itHasToUpdatePackagesAttData];
    }
}

// returns whether or not the activity state should be written
- (BOOL)updateActivityStateI:(ADJActivityHandler *)selfI
                         now:(double)now {
    if (![selfI checkActivityStateI:selfI]) return NO;

    double lastInterval = now - selfI.activityState.lastActivity;

    // ignore late updates
    if (lastInterval > kSessionInterval) return NO;

    selfI.activityState.lastActivity = now;

    if (lastInterval < 0) {
        [selfI.logger error:@"Time travel!"];
        return YES;
    } else {
        selfI.activityState.sessionLength += lastInterval;
        selfI.activityState.timeSpent += lastInterval;
    }

    return YES;
}

- (void)writeActivityStateI:(ADJActivityHandler *)selfI
{
    if (selfI.activityState == nil) {
        return;
    }
    ADJActivityState *activityStateSnapshot = [selfI.activityState deepCopy];
    [ADJUtil writeObject:activityStateSnapshot
                fileName:kActivityStateFilename
              objectName:@"Activity state"
              syncObject:[ADJActivityState class]];
}

- (void)teardownActivityStateS
{
    @synchronized ([ADJActivityState class]) {
        if (self.activityState == nil) {
            return;
        }
        self.activityState = nil;
    }
}

- (void)writeAttributionI:(ADJActivityHandler *)selfI {
    @synchronized ([ADJAttribution class]) {
        if (selfI.attribution == nil) {
            return;
        }
        ADJAttribution *attributionSnapshot = [selfI.attribution copy];
        [ADJUtil writeObject:attributionSnapshot
                    fileName:kAttributionFilename
                  objectName:@"Attribution"
                  syncObject:[ADJAttribution class]];
    }
}

- (void)teardownAttributionS
{
    @synchronized ([ADJAttribution class]) {
        if (self.attribution == nil) {
            return;
        }
        self.attribution = nil;
    }
}

- (void)writeEventsMetadataI:(ADJActivityHandler *)selfI {
    @synchronized ([ADJEventMetadata class]) {
        if (selfI.eventsMetadata == nil) {
            return;
        }
        ADJEventMetadata *eventsMetadataSnapshot = [selfI.eventsMetadata deepCopy];
        [ADJUtil writeObject:eventsMetadataSnapshot
                    fileName:kEventMetadataFilename
                  objectName:@"Event metadata"
                  syncObject:[ADJEventMetadata class]];
    }
}

- (void)teardownEventsMetadataS
{
    @synchronized ([ADJEventMetadata class]) {
        if (self.eventsMetadata == nil) {
            return;
        }
        self.eventsMetadata = nil;
    }
}


- (void)readActivityState {
    [NSKeyedUnarchiver setClass:[ADJActivityState class] forClassName:@"AIActivityState"];
    NSSet<Class> *allowedClasses = [NSSet setWithObjects:[ADJActivityState class], nil];
    self.activityState = [ADJUtil readObject:kActivityStateFilename
                                  objectName:@"Activity state"
                                     classes:allowedClasses
                                  syncObject:[ADJActivityState class]];
}

- (void)readAttribution {
    NSSet<Class> *allowedClasses = [NSSet setWithObjects:[ADJAttribution class], nil];
    self.attribution = [ADJUtil readObject:kAttributionFilename
                                objectName:@"Attribution"
                                   classes:allowedClasses
                                syncObject:[ADJAttribution class]];
}

- (void)readThirdPartySharingResult {
    self.thirdPartySharingResult = [ADJUserDefaults getThirdPartySharingResult];
}

- (void)readEventsMetadata {
    [ADJUtil launchSynchronisedWithObject:[ADJEventMetadata class]
                                    block:^{
        NSSet<Class> *allowedClasses = [NSSet setWithObjects:[ADJEventMetadata class], nil];
        self.eventsMetadata = [ADJUtil readObject:kEventMetadataFilename
                                       objectName:@"Event metadata"
                                          classes:allowedClasses
                                       syncObject:[ADJEventMetadata class]];
        if (self.eventsMetadata == nil) {
            self.eventsMetadata = [[ADJEventMetadata alloc] init];
        }
    }];
}

- (void)writeGlobalCallbackParametersI:(ADJActivityHandler *)selfI {
    @synchronized ([ADJGlobalParameters class]) {
        if (selfI.globalParameters == nil) {
            return;
        }
        NSMutableDictionary *callbackParametersSnapshot =
            [[ADJUtil dictionaryDeepCopy:selfI.globalParameters.callbackParameters] mutableCopy];
        [ADJUtil writeObject:callbackParametersSnapshot
                    fileName:kGlobalCallbackParametersFilename
                  objectName:@"Global Callback parameters"
                  syncObject:[ADJGlobalParameters class]];
    }
}

- (void)writeGlobalPartnerParametersI:(ADJActivityHandler *)selfI {
    @synchronized ([ADJGlobalParameters class]) {
        if (selfI.globalParameters == nil) {
            return;
        }
        NSMutableDictionary *partnerParametersSnapshot =
            [[ADJUtil dictionaryDeepCopy:selfI.globalParameters.partnerParameters] mutableCopy];
        [ADJUtil writeObject:partnerParametersSnapshot
                    fileName:kGlobalPartnerParametersFilename
                  objectName:@"Global Partner parameters"
                  syncObject:[ADJGlobalParameters class]];
    }
}

- (void)teardownAllGlobalParametersS {
    @synchronized ([ADJGlobalParameters class]) {
        if (self.globalParameters == nil) {
            return;
        }
        [self.globalParameters.callbackParameters removeAllObjects];
        [self.globalParameters.partnerParameters removeAllObjects];
        self.globalParameters = nil;
    }
}

- (void)readGlobalCallbackParametersI:(ADJActivityHandler *)selfI {
    NSSet<Class> *allowedClasses = [NSSet setWithObjects:[NSDictionary class], [NSMutableDictionary class], [NSString class], nil];
    NSDictionary *callbackParameters = [ADJUtil readObject:kGlobalCallbackParametersFilename
                                                objectName:@"Global Callback parameters"
                                                   classes:allowedClasses
                                                syncObject:[ADJGlobalParameters class]];
    selfI.globalParameters.callbackParameters = callbackParameters != nil ? [callbackParameters mutableCopy] : nil;
}

- (void)readGlobalPartnerParametersI:(ADJActivityHandler *)selfI {
    NSSet<Class> *allowedClasses = [NSSet setWithObjects:[NSDictionary class], [NSMutableDictionary class], [NSString class], nil];
    NSDictionary *partnerParameters = [ADJUtil readObject:kGlobalPartnerParametersFilename
                                               objectName:@"Global Partner parameters"
                                                  classes:allowedClasses
                                               syncObject:[ADJGlobalParameters class]];
    selfI.globalParameters.partnerParameters = partnerParameters != nil ? [partnerParameters mutableCopy] : nil;
}

# pragma mark - handlers status
- (void)updateHandlersStatusAndSendI:(ADJActivityHandler *)selfI {
    // check if it should stop sending
    if (![selfI toSendI:selfI]) {
        [selfI pauseSendingI:selfI];
        return;
    }

    [selfI resumeSendingI:selfI];

    // try to send
    [selfI.packageHandler sendFirstPackage];
}

- (void)pauseSendingI:(ADJActivityHandler *)selfI {
    [selfI.attributionHandler pauseSending];
    [selfI.packageHandler pauseSending];
    // the conditions to pause the sdk click handler are less restrictive
    // it's possible for the sdk click handler to be active while others are paused
    if (![selfI toSendI:selfI]) {
        [selfI.sdkClickHandler pauseSending];
        [selfI.purchaseVerificationHandler pauseSending];
    } else {
        [selfI.sdkClickHandler resumeSending];
        [selfI.purchaseVerificationHandler resumeSending];
    }
}

- (void)resumeSendingI:(ADJActivityHandler *)selfI {
    [selfI.attributionHandler resumeSending];
    [selfI.packageHandler resumeSending];
    [selfI.sdkClickHandler resumeSending];
    [selfI.purchaseVerificationHandler resumeSending];
}

- (BOOL)pausedI:(ADJActivityHandler *)selfI {
    return [selfI.internalState isOffline]                  // it's offline
    || ![selfI isEnabledI:selfI]                            // is disabled
    || [selfI.internalState isWaitingForAttStatus];         // Waiting for ATT status
}

- (BOOL)toSendI:(ADJActivityHandler *)selfI {
    // don't send when it's paused
    if ([selfI pausedI:selfI]) {
        return NO;
    }

    // has the option to send in the background -> is to send
    if (selfI.adjustConfig.isSendingInBackgroundEnabled) {
        return YES;
    }

    // doesn't have the option -> depends on being on the background/foreground
    return [selfI.internalState isInForeground];
}

- (void)setAskingAttributionI:(ADJActivityHandler *)selfI
            askingAttribution:(BOOL)askingAttribution
{
    selfI.activityState.askingAttribution = askingAttribution;
    [selfI writeActivityStateI:selfI];
}

# pragma mark - timer
- (void)startForegroundTimerI:(ADJActivityHandler *)selfI {
    // don't start the timer when it's disabled
    if (![selfI isEnabledI:selfI]) {
        return;
    }

    [selfI.foregroundTimer resume];
}

- (void)stopForegroundTimerI:(ADJActivityHandler *)selfI {
    [selfI.foregroundTimer suspend];
}

- (void)foregroundTimerFiredI:(ADJActivityHandler *)selfI {
    // stop the timer cycle when it's disabled
    if (![selfI isEnabledI:selfI]) {
        [selfI stopForegroundTimerI:selfI];
        return;
    }

    if ([selfI toSendI:selfI]) {
        [selfI.packageHandler sendFirstPackage];
    }

    double now = [NSDate.date timeIntervalSince1970];
    if ([selfI updateActivityStateI:selfI now:now]) {
        [selfI writeActivityStateI:selfI];
    }

    [selfI.trackingStatusManager updateAndTrackAttStatus];
}

- (void)startBackgroundTimerI:(ADJActivityHandler *)selfI {
    if (selfI.backgroundTimer == nil) {
        return;
    }

    // check if it can send in the background
    if (![selfI toSendI:selfI]) {
        return;
    }

    // background timer already started
    if ([selfI.backgroundTimer fireIn] > 0) {
        return;
    }

    [selfI.backgroundTimer startIn:kBackgroundTimerInterval];
}

- (void)stopBackgroundTimerI:(ADJActivityHandler *)selfI {
    if (selfI.backgroundTimer == nil) {
        return;
    }

    [selfI.backgroundTimer cancel];
}

- (void)backgroundTimerFiredI:(ADJActivityHandler *)selfI {
    if ([selfI toSendI:selfI]) {
        [selfI.packageHandler sendFirstPackage];
    }
}

#pragma mark - waiting for ATT status

- (void)activateWaitingForAttStatusI:(ADJActivityHandler *)selfI {
    if (![selfI.internalState isWaitingForAttStatus]) {
        return;
    }
    [selfI.trackingStatusManager setAppInActiveState:YES];
}

- (void)pauseWaitingForAttStatusI:(ADJActivityHandler *)selfI {
    if (![selfI.internalState isWaitingForAttStatus]) {
        return;
    }
    [selfI.trackingStatusManager setAppInActiveState:NO];
}

- (void)resumeActivityFromWaitingForAttStatusI:(ADJActivityHandler *)selfI  {
    // update packages in queue
    [selfI updatePackagesAttStatusAndIdfaI:selfI];
    // update waiting for ATT status flag
    selfI.internalState.waitingForAttStatus = NO;
    // update the status and try to send first package
    [selfI updateHandlersStatusAndSendI:selfI];
}

- (void)updatePackagesAttStatusAndIdfaI:(ADJActivityHandler *)selfI {
    // Only in case ATT status is accessible (ADJConfig's isAppTrackingTransparencyUsageEnabled)
    // and not ATTrackingManagerAuthorizationStatusNotDetermined (0), update it in packages.
    int attStatus = [selfI.trackingStatusManager attStatus];
    if (attStatus > 0) {
        [selfI.packageHandler updatePackagesWithAttStatus:attStatus];
        [selfI.sdkClickHandler updatePackagesWithAttStatus:attStatus];
        [selfI.purchaseVerificationHandler updatePackagesWithAttStatus:attStatus];
        
        // change happend from non-3 to 3
        if (attStatus == 3) {
            [self.logger debug:@"ATT status changed from 0 to 3, triggering AdServices re-check"];
            [selfI.adServicesManager forceRecheckAdServicesAttribution];
        }
    }

    selfI.internalState.updatePackagesAttData = NO;
    if (selfI.activityState != nil) {
        selfI.activityState.updatePackagesAttData = NO;
        [selfI writeActivityStateI:selfI];
    }
}

#pragma mark - session parameters
- (void)addGlobalCallbackParameterI:(ADJActivityHandler *)selfI
                              param:(NSString *)param
                             forKey:(NSString *)key {
    if (![ADJUtil isValidParameter:key
                     attributeType:@"key"
                     parameterName:@"Global Callback"]) {
        return;
    }

    if (![ADJUtil isValidParameter:param
                     attributeType:@"value"
                     parameterName:@"Global Callback"]) {
        return;
    }

    if (selfI.globalParameters.callbackParameters == nil) {
        selfI.globalParameters.callbackParameters = [NSMutableDictionary dictionary];
    }

    NSString *oldValue = [selfI.globalParameters.callbackParameters objectForKey:key];

    if (oldValue != nil) {
        if ([oldValue isEqualToString:param]) {
            [selfI.logger verbose:@"Key %@ already present with the same value", key];
            return;
        }
        [selfI.logger warn:@"Key %@ will be overwritten", key];
    }

    [selfI.globalParameters.callbackParameters setObject:param forKey:key];
    [selfI writeGlobalCallbackParametersI:selfI];
}

- (void)addGlobalPartnerParameterI:(ADJActivityHandler *)selfI
                               param:(NSString *)param
                             forKey:(NSString *)key {
    if (![ADJUtil isValidParameter:key
                     attributeType:@"key"
                     parameterName:@"Global Partner"]) {
        return;
    }

    if (![ADJUtil isValidParameter:param
                     attributeType:@"value"
                     parameterName:@"Global Partner"]) {
        return;
    }

    if (selfI.globalParameters.partnerParameters == nil) {
        selfI.globalParameters.partnerParameters = [NSMutableDictionary dictionary];
    }

    NSString *oldValue = [selfI.globalParameters.partnerParameters objectForKey:key];

    if (oldValue != nil) {
        if ([oldValue isEqualToString:param]) {
            [selfI.logger verbose:@"Key %@ already present with the same value", key];
            return;
        }
        [selfI.logger warn:@"Key %@ will be overwritten", key];
    }


    [selfI.globalParameters.partnerParameters setObject:param forKey:key];
    [selfI writeGlobalPartnerParametersI:selfI];
}

- (void)removeGlobalCallbackParameterI:(ADJActivityHandler *)selfI
                                forKey:(NSString *)key {
    if (![ADJUtil isValidParameter:key
                     attributeType:@"key"
                     parameterName:@"Global Callback"]) return;

    if (selfI.globalParameters.callbackParameters == nil) {
        [selfI.logger warn:@"Global Callback parameters are not set"];
        return;
    }

    NSString *oldValue = [selfI.globalParameters.callbackParameters objectForKey:key];
    if (oldValue == nil) {
        [selfI.logger warn:@"Key %@ does not exist", key];
        return;
    }

    [selfI.logger debug:@"Key %@ will be removed", key];
    [selfI.globalParameters.callbackParameters removeObjectForKey:key];
    [selfI writeGlobalCallbackParametersI:selfI];
}

- (void)removeGlobalPartnerParameterI:(ADJActivityHandler *)selfI
                               forKey:(NSString *)key {
    if (![ADJUtil isValidParameter:key
                     attributeType:@"key"
                     parameterName:@"Global Partner"]) {
        return;
    }

    if (selfI.globalParameters.partnerParameters == nil) {
        [selfI.logger warn:@"Global Partner parameters are not set"];
        return;
    }

    NSString *oldValue = [selfI.globalParameters.partnerParameters objectForKey:key];
    if (oldValue == nil) {
        [selfI.logger warn:@"Key %@ does not exist", key];
        return;
    }

    [selfI.logger debug:@"Key %@ will be removed", key];
    [selfI.globalParameters.partnerParameters removeObjectForKey:key];
    [selfI writeGlobalPartnerParametersI:selfI];
}

- (void)removeGlobalCallbackParametersI:(ADJActivityHandler *)selfI {
    if (selfI.globalParameters.callbackParameters == nil) {
        [selfI.logger warn:@"Global Callback parameters are not set"];
        return;
    }
    selfI.globalParameters.callbackParameters = nil;
    [selfI writeGlobalCallbackParametersI:selfI];
}

- (void)removeGlobalPartnerParametersI:(ADJActivityHandler *)selfI {
    if (selfI.globalParameters.partnerParameters == nil) {
        [selfI.logger warn:@"Global Partner parameters are not set"];
        return;
    }
    selfI.globalParameters.partnerParameters = nil;
    [selfI writeGlobalPartnerParametersI:selfI];
}

- (void)setExternalUserIdI:(ADJActivityHandler *)selfI
            externalUserId:(NSString *)externalUserId {
    selfI.internalState.externalUserId = externalUserId;
}

- (void)removeExternalUserIdI:(ADJActivityHandler *)selfI {
    selfI.internalState.externalUserId = @"";
}

- (void)preLaunchActionsI:(ADJActivityHandler *)selfI
    preLaunchActionsArray:(NSMutableArray *)preLaunchActionsArray
{
    for (activityHandlerBlockI activityHandlerActionI in preLaunchActionsArray) {
        activityHandlerActionI(selfI);
    }
    [preLaunchActionsArray removeAllObjects];
}

#pragma mark - notifications
- (void)addNotificationObserver {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;

    [center removeObserver:self];
    [center addObserver:self
               selector:@selector(applicationDidBecomeActive)
                   name:UIApplicationDidBecomeActiveNotification
                 object:nil];

    [center addObserver:self
               selector:@selector(applicationWillResignActive)
                   name:UIApplicationWillResignActiveNotification
                 object:nil];

    [center addObserver:self
               selector:@selector(removeNotificationObserver)
                   name:UIApplicationWillTerminateNotification
                 object:nil];
}

- (void)removeNotificationObserver {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

#pragma mark - checks

- (BOOL)shouldProcessEventI:(ADJActivityHandler *)selfI
        withDeduplicationId:(NSString *)deduplicationId {
    if (deduplicationId == nil || deduplicationId.length == 0) {
        return YES; // no deduplication ID given
    }

    if ([selfI.activityState eventDeduplicationIdExists:deduplicationId]) {
        [selfI.logger info:@"Skipping duplicate event with deduplication ID '%@'", deduplicationId];
        [selfI.logger verbose:@"Found deduplication ID in %@", selfI.activityState.eventDeduplicationIds];
        return NO; // deduplication ID found -> used already
    }

    [selfI.logger verbose:@"Adding deduplication ID [%@] to array [%@]",
     deduplicationId,
     self.activityState.eventDeduplicationIds];

    [selfI.activityState addEventDeduplicationId:deduplicationId];
    // activity state will get written by caller
    return YES;
}

- (BOOL)checkEventI:(ADJActivityHandler *)selfI
              event:(ADJEvent *)event {
    if (event == nil) {
        [selfI.logger error:@"Event missing"];
        return NO;
    }

    if (![event isValid]) {
        [selfI.logger error:@"Event not initialized correctly"];
        return NO;
    }

    return YES;
}

- (BOOL)checkActivityStateI:(ADJActivityHandler *)selfI {
    if (selfI.activityState == nil) {
        [selfI.logger error:@"Missing activity state"];
        return NO;
    }
    return YES;
}

- (BOOL)checkAdRevenueI:(ADJActivityHandler *)selfI
              adRevenue:(ADJAdRevenue *)adRevenue {
    if (adRevenue == nil) {
        [selfI.logger error:@"Ad revenue missing"];
        return NO;
    }

    if (![adRevenue isValid]) {
        [selfI.logger error:@"Ad revenue not initialized correctly"];
        return NO;
    }

    return YES;
}

- (void)checkConversionValue:(ADJResponseData *)responseData {
    if (!self.adjustConfig.isSkanAttributionEnabled) {
        return;
    }
    if (responseData.jsonResponse == nil) {
        return;
    }

    NSNumber *conversionValue = [responseData.jsonResponse objectForKey:kSkanConversionValueResponseKey];
    if (!conversionValue) {
        return;
    }
    NSString *coarseValue = [responseData.jsonResponse objectForKey:kSkanCoarseValueResponseKey];
    NSNumber *lockWindow = [responseData.jsonResponse objectForKey:kSkanLockWindowResponseKey];

    [[ADJSKAdNetwork getInstance] updateConversionValue:conversionValue
                                            coarseValue:coarseValue
                                             lockWindow:lockWindow
                                                 source:ADJSkanSourceBackend
                                  withCompletionHandler:^(NSDictionary * _Nonnull result) {
        [self invokeClientSkanUpdateCallbackWithResult:result];
    }];
}

- (void)updateAndTrackAttStatusFromUserCallback:(int)newAttStatusFromUser {
    [self.firstSessionDelayManager processApiAction:@"request app tracking authorization"
                                        isPreLaunch:NO
                                          withBlock:^(ADJActivityHandler * selfI) {
        [selfI.trackingStatusManager updateAndTrackAttStatusFromUserCallback:newAttStatusFromUser];
    }];
}

- (void)processCoppaComplianceI:(ADJActivityHandler *)selfI {
    if (!selfI.adjustConfig.isCoppaComplianceEnabled) {
        [self resetThirdPartySharingCoppaActivityStateI:selfI];
        return;
    }

    if (![selfI shouldDisableThirdPartySharingWhenCoppaEnabled:selfI]) {
        return;
    }

    selfI.activityState.isThirdPartySharingDisabledForCoppa = YES;
    [selfI writeActivityStateI:selfI];
    
    ADJThirdPartySharing *thirdPartySharing =
    [[ADJThirdPartySharing alloc] initWithIsEnabled:[NSNumber numberWithBool:NO]];
    
    double now = [NSDate.date timeIntervalSince1970];
    
    // build package
    ADJPackageBuilder *tpsBuilder =
    [[ADJPackageBuilder alloc] initWithPackageParams:selfI.packageParams
                                       activityState:selfI.activityState
                                              config:selfI.adjustConfig
                                    globalParameters:selfI.globalParameters
                               trackingStatusManager:selfI.trackingStatusManager
                            firstSessionDelayManager:selfI.firstSessionDelayManager
                                           createdAt:now
                                          odmEnabled:selfI.isOdmEnabled
                    remoteTriggerCallbackImplemented:[selfI.adjustDelegate respondsToSelector:@selector(adjustRemoteTriggerReceived:)]];
    tpsBuilder.internalState = selfI.internalState;

    ADJActivityPackage *dtpsPackage = [tpsBuilder buildThirdPartySharingPackage:thirdPartySharing
                                                                 externalUserId:selfI.internalState.externalUserId];
    [selfI.packageHandler addPackage:dtpsPackage];
    [selfI.packageHandler sendFirstPackage];
}

- (void)resetThirdPartySharingCoppaActivityStateI:(ADJActivityHandler *)selfI {
    if (selfI.activityState == nil) {
        return;
    }
    
    if(selfI.activityState.isThirdPartySharingDisabledForCoppa) {
        selfI.activityState.isThirdPartySharingDisabledForCoppa = NO;
        [selfI writeActivityStateI:selfI];
    }
}

- (BOOL)shouldDisableThirdPartySharingWhenCoppaEnabled:(ADJActivityHandler *)selfI {
    if (selfI.activityState == nil) {
        return NO;
    }
    if (![selfI isEnabledI:selfI]) {
        return NO;
    }
    if (selfI.activityState.isGdprForgotten) {
        return NO;
    }
    
    return !selfI.activityState.isThirdPartySharingDisabledForCoppa;
}

- (void)invokeClientSkanUpdateCallbackWithResult:(NSDictionary * _Nonnull)result {
    NSDictionary *conversionParams = [result objectForKey:ADJSkanClientCallbackParamsKey];
    // Ping the callback method if implemented
    if ([self.adjustDelegate respondsToSelector:@selector(adjustSkanUpdatedWithConversionData:)]) {
        [self.logger debug:@"Launching delegate's method adjustSkanUpdatedWithConversionData:"];
        [ADJUtil launchInMainThread:^{
            [self.adjustDelegate adjustSkanUpdatedWithConversionData:conversionParams];
        }];
    }
}

- (void)endFirstSessionDelay {
    [self.firstSessionDelayManager endFirstSessionDelay];
}

- (BOOL)isOdmEnabled { 
    return (self.odmManager != nil);
}


- (void)fetchAndProcessGoogleOdmInfoI:(ADJActivityHandler *)selfI {
    if (!selfI.isOdmEnabled) {
        return;
    }

    [selfI.odmManager handleFetchedOdmInfoWithCompletionHandler:^(NSString * _Nullable odmInfo,
                                                                  NSError * _Nullable error) {
        [selfI sendGoogleOdmInfo:odmInfo error:error];
    }];
}

- (void)updateGoogleOdmInfoProcessedState:(ADJResponseData *)responseData {
    if (!self.isOdmEnabled) {
        return;
    }

    if (responseData.sdkClickPackage == nil) {
        [self.logger verbose:@"Cannot update Google ODM Info processing state - no sdkClickObject is found in responseData."];
        return;
    }

    NSString *source = responseData.sdkClickPackage.parameters[@"source"];
    if ([ADJUtil isNotNull:source] && [source isEqualToString:ADJClickSourceGoogleOdm]) {
        [self.odmManager completeProcessingOdmInfoWithSuccess:(responseData.jsonResponse != nil)];
    }
}

@end

typedef NS_ENUM(NSUInteger, ADJDelayState) {
    ADJDelayStateNotStarted = 0,
    ADJDelayStateNotSet = 1,
    ADJDelayStateStarted = 2,
    ADJDelayStateEnded = 3
};

@interface ADJFirstSessionDelayManager ()

@property (nonatomic, readonly, weak) ADJActivityHandler *activityHandler;
@property (nonatomic, assign) ADJDelayState delayState;

@property (nonatomic, nonnull, strong) NSMutableArray<selfInjectedBlock> *apiActions;
@property (nonatomic, copy) void (^initBlock)(ADJActivityHandler * selfI, BOOL isInactive);

@end

@implementation ADJFirstSessionDelayManager {
    atomic_bool _isWaitingForMainThread;
}

// constructors
- (nonnull instancetype)initWithActivityHandler:(nonnull ADJActivityHandler *)activityHandler {
    self = [super init];

    _activityHandler = activityHandler;
    atomic_init(&_isWaitingForMainThread, false);

    _apiActions = [NSMutableArray new];

    if (activityHandler.internalState.isFirstLaunch &&
        activityHandler.adjustConfig.isFirstSessionDelayEnabled)
    {
        _delayState = ADJDelayStateNotStarted;
    } else {
        _delayState = ADJDelayStateNotSet;
    }

    return self;
}

- (void)delayOrInitWithBlock:
    (void (^_Nonnull)(ADJActivityHandler *_Nonnull selfI, BOOL isInactive))initBlock
{
    ADJActivityHandler *strongActivityHandler = self.activityHandler;
    if (strongActivityHandler == nil) {
        return;
    }

    if (self.delayState == ADJDelayStateNotStarted) {
        self.initBlock = initBlock;
        self.delayState = ADJDelayStateStarted;
        return;
    }

    if (self.delayState == ADJDelayStateNotSet) {
        [self initSdkBlock:initBlock strongActivityHandler:strongActivityHandler];
        return;
    }
}

- (void)endFirstSessionDelay {
    if (self.delayState != ADJDelayStateStarted) {
        return;
    }
    self.delayState = ADJDelayStateEnded;

    ADJActivityHandler *strongActivityHandler = self.activityHandler;
    if (strongActivityHandler == nil) {
        return;
    }

    [self initSdkBlock:self.initBlock strongActivityHandler:strongActivityHandler];

    return;
}

- (void)setCoppaComplianceInDelay:(BOOL)isCoppaComplianceEnabled {
    if (self.delayState != ADJDelayStateStarted) {
        return;
    }

    ADJActivityHandler *strongActivityHandler = self.activityHandler;
    if (strongActivityHandler == nil) {
        return;
    }

    strongActivityHandler.adjustConfig.isCoppaComplianceEnabled = isCoppaComplianceEnabled;
}

- (void)setExternalDeviceIdInDelay:(nullable NSString *)externalDeviceId {
    if (self.delayState != ADJDelayStateStarted) {
        return;
    }

    ADJActivityHandler *strongActivityHandler = self.activityHandler;
    if (strongActivityHandler == nil) {
        return;
    }

    strongActivityHandler.adjustConfig.externalDeviceId = externalDeviceId;
}

- (void)processApiAction:(NSString *)actionName
             isPreLaunch:(BOOL)isPreLaunch
               withBlock:(selfInjectedBlock)block {
    ADJActivityHandler *strongActivityHandler = self.activityHandler;
    if (strongActivityHandler == nil) {
        return;
    }

    if (self.delayState == ADJDelayStateStarted) {
        [strongActivityHandler.logger debug:
         @"Enqueuing \"%@\" action to be executed after first session delay ends", actionName];
        if (isPreLaunch) {
            [strongActivityHandler.savedPreLaunch.preLaunchActionsArray addObject:block];
        } else {
            [self.apiActions addObject:block];
        }
    } else if (atomic_load_explicit(&_isWaitingForMainThread, __ATOMIC_ACQUIRE)) {
        [ADJUtil launchInQueue:strongActivityHandler.internalQueue
                    selfInject:strongActivityHandler
                         block:^(ADJActivityHandler *activityHandler)
         {
            if (atomic_load_explicit(&self->_isWaitingForMainThread, __ATOMIC_ACQUIRE)) {
                [self.apiActions addObject:block];
            } else {
                block(activityHandler);
            }
        }];
    } else {
        [ADJUtil launchInQueue:strongActivityHandler.internalQueue
                    selfInject:strongActivityHandler
                         block:block];
    }
}

- (BOOL)wasSet {
    return self.delayState != ADJDelayStateNotSet;
}

- (void)initSdkBlock:
    (void (^_Nonnull)(ADJActivityHandler *_Nonnull selfI, BOOL isInactive))initBlock
    strongActivityHandler:(ADJActivityHandler *)strongActivityHandler
{
    atomic_store_explicit(&_isWaitingForMainThread, true, __ATOMIC_RELEASE);

    [ADJUtil launchInMainThreadWithInactive:^(BOOL isInactive) {
        [ADJUtil launchInQueue:strongActivityHandler.internalQueue
                    selfInject:strongActivityHandler
                         block:^(ADJActivityHandler * selfI)
        {
            atomic_store_explicit(&self->_isWaitingForMainThread, false, __ATOMIC_RELEASE);

            initBlock(selfI, isInactive);

            for (selfInjectedBlock apiAction in self.apiActions) {
                apiAction(selfI);
            }
        }];
    }];
}

@end


@interface ADJTrackingStatusManager ()
@property (nonatomic, readonly, weak) ADJActivityHandler *activityHandler;
@property (nonatomic, assign) BOOL activeState;
@property (nonatomic, strong) dispatch_queue_t waitingForAttQueue;
@end

@implementation ADJTrackingStatusManager
// constructors
- (instancetype)initWithActivityHandler:(ADJActivityHandler *)activityHandler {
    self = [super init];

    _activityHandler = activityHandler;
    _waitingForAttQueue = dispatch_queue_create(kWaitingForAttQueueName, DISPATCH_QUEUE_SERIAL);

    return self;
}

// public api
- (BOOL)isAttSupported {
    return [ADJUtil isAppTrackingTransparencySupported];
}

- (BOOL)isTrackingEnabled {
    return [ADJUtil trackingEnabled];
}

- (int)updateAndGetAttStatus {
    int attStatus = [self attStatus];
    [self updateAttStatus:attStatus];
    return attStatus;
}

- (void)updateAndTrackAttStatus {
    [self updateAndTrackAttStatusWithStatus:[self attStatus]];
}

- (void)updateAndTrackAttStatusFromUserCallback:(int)attStatusFromUser {
    [self updateAndTrackAttStatusWithStatus:attStatusFromUser];
}

- (void)setAppInActiveState:(BOOL)activeState {
    dispatch_async(self.waitingForAttQueue, ^{
        // skip in case active state didn't change
        if (self.activeState == activeState) {
            return;
        }
        self.activeState = activeState;
        if (self.activeState) {
            [self startWaitingForAttStatus];
        }
    });
}

- (BOOL)shouldWaitForAttStatus {
    if (self.activityHandler.adjustConfig.isFirstSessionDelayEnabled) {
        return NO;
    }

    if (![ADJUtil isAppTrackingTransparencySupported]) {
        return NO;
    }

    // check current ATT status
    int attStatus = [self attStatus];
    // if attStatus is !=0 means:
    // - consent changed from ATTrackingManagerAuthorizationStatusNotDetermined ( attStatus > 0 )
    // or
    // - App Tracking Transparency framework usage is disabled ( attStatus == -1 )
    // In these cases:
    // 1. NO returned
    // 2. ATT Waiting related stuff is removed from UserDefaults as irrelevant.
    if (attStatus != 0) {
        // Delete att_waiting_seconds key from UserDefaults.
        [ADJUserDefaults removeAttWaitingRemainingSeconds];
        return NO;
    }

    BOOL keyExists = [ADJUserDefaults attWaitingRemainingSecondsKeyExists];
    // check ATT timeout configuration
    if (self.activityHandler.adjustConfig.attConsentWaitingInterval == 0) {
        // ATT timmeout is not configured in ADJConfig for current SDK running session.
        // Already existing NSUserDefaults key means ATT timeout was configured in the previous SDK initialization.
        // Setting `0` to the NSUserDefaults key for skipping ATT waiting configuration in next SDK initializations,
        // no matter it is confgured in Adjust configuration or not.
        if (keyExists) {
            [ADJUserDefaults setAttWaitingRemainingSeconds:0];
        }
        return NO;
    }

    // Setting timeout value according to configured/predefined_limit number of seconds.
    NSUInteger timeoutSec = (self.activityHandler.adjustConfig.attConsentWaitingInterval <= kWaitingForAttStatusLimitSeconds) ?
    self.activityHandler.adjustConfig.attConsentWaitingInterval : kWaitingForAttStatusLimitSeconds;
    if (keyExists && [ADJUserDefaults getAttWaitingRemainingSeconds] == 0) {
        // Existing NSUserDefaults key with `0` value means:
        // OR timeout has elapsed and user didn't succeed to invoke ATT dialog during this time
        // OR SDK already has been initialized without AttTimeout.
        // We are skipping this ATT status waiting logic.
        return NO;
    }

    // NSUserDefaults key doesn't exist means => first SDK init with timeout configured).
    // OR
    // NSUserDefaults key exists with value > 0 means => application was killed before the timeout has been elapsed.

    // We have to set the configured waiting timeout and start ATT status monitoring logic.
    [ADJUserDefaults setAttWaitingRemainingSeconds:timeoutSec];

    return YES;
}

// internal methods
- (int)attStatus {
    int attStatus = -1;
    if (self.activityHandler.adjustConfig.isAppTrackingTransparencyUsageEnabled) {
        attStatus = [ADJUtil attStatus];
    }
    return attStatus;
}

- (void)updateAndTrackAttStatusWithStatus:(int)status {
    BOOL statusHasBeenUpdated = [self updateAttStatus:status];
    if (statusHasBeenUpdated) {
        [self.activityHandler trackAttStatusUpdate];
        
        // if status has changed to 3, re-fetch ASA token
        if (status == 3) {
            [self.activityHandler forceRecheckAdServicesAttribution];
        }
    }
}

- (BOOL)updateAttStatus:(int)readAttStatus {
    if (readAttStatus < 0) {
        return NO;
    }

    ADJActivityState *activityStateSnapshot = [self.activityHandler activityStateCopy];
    if (activityStateSnapshot == nil) {
        return NO;
    }

    if (readAttStatus == activityStateSnapshot.trackingManagerAuthorizationStatus) {
        return NO;
    }

    [self.activityHandler updateActivityStateWithBlock:^(ADJActivityState *activityState) {
        activityState.trackingManagerAuthorizationStatus = readAttStatus;
    }];
    [self.activityHandler writeActivityState];

    return YES;
}

- (void)startWaitingForAttStatus {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), self.waitingForAttQueue, ^{
        [self checkAttStatusPeriodic];
    });
}

- (void)checkAttStatusPeriodic {
    if (!self.activeState) {
        return;
    }

    // check current ATT status
    int attStatus = [self attStatus];
    if (attStatus != 0) {
        [self.activityHandler.logger info:@"ATT consent status updated to: %d", attStatus];
        [ADJUserDefaults removeAttWaitingRemainingSeconds];
        [self.activityHandler resumeActivityFromWaitingForAttStatus];
        return;
    }

    NSUInteger seconds = [ADJUserDefaults getAttWaitingRemainingSeconds];
    if (seconds == 0) {
        [self.activityHandler.logger warn:@"ATT status waiting timeout elapsed without receiving any consent status update"];
        [self.activityHandler resumeActivityFromWaitingForAttStatus];
        return;
    }

    [ADJUserDefaults setAttWaitingRemainingSeconds:(seconds-1)];
    [self startWaitingForAttStatus];
}

@end

@interface ADJAdServicesManager ()
@property (nonatomic, readonly, weak) ADJActivityHandler *activityHandler;
@property (nonatomic, assign) NSInteger retriesLeft;
@property (nonatomic, assign) BOOL isRechecking;
@end

@implementation ADJAdServicesManager

- (instancetype)initWithActivityHandler:(ADJActivityHandler *)activityHandler {
    self = [super init];
    if (self == nil) {
        return nil;
    }

    _activityHandler = activityHandler;
    _retriesLeft = kAdServicesdRetriesCount;
    _isRechecking = NO;
    
    return self;
}

- (void)checkForAdServicesAttribution {
    ADJActivityHandler *activityHandler = self.activityHandler;
    if (activityHandler == nil) {
        return;
    }
    
    [ADJUtil launchInQueue:activityHandler.internalQueue
                selfInject:activityHandler
                     block:^(ADJActivityHandler * selfI) {
        [self checkForAdServicesAttributionI:selfI];
    }];
}

- (void)forceRecheckAdServicesAttribution {
    ADJActivityHandler *activityHandler = self.activityHandler;
    if (activityHandler == nil) {
        return;
    }
    
    [ADJUtil launchInQueue:activityHandler.internalQueue
                selfInject:activityHandler
                     block:^(ADJActivityHandler * selfI) {
        [self forceRecheckAdServicesAttributionI:selfI];
    }];
}

- (void)checkForAdServicesAttributionI:(ADJActivityHandler *)selfI {
    if (@available(iOS 14.3, tvOS 14.3, *)) {
        if ([self shouldFetchAdServicesI:selfI]) {
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                NSError *error = nil;
                NSString *token = [ADJUtil fetchAdServicesAttribution:&error];
                [ADJUtil launchInQueue:selfI.internalQueue
                            selfInject:selfI
                                 block:^(ADJActivityHandler * selfI) {
                    [self setAdServicesAttributionTokenI:token error:error activityHandler:selfI];
                }];
            });
            return;
        }
    }

    // if async operation doesn't start (shouldFetchAdServicesI returned NO),
    // OR
    // if iOS version doesn't support AdServices,
    // reset the recheck flag if it was set
    if (self.isRechecking) {
        self.isRechecking = NO;
    }
}

- (void)forceRecheckAdServicesAttributionI:(ADJActivityHandler *)selfI {
    // guard against concurrent execution - if already rechecking, skip this call
    if (self.isRechecking) {
        return;
    }
    
    if (@available(iOS 14.3, tvOS 14.3, *)) {
        if (selfI.adjustConfig.isAdServicesEnabled == YES) {
            // mark that we're starting a recheck
            self.isRechecking = YES;
            // clear the tracked flag to force re-reading
            [ADJUserDefaults removeAdServicesTracked];
            // now call the regular check which will proceed since the flag is cleared
            [self checkForAdServicesAttributionI:selfI];
        }
    }
}

- (BOOL)shouldFetchAdServicesI:(ADJActivityHandler *)selfI {
    if (selfI.adjustConfig.isAdServicesEnabled == NO) {
        return NO;
    }
    
    // Fetch if no attribution OR not sent to backend yet
    BOOL isAdServicesAlreadyTracked = [ADJUserDefaults getAdServicesTracked];
    if (isAdServicesAlreadyTracked) {
        [selfI.logger debug:@"AdServices attribution info already fetched and tracked"];
    }
    return (selfI.attribution == nil || !isAdServicesAlreadyTracked);
}

- (void)setAdServicesAttributionTokenI:(NSString *)token
                                 error:(NSError *)error
                       activityHandler:(ADJActivityHandler *)selfI {

    NSString *tokenToSend = token;
    NSNumber *errorToSend = (error != nil) ? [NSNumber numberWithInteger:error.code] : nil;
    if (![ADJUtil isNull:error]) {
        [selfI.logger warn:@"Unable to read AdServices details"];

        // 3 == platform not supported
        if (error.code != 3 && self.retriesLeft > 0) {
            self.retriesLeft = self.retriesLeft - 1;
            // retry after 5 seconds
            dispatch_time_t retryTime = dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC);
            dispatch_after(retryTime, selfI.internalQueue, ^{
                [self checkForAdServicesAttributionI:selfI];
            });
            return;
        }

        // we get a critical error
        tokenToSend = nil;
    }

    // reset the recheck flag when operation completes (success or no more retries)
    self.isRechecking = NO;
    self.retriesLeft = kAdServicesdRetriesCount;
    [selfI sendAdServicesClickPackageI:selfI
                                 token:tokenToSend
                       errorCodeNumber:errorToSend];
}

@end
