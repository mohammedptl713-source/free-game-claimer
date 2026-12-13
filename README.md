# Free Game Claimer (Flutter — Windows `.exe` & Android `.apk`)

Cross-platform starter project for discovering 100%-off games on **Steam** and the **Epic Games Store**, deduplicating offers in **SQLite**, and claiming them through a persistent in-app **WebView** (WebView2 on Windows, Android WebView on Android).

## Project Structure

```text
free_game_claimer/
├── .github/workflows/build.yml   # Builds Android .apk + Windows .exe via GitHub Actions
├── installer/windows_installer.iss # Inno Setup script for single-file Windows installer
├── lib/
│   ├── main.dart                 # App entry point & service bootstrapping
│   ├── models/free_game.dart     # FreeGame model, StorePlatform & ClaimStatus enums
│   ├── services/
│   │   ├── database_service.dart     # Cross-platform SQLite (sqflite + sqflite_common_ffi)
│   │   ├── discovery_service.dart    # Epic JSON promotions & Steam 100%-off discovery
│   │   ├── notification_service.dart # Local notifications for new drops & CAPTCHAs
│   │   └── background_service.dart   # Android WorkManager + Windows periodic timer
│   └── ui/
│       ├── home_page.dart            # Material 3 dashboard with filters & account login
│       └── webview_claimer_page.dart # Persistent WebView + auto-click helper & CAPTCHA fallback
└── pubspec.yaml
```

## Quick Start (Local)

1. **Generate platform runner folders** (`android/` and `windows/`):
   ```bash
   flutter create . --platforms=android,windows
   ```
2. **Install dependencies**:
   ```bash
   flutter pub get
   ```
3. **Android permission check**:
   Ensure `android/app/src/main/AndroidManifest.xml` includes:
   ```xml
   <uses-permission android:name="android.permission.INTERNET" />
   <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
   ```
4. **Run locally**:
   ```bash
   flutter run -d windows
   # or
   flutter run -d android
   ```

## Building `.apk` and `.exe`

- **Android APK**:
  ```bash
  flutter build apk --release
  # Output: build/app/outputs/flutter-apk/app-release.apk
  ```
- **Windows EXE**:
  ```bash
  flutter build windows --release
  # Output: build/windows/x64/runner/Release/free_game_claimer.exe
  ```
  To wrap the Windows release folder into a single-file installer, install [Inno Setup](https://jrsoftware.org/isinfo.php) and compile `installer/windows_installer.iss`.

## Cloud Builds via GitHub Actions

Push this repository to GitHub and open the **Actions** tab:
- Pushing to `main` or triggering **Build Windows EXE & Android APK** manually builds both targets automatically.
- Download `android-apk` (`app-release.apk`) and `windows-exe-installer` (`FreeGameClaimer-Setup.exe`) from the workflow run artifacts.

## Notes on Sessions, CAPTCHAs & Terms of Service

- Sign in once to Steam and Epic via the **Accounts** menu in the top-right corner. Cookies persist locally in the WebView profile.
- Epic Games Store frequently presents hCaptcha/Arkose challenges during checkout. When detected, the app pauses automation so you can complete the challenge directly in the WebView.
- Keep polling intervals reasonable (default: 6 hours) and review Steam's Subscriber Agreement and Epic's Terms of Service before automating account actions.
