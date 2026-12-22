## What and why

<!-- One or two sentences. Link the Kanban card. -->

## Verification

- [ ] **Uni Tests** (Xcode Cloud) is green on this head, or this PR changes no app code
- [ ] **Checks** (GitHub Actions) is green
- [ ] Independent review found nothing unresolved

### Try it locally

<!-- Exact commands from a fresh worktree of this branch, then what to tap and
what you should see. Add a script under scripts/ if the repo can't already
set up the state you need. See docs/testing.md ("What a PR brings"). -->

```sh
git worktree add ../uni-pr-<number> origin/<branch> && cd ../uni-pr-<number>
scripts/run-simulator --fixture success
```

1.

### UI changes

<!-- Anything a person sees: a screenshot or recording of the same screen and
state on main (Before) and on this branch (After). Delete if nothing visible
changed. -->

- Journey that reaches the changed screen: <!-- e.g. PRImportJourneyTests.testSuccess... -->

#### Before

#### After

### Manual steps

<!-- Supabase dashboard changes, new secrets, Xcode Cloud settings. A migration is not a manual step: it deploys on merge, so add the `supabase-change` label instead.
"None" lets this merge without waiting for Anlon. Anything listed here waits. -->

None
