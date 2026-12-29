# Social Feed: TestFlight checklist

This is the browse, bookmark, and copy checklist. The [meal photo publisher](social-meal-publish.md) has a separate switch and rollout checklist. Access is decided by the server: see [Social access](social-access.md). These slices do not enroll accounts. Social content uses separate records and a separate photo bucket. A private Kitchen recipe never becomes public by being saved, finished, or imported.

## Before installing a test build

- Use a staging Supabase project with the migration and synthetic, explicitly public recipes, cooks and meal photos. Include two eligible accounts and one account that has not enrolled. For a full shelf, seed eight newest meals plus older meals from six distinct recipes not shown in those first eight.
- `UNI_SOCIAL_FEED` defaults to `YES` in `Uni/Configuration.xcconfig`, so every build reveals Feed, Profile → Meals, and Kitchen → Folders → Saved. The owner approved this on 2026-12-25 without the checklist below having passed. Set it to `NO` to hide them again. The client flag is **not** a backend access control. After the migration, only eligible members can read social records, whatever the app flag says; the rollout migrates to `open` (rules version 1), so every signed-in, non-anonymous account can enroll and then becomes eligible. To close it, set `uni_social_private.rollout` to `disabled` (see [Social access](social-access.md#rollout-default-and-rollback)).
- Record the TestFlight build number and commit here or on the companion test card once a build is available. No build has been issued for this draft.

## Check on a phone

1. Scroll Feed: meal photos use Kitchen’s masonry layout, fixed at two columns. A sparse “Recipes to try” shelf is inserted in the same scroll and is absent on a short feed. Tap a meal or recommendation to open the linked recipe.
2. Open the cook on a meal. Their Profile → Meals shows that cook’s posts, never their Kitchen. Check that the recipe's author is still credited if another cook posted the photo.
3. With an eligible account, save a recipe and reopen it. It shows “Remove from Saved,” and Kitchen → Folders → Saved has one read-only entry, not an editable copy. On a slow connection, open a saved recipe, go back before its status loads, and open an unsaved recipe. Check that the second button shows “Save.”
4. Open **Make a copy**, change the title, then discard. Nothing new should appear in Kitchen or Drafts. Open it again (from Saved as well as Feed), change an ingredient, and save a draft. Only the new private draft has that change. Remove the original from Saved and refresh; the copy remains, and the original is unchanged when re-opened from Feed.
5. With an account that has not enrolled, verify Feed, Profile → Meals and Kitchen → Saved show nothing from other cooks and Save and Make a copy are not shown. Check that the app still opens with the flag off. Enable airplane mode after loading Feed and refresh: a failed refresh clears the social screens and Kitchen keeps working. Try offline first launch (which should offer Retry), a slow connection, VoiceOver and large text.
6. On staging, withdraw a recipe. Its reference disappears from Saved and linked meals and photos stop being available to new reads. A cook’s linked meal is retained privately for a future relink workflow. This does not revoke content people already downloaded.

## Host check

With Swift 6.2, from the repository root:

```sh
scratch=$(mktemp -d)
swiftc -parse-as-library -default-isolation MainActor \
  Uni/Uni/{Models,InstructionAnnotation,RecipeWrite}.swift \
  Uni/Uni/Features/Feed/SocialFeed.swift tests/social_feed_harness.swift \
  -o "$scratch/social-feed-test"
"$scratch/social-feed-test"
```

This exercises production decoding, feed ordering and the draft payload. It does not run SwiftUI navigation or persist data.

## Still required before release

- Verify real PostgREST relation embeds, SwiftUI and Storage behavior against staging and a native build. Anonymous reads are revoked by the migration and covered by its pgTAP tests; the signed-out app entry point is not implemented.
- Onboarding, moderation/reporting, recipe suggestions from a photo, and relinking are separate slices. Do not seed or migrate real user data as part of this draft.
- Social and direct-media import are separate. TikTok **and** Instagram, plus direct photo, audio and video, need actual end-to-end evidence. A successful caption fixture is not proof that the platform grants usable media. See [import handoff](social-recipe-import-handoff.md).
