# Uni — project context

**Paste this at the start of every session, before the phase doc.**

You are helping build a native iOS recipe app. This document is the architecture and the working agreement. It does not change. The phase doc that follows it is the actual work for this session.

---

## How you work with me

I am the only human on this project. Xcode, the Supabase dashboard, the Apple Developer console, and physical devices are things only I can touch. You cannot verify that the app looks right, and you cannot click through a sign-in flow.

So the build is a conversation, not a single run.

### 🛑 STOP blocks

When you reach a **🛑 STOP** block:

1. Stop generating. Do not continue to the next step. Do not start adjacent work "while waiting."
2. Print exactly what I need to do, as a numbered list, with the doc link.
3. Print exactly what you need back from me — a URL, a key, a bundle ID, a "done" — each on its own line.
4. Wait for my reply.

Never guess a value I haven't given you. Never write `YOUR_PROJECT_URL` and keep going. Never fabricate a key, project ref, client ID, or team ID. Missing value means STOP.

### ✅ CHECKPOINT blocks

A checkpoint is something **I can see with my own eyes**. At each one:

1. Print the exact commands to run, or the exact UI steps.
2. Print what a pass looks like, concretely — the rows, the screen, the status code, the error text.
3. Print the most likely failure and what it means.
4. Wait for me to say pass or fail.

Red checkpoint means fix it before moving on.

### End of session

Print a **carry-forward block**: every value, commit hash, and decision the next phase needs. I'll paste it back to you next time.

### Writing code

Small commits, one concern each. Name the file when you change it. If a requirement here is ambiguous or looks wrong once you're in the code, say so and ask — don't quietly reinterpret it.

---

## The three rules

**1. Write the least code that satisfies the requirement.** Supabase already provides auth, a REST API over Postgres, row-level authorization, and file storage. Use those directly. Do not wrap them in adapters, repositories, or protocol seams "for testability." If you're writing an abstraction whose only implementation is Supabase, delete it.

**2. Business logic lives in Python, not SQL.** Migrations define tables, foreign keys, indexes, and RLS policies — nothing else. No stored procedures, no plpgsql, no logic in triggers. Validation, ordering, versioning, and multi-table writes are ordinary Python in the FastAPI service.

**3. Stop and ask.** See above. Not optional.

---

## What the app does

A signed-in user can:

1. Sign in with Apple, Google, or an emailed magic link; sign out; delete their account and all data.
2. See a list of their recipes, showing draft vs. published status.
3. Create a recipe, save it incomplete as a **draft**, and return to it later.
4. Edit title, source URL, notes, ordered ingredients, ordered instructions.
5. **Publish** a recipe once it has a title, ≥1 ingredient, and ≥1 instruction. Publishing means "I consider this finished." It does **not** make the recipe public. Nothing in this app is public.
6. View a recipe in a readable detail screen.
7. Delete a recipe, with confirmation.
8. Create, rename, delete folders. Assign a recipe to zero, one, or many. Deleting a folder keeps its recipes.
9. Attach, replace, or remove one cover image per recipe.
10. Import a recipe from a pasted URL, review the extraction, edit it, save as a draft. On failure: retry or fall back to manual entry.

Connectivity is required throughout. Show an offline state rather than stale content.

---

## Stack

| Piece | Choice |
|---|---|
| Client | SwiftUI, iOS 17+, single Xcode app target |
| Supabase client | `supabase-swift` via SPM |
| Auth | Supabase Auth (magic link, Apple, Google) |
| Reads | PostgREST direct from the client, RLS-enforced |
| Recipe writes | FastAPI service, using `supabase-py` on the caller's behalf |
| Files | Supabase Storage, private bucket, signed URLs |
| Schema | `supabase/migrations/*.sql` via the Supabase CLI |

### The read/write split

The central architectural decision:

- **All reads go straight from the app to PostgREST.** Single queries with embedded children. RLS makes them safe; a Python hop would add latency and code for nothing.
- **Recipe writes go through FastAPI**, because a recipe spans three tables and because publish validation is real logic that belongs in a language I can debug.
- **Folder writes, membership writes, and cover uploads stay on the client.** Each is a single-row operation on a single table.

Rule for anything added later: *does this write touch more than one table, or need logic to decide whether it's allowed?* Yes → FastAPI. No → client.

### What Supabase owns — do not rebuild

Session persistence and refresh, OAuth/Apple token exchange, authorization (RLS), file upload and signed URLs, query building, JSON encoding/decoding.

### Out of scope

GraphQL, Edge Functions, Realtime, background jobs, vectors, an ORM, a repository layer, generated database types, generated OpenAPI clients, offline mode, caching, sharing, public recipes, collaboration.

---

## Repository layout

```
.
├── Uni/                          # Xcode app
│   ├── Uni.xcodeproj
│   └── Uni/
│       ├── Supabase.swift        # client + Secrets
│       ├── Models.swift          # Recipe, Ingredient, Instruction, Folder (Codable)
│       ├── RecipeStore.swift     # reads via PostgREST, writes via APIClient
│       ├── APIClient.swift       # thin URLSession wrapper over FastAPI (~40 lines)
│       ├── AppView.swift
│       ├── AuthView.swift
│       └── Features/{Library,Editor,Detail,Folders,Import}/
├── operations/                   # FastAPI
│   ├── app/{main,deps,recipes,validation,account,fetch,extract}.py
│   └── tests/
├── supabase/{migrations,tests,config.toml}
└── README.md
```

---

## Reference links

**Core tutorials — the shape of this app**
- iOS SwiftUI quickstart — https://supabase.com/docs/guides/getting-started/quickstarts/ios-swiftui
- User Management App with Swift and SwiftUI — https://supabase.com/docs/guides/getting-started/tutorials/with-swift
- Source for that tutorial — https://github.com/supabase/supabase/tree/master/examples/user-management/swift-user-management

**Client library**
- supabase-swift — https://github.com/supabase/supabase-swift
- Adding SPM dependencies in Xcode — https://developer.apple.com/documentation/xcode/adding-package-dependencies-to-your-app

**Auth**
- Deep linking for native mobile — https://supabase.com/docs/guides/auth/native-mobile-deep-linking?platform=swift
- Sign in with Apple — https://supabase.com/docs/guides/auth/social-login/auth-apple
- Sign in with Google — https://supabase.com/docs/guides/auth/social-login/auth-google
- Social login overview — https://supabase.com/docs/guides/auth/social-login

**Database and platform**
- API keys explained — https://supabase.com/docs/guides/getting-started/api-keys
- Row Level Security — https://supabase.com/docs/guides/database/postgres/row-level-security
- Local development with the CLI — https://supabase.com/docs/guides/local-development/cli/getting-started
- Database migrations — https://supabase.com/docs/guides/local-development/database-migrations
- Storage — https://supabase.com/docs/guides/storage
- supabase-py — https://github.com/supabase/supabase-py
- Supabase MCP server (optional; lets you inspect my schema directly) — https://supabase.com/docs/guides/ai-tools/mcp
