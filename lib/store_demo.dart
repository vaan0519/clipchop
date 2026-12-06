// Store-listing capture hooks. Only active when built with
// --dart-define=STORE_DEMO=true (used by the store-capture CI workflow).
// In normal builds kStoreDemo is a compile-time false, so all hooks are dead code.
import 'dart:io';

const bool kStoreDemo = bool.fromEnvironment('STORE_DEMO');

class StoreDemo {
  /// Video used by Reverse Engineer instead of the file picker.
  static String? reverseVideoPath;

  /// Clips used by Reelify / + REEL instead of the gallery picker.
  static List<File>? reelFiles;
  static List<double>? reelDurations;

  /// Caption chunks used by Auto Captions instead of calling Gemini.
  /// Each item: {'startMs': int, 'endMs': int, 'text': String}
  static List<Map<String, dynamic>>? captions;
}
