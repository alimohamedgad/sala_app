# iOS WebView White-Label Project Guide

This repository is a reusable **iOS-first Flutter WebView template** (iPhone-only). Each client/store app lives on its own dedicated Git branch (for example: `ddperfume`, `prizero`, `waslney`, `Noor-digital`).

Whenever the user asks to set up a new WebView app, change the logo/URL/package name/app name, or create and publish a new client branch, follow this exact workflow.

---

## 1. Required Inputs

Before editing files, confirm you have all of the following from the user (ask concisely for anything missing):

1. **Client / Branch Name**: Git branch slug (e.g., `client_store`) and **App Display Name** (e.g., shown under the home screen icon).
2. **Logo Image**: Path to the source logo image (or existing file in `assets/`).
3. **WebView URL**: Target website URL (`https://...`).
4. **Package Name / Bundle ID**: Reverse-domain identifier (e.g., `com.example.app`).
   - **iOS Rule**: Must NOT contain underscores (`_`). Only letters (`A-Z`, `a-z`), digits (`0-9`), hyphens (`-`), and dots (`.`) are allowed by Apple App Store Connect.
5. **Optional Overrides**:
   - Version & build number in `pubspec.yaml` (default for a new app: `1.0.0+1` unless specified).
   - Splash background color in `native_splash.yaml` and `lib/feature/splash_screen.dart` (default: `#ffffff` / `Colors.white`).
   - WebView `underPageBackgroundColor` in `lib/feature/in_app_webview_screen.dart` if requested.
   - Whether to commit and **publish** (`git push -u origin <branch_name>`) immediately after verification.

---

## 2. Step-by-Step Rebrand & Branch Workflow

### Step 1: Create the New Git Branch
- Check `git status`. Do NOT discard uncommitted work without asking the user first.
- Ensure you branch from the latest clean iOS-ready template branch (or the branch the user specifies):
  ```sh
  git checkout -b <branch_name>
  ```

### Step 2: Add the Logo Asset
- Copy or save the logo PNG into `assets/<client_slug>_logo.png` (replace or keep old unused client logos only if desired; do not delete shared assets like `assets/no_internet.jpg`).
- Verify `pubspec.yaml` keeps `assets/` under `flutter.assets`.

### Step 3: Update & Generate App Icons (`flutter_launcher_icons.yaml`)
- Edit `flutter_launcher_icons.yaml`:
  - Update `image_path: "assets/<client_slug>_logo.png"`
  - Update `adaptive_icon_foreground: "assets/<client_slug>_logo.png"`
  - Keep `ios: true` and `remove_alpha_ios: true` (App Store Connect rejects icons with an alpha channel).
- Generate the icons:
  ```sh
  dart run flutter_launcher_icons -f flutter_launcher_icons.yaml
  ```
- Verify the App Store icon has no alpha channel:
  ```sh
  sips -g hasAlpha ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png
  ```

### Step 4: Update & Generate Native Splash (`native_splash.yaml`)
- Edit `native_splash.yaml`:
  - Update `image: assets/<client_slug>_logo.png`
  - Update `color` if a custom background color was requested (default `"#ffffff"`).
  - Keep `ios: true`, `android: true`, `ios_content_mode: center`, `android_gravity: center`.
- Generate native splash assets:
  ```sh
  dart run flutter_native_splash:create --path=native_splash.yaml
  ```

### Step 5: Update Flutter Splash Screen (`lib/feature/splash_screen.dart`)
- Edit `lib/feature/splash_screen.dart` (around line 32) so `Image.asset(...)` points to `'assets/<client_slug>_logo.png'`.
- Update `backgroundColor` in `Scaffold` if a custom splash color was requested.

### Step 6: Update WebView URL (`lib/feature/in_app_webview_screen.dart`)
- Edit `lib/feature/in_app_webview_screen.dart` (around line 15):
  ```dart
  String baseUrl = "<TARGET_URL>";
  ```
- Keep `SafeArea`, connectivity checks, external URL launcher handling, and `InAppWebViewSettings` intact unless the client specifically needs additional features (e.g., geolocation or custom background color).

### Step 7: Update Package Name / Bundle ID (`change_app_package_name` in `pubspec.yaml`)
- Validate `<new_package_name>` matches `^[a-zA-Z0-9.-]+$` (no `_`).
- Run `change_app_package_name` (configured in `pubspec.yaml` `dev_dependencies`):
  ```sh
  dart run change_app_package_name:main <new_package_name>
  ```
- Verify `PRODUCT_BUNDLE_IDENTIFIER` in `ios/Runner.xcodeproj/project.pbxproj` is updated to `<new_package_name>` for `Runner` and `<new_package_name>.RunnerTests` for `RunnerTests` across `Debug`, `Release`, and `Profile`.
- Verify `applicationId` and `namespace` in `android/app/build.gradle` match `<new_package_name>`.

### Step 8: Update App Name & Version
- Edit `ios/Runner/Info.plist`:
  - Set `CFBundleDisplayName` to `<App Display Name>`.
  - Set `CFBundleName` to `<App Display Name>`.
- Edit `android/app/src/main/AndroidManifest.xml`:
  - Set `android:label="<App Display Name>"`.
- Edit `pubspec.yaml`:
  - Set `version:` (e.g., `1.0.0+1` for a new app, or increment build number `+N` for updates).

---

## 3. Mandatory iOS App Store & iPhone-Only Guardrails

Before finishing any branch, verify all of the following remain true (and fix immediately if any generator overwrote them):

1. **iPhone-Only Target**:
   - In `ios/Runner.xcodeproj/project.pbxproj`: `TARGETED_DEVICE_FAMILY = 1;` (never `"1,2"`) in `Debug`, `Release`, and `Profile`.
   - In `ios/Runner/Info.plist`: `UISupportedInterfaceOrientations~ipad` must NOT be present.
2. **iOS Deployment Target & CocoaPods**:
   - In `ios/Runner.xcodeproj/project.pbxproj`: `IPHONEOS_DEPLOYMENT_TARGET = 15.0;` across `Debug`, `Release`, and `Profile`.
   - In `ios/Podfile`: `platform :ios, '15.0'` is uncommented and `post_install` enforces `config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'`.
3. **Signing & Export Compliance**:
   - In `ios/Runner.xcodeproj/project.pbxproj`: `CODE_SIGN_STYLE = Automatic;` on `Runner` targets.
   - In `ios/Runner/Info.plist`: `<key>ITSAppUsesNonExemptEncryption</key><false/>` is present.
4. **Permissions**:
   - Only add `NSCameraUsageDescription`, `NSMicrophoneUsageDescription`, `NSPhotoLibraryUsageDescription`, or `NSLocationWhenInUseUsageDescription` to `ios/Runner/Info.plist` if the client website actually requires them (Apple App Review rejects unused permission strings).

---

## 4. Verification & Publish Checklist

Run these checks after all edits:

```sh
flutter pub get
flutter analyze
plutil -lint ios/Runner/Info.plist
cd ios && pod install && cd ..
```

Optionally verify an unsigned iOS Release build before archiving/uploading:
```sh
xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner -configuration Release -sdk iphoneos CODE_SIGNING_ALLOWED=NO build
```

When the user asks to **publish** the branch:
```sh
git status
git add -A
git commit -m "feat(<branch_name>): configure <App Display Name> iOS webview app"
git push -u origin <branch_name>
```
Never force-push (`--force`) and never push to `main` or another client's branch unless explicitly instructed.
