/// Credentials of the Strava API application.
///
/// Create the app at https://www.strava.com/settings/api with
/// "Authorization Callback Domain" set to `localhost`, then build with
///
///     flutter build windows --dart-define=STRAVA_CLIENT_ID=12345 \
///         --dart-define=STRAVA_CLIENT_SECRET=abc...
///
/// Strava has no PKCE flow, so a desktop app has to ship the secret. That is
/// acceptable for a personal app; never commit the values to the repository.
class StravaConfig {
  const StravaConfig({required this.clientId, required this.clientSecret});

  static const fromEnvironment = StravaConfig(
    clientId: String.fromEnvironment('STRAVA_CLIENT_ID'),
    clientSecret: String.fromEnvironment('STRAVA_CLIENT_SECRET'),
  );

  final String clientId;
  final String clientSecret;

  bool get isConfigured => clientId.isNotEmpty && clientSecret.isNotEmpty;

  /// Needed to upload activities. `read` is implied.
  static const scope = 'activity:write';

  /// Needed to read the ride history for the coach, including rides set
  /// to "only me". Optional: uploads work without it.
  static const readScope = 'activity:read_all';

  /// What the app asks for when connecting.
  static const requestedScopes = '$scope,$readScope';
}
