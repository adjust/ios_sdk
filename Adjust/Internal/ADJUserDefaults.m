//
//  ADJUserDefaults.m
//  Adjust
//
//  Created by Uglješa Erceg on 16.08.17.
//  Copyright © 2017 adjust GmbH. All rights reserved.
//

#import "ADJUserDefaults.h"

static NSString * const PREFS_KEY_PUSH_TOKEN_DATA = @"adj_push_token";
static NSString * const PREFS_KEY_PUSH_TOKEN_STRING = @"adj_push_token_string";
static NSString * const PREFS_KEY_GDPR_FORGET_ME = @"adj_gdpr_forget_me";
static NSString * const PREFS_KEY_INSTALL_TRACKED = @"adj_install_tracked";
static NSString * const PREFS_KEY_DEEPLINK_URL = @"adj_deeplink_url";
static NSString * const PREFS_KEY_DEEPLINK_REFERRER = @"adj_deeplink_referrer";
static NSString * const PREFS_KEY_DEEPLINK_CLICK_TIME = @"adj_deeplink_click_time";
static NSString * const PREFS_KEY_ADSERVICES_TRACKED = @"adj_adservices_tracked";
static NSString * const PREFS_KEY_SKAD_REGISTER_CALL_TIME = @"adj_skad_register_call_time";
static NSString * const PREFS_KEY_LINK_ME_CHECKED = @"adj_link_me_checked";
static NSString * const PREFS_KEY_DEEPLINK_URL_CACHED = @"adj_deeplink_url_cached";
static NSString * const PREFS_KEY_ATT_WAITING_REMAINING_SECONDS = @"adj_att_waiting_remaining_seconds";
static NSString * const PREFS_KEY_CONTROL_PARAMS = @"adj_control_params";
static NSString * const PREFS_KEY_LAST_SKAN_UPDATE_DATA = @"adj_last_skan_update";
static NSString * const PREFS_KEY_APP_FIRST_LAUNCH_TIME = @"adj_app_first_launch_time";
static NSString * const PREFS_KEY_GOOGLE_ODM_INFO = @"adj_google_odm_info";
static NSString * const PREFS_KEY_GOOGLE_ODM_INFO_PROCESSED = @"adj_google_odm_info_processed";
static NSString * const PREFS_KEY_THIRD_PARTY_SHARING_SETTINGS = @"adj_third_party_sharing_settings";
static NSString * const PREFS_KEY_EXTERNAL_USER_ID = @"adj_external_user_id";

@implementation ADJUserDefaults

#pragma mark - Public methods

+ (void)savePushTokenData:(NSData *)pushToken {
    [[NSUserDefaults standardUserDefaults] setObject:pushToken forKey:PREFS_KEY_PUSH_TOKEN_DATA];
}

+ (void)savePushTokenString:(NSString *)pushToken {
    [[NSUserDefaults standardUserDefaults] setObject:pushToken forKey:PREFS_KEY_PUSH_TOKEN_STRING];
}

+ (NSData *)getPushTokenData {
    return [[NSUserDefaults standardUserDefaults] objectForKey:PREFS_KEY_PUSH_TOKEN_DATA];
}

+ (NSString *)getPushTokenString {
    return [[NSUserDefaults standardUserDefaults] objectForKey:PREFS_KEY_PUSH_TOKEN_STRING];
}

+ (void)removePushToken {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_PUSH_TOKEN_DATA];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_PUSH_TOKEN_STRING];
}

+ (void)setInstallTracked {
    [[NSUserDefaults standardUserDefaults] setBool:YES forKey:PREFS_KEY_INSTALL_TRACKED];
}

+ (BOOL)getInstallTracked {
    return [[NSUserDefaults standardUserDefaults] boolForKey:PREFS_KEY_INSTALL_TRACKED];
}

+ (void)setGdprForgetMe {
    [[NSUserDefaults standardUserDefaults] setBool:YES forKey:PREFS_KEY_GDPR_FORGET_ME];
}

+ (BOOL)getGdprForgetMe {
    return [[NSUserDefaults standardUserDefaults] boolForKey:PREFS_KEY_GDPR_FORGET_ME];
}

+ (void)removeGdprForgetMe {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_GDPR_FORGET_ME];
}

+ (void)saveDeeplink:(ADJDeeplink *)deeplink
           clickTime:(NSDate *)clickTime {
    [[NSUserDefaults standardUserDefaults] setURL:deeplink.deeplink forKey:PREFS_KEY_DEEPLINK_URL];
    [[NSUserDefaults standardUserDefaults] setURL:deeplink.referrer forKey:PREFS_KEY_DEEPLINK_REFERRER];
    [[NSUserDefaults standardUserDefaults] setObject:clickTime forKey:PREFS_KEY_DEEPLINK_CLICK_TIME];
}

+ (NSURL *)getDeeplinkUrl {
    return [[NSUserDefaults standardUserDefaults] URLForKey:PREFS_KEY_DEEPLINK_URL];
}

+ (NSURL *)getDeeplinkReferrer {
    return [[NSUserDefaults standardUserDefaults] URLForKey:PREFS_KEY_DEEPLINK_REFERRER];
}

+ (NSDate *)getDeeplinkClickTime {
    return [[NSUserDefaults standardUserDefaults] objectForKey:PREFS_KEY_DEEPLINK_CLICK_TIME];
}

+ (void)removeDeeplink {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_DEEPLINK_URL];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_DEEPLINK_REFERRER];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_DEEPLINK_CLICK_TIME];
}

+ (void)setAdServicesTracked {
    [[NSUserDefaults standardUserDefaults] setBool:YES forKey:PREFS_KEY_ADSERVICES_TRACKED];
}

+ (BOOL)getAdServicesTracked {
    return [[NSUserDefaults standardUserDefaults] boolForKey:PREFS_KEY_ADSERVICES_TRACKED];
}

+ (void)removeAdServicesTracked {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_ADSERVICES_TRACKED];
}

+ (void)saveSkadRegisterCallTimestamp:(NSDate *)callTime {
    [[NSUserDefaults standardUserDefaults] setObject:callTime forKey:PREFS_KEY_SKAD_REGISTER_CALL_TIME];
}

+ (NSDate *)getSkadRegisterCallTimestamp {
    return [[NSUserDefaults standardUserDefaults] objectForKey:PREFS_KEY_SKAD_REGISTER_CALL_TIME];
}

+ (void)setLinkMeChecked {
    [[NSUserDefaults standardUserDefaults] setBool:YES forKey:PREFS_KEY_LINK_ME_CHECKED];
}

+ (BOOL)getLinkMeChecked {
    return [[NSUserDefaults standardUserDefaults] boolForKey:PREFS_KEY_LINK_ME_CHECKED];
}

+ (void)cacheDeeplinkUrl:(NSURL *)deeplink {
    [[NSUserDefaults standardUserDefaults] setURL:deeplink forKey:PREFS_KEY_DEEPLINK_URL_CACHED];
}

+ (NSURL *)getCachedDeeplinkUrl {
    return [[NSUserDefaults standardUserDefaults] URLForKey:PREFS_KEY_DEEPLINK_URL_CACHED];
}

+ (BOOL)attWaitingRemainingSecondsKeyExists {
    return (nil != [[NSUserDefaults standardUserDefaults] objectForKey:PREFS_KEY_ATT_WAITING_REMAINING_SECONDS]);
}

+ (void)setAttWaitingRemainingSeconds:(NSUInteger)seconds {
    [[NSUserDefaults standardUserDefaults] setInteger:seconds forKey:PREFS_KEY_ATT_WAITING_REMAINING_SECONDS];
}

+ (NSUInteger)getAttWaitingRemainingSeconds {
    NSInteger iSeconds = [[NSUserDefaults standardUserDefaults] integerForKey:PREFS_KEY_ATT_WAITING_REMAINING_SECONDS];
    NSUInteger uiSeconds = (iSeconds < 0) ? 0 : iSeconds;
    return uiSeconds;
}

+ (void)removeAttWaitingRemainingSeconds {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_ATT_WAITING_REMAINING_SECONDS];
}

+ (void)saveControlParams:(NSDictionary *)controlParams {
    [[NSUserDefaults standardUserDefaults] setObject:controlParams forKey:PREFS_KEY_CONTROL_PARAMS];
}

+ (NSDictionary *)getControlParams {
    return [[NSUserDefaults standardUserDefaults] dictionaryForKey:PREFS_KEY_CONTROL_PARAMS];
}

+ (void)saveLastSkanUpdateData:(NSDictionary *)skanUpdateData {
    [[NSUserDefaults standardUserDefaults] setObject:skanUpdateData forKey:PREFS_KEY_LAST_SKAN_UPDATE_DATA];
}

+ (NSDictionary *)getLastSkanUpdateData {
    return [[NSUserDefaults standardUserDefaults] dictionaryForKey:PREFS_KEY_LAST_SKAN_UPDATE_DATA];
}

+ (void)saveAppFirstLaunchTimestamp:(NSDate *)initTime {
    [[NSUserDefaults standardUserDefaults] setObject:initTime forKey:PREFS_KEY_APP_FIRST_LAUNCH_TIME];
}

+ (NSDate *)getAppFirstLaunchTimestamp {
    return [[NSUserDefaults standardUserDefaults] objectForKey:PREFS_KEY_APP_FIRST_LAUNCH_TIME];
}

+ (void)setGoogleOdmInfo:(NSString *)odmInfo {
    [[NSUserDefaults standardUserDefaults] setObject:odmInfo forKey:PREFS_KEY_GOOGLE_ODM_INFO];
}

+ (NSString *)getGoogleOdmInfo {
    return [[NSUserDefaults standardUserDefaults] objectForKey:PREFS_KEY_GOOGLE_ODM_INFO];
}

+ (void)setGoogleOdmInfoProcessed {
    [[NSUserDefaults standardUserDefaults] setBool:YES forKey:PREFS_KEY_GOOGLE_ODM_INFO_PROCESSED];
}

+ (BOOL)getGoogleOdmInfoProcessed {
    return [[NSUserDefaults standardUserDefaults] boolForKey:PREFS_KEY_GOOGLE_ODM_INFO_PROCESSED];
}

+ (void)saveThirdPartySharingResult:(ADJThirdPartySharingResult *)thirdPartySharingResult {
    [[NSUserDefaults standardUserDefaults] setObject:thirdPartySharingResult.thirdPartySharingSettingsJson
                                              forKey:PREFS_KEY_THIRD_PARTY_SHARING_SETTINGS];
}

+ (ADJThirdPartySharingResult *)getThirdPartySharingResult {
    NSString *thirdPartySharingSettings = [[NSUserDefaults standardUserDefaults]
                                           stringForKey:PREFS_KEY_THIRD_PARTY_SHARING_SETTINGS];

    if (thirdPartySharingSettings == nil) {
        return nil;
    }

    return [[ADJThirdPartySharingResult alloc] initWithThirdPartySharingSettings:thirdPartySharingSettings];
}

+ (void)removeThirdPartySharingResult {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_THIRD_PARTY_SHARING_SETTINGS];
}

+ (void)setExternalUserId:(NSString *)externalUserId {
    [[NSUserDefaults standardUserDefaults] setObject:externalUserId forKey:PREFS_KEY_EXTERNAL_USER_ID];
}

+ (NSString *)getExternalUserId {
    return [[NSUserDefaults standardUserDefaults] stringForKey:PREFS_KEY_EXTERNAL_USER_ID];
}

+ (void)clearAdjustStuff {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_PUSH_TOKEN_DATA];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_PUSH_TOKEN_STRING];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_INSTALL_TRACKED];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_GDPR_FORGET_ME];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_DEEPLINK_URL];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_DEEPLINK_REFERRER];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_DEEPLINK_CLICK_TIME];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_ADSERVICES_TRACKED];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_SKAD_REGISTER_CALL_TIME];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_LINK_ME_CHECKED];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_DEEPLINK_URL_CACHED];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_ATT_WAITING_REMAINING_SECONDS];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_CONTROL_PARAMS];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_LAST_SKAN_UPDATE_DATA];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_APP_FIRST_LAUNCH_TIME];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_GOOGLE_ODM_INFO];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_GOOGLE_ODM_INFO_PROCESSED];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_THIRD_PARTY_SHARING_SETTINGS];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PREFS_KEY_EXTERNAL_USER_ID];
}

@end
