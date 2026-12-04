# Releasing WODrounds

How a release reaches the App Store. Two separate CI systems, one job each:

- **GitHub Actions** runs on pull requests: unit tests, CodeQL, and docs validation. It never builds a release. (Docs-only PRs skip the Swift build and CodeQL via `paths-ignore`; see `.github/workflows/`.)
- **Xcode Cloud** builds and uploads release archives. It runs **only** when the `release` branch moves, so normal pushes and merges to `main` never trigger a build.

## The release flow

1. **Bump the version and build number** in `WODrounds.xcodeproj` (target → General, or edit `project.pbxproj`):
   - `MARKETING_VERSION` (e.g. `1.5.1`) for a user-visible version.
   - `CURRENT_PROJECT_VERSION` (the build number). **Always increase it.** App Store Connect enforces the build number across the whole app record, not per platform, so reusing a number fails with error 90061 even on a platform that never uploaded it. When in doubt, bump.
2. **Update `CHANGELOG.md`** with a new top entry (What's New copy + details).
3. **If anything user-facing changed:** update `docs/APP_STORE_CONNECT.md` (description / keywords / What's New, EN + es-MX) and the marketing site under `docs/`. Run `python3 scripts/validate_docs.py`.
4. **Merge to `main`** via a pull request, as usual. (This does not build anything.)
5. **Trigger the release build** by moving the `release` branch to the new `main`:
   ```sh
   git push origin main:release
   ```
   Xcode Cloud's "Default" workflow archives iOS, macOS and tvOS (build number from step 1), runs `ci_scripts/ci_post_clone.sh` to recreate the gitignored `Sentry.xcconfig`, and uploads all three to App Store Connect.
6. **In App Store Connect:** the builds appear under **TestFlight → Builds**. Test on hardware if you want, then in each platform's **Prepare for Submission** add the build to the version and **submit**. (Xcode Cloud uploads but does not auto-submit to review.)

That is the whole loop. No manual Xcode archives.

## The metadata window, and what keeps getting missed

Step 6 opens the **only** window in which subtitle, description, keywords, screenshots and What's
New can be edited. They are version-locked: editable while a version is being prepared or is in
review, frozen the moment it is approved. Promotional Text is the sole exception and can be changed
on a live version, but it is emptied by every new version, so it needs re-pasting regardless.

The predictable failure is not forgetting the window. It is that the two fields which changed *for
this release*, What's New and Promotional Text, prompt themselves, while anything written earlier
and merely never applied has nothing prompting it. So work through this list at step 6 rather than
trusting memory:

- [ ] **Recapture the Apple Watch screenshot.** The current one cuts the Start button in half, and
      there is no caption or crop to rescue it on that slot. A Watch screen is a scroll view, so
      capture it scrolled, or pick a screen that fits whole. Needed in `en`, `da` and `es`, and
      Apple requires the same Watch size across every localization. See issue #133.
- [ ] Regenerate the whole screenshot set if the app's appearance changed at all, and check
      `appstore/raw/` for captures that predate a redesign.
- [ ] Confirm the keyword field on **every** localization, not just the primary one. Keywords and
      subtitles are never exposed by the public lookup API, so this can only be seen in ASC.
- [ ] Re-paste Promotional Text on every platform and language.
- [ ] Check any description or subtitle rewrite that was written for an earlier release and parked.

To verify what is actually live afterwards, look the listing up per storefront with Apple's
public lookup (`https://itunes.apple.com/lookup?id=6759229877&country=dk&lang=da`).
**Pass the storefront's own language**, or the lookup endpoint answers in English for every
storefront and a healthy localization reads as missing. The trap cost a wrong conclusion once
already.

## Xcode Cloud configuration (reference)

Configured in App Store Connect → WODrounds → Xcode Cloud → Manage Workflows → **Default**. It is not stored in this repo (only `ci_scripts/` is), so this is the record of how it is set up:

- **Start Condition:** Branch Changes on **`release`** (this is the only condition; there is deliberately no `main` or tag trigger).
- **Environment:** Xcode **27.1**, pinned on 2026-10-16 for the iPhone Duo release (not "Latest Release").
- **Actions:** three Archive actions, one each for **iOS**, **macOS** (Build For: Any Mac) and **tvOS**, scheme **WODrounds**, Distribution Preparation = **App Store Connect**. This uploads the builds; it does not put them in front of any tester.
- **Environment variables (shared, secret):**
  - `SENTRY_DSN` holds the real Sentry DSN. `ci_scripts/ci_post_clone.sh` writes it into `Sentry.xcconfig` after clone, and `ci_scripts/ci_pre_xcodebuild.sh` fails an archive without it, so no build ships with crash reporting off.
  - `SENTRY_AUTH_TOKEN` lets `ci_scripts/ci_post_xcodebuild.sh` upload the iOS archive's dSYMs, so crash reports arrive symbolicated. Sentry runs on iOS only, so the macOS and tvOS archives are skipped. Without the token the build goes on with a warning. See [SENTRY.md](SENTRY.md).
- **Post-Actions:** three **TestFlight Internal Testing** actions, one each for **iOS**, **macOS** and **tvOS**, all to the group **Internal**. They are needed: Apple's help says "You must always manually add builds created by Xcode Cloud to groups in App Store Connect", so without a post-action a build uploads but reaches no tester. Until 2026-12 only tvOS had one, and 1.11 (118) reached no group on any platform.

## Why a `release` branch and not a git tag

We first tried triggering on version tags (`v*`). Xcode Cloud's GitHub integration did not pick the tags up for this repo (they never appeared for auto-builds or in the manual Start Build list, even after re-pushing and waiting hours). Branch triggers work reliably here, so the release trigger is a dedicated `release` branch instead. Version tags may still be created as plain markers, but they do not drive CI.

## Fallback: manual archive

If Xcode Cloud is unavailable, you can still release the old way: in Xcode, select the WODrounds scheme and Archive once per destination (Any iOS Device, Any Mac, Any tvOS Device), then Distribute from the Organizer. Make sure the build number is higher than anything already uploaded (see step 1), and pick the newest archive in the Organizer, not a stale one.
