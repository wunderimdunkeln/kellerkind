/// Firebase project shared with mybrevet (route weather app), so that one
/// account works in both apps.
///
/// These values are not secret: every Firebase web app ships them to the
/// browser. Data is protected by the Firestore rules, which live in the
/// mybrevet repository (`firestore.rules`, document
/// `users/{uid}/prefs/kellerkind`).
///
/// Another project can be set with `--dart-define=FIREBASE_API_KEY=…` and
/// `--dart-define=FIREBASE_PROJECT_ID=…`.
class FirebaseConfig {
  const FirebaseConfig({required this.apiKey, required this.projectId});

  final String apiKey;
  final String projectId;

  static const mybrevet = FirebaseConfig(
    apiKey: String.fromEnvironment(
      'FIREBASE_API_KEY',
      defaultValue: 'AIzaSyDAbpzNdX6PzGllzzWg_auj_eARzazYV-M',
    ),
    projectId: String.fromEnvironment(
      'FIREBASE_PROJECT_ID',
      defaultValue: 'mybrevet-f90a1',
    ),
  );
}
