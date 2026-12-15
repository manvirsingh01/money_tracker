/// ---------------------------------------------------------------------------
///  CREDENTIALS YOU MUST SUPPLY  (see README.md -> "Firebase & Google Sign-In")
/// ---------------------------------------------------------------------------
///
/// The *Web* OAuth 2.0 client ID of your Firebase project
/// (Firebase console -> Authentication -> Sign-in method -> Google ->
///  "Web SDK configuration" -> Web client ID). Looks like
/// `1234567890-abc123.apps.googleusercontent.com`.
///
/// Android needs it as the server client ID so that Google returns an ID token
/// that Firebase Auth accepts. Leave empty to let the plugin read
/// `default_web_client_id` from google-services.json instead.
const String kGoogleServerClientId = '';

/// The iOS OAuth client ID (CLIENT_ID in GoogleService-Info.plist).
/// Leave empty to let the plugin read it from GoogleService-Info.plist.
const String kGoogleIosClientId = '';

/// ---------------------------------------------------------------------------
///  IN-APP UPDATES (Android, via GitHub Releases)
/// ---------------------------------------------------------------------------
///
/// The public GitHub repository you publish releases to, as `owner/repo`
/// (e.g. `manvir/money_tracker`). On start the app reads the latest release
/// and, if its tag (e.g. `v1.0.1`) is newer than the installed version, shows
/// an "Update available" dialog that downloads the APK attached to it.
/// Leave empty to turn update checks off.
const String kGithubRepo = 'manvirsingh01/money_tracker';
