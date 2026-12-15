# Penny — Money Tracker

A cross-platform (Android + iOS) Flutter app built from the **Finance Tracker Template** Excel sheet.
It follows the sheet's **50 / 30 / 20 rule** (Needs / Wants / Savings), signs in with **Google**, syncs
per-user data with **Firebase**, and has full create / read / update / delete for expenses, categories,
payment modes and yearly salary plans.

* **Android:** Material 3 **Expressive**. It uses the official `material_ui` package, which is Flutter's
  Material library now that it ships separately. Expressive button/FAB variants, the 2025 expressive type
  scale, the morphing `LoadingIndicator`, springy motion, large rounded shapes, predictive back and a
  themed (monochrome) app icon.
* **iOS:** a Cupertino-flavoured theme with large-title navigation bars, `CupertinoTabBar`, sliding segmented
  controls, wheel date pickers, adaptive dialogs and switches, and iOS page transitions.
* You can switch design live in **Setup → Appearance → Design** (Native / Expressive / iOS) to preview either look on any device.

---

## How the Excel tabs map to the app

| Excel tab | App screen | What it does |
|---|---|---|
| **Setup** | **Setup** tab | Monthly salary per year. Missing years are projected at +10%/yr (`=B2*1.1`, adjustable). Needs/Wants/Savings use `FLOOR(salary×50%)`, `FLOOR(×30%)` and `CEILING(×20%)`, and the split is adjustable with sliders. Categories (each mapped to Need / Want / Saving) and payment modes are fully editable: add, rename, recolour, change icon, reorder and delete with reassignment. Weekly limit (default 10,000). |
| **Daily Expense Tracker** | **Expenses** tab + add/edit sheet | Date, Description, Category, Amount, Payment Mode, Type, Notes. Type is auto-filled from the category, like the sheet. Search, filters (period, category, type, payment mode), grouping by day with day totals, swipe left to delete (with Undo), swipe right to duplicate, and tap to edit. Description autocomplete re-fills the category, payment mode and amount from history. |
| **Calc** | **Home** tab | For the selected month: Budget vs Actual vs Difference for Need / Want / Saving, actual spend per category (interactive donut), *Amount left* (`salary − total`) and *Percentage left*. |
| **Weekly Analysis** | **Insights → Weekly** | Mode *Quarter* (Q1–Q4) or *Custom months* (start/end month), Category and Payment-mode filters (or *All*). Monday–Sunday weeks show Spend, Limit and Ratio %, in a bar chart with a dashed limit line. |
| **Monthly Analysis** | **Insights → Monthly** | Daily spend for the month (Need + Want only, like the sheet's `MAP/FILTER` formula), no-spend days highlighted, and a **monthly score out of 10** coloured green ≥ 8, amber 7–7.99, red < 7. |
| **Yearly Calendar** | **Insights → Calendar** | A heatmap of daily spend for the whole year (Mon–Sun rows). Tap any day to see or add that day's expenses. |

**Score formula.** The sheet only shows the score's value, so the app defines it. Needs within budget earn 4 points, wants within budget earn 4 points, and both lose points in proportion to any overspend. Reaching the savings target earns 2 points, pro-rated if you fall short.
See `lib/logic/analytics.dart`, where all the sheet's formulas live as plain, unit-tested Dart.

The 289 sample rows from the sheet are bundled. Load them with **Setup → Import template sample data**, or with the button on the empty Home screen, then look at Jan–Apr 2026.

---

## Project layout

```
lib/
  main.dart                  Firebase init (falls back to guest mode), app start
  app.dart                   Providers, MaterialApp, light/dark + platform theming
  config.dart                ← your Google OAuth client IDs (optional, see below)
  firebase_options.dart      ← replaced by `flutterfire configure`
  models/models.dart         Expense, Category, PaymentMode, YearPlan, AppSettings
  logic/analytics.dart       Every Excel formula (Setup, Calc, Weekly, Monthly, Calendar)
  data/                      Repository interface, Firestore + on-device implementations, seed data
  auth/auth_service.dart     Google Sign-In 7.x → Firebase Auth, guest mode
  state/                     FinanceStore (CRUD + streams), UiState (tab / month)
  ui/theme.dart              M3 Expressive (Android) and Cupertino-style (iOS) themes
  ui/screens/                Sign-in, Home, Expenses, add/edit sheet, Insights, Setup, Categories, Payment modes
  ui/widgets/                Animated amounts, springy Pressable, budget bars, month picker…
assets/
  sample_transactions.json   The sheet's 289 sample expenses
  icon/                      App icon sources (1024 px full, adaptive foreground/background, monochrome)
firestore.rules              Security rules: each user can only access users/{uid}/…
test/                        Formula tests + a smoke test that renders every screen on Android and iOS
```

---

## 1. Prerequisites

* Flutter **3.50+** (stable) → `flutter --version` (Dart 3.14+)
* Android Studio with an Android SDK and emulator, or a phone with USB debugging enabled
* For iOS: a Mac with Xcode 16+ and CocoaPods (`sudo gem install cocoapods`)
* A Google account for the Firebase console

```bash
unzip money_tracker.zip && cd money_tracker
flutter pub get
flutter test            # 7 tests should pass
```

**Try it right away without Firebase.** Run `flutter run`, then tap **"Use without an account"**. Everything works; the data is just stored on the device.

---

## 2. Firebase & Google Sign-In (credentials you must supply)

You need to set these up for **"Continue with Google"** and cloud sync.

### 2a. Create the Firebase project
1. Go to <https://console.firebase.google.com> → **Add project**.
2. **Build → Authentication → Get started → Sign-in method → Google → Enable**. Pick a support email and save.
3. **Build → Firestore Database → Create database** (production mode). Then open the **Rules** tab, paste the contents of `firestore.rules` and click **Publish**.

### 2b. Connect the app (easiest: FlutterFire CLI)
```bash
dart pub global activate flutterfire_cli
npm install -g firebase-tools && firebase login
flutterfire configure            # pick your project, tick android + ios
```
This creates:
* `lib/firebase_options.dart` (overwrites the placeholder, so no code change is needed)
* `android/app/google-services.json`
* `ios/Runner/GoogleService-Info.plist`

<details><summary>Manual alternative</summary>

In Firebase **Project settings → Your apps**, add an **Android** app with package `com.moneytracker.money_tracker`, then download `google-services.json` into `android/app/`.
Add an **iOS** app with bundle ID `com.moneytracker.moneyTracker`, download `GoogleService-Info.plist` and drag it into `ios/Runner` in Xcode, ticking *Copy items* and the *Runner* target.
</details>

> Want your own app ID? Change `applicationId`/`namespace` in `android/app/build.gradle.kts` and the bundle ID in Xcode **before** registering the apps in Firebase.

### 2c. Android: add your SHA-1 / SHA-256 fingerprints (required for Google Sign-In)
```bash
cd android && ./gradlew signingReport     # copy SHA1 and SHA-256 of the "debug" variant
```
Firebase console → Project settings → your Android app → **Add fingerprint**, and add both. Then download
`google-services.json` again and replace the old one. Add your **release / Play signing** keys the same way before publishing.

### 2d. iOS: URL scheme
Open `ios/Runner/Info.plist` and replace `com.googleusercontent.apps.REPLACE-WITH-YOUR-REVERSED-CLIENT-ID`
with the `REVERSED_CLIENT_ID` value from `GoogleService-Info.plist`.

### 2e. (Only if sign-in says "missing client ID") `lib/config.dart`
* `kGoogleServerClientId`: the **Web client ID** (Firebase → Authentication → Sign-in method → Google → *Web SDK configuration*). Android needs it to get an ID token. It's normally read from `google-services.json` automatically.
* `kGoogleIosClientId`: `CLIENT_ID` from `GoogleService-Info.plist`. It's normally read automatically.

---

## 3. Run

```bash
flutter devices
flutter run                     # picks a connected device or emulator
flutter run -d <device-id>
```
For iOS, the first time: `cd ios && pod install && cd ..`, then open `ios/Runner.xcworkspace` in Xcode, choose your
**Team** under *Signing & Capabilities*, and run.

## 4. Build release bundles

```bash
# Android (Play Store)
flutter build appbundle --release        # build/app/outputs/bundle/release/app-release.aab
flutter build apk --release --split-per-abi   # APKs to side-load

# iOS (App Store / TestFlight), on a Mac
flutter build ipa --release              # then upload with Xcode Organizer or Transporter
```
Before publishing on Android, create an upload keystore and replace the debug `signingConfig` in
`android/app/build.gradle.kts` (see <https://docs.flutter.dev/deployment/android#sign-the-app>).

### 4a. Publish an update (in-app updates via GitHub Releases)
The Android app checks `kGithubRepo` in `lib/config.dart` (`manvirsingh01/money_tracker`) on start. When the latest
GitHub release is newer than the installed version, it shows an **Update available** dialog, and **Setup → Check for updates** runs the same check on demand.
1. Increase `version:` in `pubspec.yaml`, for example `1.0.0+1` → `1.0.1+2`. Always increase the number after `+`.
2. Build:
   ```bash
   flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/debug-info
   ```
3. Publish a release whose tag matches the version, and attach the APKs:
   ```bash
   gh release create v1.0.1 build/app/outputs/flutter-apk/app-*-release.apk --title "v1.0.1" --notes "What's new…"
   ```
The release notes are shown in the dialog. Sign every release with the **same key**. Otherwise Android refuses to install it over the old version.

---

## Features at a glance
* **First-run setup and app tour:** asks for your monthly salary, currency, budget split and weekly limit, then walks through each tab. You can run it again from **Setup → Run setup & tour again**.
* **Import transactions** (Setup → Import transactions):
  * **Bank SMS auto-sync (Android) — currently switched off** (`kSmsImportEnabled` in `lib/config.dart`; also restore `READ_SMS` in the manifest to turn it on): reads UPI, card and bank debit alerts on the phone (covers Paytm, PhonePe and Google Pay payments) and adds them each time the app opens. OTPs, offers, failed payments and money received are ignored.
  * **Statement import:** CSV or Excel files from Paytm or any bank. The header row is detected automatically.
  * Every payment is sorted into Need, Want or Saving: first by how you filed that payee before, then by keywords. Fixing a category teaches the app. Payments already added are skipped, even across SMS and statements.
  * ⚠️ SMS reading (`READ_SMS`) is fine for APKs from GitHub, but Google Play only allows it for default SMS apps. Remove the permission (and the SMS card) before publishing on Play.
* **What's new:** after an update, a sheet shows the GitHub release notes for the new version, once.
* Google Sign-In with Firebase Auth, or a local guest mode. Data lives in Firestore under your account, with an offline cache.
* Add, edit, duplicate and delete expenses, with swipe gestures, Undo, haptics and autocomplete.
* Categories and payment modes: create, rename, recolour, pick an icon, drag to reorder, and delete safely (existing expenses are moved to another category or mode first).
* Year salary plans with a growth projection, an editable 50/30/20 split and a weekly limit.
* Dashboard: animated amount-left counter, score ring, budget bars and an interactive donut.
* Insights: weekly bars against the limit, daily bars, a score badge and a yearly heatmap.
* Light, dark or auto theme, 16 accent colours, currency symbol (₹ $ € £ ¥), and CSV copy for Excel or Sheets.
* Tablet layout on Android (navigation rail at widths of 840 dp and up).

## Troubleshooting
| Problem | Fix |
|---|---|
| "Firebase is not configured yet" on the sign-in screen | Do step 2b. The config files are missing. |
| Android sign-in error `[16] Account reauth failed` / `developer console is not set up correctly` | Add your SHA-1 and SHA-256 (step 2c), download `google-services.json` again, then rebuild. |
| iOS crashes on tapping Google | The URL scheme from step 2d is missing or wrong. |
| `PERMISSION_DENIED` from Firestore | Publish `firestore.rules` (step 2a). |
| Pods errors | `cd ios && pod repo update && pod install`. Firebase needs iOS 15+, which is already set. |
