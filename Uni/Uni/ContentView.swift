//
//  ContentView.swift
//  Uni
//
//  Created by Anlon Zhu on 9/11/26.
//

import PostgREST
import Supabase
import SwiftUI

private struct Ping: Decodable, Identifiable {
    let id: Int
    let message: String
}

struct ContentView: View {
    @State private var pings: [Ping] = []
    @State private var errorMessage: String?
    @State private var isLoading = true

    var body: some View {
        List(pings) { ping in
            Text(ping.message)
        }
        .overlay {
            if let errorMessage {
                ContentUnavailableView(
                    "Could not load ping rows",
                    systemImage: "wifi.exclamationmark",
                    description: Text(errorMessage)
                )
            } else if isLoading {
                ProgressView()
            }
        }
        .task {
            do {
                pings = try await supabase
                    .from("ping")
                    .select()
                    .execute()
                    .value
            } catch {
                errorMessage = error.localizedDescription
            }

            isLoading = false
        }
    }
}

#Preview {
    ContentView()
}
