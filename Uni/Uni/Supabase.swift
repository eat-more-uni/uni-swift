import Foundation
import Supabase

enum Secrets {
  static let apiBaseURL = URL(
    string: requiredValue(for: "API_BASE_URL")
  )!
  static let supabaseURL = requiredValue(for: "SUPABASE_URL")
  static let supabasePublishableKey = requiredValue(
    for: "SUPABASE_PUBLISHABLE_KEY"
  )

  private static func requiredValue(for key: String) -> String {
    guard
      let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
      !value.isEmpty,
      !value.hasPrefix("$(")
    else {
      fatalError("Missing \(key) in the app configuration")
    }

    return value
  }
}

#if UNI_PR_FIXTURE
let supabase: SupabaseClient = {
  fatalError("Supabase is forbidden in the PR fixture build")
}()
#else
let supabase = SupabaseClient(
  supabaseURL: URL(string: Secrets.supabaseURL)!,
  supabaseKey: Secrets.supabasePublishableKey,
  options: SupabaseClientOptions(
    auth: .init(emitLocalSessionAsInitialSession: true)
  )
)
#endif

// APIClient will send supabase.auth.session.accessToken as a bearer token.
