# Sentry (iOS and Android)

Crash reports, crash-free sessions, MetricKit diagnostics and two anonymous feature counts go to **Sentry on iOS** (not macOS, tvOS, or Watch). The Android app (`android/`, #234) sends crash reports and crash-free sessions only; see [Android](#android) below. The code is `WODrounds/Telemetry.swift`. How the target links `Sentry-Dynamic` and platform filters are documented in [ARCHIVE.md](ARCHIVE.md).

## What is sent, and what isn't

Anonymous is a recipe, not Sentry's default (#225, #226). Out of the box sentry-cocoa sends a random installation ID as the user, as every session's `did` and on every metric, plus `device_app_hash` (a hash of the vendor ID) on every event. `Telemetry.swift` stops all of it:

- **One shared user, `anonymous`,** set right after `SentrySDK.start` and again on every event in `beforeSend`, which in sentry-cocoa 9 also covers MetricKit diagnostics and transactions.
- **No device IDs:** `beforeSend` drops `contexts.app.device_app_hash` and `contexts.device.id`.
- **No container path ID:** stack frames' `package`, debug images' `code_file` and exception values carry the app's bundle path, `/var/containers/Bundle/Application/<UUID>/…`, a UUID new on every install and update. `beforeSend` replaces it with `00000000-0000-0000-0000-000000000000` and keeps the rest of the path, so Sentry still marks the app's frames `in_app`.
- **Sessions without an ID:** sentry-cocoa sets a session's `did` from the `INSTALLATION` file in its cache directory and has no option to change it. The app writes `anonymous` into that file before the SDK starts, so every install reports the same `did`. This relies on SDK internals, so **check it after every sentry-cocoa upgrade** (below).
- **Feature counts:** `workout.started` (after the count-in) and `workout.finished` (the Done screen), each with one attribute, `mode` (`emom`, `intervals` or `fortime`). `beforeSendMetric` keeps only the SDK's coarse facts (SDK, release, environment, OS, device model) and `mode`, and drops everything else, `user.id` included.
- **Off:** `sendDefaultPii`, screenshots, view hierarchy, session replay, and performance tracing in release builds (`tracesSampleRate` 0).
- **Environment:** `simulator`, `debug`, `testflight` (a sandbox receipt) or `production` (App Store builds only).

The `iamjarl` Sentry organisation also strips `user.id`, `contexts.device.id` and `contexts.app.device_app_hash` server-side and stores no IP addresses, as a safety net.

### Checking the envelopes (after every sentry-cocoa upgrade)

Point a Debug build at a local stand-in for Sentry and read what it sends. Run a tiny HTTP server on `127.0.0.1:8969` that saves each POST body (gunzip it if `Content-Encoding: gzip`), then launch with `SIMCTL_CHILD_SENTRY_DSN="http://0123456789abcdef0123456789abcdef@127.0.0.1:8969/1" xcrun simctl launch <sim> com.iamjarl.WODrounds`. Seed `Library/Caches/INSTALLATION` with a fake ID first to stand in for an existing install. Pass when the `session` item's `did` is `anonymous`, the `event` item's `user` is `{"id": "anonymous"}` with no `device_app_hash`, `trace_metric` items carry no `user.*` attribute, the fake ID appears nowhere, and the app's real container UUID (`xcrun simctl get_app_container <sim> com.iamjarl.WODrounds app`) appears nowhere while the app's frames are still `in_app`. Last checked with sentry-cocoa 9.32.0 on 2026-11-15: passed, container paths included.

## DSN – Where to Set It

The app reads the DSN in this order: **1)** environment variable `SENTRY_DSN` (e.g. from Scheme), **2)** the `SentryDSN` key in `Info.plist`, which is `$(SENTRY_DSN)` from `Sentry.xcconfig` at build time. (A build setting named `INFOPLIST_KEY_SentryDSN` does nothing: Xcode only turns `INFOPLIST_KEY_` settings into keys for Apple's own keys. Until 2026-11-15 that's how the project tried it, so no build ever carried a DSN.) The app skips Sentry when the DSN is empty or isn't a whole `…://…@…` URL.

### A) Environment Variable (recommended for local testing)

1. In Xcode: **Product → Scheme → Edit Scheme…** (or **⌘<**).
2. Select **Run** on the left → **Arguments** tab.
3. Under **Environment Variables** click **+** and add:
   - **Name:** `SENTRY_DSN`
   - **Value:** your DSN URL (from Sentry → Project Settings → Client Keys (DSN)).
4. Close and run the app on iOS (⌘R). The DSN is used when running from Xcode.

### B) Sentry.xcconfig (for builds/archives)

1. **Open `Sentry.xcconfig`** in the project root.
2. Set `SENTRY_DSN = https:/$()/your-key@o0.ingest.sentry.io/your-project-id` (with a space after `=`). **Write the `//` as `/$()/`:** an xcconfig reads `//` as the start of a comment, so a plain URL is cut to `https:`. `$()` expands to nothing, so the app gets the whole URL.
3. At build time, Xcode puts the value into `Info.plist` as `SentryDSN`, so archives and runs without scheme-env also get the DSN. Check it with `xcodebuild -project WODrounds.xcodeproj -target WODrounds -configuration Release -showBuildSettings | grep SENTRY_DSN`.

**If Sentry still doesn't receive events:** In Debug, the Xcode console will show `[Sentry] No DSN: ...` if no DSN was found. Verify that the environment variable is set under Run, or that `Sentry.xcconfig` is used as base config for the WODrounds target.

### C) Xcode Cloud (archives in CI)

`Sentry.xcconfig` is gitignored, so a fresh Xcode Cloud clone has no config file and the build fails at the xcconfig reference. `ci_scripts/ci_post_clone.sh` recreates it after clone from the `SENTRY_DSN` environment variable, writing each `//` as `/$()/`.

To set it up: in the Xcode Cloud workflow, add an environment variable named `SENTRY_DSN` (mark it secret) with your real DSN. Builds and tests run without it, but **an archive without it fails**: `ci_scripts/ci_pre_xcodebuild.sh` stops the archive when the variable is empty, and `ci_scripts/ci_post_xcodebuild.sh` stops it when the archived app's `SentryDSN` isn't a whole DSN, so a release can't ship with crash reporting silently off. GitHub Actions copies `Sentry.xcconfig.example` instead (see `.github/workflows/`) and never archives.

### D) dSYM upload (readable crashes)

`ci_scripts/ci_post_xcodebuild.sh` uploads the iOS archive's dSYMs to Sentry with a pinned, checksum-checked `sentry-cli`. It needs a second secret on the workflow, `SENTRY_AUTH_TOKEN` (an organisation token from Sentry → Settings → Auth Tokens, with `project:releases` / debug-file upload rights). `SENTRY_ORG` and `SENTRY_PROJECT` default to `iamjarl` and `wodrounds`; set them on the workflow if the slugs differ. Without the token, or if the upload fails, the build still goes on with a warning: the release is fine, only its stack traces are unreadable.

## Adding the Sentry Package (Swift Package)

If you haven't added the package yet:

1. In Xcode: **File → Add Package Dependencies…**
2. Enter URL: `https://github.com/getsentry/sentry-cocoa.git`
3. Select version (**Up to Next Major** from 9.32.0; Application Metrics need 9.12 or newer).
4. Select the product **Sentry-Dynamic** and link it to the target **WODrounds**. (The project uses Sentry-Dynamic to avoid the "Upload Symbols Failed" warning on archive.)
5. Click **Add Package**.

The app will then build with Sentry, and when running on iOS with the DSN set in `Sentry.xcconfig`, crashes and errors are sent to your Sentry project.

## Sentry MCP (optional)

[Sentry MCP](https://docs.sentry.io/ai/mcp/) gives Cursor (or other AI tools) access to read issues and errors from Sentry. This is **independent** of the DSN in the app: the DSN is only used in the iOS app to send events; MCP uses OAuth with Sentry. Configure MCP in Cursor per the [Sentry MCP documentation](https://docs.sentry.io/ai/mcp/).

## "Upload Symbols Failed" on Archive / TestFlight

When uploading an archive to App Store Connect, Xcode may show: **Upload Symbols Failed – The archive did not include a dSYM for the Sentry.framework**. This is a **known warning** with Sentry via Swift Package Manager. The project uses **Sentry-Dynamic** (dynamic framework) instead of Sentry (static) — this can reduce or eliminate the warning because dynamic frameworks sometimes include dSYM. If the warning still appears: the upload completed ("Upload completed **with warnings**"). Click **Done**; the build should appear on TestFlight. Crashes from **your app code** can still be symbolicated by Sentry via your own app dSYM. See [ARCHIVE.md](ARCHIVE.md) for platform filtering (Sentry is iOS-only in this project).

## Android

`android/app/src/main/java/com/iamjarl/wodrounds/Telemetry.kt`, with `io.sentry:sentry-android-core` (no NDK, no replay, no Gradle plugin), into the same `wodrounds` project. Sentry's own auto-init is off in the manifest, so the SDK only ever starts with these options:

- **One shared user, `anonymous`,** set right after `SentryAndroid.init` and on every event in `beforeSend`.
- **Sessions without an ID:** sentry-android sets a session's `did` to its installation ID unless `distinctId` is set, so it's set to `anonymous`. Unlike iOS, this is a public option.
- **No device IDs and no boot time:** `beforeSend` drops `contexts.device.id`, `contexts.app.device_app_hash` and `contexts.device.boot_time`. The exact boot time, with the model, would tell one phone's reports from another's.
- **Off:** `sendDefaultPii`, screenshots, view hierarchy, user-interaction breadcrumbs and tracing, and performance tracing (`tracesSampleRate` 0). No feature counts yet.
- **Environment:** `debug` for debug builds; release builds take `WODROUNDS_SENTRY_ENVIRONMENT`, `internal` unless set. A store build sets `production`.
- **DSN:** the environment's `SENTRY_DSN`, else `sentry.dsn` in the gitignored `android/local.properties`. Empty means no Sentry. It is never in the repo.

### Checking the envelopes on Android

Debug builds may send cleartext to `10.0.2.2` only (the emulator's address for the Mac; `app/src/debug`). Run the same capture server on `127.0.0.1:8969`, build with `SENTRY_DSN="http://0123456789abcdef0123456789abcdef@10.0.2.2:8969/1" ./gradlew assembleDebug`, install, start the app, crash it with `adb shell am crash com.iamjarl.wodrounds` and start it again. Pass when every `session` has `did` `anonymous`, the `event` has `user` `{"id": "anonymous"}` and no `device.id`, `device_app_hash` or `boot_time`, and no UUID or `/data/app/` path appears anywhere. Last checked with sentry-android 8.63.0 on 2026-12-23 on the API 36 emulator: passed.

R8 rewrites only the release build, so check that one too after an SDK upgrade or a change to the R8 rules. A release build can't send cleartext, so give it debug's `network_security_config` for the check and take it out again before committing. Last checked with R8 on 2026-12-30 (8.63.0, version 1.0.1): passed, and `retrace` gave the crash its real names and lines back.

### Reading a crash after R8

Release builds go through R8 (since 1.0.1, #255), so class and method names in a stack trace are short ones like `a.b.c`. Each bundle has a mapping that turns them back. Play Console gets it inside the bundle and reads its own crash reports with it.

For Sentry, `android/scripts/bundle-release.sh` gives each bundle a new ProGuard UUID, passes it to the app (`options.proguardUuid`, sent as a debug image of type `proguard`) and keeps the mapping in `~/.android/mappings/wodrounds/<versionCode>-<UUID>-mapping.txt`, outside the repo. The UUID belongs to the build, so it's the same for every install and names no one. Upload the mapping when the bundle goes to Play:

```sh
sentry-cli upload-proguard --org iamjarl --project wodrounds --uuid <UUID> <mapping file>
```

`--uuid` is hidden in sentry-cli's help and marked deprecated, but works in 3.4.0 (checked 2026-12-30). Without it, sentry-cli makes a UUID from the file's content, and Sentry can't match the crash to the mapping.

To read a trace by hand, use `retrace <mapping file> <trace file>` from the Android SDK's command-line tools.

### Google Play's Data safety

With these reports on, Data safety can no longer say "no data": it lists Crash logs and Diagnostics, collected, not shared, not linked to an identity, required, encrypted in transit, purpose Analytics (Google's Analytics includes diagnosing and fixing crashes), as Wean's does. Google exempts apps that are only on the internal track, so the form must change before a build with Sentry goes past internal.

## Privacy

Both SDKs add facts about the device to every report by themselves, and the privacy policy names them. Read them again after every SDK upgrade, and change the policy if the list grows:

- **iOS (sentry-cocoa 9.32.0):** app start time, model, screen size, processor count, memory, thermal state, low power mode, battery level and charging (not on the simulator), connection type, orientation, locale, calendar and time zone.
- **Android (sentry-android 8.63.0):** app start time, the app's permissions, manufacturer and model, screen size, processor, memory, storage, battery level, temperature and charging, orientation, locale and time zone. No connection type: the app doesn't have `ACCESS_NETWORK_STATE`.

The privacy policy, `PrivacyInfo.xcprivacy` and the App Store label name every kind of data, all not linked to the user and not used for tracking: Crash Data, Performance Data and Other Diagnostic Data (crashes, MetricKit, app hangs), and Product Interaction and Fitness (the two feature counts: a workout starting or finishing is Product Interaction, and its mode is Fitness). The App Store label reads: Data Not Linked to You, Diagnostics (Crash Data, Performance Data, Other Diagnostic Data), Usage Data (Product Interaction), Health & Fitness (Fitness). Health is not on the label: the workout saved to Apple Health stays on the device, and Apple counts data processed only on the device as not collected. See [Sentry privacy](https://docs.sentry.io/product/security/).
