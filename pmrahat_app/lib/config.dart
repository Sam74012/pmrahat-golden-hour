class AppConfig {
  // Override at build/run time: --dart-define=API_BASE=https://your-project.vercel.app
  static String baseUrl = const String.fromEnvironment(
    'API_BASE',
    defaultValue: 'https://YOUR-PROJECT.vercel.app',
  ).replaceAll(RegExp(r'/+$'), '');

  static String get wsUrl {
    final uri = Uri.parse(baseUrl);
    final scheme = uri.scheme == 'https' ? 'wss' : 'ws';
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '$scheme://${uri.host}$port/ws/live';
  }
}