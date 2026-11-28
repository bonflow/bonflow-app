/// Build-time configuration, set with `--dart-define`.
class AppConfig {
  const AppConfig._();

  /// Optional preset of the server address, e.g. for development:
  /// `flutter run --dart-define=API_BASE_URL=https://bonflow.example.ch`.
  /// Without it the address is entered in the app at the login (and stored on the device).
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

  static const apiPath = '/api/v1';
}
