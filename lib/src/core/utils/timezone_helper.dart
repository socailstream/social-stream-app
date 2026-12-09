import 'package:intl/intl.dart';

/// Helper for showing times in the phone's own timezone.
/// The server stores UTC; everything shown to the user is converted to local time.
class TimezoneHelper {
  /// Current time in the phone's timezone
  static DateTime now() {
    return DateTime.now();
  }

  /// Convert a DateTime to the phone's timezone
  static DateTime toLocalTime(DateTime dateTime) {
    return dateTime.toLocal();
  }

  /// Convert local time to UTC
  static DateTime toUtc(DateTime localTime) {
    return localTime.toUtc();
  }

  /// Parse an ISO date string from the server (UTC) into the phone's timezone
  static DateTime parseFromServer(String isoDate) {
    // DateTime.parse reads the 'Z' / offset suffix; toLocal converts to phone time
    return DateTime.parse(isoDate).toLocal();
  }

  /// Format a DateTime in the phone's timezone
  static String format(DateTime dateTime, String pattern) {
    return DateFormat(pattern).format(dateTime.toLocal());
  }

  /// Format with default pattern (yyyy-MM-dd HH:mm)
  static String formatDefault(DateTime dateTime) {
    return format(dateTime, 'yyyy-MM-dd HH:mm');
  }

  /// Format for display (e.g., "Dec 14, 2025 10:30 AM")
  static String formatDisplay(DateTime dateTime) {
    return format(dateTime, 'MMM dd, yyyy hh:mm a');
  }

  /// Format time only (e.g., "10:30 AM")
  static String formatTime(DateTime dateTime) {
    return format(dateTime, 'hh:mm a');
  }

  /// Format date only (e.g., "Dec 14, 2025")
  static String formatDate(DateTime dateTime) {
    return format(dateTime, 'MMM dd, yyyy');
  }

  /// Get relative time string (e.g., "2 hours ago", "Just now")
  static String getRelativeTime(DateTime dateTime) {
    final difference = now().difference(dateTime);

    if (difference.inSeconds < 60) {
      return 'Just now';
    } else if (difference.inMinutes < 60) {
      final minutes = difference.inMinutes;
      return '$minutes min${minutes > 1 ? 's' : ''} ago';
    } else if (difference.inHours < 24) {
      final hours = difference.inHours;
      return '$hours hour${hours > 1 ? 's' : ''} ago';
    } else if (difference.inDays < 7) {
      final days = difference.inDays;
      return '$days day${days > 1 ? 's' : ''} ago';
    } else {
      return formatDate(dateTime);
    }
  }

  /// Check if date is today in the phone's timezone
  static bool isToday(DateTime dateTime) {
    final local = dateTime.toLocal();
    final today = now();
    return local.year == today.year &&
        local.month == today.month &&
        local.day == today.day;
  }

  /// Check if date is tomorrow in the phone's timezone
  static bool isTomorrow(DateTime dateTime) {
    final local = dateTime.toLocal();
    final tomorrow = now().add(const Duration(days: 1));
    return local.year == tomorrow.year &&
        local.month == tomorrow.month &&
        local.day == tomorrow.day;
  }

  /// Get start of day in the phone's timezone
  static DateTime startOfDay([DateTime? dateTime]) {
    final date = dateTime != null ? dateTime.toLocal() : now();
    return DateTime(date.year, date.month, date.day);
  }

  /// Get end of day in the phone's timezone
  static DateTime endOfDay([DateTime? dateTime]) {
    final date = dateTime != null ? dateTime.toLocal() : now();
    return DateTime(date.year, date.month, date.day, 23, 59, 59, 999);
  }

  /// Hour on a 12-hour clock: 0 -> 12, 13 -> 1
  static int hour12(int hour) {
    final h = hour % 12;
    return h == 0 ? 12 : h;
  }
}
