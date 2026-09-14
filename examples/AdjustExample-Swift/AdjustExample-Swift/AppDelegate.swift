//
//  AppDelegate.swift
//  AdjustExample-Swift
//
//  Created by Uglješa Erceg (@uerceg) on 6th April 2016.
//  Copyright © 2016-Present Adjust GmbH. All rights reserved.
//

import UIKit

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate, AdjustDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let appToken = "2fm9gkqubvpc"
        let environment = ADJEnvironmentSandbox
        let adjustConfig = ADJConfig(appToken: appToken, environment: environment)

        // Change the log level.
        adjustConfig?.logLevel = ADJLogLevel.verbose

        // Set delegate object.
        adjustConfig?.delegate = self

        // Add global callback parameters.
        Adjust.addGlobalCallbackParameter("wan", forKey: "obi")
        Adjust.addGlobalCallbackParameter("yoda", forKey: "master")

        // Add global partner parameters.
        Adjust.addGlobalPartnerParameter("vader", forKey: "darth")
        Adjust.addGlobalPartnerParameter("solo", forKey: "han")

        // Remove global callback parameter.
        Adjust.removeGlobalCallbackParameter(forKey: "obi")
        // Remove global partner parameter.
        Adjust.removeGlobalPartnerParameter(forKey: "han")

        // Initialise the SDK.
        Adjust.initSdk(adjustConfig!)

        return true
    }

    func adjustAttributionChanged(_ attribution: ADJAttribution?) {
        print("Attribution callback called!")
        print("Attribution: \(String(describing: attribution))")
    }

    func adjustThirdPartySharingSettingsChanged(_ thirdPartySharingResult: ADJThirdPartySharingResult?) {
        print("Third Party sharing callback called!")
        print("Third party sharing: \(thirdPartySharingResult?.thirdPartySharingSettingsJson ?? "")")
    }

    func adjustEventTrackingSucceeded(_ eventSuccessResponseData: ADJEventSuccess?) {
        print("Event success callback called!")
        print("Event success data: \(String(describing: eventSuccessResponseData))")
    }

    func adjustEventTrackingFailed(_ eventFailureResponseData: ADJEventFailure?) {
        print("Event failure callback called!")
        print("Event failure data: \(String(describing: eventFailureResponseData))")
    }

    func adjustSessionTrackingSucceeded(_ sessionSuccessResponseData: ADJSessionSuccess?) {
        print("Session success callback called!")
        print("Session success data: \(String(describing: sessionSuccessResponseData))")
    }

    func adjustSessionTrackingFailed(_ sessionFailureResponseData: ADJSessionFailure?) {
        print("Session failure callback called!")
        print("Session failure data: \(String(describing: sessionFailureResponseData))")
    }

    func adjustDeferredDeeplinkReceived(_ deeplink: URL?) -> Bool {
        print("Deferred deep link callback called!")
        print("Deferred deep link URL: \(deeplink?.absoluteString ?? "")")
        return true
    }

    func applicationWillTerminate(_ application: UIApplication) {
    }

    // MARK: UISceneSession Lifecycle

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        return UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }

    func application(_ application: UIApplication, didDiscardSceneSessions sceneSessions: Set<UISceneSession>) {
    }
}

