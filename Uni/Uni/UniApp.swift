//
//  UniApp.swift
//  Uni
//
//  Created by Anlon Zhu on 9/11/26.
//

import SwiftUI

@main
struct UniApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG && targetEnvironment(simulator)
            if let fixture = PRImportFixture.current {
                MainTabView(store: fixture.store, services: fixture.services)
            } else {
                AppView()
            }
            #else
            AppView()
            #endif
        }
    }
}
