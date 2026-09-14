//
//  SceneDelegate.swift
//  AdjustExample-Swift
//
//  Created by Aditi Agrawal on 14.09.26.
//  Copyright © 2026 Adjust GmbH. All rights reserved.
//

import Foundation
import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let storyboard = UIStoryboard(name: "Main", bundle: nil)
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = storyboard.instantiateInitialViewController()
        self.window = window
        window.makeKeyAndVisible()

        if let userActivity = connectionOptions.userActivities.first ?? session.stateRestorationActivity {
            self.scene(scene, continue: userActivity)
        }
        if let url = connectionOptions.urlContexts.first?.url {
            print("Scheme based deep link opened an app: \(url.absoluteString)")
            // Call the below method to send deep link to Adjust backend
            Adjust.processDeeplink(ADJDeeplink(deeplink: url)!)
        }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard let url = URLContexts.first?.url else { return }
        print("Scheme based deep link opened an app: \(url.absoluteString)")
        // add your code below to handle deep link
        // (e.g., open deep link content)
        // url object contains the deep link

        // Call the below method to send deep link to Adjust backend
        Adjust.processDeeplink(ADJDeeplink(deeplink: url)!)
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        if userActivity.activityType == NSUserActivityTypeBrowsingWeb, let webpageURL = userActivity.webpageURL {
            print("Universal link opened an app: \(webpageURL.absoluteString)")
            // Pass deep link to Adjust in order to potentially reattribute user.
            Adjust.processDeeplink(ADJDeeplink(deeplink: webpageURL)!)
        }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {

        DispatchQueue.main.async {
            // Show ATT dialog.
            Adjust.requestAppTrackingAuthorization { status in
                switch status {
                case 0:
                    // ATTrackingManagerAuthorizationStatusNotDetermined case
                    break
                case 1:
                    // ATTrackingManagerAuthorizationStatusRestricted case
                    break
                case 2:
                    // ATTrackingManagerAuthorizationStatusDenied case
                    break
                case 3:
                    // ATTrackingManagerAuthorizationStatusAuthorized case
                    break
                default:
                    break
                }
            }
        }
    }
}
