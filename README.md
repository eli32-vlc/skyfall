# Zenith Skyfall

An Android assistant that runs tasks in apps on a background screen while you
keep using your phone.

Skyfall splits the work in two:

- **Main model** (any chat-completions endpoint) plans, writes goals, and checks
  results. Reasoning effort is configurable per model.
- **Jev** (TypeSafe System One) is the fast executor. In **Runner** mode the main
  model writes one goal contract and Jev taps, scrolls, waits and types the text
  it was given, then hands back the outcome.

## Build

```bash
flutter pub get
flutter test
flutter build apk --release
```

Phone control needs Shizuku or Root. Add a chat-completions endpoint, model and
key under Models, and a Jev key under Models → Jev.

Requires Flutter 3.50.3 / Dart 3.14.3.

### CI builds

- `.github/workflows/ci.yml` — `flutter analyze` and `flutter test` on every
  push and pull request.
- `.github/workflows/android.yml` — debug APK on pull requests, release APKs
  (split per ABI) on `main` and tags. Artifacts are uploaded; tags also attach
  the APKs to a GitHub Release.

The Gradle wrapper is gitignored, so CI generates it before building. To build
locally, run `gradle wrapper --gradle-version 9.5.0` in `android/` once, or open
the project in Android Studio.

## Jev modes

| Mode | What happens | Use when |
| --- | --- | --- |
| Off | The main model performs every step. | You want one model to see every screen. |
| Assistant | The main model asks Jev to find one control per step and verifies it. | You want tighter supervision per tap. |
| Runner | The main model writes a goal; Jev executes it autonomously. | You want speed: far fewer model round trips. |

Runner never types text it was not given, and it stops for payments, logins,
permissions and deletions so the main model can ask you first.
