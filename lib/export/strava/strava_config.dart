/// Credentials of the Strava API application.
///
/// Create the app at https://www.strava.com/settings/api with
/// "Authorization Callback Domain" set to `localhost`.
///
/// Strava has no PKCE flow: exchanging and refreshing tokens needs the
/// client secret. Anything compiled into the app can be read out of the
/// .exe, so release builds use a small token service that holds the secret
/// (see `tools/strava-token-proxy/`) and only get its URL:
///
///     flutter build windows --dart-define=STRAVA_CLIENT_ID=12345 \
///         --dart-define=STRAVA_TOKEN_URL=https://….workers.dev/token
///
/// For local development `--dart-define=STRAVA_CLIENT_SECRET=…` still works
/// without the service. Never ship such a build to others.
class StravaConfig {
  const StravaConfig({
    required this._clientId,
    this._clientSecret = '',
    this._tokenUrl = '',
  });

  static const fromEnvironment = StravaConfig(
    clientId: String.fromEnvironment('STRAVA_CLIENT_ID'),
    clientSecret: String.fromEnvironment('STRAVA_CLIENT_SECRET'),
    tokenUrl: String.fromEnvironment('STRAVA_TOKEN_URL'),
  );

  final String _clientId;
  final String _clientSecret;
  final String _tokenUrl;

  // Trimmed: a secret pasted into GitHub with a trailing newline or space
  // would otherwise be rejected by Strava.
  String get clientId => _clientId.trim();
  String get clientSecret => _clientSecret.trim();

  /// Token service that adds the secret; empty for direct calls to Strava.
  String get tokenUrl => _tokenUrl.trim();

  /// True when token requests go through the token service, so no secret
  /// is needed (or used) in the app.
  bool get usesTokenService => tokenUrl.isNotEmpty;

  bool get isConfigured =>
      clientId.isNotEmpty && (usesTokenService || clientSecret.isNotEmpty);

  /// Needed to upload activities. `read` is implied.
  static const scope = 'activity:write';

  /// Needed to read the ride history for the coach, including rides set
  /// to "only me". Optional: uploads work without it.
  static const readScope = 'activity:read_all';

  /// What the app asks for when connecting.
  static const requestedScopes = '$scope,$readScope';
}
