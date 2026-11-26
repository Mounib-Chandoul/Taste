/// Compile-time build variant for the two published APKs.
///
/// Hosted build (uses the owner's music library):
///   flutter build apk --release --dart-define=APP_MODE=hosted
///
/// Self-hosted build (each person runs their own server):
///   flutter build apk --release --dart-define=APP_MODE=selfhosted
///
/// Both builds share one package id, so installing one replaces the other.
/// The only shipped difference is the starting server address and the hint
/// shown on the login screen - the Server field stays editable in both.
library;

const String appMode =
    String.fromEnvironment('APP_MODE', defaultValue: 'hosted');

const bool isHostedBuild = appMode != 'selfhosted';

/// Prefilled only for the hosted build. Override at build time if the public
/// URL ever changes, without touching Dart sources.
const String hostedServerUrl = String.fromEnvironment(
  'HOSTED_SERVER_URL',
  defaultValue: 'https://mounib.taild65d23.ts.net',
);

/// Hosted builds start pointed at the owner's server. Self-hosted builds
/// start empty so the person running their own server can type its address.
String get initialServerUrl => isHostedBuild ? hostedServerUrl : '';

String get serverFieldHint => isHostedBuild
    ? 'your server is ready - edit only if needed'
    : 'http://<your-pc-ip>:4533';

const String projectUrl = 'https://github.com/Mounib-Chandoul/Taste';
