# Social Feed: TestFlight checklist

This draft is the browse-and-save slice. It does not issue invitations or publish from the app. The preview uses separate social records and a separate photo bucket. A private Kitchen recipe never becomes public by being saved, finished, or imported.

## Before installing a test build

- Use a staging Supabase project with the migration and synthetic, explicitly public recipes, cooks and meal photos. Include two invited accounts, one uninvited account, and at least nine meals with six distinct published recipes to exercise the recommendation shelf.
- `UNI_SOCIAL_FEED` defaults to `NO`. A staging archive built with `UNI_SOCIAL_FEED = YES` reveals Feed, Profile → Meals, and Kitchen → Folders → Saved. The client flag is **not** a backend access control. Applying the migration allows reading any seeded social records, even when the app flag is off.
- Record the TestFlight build number and commit here or on the companion test card once a build is available. No build has been issued for this draft.

## Check on a phone

1. Scroll Feed: meal photos use Kitchen’s masonry layout, fixed at two columns. A sparse “Recipes to try” shelf is inserted in the same scroll and is absent on a short feed. Tap a meal or recommendation to open the linked recipe.
2. Open the cook on a meal. Their Profile → Meals shows that cook’s posts, never their Kitchen. Check that the recipe's author is still credited if another cook posted the photo.
3. With an invited account, save the same recipe twice (reopen the detail between attempts). In Kitchen → Folders → Saved there is one read-only entry, not an editable copy. Remove it, then refresh the folder. Make a copy is not part of this slice.
4. With an uninvited account, browse but check that a save does not persist. Verify the app still opens correctly with the flag off. Try airplane mode, a slow connection, VoiceOver and large text.
5. On staging, withdraw a recipe. Its reference disappears from Saved and linked meals and photos stop being available to new reads. A cook’s linked meal is retained privately for a future relink workflow. This does not revoke content people already downloaded.

## Still required before release

- Verify real PostgREST relation embeds, SwiftUI and Storage behavior against staging and a native build. Database-level anonymous reads are covered by the migration; the signed-out app entry point is not implemented.
- Invite redemption, moderation/reporting, owner posting (choose or create a recipe), recipe suggestions from a photo, relinking, and an explicit editable-copy flow are separate slices. Do not seed or migrate real user data as part of this draft.
- Social and direct-media import are separate. TikTok **and** Instagram, plus direct photo, audio and video, need actual end-to-end evidence. A successful caption fixture is not proof that the platform grants usable media. See [import handoff](social-recipe-import-handoff.md).
