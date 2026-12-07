# Hermes build of Home Assistant for Android

This is a shallow, rebuilt-per-release fork of
[home-assistant/android](https://github.com/home-assistant/android) that adds one
thing: a custom **"Hey Hermes"** microWakeWord model baked into the APK assets, so
the phone can be woken by name and the request goes to the Hermes `Assist`
pipeline instead of the built-in agent.

Upstream is Apache-2.0; this fork keeps that license. The app name and icon are
Home Assistant trademarks and are **not** rebranded here — this build is for
personal sideloading only, not redistribution.

## What is different from upstream

| path | change |
|---|---|
| `app/src/main/assets/wakeword/hey_hermes.json` + `.tflite` | the custom model (added by the payload) |
| `.github/workflows/` | upstream CI deleted; only `hermes-build.yml` remains |
| `.github/workflows/hermes-build.yml` | builds `:app:assembleMinimalRelease`, signs it, publishes a Release |

Nothing in the app source is patched: `MicroWakeWordModelConfig.loadAvailableModels()`
scans `assets/wakeword/` for `*.json` at startup, so dropping the two files in is
the entire integration.

## Why `minimal` and not `full`

`minimal` is the build without Firebase / Google services. It is what F-Droid
ships, needs no `google-services.json`, and produces no proprietary push
dependency. The workflow passes `mock-google-services: true` to the shared
`setup-build-env` action so the flavor matrix still configures cleanly.

## How a release is produced

1. `refresh-upstream.sh` (cron on `.61`) checks for a new upstream tag.
2. If there is one: fetch that tag shallow, `git reset --hard` onto it, re-apply
   the payload, commit `hermes: upstream <tag>`, force-push `main` and push the
   tag `hermes-v<tag>`.
3. The Forgejo **push mirror** forwards `main` and tags to GitHub.
4. The tag push triggers `hermes-build.yml` on GitHub, which builds, verifies
   (versionCode > 0, signature present, wake word assets inside the APK) and
   publishes the APK as a Release.
5. Obtainium on the phone sees a higher `versionCode` and updates.

`versionCode` comes from `github.run_number`, which always increases, so
Obtainium never misses an update and never downgrades.

## Required GitHub secrets

| secret | purpose |
|---|---|
| `HERMES_KEYSTORE_B64` | base64 of the release keystore (one you own, forever) |
| `HERMES_KEYSTORE_PASSWORD` | keystore password |
| `HERMES_KEYSTORE_ALIAS` | key alias |
| `HERMES_KEYSTORE_ALIAS_PASSWORD` | key password |
| `GRADLE_ENCRYPTION_KEY` | any base64 16-byte key for the Gradle build cache |

Losing the keystore means every install has to be uninstalled before the next
update; there is no recovery and no way to re-sign with the old identity.

## Installing once

The signature differs from the Play Store build, so the Play copy must be
uninstalled before the first sideload (settings, widgets and the sensor
registration in Home Assistant are lost and must be re-added). After that,
Obtainium handles every update.
