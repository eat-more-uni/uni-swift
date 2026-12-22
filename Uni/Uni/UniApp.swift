//
//  UniApp.swift
//  Uni
//
//  Created by Anlon Zhu on 9/11/26.
//

import SwiftUI

@main
struct UniApp: App {
    init() {
        // Parse the Rive file before the first frame, so the launch
        // animation doesn't start late or jump while it loads.
        _ = UniRiveFile.mascot
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG && targetEnvironment(simulator)
            if let fixture = PRImportFixture.current {
                MainTabView(store: fixture.store, services: fixture.services)
            } else if let fixture = SocialMembershipFixture.current {
                SocialMembershipFixtureRoot(fixture: fixture)
            } else if Self.hostsUnitTests {
                // Unit tests only need the app's code loaded. The real shell
                // would start auth against services a clean test checkout
                // doesn't configure.
                Color.clear
            } else {
                AppView()
            }
            #else
            AppView()
            #endif
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    /// XCTest launched this process to host `UniTests`. UI tests run the app
    /// in its own process, where this is false.
    private static let hostsUnitTests =
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    #endif
}
