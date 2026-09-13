//
//  UniTests.swift
//  UniTests
//
//  Created by Anlon Zhu on 9/11/26.
//

import Supabase
import Testing
@testable import Uni

struct UniTests {

    @Test func includes_google_nonce_in_supabase_credentials() {
        let nonce = "google-nonce"

        let credentials = googleCredentials(
            idToken: "id-token",
            accessToken: "access-token",
            nonce: nonce
        )

        #expect(credentials.nonce == nonce)
    }

    @Test func hashes_google_nonce_for_id_token() {
        #expect(
            googleIDTokenNonce("google-nonce")
                == "cc97994d514093b5ea5e59d14804b984df73f31a789cf6247883301a58c70b16"
        )
    }

}
