# Uni

Uni is a native iOS recipe app built with SwiftUI, Supabase, and a small
FastAPI service.

The iOS app reads directly from Supabase through PostgREST. Recipe writes
that span multiple tables go through the FastAPI service.

## Repository layout

- `Uni/`: Xcode project and Swift source
- `operations/`: FastAPI service
- `supabase/`: database migrations and tests

Copy `Uni/Secrets.xcconfig.example` to `Uni/Secrets.xcconfig`, add the project
URL and publishable key, and assign it to the app target's build
configurations. The local secrets file is ignored by Git.
