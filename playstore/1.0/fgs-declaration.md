# Foreground service declaration: WODrounds 1.0 (7)

For Play Console's Foreground service permissions declaration (App content). The answers
match `WorkoutService.kt` and the manifest on `android/trial` (03112fb, 4d3ab32).

**Foreground service type:** Special use (`FOREGROUND_SERVICE_SPECIAL_USE`), subtype in the
manifest: "Workout interval timer: keeps a workout the user started counting with the screen
off and plays its round-change audio cues".

**What the feature does (for the description field):**

> WODrounds is a workout timer for EMOM, intervals and For Time. When the user taps Start, a
> foreground service keeps the workout they started counting while the screen is off or another
> app is open: it moves to the next round or between work and rest on time, plays the short
> audio cues for each change (a voice line and a 3-2-1 beep) and shows the time and round in an
> ongoing notification. The service runs only from Start until the workout ends or the user
> cancels it, and then stops itself.

**Why none of the named types fits (if asked):**

> The service doesn't play media (mediaPlayback), read sensors or health data (health), or do
> any of the other named tasks. It runs a timer the user started and plays its cues, which is
> the case Google's special use type is for.

**What happens if the task is deferred or interrupted:**

> The workout would stop counting or fall behind while the screen is off, so the user would miss
> the round changes and the cues they rely on to train without looking at the phone.

**Video:** `fgs-specialuse.mp4` (75 s, recorded on the WODrounds emulator). Upload it to YouTube
(unlisted) or Google Drive and paste the link. It shows: setting up EMOM, Start and the 10-second
count-in, leaving the app, the notification counting the round down, the screen going off and on,
and the workout still running in round 2 when the app is opened again.
