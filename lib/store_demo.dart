// Store-listing capture hooks. Only active when built with
// --dart-define=STORE_DEMO=true (used by the store-capture CI workflow).
// In normal builds kStoreDemo is a compile-time false, so all hooks are dead code.
import 'dart:io';

const bool kStoreDemo = bool.fromEnvironment('STORE_DEMO');

class StoreDemo {
  /// Video used by Reverse Engineer instead of the file picker.
  static String? reverseVideoPath;

  /// Project zip used by Import Project instead of the file picker.
  static String? importZipPath;

  /// Clips used by Reelify / + REEL instead of the gallery picker.
  static List<File>? reelFiles;
  static List<double>? reelDurations;

  /// Clips used by Replace Media (Remix) instead of the gallery picker.
  static List<File>? remixFiles;

  /// Caption chunks used by Auto Captions instead of calling Gemini.
  /// Each item: {'startMs': int, 'endMs': int, 'text': String}
  static List<Map<String, dynamic>>? captions;

  /// Maps remote template media URLs to locally served demo media.
  static String Function(String url, String kind)? remapUrl;

  // Studio controls registered by the studio screen (demo builds only).
  static void Function(int frame)? seek;
  static void Function()? clearSelection;
  static void Function(bool visible)? showTimeline;
  static Future<void> Function(double fraction)? scrollMain;
  static Future<void> Function(int index)? openLayer;
  static List<String> Function()? layerSummary;
  static void Function()? showCode;
}
