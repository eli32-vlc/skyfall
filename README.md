# Zenith Skyfall

An Android assistant that runs tasks in apps on a background screen while you
keep using your phone.

Skyfall splits the work in two:

- The main model (any chat-completions endpoint) plans, writes goals and checks
  results. Reasoning effort is configurable per model.
- Jev (TypeSafe System One) runs a goal: it taps, scrolls, waits and types the
  text it was given. It checks in with the main model every 6 steps.

## Build

```bash
flutter pub get
flutter test
flutter build apk --release
```

Phone control needs Shizuku or Root. Add a chat-completions endpoint, model and
key under Models, and a Jev key under Models > Jev.

Requires Flutter 3.50.3 / Dart 3.14.3.

### CI builds

- `.github/workflows/ci.yml`: `flutter analyze` and `flutter test` on every push
  and pull request.
- `.github/workflows/android.yml`: debug APK on pull requests, release APKs
  (split per ABI) on `main` and tags. Artifacts are uploaded. Tags attach the
  APKs to a GitHub Release.

The Gradle wrapper is gitignored, so CI generates it before building. To build
locally, run `gradle wrapper --gradle-version 9.5.0` in `android/` once, or open
the project in Android Studio.

## Jev modes

| Mode | Behavior |
| --- | --- |
| Off | The main model performs every step. |
| Runner | Jev runs the goal and checks in every 6 steps. |

Jev types only text the main model supplies. It stops for payments, logins,
permissions and deletions so the main model can ask you first.
