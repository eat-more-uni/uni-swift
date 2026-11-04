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
            AppView()
        }
    }
}
