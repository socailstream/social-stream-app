import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Environment configuration helper
class EnvConfig {
  /// base URL for API calls
  static String get BaseUrl => dotenv.env['BASE_URL'] ?? 'http://localhost:5000';

  /// Gemini API key for AI features
  static String get geminiApiKey => dotenv.env['GEMINI_API_KEY'] ?? '';


  /// Initialize environment variables
  static Future<void> initialize() async {
    await dotenv.load(fileName: ".env");
  }
}
