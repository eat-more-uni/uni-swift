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

## Worktrees

Keep ignored local configuration in the main checkout, then install the
repository's shared Git hook once:

```sh
./scripts/install-worktree-hooks
```

When Git creates or checks out a worktree, the hook links these files from the
main checkout when they exist:

- `Uni/Secrets.xcconfig`
- `operations/.env`

The hook never replaces an existing file. Run `./scripts/worktree-sync-links`
inside a worktree to create or repair the links manually.
