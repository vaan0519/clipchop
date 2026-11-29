// ==========================================
// SECTION 1: IMPORTS & GLOBALS
// ==========================================
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:typed_data'; // 🔑 NEW: Required for Endian and ByteData (WAV Audio creation)

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:http/http.dart' as http;

import 'package:file_picker/file_picker.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import 'package:video_player/video_player.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:archive/archive.dart';

import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:pro_video_editor/pro_video_editor.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';

import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';

import 'package:share_handler/share_handler.dart';

import 'package:gif_view/gif_view.dart';

import 'package:url_launcher/url_launcher.dart';

import 'package:speech_to_text/speech_to_text.dart' as stt;

import 'package:flutter_colorpicker/flutter_colorpicker.dart';

import 'package:share_plus/share_plus.dart';

import 'package:image_picker/image_picker.dart';

import 'package:record/record.dart';

import 'cloud_ai.dart';
import 'onboarding_walkthrough.dart';
import 'reverse_engineer.dart';
import 'clipchop_pro.dart';

WebViewController? globalTestWebViewController;

final Map<String, String> _globalGraphicCodeRegistry = {};



// ==========================================
// AI CONFIGURATION & SERVICE (BYOK)
// ==========================================
const bool kEnableAiFeatures = true; // Global Kill Switch

const String kAiPreamble = '''
You are an expert React Remotion and JSON Video Editing AI engine embedded in the ClipChop app.

CRITICAL RULES:
1. Output ONLY the raw executable code (JSON or TSX) requested.
2. NEVER include explanations, greetings, markdown code block fences (do NOT use ```json or ```tsx).
3. NEVER use placeholders like "// rest of code here". Provide the 100% COMPLETE code block.
4. Make minimal modifications. Do NOT change layer IDs, timestamps, or file paths unless requested.

SCHEMA CONSTRAINTS & BOUNDS:
- Colors: Must be valid Hex strings (e.g., "#FFFFFF" or "#00000000" for transparent). Do not use rgb() or named colors.
- Opacity & Volume: Must be floats between 0.0 and 1.0.
- Typography: fontStyle must be EXACTLY "normal", "bold", or "italic".
- Transform: rotation is in degrees (0 to 360). scale is a float (default 1.0).
- Layout: x, y, width, height are percentages (float values usually 0.0 to 100.0).
- React/Remotion (TSX): Use strict inline CSS camelCase (e.g., backgroundColor, borderRadius). Ensure valid JSX syntax.
''';

enum AiTargetMode { wholeCode, layerJson, graphicSource }

class AiChatTurn {
  AiChatTurn({required this.role, required this.text});
  final String role; // 'user' | 'model'
  final String text;
}

final Map<String, List<AiChatTurn>> globalProjectAiHistories = {};

String cleanAiCodeOutput(String raw) {
  var clean = raw.trim();
  if (clean.startsWith('```')) {
    final firstNewline = clean.indexOf('\n');
    if (firstNewline != -1) {
      clean = clean.substring(firstNewline + 1);
    }
    if (clean.endsWith('```')) {
      clean = clean.substring(0, clean.length - 3);
    }
  }
  return clean.trim();
}

Future<List<String>> getStoredGeminiKeys() async {
  final prefs = await SharedPreferences.getInstance();
  final keysStr = prefs.getString('clipchop_gemini_api_keys');
  if (keysStr != null) {
    try {
      return List<String>.from(jsonDecode(keysStr));
    } catch (_) {}
  }
  // Fallback to legacy single key for backward compatibility
  final oldKey = prefs.getString('clipchop_gemini_api_key');
  if (oldKey != null && oldKey.isNotEmpty) return [oldKey];
  return [];
}

Future<void> storeGeminiKeys(List<String> keys, List<Map<String, dynamic>> models) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('clipchop_gemini_api_keys', jsonEncode(keys));
  if (models.isNotEmpty) {
    await prefs.setString('clipchop_gemini_models_json', jsonEncode(models));
  }
}

Future<List<Map<String, dynamic>>> getStoredGeminiModels() async {
  final prefs = await SharedPreferences.getInstance();
  final str = prefs.getString('clipchop_gemini_models_json');
  if (str != null) {
    try {
      final List<dynamic> decoded = jsonDecode(str);
      return decoded.map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {}
  }
  return [
    {'name': 'models/gemini-2.5-flash', 'displayName': 'Gemini 2.5 Flash', 'supportsThinking': true, 'supportsContext': true},
    {'name': 'models/gemini-2.0-flash', 'displayName': 'Gemini 2.0 Flash', 'supportsThinking': true, 'supportsContext': true},
    {'name': 'models/gemini-1.5-flash', 'displayName': 'Gemini 1.5 Flash', 'supportsThinking': false, 'supportsContext': true},
  ];
}

Future<String?> getStoredGeminiSelectedModel() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString('clipchop_gemini_selected_model');
}

Future<void> setStoredGeminiSelectedModel(String modelName) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('clipchop_gemini_selected_model', modelName);
}

Future<bool> getGeminiThinkingMode() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getBool('clipchop_gemini_thinking') ?? false;
}

Future<void> setGeminiThinkingMode(bool val) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool('clipchop_gemini_thinking', val);
}

Future<bool> getGeminiContextMode() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getBool('clipchop_gemini_context') ?? false;
}

Future<void> setGeminiContextMode(bool val) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool('clipchop_gemini_context', val);
}

// Dynamically fetches every text generation model the key can use (Flash first)
Future<List<Map<String, dynamic>>?> validateAndFetchBestModels(String apiKey) async {
  try {
    final uri = Uri.parse('https://generativelanguage.googleapis.com/v1beta/models?key=$apiKey');
    final response = await http.get(uri).timeout(const Duration(seconds: 8));

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final models = data['models'] as List<dynamic>? ?? [];

      final validModels = models.where((m) {
        final methods = m['supportedGenerationMethods'] as List<dynamic>? ?? [];
        final name = (m['name'] as String).toLowerCase();

        return methods.contains('generateContent') &&
            !['omni', 'live', 'tts', 'image', 'audio', 'embedding', 'aqa', 'veo', 'computer-use', 'robotics'].any(name.contains);
      }).toList();

      if (validModels.isNotEmpty) {
        // Flash first (fast, big free limits), then the rest; newest first within each.
        int rank(String n) => n.contains('flash') && !n.contains('lite') ? 0 : (n.contains('flash') ? 1 : 2);
        validModels.sort((a, b) {
          final r = rank((a['name'] as String).toLowerCase()) - rank((b['name'] as String).toLowerCase());
          return r != 0 ? r : (b['name'] as String).compareTo(a['name'] as String);
        });
        return validModels.map((m) {
           final name = m['name'] as String;
           final supportsThinking = name.contains('2.0') || name.contains('2.5') || name.contains('3.');
           final limit = m['inputTokenLimit'] as int? ?? 0;
           final supportsContext = limit >= 8192;
           
           return {
             'name': name,
             'displayName': m['displayName'] ?? name,
             'supportsThinking': supportsThinking,
             'supportsContext': supportsContext
           };
        }).toList();
      }
    }
  } catch (_) {}
  return null;
}

///////////////////////////////


// Helper method to use throughout your app
Future<Directory> getAppMediaDirectory() async {
  Directory? directory;
  if (Platform.isAndroid) {
    // Keeps your current Android behavior
    directory = Directory('/storage/emulated/0/Download/clipchop_media'); //TBD Kept in downloads foer testing now. Change it to app directory (see below code)
  } else if (Platform.isIOS) {
    // iOS requires using the sandboxed Documents directory
    directory = await getApplicationDocumentsDirectory();
    directory = Directory('${directory.path}/clipchop_media');
  }

  if (!await directory!.exists()) {
    await directory.create(recursive: true);
  }
  return directory;
}

/*
Future<Directory> getAppMediaDirectory() async {
  Directory? baseDir;

  if (Platform.isAndroid) {
    // Maps to: /storage/emulated/0/Android/data/<your_package_name>/files
    // Best for heavy media files on Android. Fully sandboxed.
    baseDir = await getExternalStorageDirectory();
  } else if (Platform.isIOS) {
    // Maps to the sandboxed Documents directory on iOS
    baseDir = await getApplicationDocumentsDirectory();
  }

  // Fallback just in case getExternalStorageDirectory() returns null on a weird Android device
  baseDir ??= await getApplicationDocumentsDirectory();

  final directory = Directory('${baseDir.path}/clipchop_media');

  if (!await directory.exists()) {
    await directory.create(recursive: true);
  }

  return directory;
}
 */
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppTheme.load(); // light by default
  ProService.instance.init(); // ClipChop Pro entitlement (cached locally, refreshed from Google Play)
  ErrorWidget.builder = (FlutterErrorDetails details) {
    final fullError = '${details.exceptionAsString()}\n${details.stack}';
    final tailError = fullError.length > 800 ? '...${fullError.substring(fullError.length - 800)}' : fullError;
    
    return Material(
      color: Colors.transparent,
      child: Container(
        alignment: Alignment.bottomCenter,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return Container(
              constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.3),
              color: Colors.redAccent.withValues(alpha: 0.9),
              padding: const EdgeInsets.all(8),
              child: SingleChildScrollView(
                reverse: true, // Auto-scrolls to the tail of the error!
                child: Text(
                  tailError,
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                ),
              ),
            );
          }
        ),
      ),
    );
  };
  runApp(const ClipchopApp());
}

// ==========================================
// SECTION 2: APP ROOT, THEMES & CONSTANTS
// ==========================================



// 🔑 RESTORED & TWEAKED: Cinematic Animated Splash Screen
class AnimatedSplashScreen extends StatefulWidget {
  const AnimatedSplashScreen({super.key});

  @override
  State<AnimatedSplashScreen> createState() => _AnimatedSplashScreenState();
}

class _AnimatedSplashScreenState extends State<AnimatedSplashScreen> with TickerProviderStateMixin {
  late AnimationController _mainController;

  // Cinematic Animation Layers
  late Animation<double> _crashZoom;
  late Animation<double> _focusPull;
  late Animation<double> _impactFlare;
  late Animation<double> _textOpacity;
  late Animation<double> _continuousBreath;

  // 🔑 NEW: Dedicated cross-fade layers for the text replacement
  late Animation<double> _chopFadeOut;
  late Animation<double> _clipFadeIn;
  late Animation<Offset> _clipSlide;

  @override
  void initState() {
    super.initState();
    // 🔑 Shortened controller from 3200ms to 1800ms for a snappy, modern feel
    _mainController = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

    // 1. Crash Zoom (settles quickly by ~500ms)
    _crashZoom = Tween<double>(begin: 3.5, end: 1.0).animate(
        CurvedAnimation(parent: _mainController, curve: const Interval(0.0, 0.30, curve: Curves.easeOutCubic))
    );

    // 2. Focus Pull
    _focusPull = Tween<double>(begin: 20.0, end: 0.0).animate(
        CurvedAnimation(parent: _mainController, curve: const Interval(0.0, 0.25, curve: Curves.easeOut))
    );

    // 3. Impact Flare
    _impactFlare = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0).chain(CurveTween(curve: Curves.easeOut)), weight: 35),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.1).chain(CurveTween(curve: Curves.easeInOut)), weight: 65),
    ]).animate(CurvedAnimation(parent: _mainController, curve: const Interval(0.0, 0.45)));

    // 4. Text Fade In (🔑 starts at ~450ms right as icon lands, instead of waiting 2 seconds)
    _textOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: _mainController, curve: const Interval(0.25, 0.45, curve: Curves.easeIn))
    );

    // 5. Cross-fade to "CLIP CHOP" (🔑 triggers smoothly right after text appears: ~1000ms - 1400ms)
    _chopFadeOut = Tween<double>(begin: 1.0, end: 0.0).animate(
        CurvedAnimation(parent: _mainController, curve: const Interval(0.55, 0.80, curve: Curves.easeOut))
    );

    _clipFadeIn = Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: _mainController, curve: const Interval(0.55, 0.80, curve: Curves.easeOut))
    );

    _clipSlide = Tween<Offset>(begin: const Offset(-0.25, 0.0), end: Offset.zero).animate(
        CurvedAnimation(parent: _mainController, curve: const Interval(0.55, 0.80, curve: Curves.easeOutCubic))
    );

    // 6. Continuous Breath
    _continuousBreath = Tween<double>(begin: 1.0, end: 1.08).animate(
        CurvedAnimation(parent: _mainController, curve: const Interval(0.0, 1.0, curve: Curves.linear))
    );

    _mainController.forward();

    // 🔑 Hold the finished logo briefly, then quickly transition to the studio
    Future.delayed(const Duration(milliseconds: 2100), () {
      if (mounted) {
        Navigator.pushReplacement(context, PageRouteBuilder(
          pageBuilder: (_, __, ___) => const StudioScreen(),
          transitionsBuilder: (_, anim, __, child) => FadeTransition(opacity: anim, child: child),
          transitionDuration: const Duration(milliseconds: 450), // Snappier screen transition
        ));
      }
    });
  }

  @override
  void dispose() {
    _mainController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Shared text styles for perfect alignment
    final textStyle = TextStyle(color: AppColors.text, fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: 8.0);
    // 🔑 Muted slate-grey for a premium, subtle look
    final clipStyle = TextStyle(color: AppColors.textMuted, fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: 8.0);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: AnimatedBuilder(
        animation: _mainController,
        builder: (context, child) {
          return Stack(
            fit: StackFit.expand,
            alignment: Alignment.center,
            children: [
              // --- LAYER 1: The Impact Flare ---
              Positioned(
                child: Opacity(
                  opacity: _impactFlare.value,
                  child: Container(
                    width: 300,
                    height: 300,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(color: Colors.white, blurRadius: 150, spreadRadius: 50),
                      ],
                    ),
                  ),
                ),
              ),

              // --- LAYER 2: The Continuous Creeping Zoom Stage ---
              Transform.scale(
                scale: _continuousBreath.value,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // The Icon with Focus Pull & Crash Zoom
                    ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(sigmaX: _focusPull.value, sigmaY: _focusPull.value),
                      child: Transform.scale(
                        scale: _crashZoom.value,
                        child: Container(
                          width: 130, height: 130,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(36),
                            boxShadow: [
                              const BoxShadow(color: Colors.white, blurRadius: 80, spreadRadius: 20),
                              BoxShadow(color: AppColors.shadow(0.65), blurRadius: 24, spreadRadius: 2, offset: const Offset(0, 16))
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(36),
                            child: Image.asset('assets/icons/app_icon.png', fit: BoxFit.cover),
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 48),

                    // --- 🔑 FIX: Dual-Row overlap perfectly removes any artificial gaps ---
                    Opacity(
                      opacity: _textOpacity.value,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          // Base layer fading out smoothly
                          Opacity(
                            opacity: _chopFadeOut.value,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('CHOP', style: textStyle),
                                Text('CHOP', style: textStyle),
                              ],
                            ),
                          ),

                          // Top layer fading in with natural kerning
                          Opacity(
                            opacity: _clipFadeIn.value,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SlideTransition(
                                  position: _clipSlide,
                                  child: Text('CLIP', style: clipStyle),
                                ),
                                Text('CHOP', style: textStyle),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}




class ClipchopApp extends StatefulWidget {
  const ClipchopApp({super.key});

  @override
  State<ClipchopApp> createState() => _ClipchopAppState();
}

class _ClipchopAppState extends State<ClipchopApp> {
  @override
  void initState() {
    super.initState();
    AppTheme.isDark.addListener(_onThemeChanged);
  }

  @override
  void dispose() {
    AppTheme.isDark.removeListener(_onThemeChanged);
    super.dispose();
  }

  // Widgets read AppColors directly, so repaint the whole tree (keeping all state) when the mode changes.
  void _onThemeChanged() {
    setState(() {});
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }
    (context as Element).visitChildren(rebuild);
  }

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.isDark;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Clipchop',
      theme: AppTheme.build(),
      navigatorObservers: [appRouteObserver],
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(statusBarColor: Colors.transparent),
        child: child ?? const SizedBox.shrink(),
      ),
      //TBD home: const StudioScreen(),
      home: const AnimatedSplashScreen(),
    );
  }
}

/// One colour palette. ClipChop ships a light (default) and a dark palette.
class AppPalette {
  const AppPalette({
    required this.background, required this.backgroundAlt, required this.surface, required this.surfaceSoft,
    required this.border, required this.text, required this.textMuted, required this.primary, required this.primarySoft,
    required this.accent, required this.success, required this.warning, required this.highlight, required this.shadowTint,
  });
  final Color background, backgroundAlt, surface, surfaceSoft, border, text, textMuted;
  final Color primary, primarySoft, accent, success, warning, highlight, shadowTint;
}

/// Light: same violet brand on clean light surfaces.
const kLightPalette = AppPalette(
  background: Color(0xFFF6F7FB),
  backgroundAlt: Color(0xFFEFF1F6),
  surface: Color(0xFFFFFFFF),
  surfaceSoft: Color(0xFFEFF1F6),
  border: Color(0xFFE1E4EC),
  text: Color(0xFF1B1F29),
  textMuted: Color(0xFF6B7385),
  primary: Color(0xFF7E4DF5),
  primarySoft: Color(0xFFE6DEFF),
  accent: Color(0xFFD946EF),
  success: Color(0xFF16A34A),
  warning: Color(0xFFEA580C),
  highlight: Color(0x14101735),
  shadowTint: Color(0xFF1E2350),
);

/// Dark: the original ClipChop theme, unchanged.
const kDarkPalette = AppPalette(
  background: Color(0xFF080A1A),
  backgroundAlt: Color(0xFF111435),
  surface: Color(0xFF141A33),
  surfaceSoft: Color(0xFF232A4A),
  border: Color(0xFF3A4266),
  text: Color(0xFFF8FAFC),
  textMuted: Color(0xFF9AA3C0),
  primary: Color(0xFF9466FF),
  primarySoft: Color(0xFF312E81),
  accent: Color(0xFFD946EF),
  success: Color(0xFF22C55E),
  warning: Color(0xFFF97316),
  highlight: Color(0x14FFFFFF),
  shadowTint: Color(0xFF000000),
);

/// App colours. Reads the active palette, so every widget follows light/dark mode.
class AppColors {
  static AppPalette _p = kLightPalette;
  static bool get isDark => identical(_p, kDarkPalette);
  static void use({required bool dark}) => _p = dark ? kDarkPalette : kLightPalette;

  static Color get background => _p.background;
  static Color get backgroundAlt => _p.backgroundAlt;
  static Color get surface => _p.surface;
  static Color get surfaceSoft => _p.surfaceSoft;
  static Color get border => _p.border;
  static Color get text => _p.text;
  static Color get textMuted => _p.textMuted;
  static Color get primary => _p.primary;
  static Color get primarySoft => _p.primarySoft;
  static Color get accent => _p.accent;
  static Color get success => _p.success;
  static Color get warning => _p.warning;
  static Color get highlight => _p.highlight;

  /// Colour of placeholder text drawn inside the video (unchanged so exports look the same).
  static const Color contentInk = Color(0xFF080A1A);

  // Depth tokens, used consistently for raised surfaces and primary actions.
  static LinearGradient get primaryGradient => LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [primary, accent]);
  static LinearGradient get raisedGradient => LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: isDark ? [surfaceSoft, surface] : [surface, surfaceSoft]);
  static List<BoxShadow> glow([double strength = 1]) => [BoxShadow(color: primary.withValues(alpha: (isDark ? 0.45 : 0.30) * strength), blurRadius: 18 * strength, offset: const Offset(0, 6))];
  /// Shadows: black in dark mode (as before), a soft navy tint in light mode.
  static Color shadow(double alpha) => isDark ? Colors.black.withValues(alpha: alpha) : _p.shadowTint.withValues(alpha: alpha * 0.4);
}

/// Lets screens know when a dialog, sheet, menu or another screen opens on top of them.
final RouteObserver<ModalRoute<dynamic>> appRouteObserver = RouteObserver<ModalRoute<dynamic>>();

/// Pauses a screen's playback whenever anything (alert, sheet, menu, screen) opens on top of it,
/// so the new window can play its own video/audio without the two playing at once.
mixin PauseWhenCovered<T extends StatefulWidget> on State<T> implements RouteAware {
  ModalRoute<dynamic>? _coveredRoute;

  /// Pause any playing video/audio on this screen.
  void pauseWhenCovered();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null && route != _coveredRoute) {
      if (_coveredRoute != null) appRouteObserver.unsubscribe(this);
      _coveredRoute = route;
      appRouteObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  void didPushNext() => pauseWhenCovered();
  @override
  void didPopNext() {}
  @override
  void didPush() {}
  @override
  void didPop() {}
}

/// Light / dark mode setting (light by default), saved on the device.
class AppTheme {
  static const String _prefsKey = 'clipchop_theme_mode_v1';
  static final ValueNotifier<bool> isDark = ValueNotifier<bool>(false);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      isDark.value = prefs.getString(_prefsKey) == 'dark';
    } catch (_) {}
    AppColors.use(dark: isDark.value);
  }

  static Future<void> setDark(bool dark) async {
    AppColors.use(dark: dark);
    isDark.value = dark;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, dark ? 'dark' : 'light');
    } catch (_) {}
  }

  static ThemeData build() {
    final dark = AppColors.isDark;
    final base = dark ? ThemeData.dark(useMaterial3: true) : ThemeData.light(useMaterial3: true);
    // Dark keeps the original scheme; light mirrors it on light surfaces.
    final scheme = dark
        ? ColorScheme.dark(primary: AppColors.primary, secondary: AppColors.success, surface: AppColors.surface)
        : ColorScheme.light(primary: AppColors.primary, secondary: AppColors.success, surface: AppColors.surface, onSurface: AppColors.text);
    return base.copyWith(
      scaffoldBackgroundColor: AppColors.background,
      canvasColor: dark ? base.canvasColor : AppColors.surface,
      colorScheme: scheme,
      textTheme: dark ? base.textTheme : base.textTheme.apply(bodyColor: AppColors.text, displayColor: AppColors.text),
      iconTheme: dark ? base.iconTheme : IconThemeData(color: AppColors.text),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(elevation: 6, shadowColor: AppColors.primary.withValues(alpha: dark ? 0.6 : 0.4)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.surfaceSoft,
        contentTextStyle: TextStyle(color: AppColors.text, fontWeight: FontWeight.w600),
        actionTextColor: AppColors.primary,
        elevation: 10,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
      ),
      dialogTheme: DialogThemeData(backgroundColor: AppColors.surface, elevation: 24, shadowColor: AppColors.shadow(1), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg))),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: AppColors.surface, elevation: 16, shadowColor: AppColors.shadow(1), shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.lg)))),
      // Switches: clear contrast in both modes (white thumb on a violet track when on, outlined grey when off).
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.disabled)
            ? AppColors.border
            : st.contains(WidgetState.selected) ? Colors.white : AppColors.textMuted),
        trackColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) && !st.contains(WidgetState.disabled) ? AppColors.primary : AppColors.surfaceSoft),
        trackOutlineColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) && !st.contains(WidgetState.disabled) ? AppColors.primary : AppColors.border),
      ),
      sliderTheme: SliderThemeData(activeTrackColor: AppColors.primary, inactiveTrackColor: AppColors.border, thumbColor: AppColors.primary),
      chipTheme: base.chipTheme.copyWith(backgroundColor: AppColors.surfaceSoft, side: BorderSide(color: AppColors.border), shape: const StadiumBorder()),
      dividerColor: AppColors.border,
      // iPhone-style page transitions.
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      }),
      popupMenuTheme: PopupMenuThemeData(
        color: AppColors.surfaceSoft,
        elevation: 12,
        shadowColor: AppColors.shadow(1),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md), side: BorderSide(color: AppColors.highlight)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surfaceSoft,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide(color: AppColors.border)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide(color: AppColors.border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide(color: AppColors.primary)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        labelStyle: TextStyle(color: AppColors.textMuted),
        hintStyle: TextStyle(color: AppColors.textMuted),
      ),
    );
  }
}

class Gap {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

class Radii {
  static const sm = 8.0;
  static const md = 14.0;
  static const lg = 22.0;
  static const pill = 999.0;
}

enum LayerKind { video, text, image, audio, shape, graphic, sticker, filter, autocap }

extension LayerKindLabel on LayerKind {
  String get label => name;
}

LayerKind parseLayerKind(String value) {
  return LayerKind.values.firstWhere((kind) => kind.name == value, orElse: () => LayerKind.shape);
}

enum RenderStatus { queued, rendering, saving, done, failed }

// ==========================================
// SECTION 3: CORE DATA MODELS
// ==========================================
class Keyframe {
  Keyframe({required this.frame, this.opacity, this.scale, this.translateY, this.translateX, this.rotation});

  final int frame;
  final double? opacity;
  final double? scale;
  final double? translateY;
  final double? translateX; // 🔑 NEW
  final double? rotation;   // 🔑 NEW

  factory Keyframe.fromJson(Map<String, dynamic> json) => Keyframe(
    frame: (json['frame'] as num).round(),
    opacity: (json['opacity'] as num?)?.toDouble(),
    scale: (json['scale'] as num?)?.toDouble(),
    translateY: (json['translateY'] as num?)?.toDouble(),
    translateX: (json['translateX'] as num?)?.toDouble(), // 🔑 NEW
    rotation: (json['rotation'] as num?)?.toDouble(), // 🔑 NEW
  );

  Map<String, dynamic> toJson() => {
    'frame': frame,
    if (opacity != null) 'opacity': opacity,
    if (scale != null) 'scale': scale,
    if (translateY != null) 'translateY': translateY,
    if (translateX != null) 'translateX': translateX, // 🔑 NEW
    if (rotation != null) 'rotation': rotation, // 🔑 NEW
  };
}

class LayerStyleModel {
  LayerStyleModel({
    required this.x, required this.y, required this.width, required this.height,
    required this.opacity, required this.scale, required this.rotation,
    required this.fontSize, required this.borderRadius, required this.borderWidth,
    this.borderColor = '#00000000', // NEW
    required this.volume, this.startTrimMs = 0, this.endTrimMs = 0,
    this.minCrop = const Offset(0.0, 0.0), this.maxCrop = const Offset(1.0, 1.0),
    this.isMuted = false, this.fontColor = '#FFFFFF', this.fontStyle = 'normal',
  });

  double x, y, width, height, opacity, scale, rotation, fontSize, borderRadius, borderWidth, volume;
  String borderColor; // NEW
  int startTrimMs, endTrimMs;
  Offset minCrop, maxCrop;
  bool isMuted;
  String fontColor;
  String fontStyle;

  factory LayerStyleModel.fromJson(Map<String, dynamic> json) => LayerStyleModel(
    x: (json['x'] as num).toDouble(),
    y: (json['y'] as num).toDouble(),
    width: (json['width'] as num).toDouble(),
    height: (json['height'] as num).toDouble(),
    opacity: (json['opacity'] as num).toDouble(),
    scale: (json['scale'] as num).toDouble(),
    rotation: (json['rotation'] as num).toDouble(),
    fontSize: (json['fontSize'] as num).toDouble(),
    borderRadius: (json['borderRadius'] as num).toDouble(),
    borderWidth: (json['borderWidth'] as num).toDouble(),
    borderColor: json['borderColor'] as String? ?? '#00000000', // NEW
    volume: (json['volume'] as num).toDouble(),
    startTrimMs: json['startTrimMs'] as int? ?? 0,
    endTrimMs: json['endTrimMs'] as int? ?? 0,
    minCrop: json['minCrop'] != null ? Offset((json['minCrop'][0] as num).toDouble(), (json['minCrop'][1] as num).toDouble()) : const Offset(0.0, 0.0),
    maxCrop: json['maxCrop'] != null ? Offset((json['maxCrop'][0] as num).toDouble(), (json['maxCrop'][1] as num).toDouble()) : const Offset(1.0, 1.0),
    isMuted: json['isMuted'] as bool? ?? false,
    fontColor: json['fontColor'] as String? ?? '#FFFFFF',
    fontStyle: json['fontStyle'] as String? ?? 'normal',
  );

  Map<String, dynamic> toJson() => {
    'x': x, 'y': y, 'width': width, 'height': height,
    'opacity': opacity, 'scale': scale, 'rotation': rotation,
    'fontSize': fontSize, 'borderRadius': borderRadius,
    'borderWidth': borderWidth, 'borderColor': borderColor, // NEW
    'volume': volume, 'startTrimMs': startTrimMs, 'endTrimMs': endTrimMs,
    'minCrop': [minCrop.dx, minCrop.dy], 'maxCrop': [maxCrop.dx, maxCrop.dy],
    'isMuted': isMuted, 'fontColor': fontColor, 'fontStyle': fontStyle,
  };

  LayerStyleModel clone() => LayerStyleModel.fromJson(toJson());
}

// 🔑 NEW: The Viral Voice Roster (Moved safely OUTSIDE CompositionLayer)
// 🔑 NEW: Expanded Gemini API Voice Presets
class VoicePreset {
  final String id, label, voiceName, directorTag;
  const VoicePreset(this.id, this.label, this.voiceName, this.directorTag);

  static const List<VoicePreset> roster = [
    VoicePreset('standard', 'Standard', 'Puck', '[Friendly, clear, natural, warm reading voice] '),
    VoicePreset('narrator', 'Narrator', 'Charon', '[Deep, gritty, slow, dramatic movie trailer narrator] '),
    VoicePreset('sassy', 'Sassy', 'Kore', '[Very sassy, sarcastic, expressive, confident] '),
    VoicePreset('gamer', 'Gamer', 'Fenrir', '[Extremely fast, hyperactive, loud, excited streamer] '),
    VoicePreset('story', 'Storytime', 'Aoede', '[Engaging, expressive, Reddit story reading] '),
    VoicePreset('reporter', 'Reporter', 'Puck', '[Professional, authoritative, clear news anchor] '),
    VoicePreset('chill', 'Chillhop', 'Aoede', '[Relaxed, smooth, calm podcast host] '),
    VoicePreset('hype', 'Hype', 'Fenrir', '[Yelling, extreme hype, energetic commercial] '),
    VoicePreset('creepy', 'Creepy', 'Kore', '[Whispering, unsettling, dark, true crime narrator] '),
    VoicePreset('robot', 'A.I.', 'Charon', '[Monotone, robotic, artificial intelligence assistant] '),
  ];
}

class CompositionLayer {
  CompositionLayer({
    required this.id, required this.name, required this.kind, required this.color,
    required this.content, required this.reactComponent, required this.startFrame,
    required this.durationInFrames, required this.lane, required this.style,
    required this.keyframes, this.sourceUrl, this.ttsText,
    this.mediaOrigin = 'local', this.mediaQuery = '',
    this.introAnimation = 'Fade In', this.introDurationSeconds = 0.2,
    this.outroAnimation = 'Fade Out', this.outroDurationSeconds = 0.2,
    this.ttsPresetId = 'standard', // 🔑 NEW: Tracks voice ID
  });

  String id, name, color, content, reactComponent;
  LayerKind kind;
  int startFrame, durationInFrames, lane;
  LayerStyleModel style;
  List<Keyframe> keyframes;
  String? sourceUrl;
  String? ttsText;
  String ttsPresetId; // 🔑 NEW
  String mediaOrigin;
  String mediaQuery;

  String introAnimation;
  double introDurationSeconds;
  String outroAnimation;
  double outroDurationSeconds;

  factory CompositionLayer.fromJson(Map<String, dynamic> json) => CompositionLayer(
    id: json['id'] as String,
    name: json['name'] as String,
    kind: parseLayerKind(json['kind'] as String),
    color: json['color'] as String,
    content: json['content'] as String,
    reactComponent: json['reactComponent'] as String,
    startFrame: (json['startFrame'] as num).round(),
    durationInFrames: (json['durationInFrames'] as num).round(),
    lane: (json['lane'] as num).round(),
    style: LayerStyleModel.fromJson(json['style'] as Map<String, dynamic>),
    keyframes: (json['keyframes'] as List<dynamic>).map((item) => Keyframe.fromJson(item as Map<String, dynamic>)).toList(),
    sourceUrl: json['sourceUrl'] as String?,
    ttsText: json['ttsText'] as String?,
    mediaOrigin: json['mediaOrigin'] ?? 'local',
    mediaQuery: json['mediaQuery'] ?? '',
    introAnimation: json['introAnimation'] as String? ?? 'Fade In',
    introDurationSeconds: (json['introDurationSeconds'] as num?)?.toDouble() ?? 0.2,
    outroAnimation: json['outroAnimation'] as String? ?? 'Fade Out',
    outroDurationSeconds: (json['outroDurationSeconds'] as num?)?.toDouble() ?? 0.2,
    ttsPresetId: json['ttsPresetId'] as String? ?? 'standard',
  );

  Map<String, dynamic> toJson() => {
    'id': id, 'name': name, 'kind': kind.name, 'color': color, 'content': content,
    'reactComponent': reactComponent, 'startFrame': startFrame, 'durationInFrames': durationInFrames,
    'lane': lane, 'style': style.toJson(), 'keyframes': keyframes.map((kf) => kf.toJson()).toList(),
    if (sourceUrl != null) 'sourceUrl': sourceUrl,
    if (ttsText != null) 'ttsText': ttsText,
    'mediaOrigin': mediaOrigin,
    'mediaQuery': mediaQuery,
    'introAnimation': introAnimation,
    'introDurationSeconds': introDurationSeconds,
    'outroAnimation': outroAnimation,
    'outroDurationSeconds': outroDurationSeconds,
    'ttsPresetId': ttsPresetId,
  };

  CompositionLayer clone() => CompositionLayer.fromJson(toJson());
}

class CompositionTemplate {
  CompositionTemplate({
    required this.id, required this.title, required this.description, required this.aspectRatio,
    required this.width, required this.height, required this.fps, required this.durationSeconds,
    required this.durationInFrames, required this.palette, required this.layers,
    this.fullSourceCode = '', this.projectTemplateRegistry = const {},
    this.backgroundColor = '#00000000', // 🔑 ADD THIS
  });

  String id, title, description, aspectRatio, fullSourceCode;
  String backgroundColor; // 🔑 ADD THIS
  int width, height, fps, durationInFrames;
  double durationSeconds;
  List<String> palette;
  List<CompositionLayer> layers;
  Map<String, String> projectTemplateRegistry;

  factory CompositionTemplate.fromJson(Map<String, dynamic> json) {
    final registryJson = json['projectTemplateRegistry'] as Map<String, dynamic>? ?? {};
    final parsedRegistry = registryJson.map((key, value) => MapEntry(key, value.toString()));
    return CompositionTemplate(
      id: json['id'] as String,
      title: json['title'] as String,
      description: json['description'] as String,
      aspectRatio: json['aspectRatio'] as String,
      width: (json['width'] as num).round(),
      height: (json['height'] as num).round(),
      fps: (json['fps'] as num).round(),
      durationSeconds: (json['durationSeconds'] as num).toDouble(),
      durationInFrames: (json['durationInFrames'] as num).round(),
      palette: (json['palette'] as List<dynamic>).cast<String>(),
      layers: (json['layers'] as List<dynamic>).map((item) => CompositionLayer.fromJson(item as Map<String, dynamic>)).toList(),
      fullSourceCode: json['fullSourceCode'] as String? ?? '',
      projectTemplateRegistry: parsedRegistry,
      backgroundColor: json['backgroundColor'] as String? ?? '#00000000', // 🔑 ADD THIS
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id, 'title': title, 'description': description, 'aspectRatio': aspectRatio,
    'width': width, 'height': height, 'fps': fps, 'durationSeconds': durationSeconds,
    'durationInFrames': durationInFrames, 'palette': palette,
    'layers': layers.map((layer) => layer.toJson()).toList(),
    'projectTemplateRegistry': projectTemplateRegistry,
    'backgroundColor': backgroundColor, // 🔑 ADD THIS
  };

  CompositionTemplate clone() => CompositionTemplate.fromJson(toJson());
}

class RenderTemplate {
  RenderTemplate({required this.id, required this.label, required this.resolution, required this.codec, required this.bitrate});
  final String id, label, resolution, codec, bitrate;
  Map<String, dynamic> toJson() => {'id': id, 'label': label, 'resolution': resolution, 'codec': codec, 'bitrate': bitrate};
}

class RenderJob {
  RenderJob({
    required this.id, required this.templateTitle, required this.templateLabel, required this.progress,
    required this.status, required this.compositionSnapshot, required this.codeSnapshot,
    required this.templateSnapshot, this.savedUri, this.error, this.directoryLabel,
    this.watermark = false,
  });

  final String id, templateTitle, templateLabel;
  int progress;
  RenderStatus status;
  final CompositionTemplate compositionSnapshot;
  final String codeSnapshot;
  final RenderTemplate templateSnapshot;
  String? savedUri, error, directoryLabel;
  final bool watermark; // ClipChop Pro: free exports carry a small watermark

  // 🔑 NEW: Factory and toJson for persistence
  factory RenderJob.fromJson(Map<String, dynamic> json) => RenderJob(
    id: json['id'] as String,
    templateTitle: json['templateTitle'] as String,
    templateLabel: json['templateLabel'] as String,
    progress: (json['progress'] as num).round(),
    status: RenderStatus.values.firstWhere((e) => e.name == json['status']),
    compositionSnapshot: CompositionTemplate.fromJson(json['compositionSnapshot'] as Map<String, dynamic>),
    codeSnapshot: json['codeSnapshot'] as String,
    templateSnapshot: RenderTemplate(
      id: json['templateSnapshot']['id'],
      label: json['templateSnapshot']['label'],
      resolution: json['templateSnapshot']['resolution'],
      codec: json['templateSnapshot']['codec'],
      bitrate: json['templateSnapshot']['bitrate'],
    ),
    savedUri: json['savedUri'] as String?,
    error: json['error'] as String?,
    directoryLabel: json['directoryLabel'] as String?,
    watermark: json['watermark'] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'templateTitle': templateTitle,
    'templateLabel': templateLabel,
    'progress': progress,
    'status': status.name,
    'compositionSnapshot': compositionSnapshot.toJson(),
    'codeSnapshot': codeSnapshot,
    'templateSnapshot': templateSnapshot.toJson(),
    if (savedUri != null) 'savedUri': savedUri,
    if (error != null) 'error': error,
    if (directoryLabel != null) 'directoryLabel': directoryLabel,
    'watermark': watermark,
  };
}

class FrameState {
  const FrameState({required this.opacity, required this.scale, required this.translateY, required this.translateX, required this.rotation, required this.isVisible});
  final double opacity, scale, translateY, translateX, rotation;
  final bool isVisible;
}

class RemotionTemplate {
  RemotionTemplate({required this.id, required this.title, required this.category, required this.previewUrl, required this.jsonConfig});
  final String id, title, category, previewUrl, jsonConfig;
}

class SaveResult {
  const SaveResult({required this.uri, required this.directoryLabel});
  final String uri, directoryLabel;
}

// ==========================================
// SECTION 4: CORE UTILITIES & PROCESSORS
// ==========================================
// Perf: colorFromHex is a pure function called for every layer on every frame,
// so memoize results (bounded) instead of re-parsing (and re-throwing) each time.
final Map<String, Color> _colorFromHexCache = <String, Color>{};

Color colorFromHex(String value) {
  final cached = _colorFromHexCache[value];
  if (cached != null) return cached;
  final result = _colorFromHexUncached(value);
  if (_colorFromHexCache.length >= 512) _colorFromHexCache.clear();
  _colorFromHexCache[value] = result;
  return result;
}

Color _colorFromHexUncached(String value) {
  try {
    final normalized = value.replaceFirst('#', '');
    if (normalized.length == 8) return Color(int.parse(normalized, radix: 16));
    return Color(int.parse('FF$normalized', radix: 16));
  } catch (_) {
    return Colors.transparent;
  }
}


/*
void applyLayerTransitions(CompositionLayer layer, int fps) {
  List<Keyframe> newKeyframes = [];

  int maxTransitionFrames = (layer.durationInFrames * 0.4).floor();
  int introFrames = (layer.introDurationSeconds * fps).round().clamp(1, math.max(1, maxTransitionFrames));
  int outroFrames = (layer.outroDurationSeconds * fps).round().clamp(1, math.max(1, maxTransitionFrames));

  int absStart = layer.startFrame;
  int absEnd = layer.startFrame + layer.durationInFrames;

  // ==========================================
  // 1. INTRO ANIMATIONS
  // ==========================================
  if (layer.introAnimation == 'Fade In') {
    newKeyframes.add(Keyframe(frame: absStart, opacity: 0.0));
    newKeyframes.add(Keyframe(frame: absStart + introFrames, opacity: 1.0));
  } else if (layer.introAnimation == 'Slide In (Left)') {
    newKeyframes.add(Keyframe(frame: absStart, opacity: 0.0, translateX: -100.0));
    newKeyframes.add(Keyframe(frame: absStart + introFrames, opacity: 1.0, translateX: 0.0));
  } else if (layer.introAnimation == 'Slide In (Right)') {
    newKeyframes.add(Keyframe(frame: absStart, opacity: 0.0, translateX: 100.0));
    newKeyframes.add(Keyframe(frame: absStart + introFrames, opacity: 1.0, translateX: 0.0));
  } else if (layer.introAnimation == 'Zoom In') {
    newKeyframes.add(Keyframe(frame: absStart, opacity: 0.0, scale: 0.3));
    newKeyframes.add(Keyframe(frame: absStart + introFrames, opacity: 1.0, scale: 1.0));
  } else if (layer.introAnimation == 'Crash Zoom') {
    newKeyframes.add(Keyframe(frame: absStart, opacity: 0.0, scale: 2.5));
    newKeyframes.add(Keyframe(frame: absStart + introFrames, opacity: 1.0, scale: 1.0));
  } else if (layer.introAnimation == 'Bounce In') {
    int f1 = absStart;
    int f2 = absStart + (introFrames * 0.4).round();
    int f3 = absStart + (introFrames * 0.75).round();
    int f4 = absStart + introFrames;
    newKeyframes.add(Keyframe(frame: f1, opacity: 0.0, scale: 0.0));
    newKeyframes.add(Keyframe(frame: f2, opacity: 1.0, scale: 1.15));
    newKeyframes.add(Keyframe(frame: f3, opacity: 1.0, scale: 0.95));
    newKeyframes.add(Keyframe(frame: f4, opacity: 1.0, scale: 1.0));
  } else if (layer.introAnimation == 'Glitch') {
    newKeyframes.add(Keyframe(frame: absStart, opacity: 0.2, scale: 1.1, translateX: 5.0));
    newKeyframes.add(Keyframe(frame: absStart + (introFrames / 2).round(), opacity: 0.8, scale: 0.95, translateX: -5.0));
    newKeyframes.add(Keyframe(frame: absStart + introFrames, opacity: 1.0, scale: 1.0, translateX: 0.0));
  } else if (layer.introAnimation == 'Film Flash') {
    newKeyframes.add(Keyframe(frame: absStart, opacity: 0.1, scale: 1.05));
    newKeyframes.add(Keyframe(frame: absStart + introFrames, opacity: 1.0, scale: 1.0));
  }

  // ==========================================
  // 2. OUTRO ANIMATIONS
  // ==========================================
  if (layer.outroAnimation == 'Fade Out') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0));
  } else if (layer.outroAnimation == 'Slide Out (Left)') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, translateX: 0.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0, translateX: -100.0));
  } else if (layer.outroAnimation == 'Slide Out (Right)') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, translateX: 0.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0, translateX: 100.0));
  } else if (layer.outroAnimation == 'Zoom Out') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, scale: 1.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0, scale: 1.5));
  } else if (layer.outroAnimation == 'Crash Zoom Out') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, scale: 1.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0, scale: 2.5));
  } else if (layer.outroAnimation == 'Bounce Out') {
    int f1 = absEnd - outroFrames;
    int f2 = absEnd - (outroFrames * 0.25).round();
    int f3 = absEnd;
    newKeyframes.add(Keyframe(frame: f1, opacity: 1.0, scale: 1.0));
    newKeyframes.add(Keyframe(frame: f2, opacity: 1.0, scale: 1.15));
    newKeyframes.add(Keyframe(frame: f3, opacity: 0.0, scale: 0.0));
  } else if (layer.outroAnimation == 'Glitch Out') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, scale: 1.0));
    newKeyframes.add(Keyframe(frame: absEnd - (outroFrames / 2).round(), opacity: 0.5, scale: 1.05, translateX: 6.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0, scale: 0.8, translateX: -10.0));
  } else if (layer.outroAnimation == 'Film Flash Out') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, scale: 1.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.1, scale: 1.05));
  }

  layer.keyframes = newKeyframes;
}


 */

void applyLayerTransitions(CompositionLayer layer, int fps) {
  List<Keyframe> newKeyframes = [];

  int maxTransitionFrames = (layer.durationInFrames * 0.4).floor();
  int introFrames = (layer.introDurationSeconds * fps).round().clamp(1, math.max(1, maxTransitionFrames));
  int outroFrames = (layer.outroDurationSeconds * fps).round().clamp(1, math.max(1, maxTransitionFrames));

  int absStart = layer.startFrame;
  int absEnd = layer.startFrame + layer.durationInFrames;

  // ==========================================
  // 1. INTRO ANIMATIONS
  // ==========================================
  if (layer.introAnimation == 'Fade In') {
    newKeyframes.add(Keyframe(frame: absStart, opacity: 0.0));
    newKeyframes.add(Keyframe(frame: absStart + introFrames, opacity: 1.0));
  } else if (layer.introAnimation == 'Snap Zoom') {
    int f1 = absStart;
    int f2 = absStart + (introFrames * 0.45).round();
    int f3 = absStart + (introFrames * 0.75).round();
    int f4 = absStart + introFrames;
    newKeyframes.add(Keyframe(frame: f1, opacity: 0.0, scale: 0.1));
    newKeyframes.add(Keyframe(frame: f2, opacity: 1.0, scale: 1.22));
    newKeyframes.add(Keyframe(frame: f3, opacity: 1.0, scale: 0.96));
    newKeyframes.add(Keyframe(frame: f4, opacity: 1.0, scale: 1.0));
  } else if (layer.introAnimation == 'Camera Shake') {
    int f1 = absStart;
    int f2 = absStart + (introFrames * 0.25).round();
    int f3 = absStart + (introFrames * 0.55).round();
    int f4 = absStart + (introFrames * 0.80).round();
    int f5 = absStart + introFrames;
    newKeyframes.add(Keyframe(frame: f1, opacity: 0.0, scale: 1.25, translateX: -14.0, translateY: 10.0, rotation: -3.5));
    newKeyframes.add(Keyframe(frame: f2, opacity: 1.0, scale: 1.12, translateX: 12.0, translateY: -8.0, rotation: 3.0));
    newKeyframes.add(Keyframe(frame: f3, opacity: 1.0, scale: 1.05, translateX: -7.0, translateY: 5.0, rotation: -1.5));
    newKeyframes.add(Keyframe(frame: f4, opacity: 1.0, scale: 1.02, translateX: 3.0, translateY: -2.0, rotation: 0.5));
    newKeyframes.add(Keyframe(frame: f5, opacity: 1.0, scale: 1.0, translateX: 0.0, translateY: 0.0, rotation: 0.0));
  } else if (layer.introAnimation == 'Whip Spin') {
    int f1 = absStart;
    int f2 = absStart + (introFrames * 0.7).round();
    int f3 = absStart + introFrames;
    newKeyframes.add(Keyframe(frame: f1, opacity: 0.0, scale: 0.2, rotation: -120.0));
    newKeyframes.add(Keyframe(frame: f2, opacity: 1.0, scale: 1.08, rotation: 8.0));
    newKeyframes.add(Keyframe(frame: f3, opacity: 1.0, scale: 1.0, rotation: 0.0));
  } else if (layer.introAnimation == 'Whip Slide (Up)') {
    int f1 = absStart;
    int f2 = absStart + (introFrames * 0.7).round();
    int f3 = absStart + introFrames;
    newKeyframes.add(Keyframe(frame: f1, opacity: 0.0, translateY: 100.0, scale: 0.9));
    newKeyframes.add(Keyframe(frame: f2, opacity: 1.0, translateY: -6.0, scale: 1.02));
    newKeyframes.add(Keyframe(frame: f3, opacity: 1.0, translateY: 0.0, scale: 1.0));
  } else if (layer.introAnimation == 'Whip Slide (Down)') {
    int f1 = absStart;
    int f2 = absStart + (introFrames * 0.7).round();
    int f3 = absStart + introFrames;
    newKeyframes.add(Keyframe(frame: f1, opacity: 0.0, translateY: -100.0, scale: 0.9));
    newKeyframes.add(Keyframe(frame: f2, opacity: 1.0, translateY: 6.0, scale: 1.02));
    newKeyframes.add(Keyframe(frame: f3, opacity: 1.0, translateY: 0.0, scale: 1.0));
  } else if (layer.introAnimation == 'Tilt Pop') {
    int f1 = absStart;
    int f2 = absStart + (introFrames * 0.6).round();
    int f3 = absStart + introFrames;
    newKeyframes.add(Keyframe(frame: f1, opacity: 0.0, scale: 0.4, rotation: 18.0));
    newKeyframes.add(Keyframe(frame: f2, opacity: 1.0, scale: 1.1, rotation: -4.0));
    newKeyframes.add(Keyframe(frame: f3, opacity: 1.0, scale: 1.0, rotation: 0.0));
  } else if (layer.introAnimation == 'Slide In (Left)') {
    newKeyframes.add(Keyframe(frame: absStart, opacity: 0.0, translateX: -100.0));
    newKeyframes.add(Keyframe(frame: absStart + introFrames, opacity: 1.0, translateX: 0.0));
  } else if (layer.introAnimation == 'Slide In (Right)') {
    newKeyframes.add(Keyframe(frame: absStart, opacity: 0.0, translateX: 100.0));
    newKeyframes.add(Keyframe(frame: absStart + introFrames, opacity: 1.0, translateX: 0.0));
  } else if (layer.introAnimation == 'Zoom In') {
    newKeyframes.add(Keyframe(frame: absStart, opacity: 0.0, scale: 0.3));
    newKeyframes.add(Keyframe(frame: absStart + introFrames, opacity: 1.0, scale: 1.0));
  } else if (layer.introAnimation == 'Crash Zoom') {
    newKeyframes.add(Keyframe(frame: absStart, opacity: 0.0, scale: 2.5));
    newKeyframes.add(Keyframe(frame: absStart + introFrames, opacity: 1.0, scale: 1.0));
  } else if (layer.introAnimation == 'Bounce In') {
    int f1 = absStart;
    int f2 = absStart + (introFrames * 0.4).round();
    int f3 = absStart + (introFrames * 0.75).round();
    int f4 = absStart + introFrames;
    newKeyframes.add(Keyframe(frame: f1, opacity: 0.0, scale: 0.0));
    newKeyframes.add(Keyframe(frame: f2, opacity: 1.0, scale: 1.15));
    newKeyframes.add(Keyframe(frame: f3, opacity: 1.0, scale: 0.95));
    newKeyframes.add(Keyframe(frame: f4, opacity: 1.0, scale: 1.0));
  } else if (layer.introAnimation == 'Glitch') {
    newKeyframes.add(Keyframe(frame: absStart, opacity: 0.2, scale: 1.1, translateX: 5.0));
    newKeyframes.add(Keyframe(frame: absStart + (introFrames / 2).round(), opacity: 0.8, scale: 0.95, translateX: -5.0));
    newKeyframes.add(Keyframe(frame: absStart + introFrames, opacity: 1.0, scale: 1.0, translateX: 0.0));
  } else if (layer.introAnimation == 'Film Flash') {
    newKeyframes.add(Keyframe(frame: absStart, opacity: 0.1, scale: 1.05));
    newKeyframes.add(Keyframe(frame: absStart + introFrames, opacity: 1.0, scale: 1.0));
  }

  // ==========================================
  // 2. OUTRO ANIMATIONS
  // ==========================================
  if (layer.outroAnimation == 'Fade Out') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0));
  } else if (layer.outroAnimation == 'Snap Zoom Out') {
    int f1 = absEnd - outroFrames;
    int f2 = absEnd - (outroFrames * 0.5).round();
    int f3 = absEnd;
    newKeyframes.add(Keyframe(frame: f1, opacity: 1.0, scale: 1.0));
    newKeyframes.add(Keyframe(frame: f2, opacity: 1.0, scale: 1.18));
    newKeyframes.add(Keyframe(frame: f3, opacity: 0.0, scale: 0.0));
  } else if (layer.outroAnimation == 'Camera Shake Out') {
    int f1 = absEnd - outroFrames;
    int f2 = absEnd - (outroFrames * 0.5).round();
    int f3 = absEnd;
    newKeyframes.add(Keyframe(frame: f1, opacity: 1.0, scale: 1.0, translateX: 0.0, translateY: 0.0, rotation: 0.0));
    newKeyframes.add(Keyframe(frame: f2, opacity: 0.8, scale: 1.1, translateX: 15.0, translateY: -10.0, rotation: 3.0));
    newKeyframes.add(Keyframe(frame: f3, opacity: 0.0, scale: 1.25, translateX: -20.0, translateY: 15.0, rotation: -5.0));
  } else if (layer.outroAnimation == 'Whip Spin Out') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, scale: 1.0, rotation: 0.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0, scale: 0.1, rotation: 120.0));
  } else if (layer.outroAnimation == 'Whip Slide Out (Up)') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, translateY: 0.0, scale: 1.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0, translateY: -100.0, scale: 0.9));
  } else if (layer.outroAnimation == 'Whip Slide Out (Down)') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, translateY: 0.0, scale: 1.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0, translateY: 100.0, scale: 0.9));
  } else if (layer.outroAnimation == 'Tilt Drop Out') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, scale: 1.0, rotation: 0.0, translateY: 0.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0, scale: 0.8, rotation: -18.0, translateY: 60.0));
  } else if (layer.outroAnimation == 'Slide Out (Left)') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, translateX: 0.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0, translateX: -100.0));
  } else if (layer.outroAnimation == 'Slide Out (Right)') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, translateX: 0.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0, translateX: 100.0));
  } else if (layer.outroAnimation == 'Zoom Out') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, scale: 1.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0, scale: 1.5));
  } else if (layer.outroAnimation == 'Crash Zoom Out') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, scale: 1.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0, scale: 2.5));
  } else if (layer.outroAnimation == 'Bounce Out') {
    int f1 = absEnd - outroFrames;
    int f2 = absEnd - (outroFrames * 0.25).round();
    int f3 = absEnd;
    newKeyframes.add(Keyframe(frame: f1, opacity: 1.0, scale: 1.0));
    newKeyframes.add(Keyframe(frame: f2, opacity: 1.0, scale: 1.15));
    newKeyframes.add(Keyframe(frame: f3, opacity: 0.0, scale: 0.0));
  } else if (layer.outroAnimation == 'Glitch Out') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, scale: 1.0));
    newKeyframes.add(Keyframe(frame: absEnd - (outroFrames / 2).round(), opacity: 0.5, scale: 1.05, translateX: 6.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.0, scale: 0.8, translateX: -10.0));
  } else if (layer.outroAnimation == 'Film Flash Out') {
    newKeyframes.add(Keyframe(frame: absEnd - outroFrames, opacity: 1.0, scale: 1.0));
    newKeyframes.add(Keyframe(frame: absEnd, opacity: 0.1, scale: 1.05));
  }

  layer.keyframes = newKeyframes;
}

/*
FrameState getLayerFrameState(CompositionLayer layer, int frame) {
  final endFrame = layer.startFrame + layer.durationInFrames;
  final isVisible = frame >= layer.startFrame && frame <= endFrame;

  if (!isVisible) return const FrameState(opacity: 0, scale: 1, translateY: 0, isVisible: false);
  if (layer.keyframes.isEmpty) return const FrameState(opacity: 1.0, scale: 1.0, translateY: 0.0, isVisible: true);

  final keyframes = layer.keyframes.toList()..sort((a, b) => a.frame.compareTo(b.frame));
  Keyframe previous = keyframes.first;
  Keyframe next = keyframes.last;

  for (final keyframe in keyframes) {
    if (keyframe.frame <= frame) previous = keyframe;
    if (keyframe.frame >= frame) {
      next = keyframe;
      break;
    }
  }

  double value(Keyframe keyframe, double? Function(Keyframe keyframe) read, double fallback) => read(keyframe) ?? fallback;

  if (previous.frame == next.frame) {
    return FrameState(
      opacity: value(previous, (k) => k.opacity, 1),
      scale: value(previous, (k) => k.scale, 1),
      translateY: value(previous, (k) => k.translateY, 0),
      isVisible: true,
    );
  }

  final progress = (frame - previous.frame) / (next.frame - previous.frame);
  double interpolate(double from, double to) => from + (to - from) * progress;

  return FrameState(
    opacity: interpolate(value(previous, (k) => k.opacity, 1), value(next, (k) => k.opacity, 1)),
    scale: interpolate(value(previous, (k) => k.scale, 1), value(next, (k) => k.scale, 1)),
    translateY: interpolate(value(previous, (k) => k.translateY, 0), value(next, (k) => k.translateY, 0)),
    isVisible: true,
  );
}


 */


FrameState getLayerFrameState(CompositionLayer layer, int frame) {
  final endFrame = layer.startFrame + layer.durationInFrames;
  final isVisible = frame >= layer.startFrame && frame <= endFrame;

  if (!isVisible) return const FrameState(opacity: 0, scale: 1, translateY: 0, translateX: 0, rotation: 0, isVisible: false);
  if (layer.keyframes.isEmpty) return const FrameState(opacity: 1.0, scale: 1.0, translateY: 0.0, translateX: 0.0, rotation: 0.0, isVisible: true);

  // Perf: keyframes are almost always stored in strictly increasing frame order,
  // in which case sorting a copy is a no-op. Only copy + sort when needed.
  final source = layer.keyframes;
  bool strictlyIncreasing = true;
  for (var i = 1; i < source.length; i++) {
    if (source[i - 1].frame >= source[i].frame) { strictlyIncreasing = false; break; }
  }
  final keyframes = strictlyIncreasing ? source : (source.toList()..sort((a, b) => a.frame.compareTo(b.frame)));
  Keyframe previous = keyframes.first;
  Keyframe next = keyframes.last;

  for (final keyframe in keyframes) {
    if (keyframe.frame <= frame) previous = keyframe;
    if (keyframe.frame >= frame) {
      next = keyframe;
      break;
    }
  }

  double value(Keyframe keyframe, double? Function(Keyframe keyframe) read, double fallback) => read(keyframe) ?? fallback;

  if (previous.frame == next.frame) {
    return FrameState(
      opacity: value(previous, (k) => k.opacity, 1),
      scale: value(previous, (k) => k.scale, 1),
      translateY: value(previous, (k) => k.translateY, 0),
      translateX: value(previous, (k) => k.translateX, 0), // 🔑 NEW
      rotation: value(previous, (k) => k.rotation, 0),     // 🔑 NEW
      isVisible: true,
    );
  }

  final progress = (frame - previous.frame) / (next.frame - previous.frame);
  double interpolate(double from, double to) => from + (to - from) * progress;

  return FrameState(
    opacity: interpolate(value(previous, (k) => k.opacity, 1), value(next, (k) => k.opacity, 1)),
    scale: interpolate(value(previous, (k) => k.scale, 1), value(next, (k) => k.scale, 1)),
    translateY: interpolate(value(previous, (k) => k.translateY, 0), value(next, (k) => k.translateY, 0)),
    translateX: interpolate(value(previous, (k) => k.translateX, 0), value(next, (k) => k.translateX, 0)), // 🔑 NEW
    rotation: interpolate(value(previous, (k) => k.rotation, 0), value(next, (k) => k.rotation, 0)),       // 🔑 NEW
    isVisible: true,
  );
}


const startMarker = '/* clipchop:composition:start */';
const endMarker = '/* clipchop:composition:end */';
const graphicsStartMarker = '/* clipchop:templates:start */';
const graphicsEndMarker = '/* clipchop:templates:end */';

String generateCompositionCode(CompositionTemplate composition) {
  final json = const JsonEncoder.withIndent('  ').convert(composition.toJson());
  final componentName = sanitizeComponentName(composition.title);

  final usedTypes = composition.layers.where((l) => l.kind == LayerKind.graphic).map((l) => jsonDecode(l.content)['type'] as String).toSet();

  // Perf: this is called on every playback frame for feed previews. The output is a
  // pure function of (json, componentName, registry sources of usedTypes), so reuse
  // the previous result when all of those inputs are unchanged.
  final registrySources = [for (final type in usedTypes) _globalGraphicCodeRegistry[type]];
  final cachedEntry = _compositionCodeCache[json];
  if (cachedEntry != null && cachedEntry.componentName == componentName && _sameRegistrySources(cachedEntry.registrySources, registrySources)) {
    return cachedEntry.code;
  }
  final code = _buildCompositionCode(json, componentName, usedTypes);
  if (_compositionCodeCache.length >= 32) _compositionCodeCache.clear();
  _compositionCodeCache[json] = (componentName: componentName, registrySources: registrySources, code: code);
  return code;
}

final Map<String, ({String componentName, List<String?> registrySources, String code})> _compositionCodeCache = {};

bool _sameRegistrySources(List<String?> a, List<String?> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

final RegExp _functionNameRegex = RegExp(r'function\s+([A-Za-z0-9_]+)');

String _buildCompositionCode(String json, String componentName, Set<String> usedTypes) {
  String injectedTemplates = "";
  String registryEntries = "";

  for (var type in usedTypes) {
    final pascalName = "${type.split('-').map((s) => s.isEmpty ? '' : s[0].toUpperCase() + s.substring(1)).join()}Component";
    String sanitizedCode = (_globalGraphicCodeRegistry[type] ?? '')
        .split('\n')
        .where((line) => !line.trim().startsWith('import') && !line.trim().startsWith('"use client"') && !line.trim().startsWith("'use client'"))
        .join('\n')
        .replaceAll('export default function', 'function')
        .replaceAll('export default', '');

    if (sanitizedCode.trim().isEmpty) {
      sanitizedCode = "function MissingTemplate() { return React.createElement('div', {style:{color:'red', padding:'20px'}}, 'Template missing: $type'); }";
    }

    final funcMatch = _functionNameRegex.firstMatch(sanitizedCode);
    final internalName = funcMatch != null ? funcMatch.group(1) : pascalName.replaceAll('Component', '');

    injectedTemplates += "const $pascalName = (() => { $sanitizedCode; return $internalName; })();\n";
    registryEntries += "  '$type': $pascalName,\n";
  }

  return '''
import React from 'react';
import { AbsoluteFill, Audio, Img, Sequence, Video, useCurrentFrame, useVideoConfig, interpolate, spring } from 'remotion';

$graphicsStartMarker
$injectedTemplates
export const TemplateRegistry = {
$registryEntries
};
$graphicsEndMarker

const composition = $startMarker
$json
$endMarker;

export default function $componentName() {
  return (
    <AbsoluteFill style={{ backgroundColor: window.__IS_FLUTTER_PREVIEW ? 'transparent' : (composition.backgroundColor === '#00000000' ? '#070B16' : composition.backgroundColor) }}>
      {composition.layers.map((layer) => (
        <Sequence key={layer.id} from={layer.startFrame} durationInFrames={layer.durationInFrames}>
          <LayerRenderer layer={layer} />
        </Sequence>
      ))}
    </AbsoluteFill>
  );
}

function LayerRenderer({ layer }) {
  if (window.__IS_FLUTTER_PREVIEW && layer.id !== window.__PREVIEW_LAYER_ID) return null;
  
  // 🔑 FIX: Look for 'graphic' instead of 'template'
  const config = layer.kind === 'graphic' ? JSON.parse(layer.content) : null;
  const Component = config ? TemplateRegistry[config.type] : null;
  const TemplateComponent = Component || TemplateRegistry[layer.reactComponent] || TemplateRegistry[layer.reactComponent.replace('Layer', '')];

  const [dynamicScale, setDynamicScale] = React.useState(1.0);

  React.useEffect(() => {
    function updateScale() {
      const scaleX = window.innerWidth / composition.width;
      const scaleY = window.innerHeight / composition.height;
      setDynamicScale(Math.min(scaleX, scaleY));
    }
    updateScale();
    window.addEventListener('resize', updateScale);
    return () => window.removeEventListener('resize', updateScale);
  }, []);

  const style = {
    position: 'absolute', left: layer.style.x + '%', top: layer.style.y + '%',
    width: layer.style.width + '%', height: layer.style.height + '%',
    opacity: layer.style.opacity, transform: 'scale(' + layer.style.scale + ') rotate(' + layer.style.rotation + 'deg)',
    borderRadius: layer.style.borderRadius, backgroundColor: layer.color,
    color: layer.kind === 'text' ? '#070B16' : '#F8FAFC', fontSize: layer.style.fontSize,
    border: layer.style.borderWidth > 0 ? layer.style.borderWidth + 'px solid ' + (layer.style.borderColor || 'transparent') : 'none',
    boxSizing: 'border-box',
  };
  
  const hasCrop = layer.style.minCrop && layer.style.maxCrop;
  const cMinX = hasCrop ? layer.style.minCrop[0] : 0;
  const cMinY = hasCrop ? layer.style.minCrop[1] : 0;
  const cMaxX = hasCrop ? layer.style.maxCrop[0] : 1;
  const cMaxY = hasCrop ? layer.style.maxCrop[1] : 1;
  const cropW = cMaxX - cMinX || 1;
  const cropH = cMaxY - cMinY || 1;
  
  const innerStyle = { position: 'absolute', width: (100 / cropW) + '%', height: (100 / cropH) + '%', left: -(cMinX / cropW * 100) + '%', top: -(cMinY / cropH * 100) + '%', objectFit: 'fill' };

  if (layer.kind === 'video') {
    const startFrames = layer.style.startTrimMs ? Math.round((layer.style.startTrimMs / 1000) * composition.fps) : 0;
    const endFrames = layer.style.endTrimMs ? Math.round((layer.style.endTrimMs / 1000) * composition.fps) : undefined;
    return <div style={{ ...style, overflow: 'hidden' }}><Video src={layer.content} style={innerStyle} volume={layer.style.volume} muted={layer.style.isMuted} startFrom={startFrames} endAt={endFrames} /></div>;
  }
  if (layer.kind === 'audio') {
    const startFrames = layer.style.startTrimMs ? Math.round((layer.style.startTrimMs / 1000) * composition.fps) : 0;
    const endFrames = layer.style.endTrimMs ? Math.round((layer.style.endTrimMs / 1000) * composition.fps) : undefined;
    return <Audio src={layer.content} volume={layer.style.volume} muted={layer.style.isMuted} startFrom={startFrames} endAt={endFrames} />;
  }
  if (layer.kind === 'image' || layer.kind === 'sticker') return <div style={{ ...style, overflow: 'hidden' }}><Img src={layer.content} style={innerStyle} /></div>;
  
  // 🔑 FIX: Look for 'graphic' instead of 'template'
  if (layer.kind === 'graphic') {
      if (!Component) return <div style={{color: 'red', width: '100%', height: '100%'}}>Graphic {config.type} not found</div>;
      return (
        <div style={{ width: '100%', height: '100%', position: 'relative', overflow: 'hidden', display: 'flex', justifyContent: 'center', alignItems: 'center' }}>
           <div style={{ width: composition.width + 'px', height: composition.height + 'px', transform: 'scale(' + dynamicScale + ')', transformOrigin: 'center center', flexShrink: 0 }}><Component {...layer.style} /></div>
        </div>
      );
  }
  if (layer.kind === 'text') return <div style={{ ...style, fontSize: layer.style.fontSize, color: layer.style.fontColor, fontWeight: layer.style.fontStyle === 'bold' ? 'bold' : 'normal', fontStyle: layer.style.fontStyle === 'italic' ? 'italic' : 'normal' }}>{layer.content}</div>;
  if (layer.kind === 'shape') return <div style={style}></div>;
  if (layer.kind === 'filter') {
    let filterCss = 'grayscale(100%)';
    if (layer.content === 'Sepia') filterCss = 'sepia(100%)';
    else if (layer.content === 'Invert') filterCss = 'invert(100%)';
    else if (layer.content === 'Blur') filterCss = 'blur(5px)';
    else if (layer.content === 'Retro') filterCss = 'contrast(120%) sepia(40%) saturate(130%) hue-rotate(-10deg)';
    else if (layer.content === 'Clarendon') filterCss = 'contrast(120%) saturate(125%) brightness(105%)';
    else if (layer.content === 'Gingham') filterCss = 'brightness(105%) contrast(90%) sepia(20%)';
    else if (layer.content === 'Juno') filterCss = 'contrast(115%) saturate(140%) sepia(20%)';
    else if (layer.content === 'Lark') filterCss = 'contrast(90%) sepia(10%) saturate(130%) hue-rotate(-10deg)';
    else if (layer.content === 'Valencia') filterCss = 'sepia(40%) contrast(110%) brightness(110%)';
    return <div style={{ ...style, backdropFilter: filterCss, WebkitBackdropFilter: filterCss }}></div>;
  }
  if (layer.kind === 'autocap') {
    let cfg = { style: 'hormozi', captions: [] };
    try { cfg = JSON.parse(layer.content); } catch (e) {}
    const frame = useCurrentFrame();
    const { fps } = useVideoConfig();
    const elapsedMs = (frame / fps) * 1000;
    
    const active = (cfg.captions || []).find(c => elapsedMs >= c.startMs && elapsedMs < c.endMs);
    if (!active || !active.text) return null;
    const text = active.text.toUpperCase();

    let fontColor = (layer.style.fontColor && layer.style.fontColor !== '#FFFFFF') ? layer.style.fontColor : '#FACC15';
    let bg = 'transparent';
    if (cfg.style === 'karaoke' && layer.style.fontColor === '#FFFFFF') fontColor = '#39FF14';
    if (cfg.style === 'minimal') { bg = 'rgba(0,0,0,0.85)'; }
    const fWeight = layer.style.fontStyle === 'bold' ? '900' : 'bold';
    const fStyle = layer.style.fontStyle === 'italic' ? 'italic' : 'normal';

    return (
      <div style={{ ...style, display: 'flex', alignItems: 'flex-end', justifyContent: 'center', pointerEvents: 'none' }}>
        <span style={{ backgroundColor: bg, color: fontColor, padding: '6px 14px', borderRadius: '8px', fontWeight: fWeight, fontStyle: fStyle, fontSize: Math.min(48, Math.max(10, layer.style.fontSize || 12)), lineHeight: 1.15, textAlign: 'center', maxWidth: '100%', wordBreak: 'break-word', textShadow: '2px 2px 8px black' }}>
          {text}
        </span>
      </div>
    );
  }
  return <div style={style}>{layer.content}</div>;
}

  function RootApp() {
     const [frame, setFrame] = React.useState(window.__CURRENT_FRAME);
     React.useEffect(() => {
        const handler = (e) => setFrame(e.detail);
        window.addEventListener('frameupdate', handler);
        return () => window.removeEventListener('frameupdate', handler);
     }, []);
     return React.createElement(window.RemotionFrameContext.Provider, { value: frame }, React.createElement('div', { style: { width: '100%', height: '100%' } }, React.createElement($componentName)));
  }
  const container = document.getElementById('root');
  const root = ReactDOM.createRoot(container);
  root.render(React.createElement(RootApp));
''';
}

CompositionTemplate parseCompositionCode(String code) {
  final start = code.indexOf(startMarker);
  final end = code.indexOf(endMarker);
  if (start == -1 || end == -1 || end <= start) throw const FormatException('Could not find the editable composition block markers.');

  final jsonText = code.substring(start + startMarker.length, end).trim();
  final composition = CompositionTemplate.fromJson(jsonDecode(jsonText) as Map<String, dynamic>);
  composition.fullSourceCode = code;


  // 🔑 ROBUST TEMPLATE EXTRACTOR: Handles any whitespace, newlines, or pre-wrapped IIFEs
  final tStart = code.indexOf(graphicsStartMarker);
  final tEnd = code.indexOf(graphicsEndMarker);
  if (tStart != -1 && tEnd != -1 && tEnd > tStart) {
    final templatesBlock = code.substring(tStart + graphicsStartMarker.length, tEnd);
    for (var layer in composition.layers) {
      if (layer.kind == LayerKind.graphic) {
        try {
          final type = jsonDecode(layer.content)['type'] as String;

          String cleanCode = templatesBlock;

          // Strip out the export registry block if present
          cleanCode = cleanCode.replaceAll(RegExp(r'export\s+const\s+TemplateRegistry\s*=\s*\{[\s\S]*?\};', multiLine: true), '');

          // If wrapped in an IIFE `const ... = (() => { ... })();`, unwrap it to get the inner function
          final iifeMatch = RegExp(r'\(\s*\)\s*=>\s*\{([\s\S]*)\}\s*\)\s*\(\s*\)', multiLine: true).firstMatch(cleanCode) ??
              RegExp(r'function\s*\(\s*\)\s*\{([\s\S]*)\}\s*\)\s*\(\s*\)', multiLine: true).firstMatch(cleanCode);
          if (iifeMatch != null && iifeMatch.group(1) != null) {
            cleanCode = iifeMatch.group(1)!;
            // Remove the trailing `return FunctionName;`
            cleanCode = cleanCode.replaceAll(RegExp(r'return\s+[A-Za-z0-9_]+\s*;?\s*$'), '');
          }

          _globalGraphicCodeRegistry[type] = cleanCode.trim();
        } catch (_) {}
      }
    }
  }

  if (composition.title.isEmpty || composition.width <= 0 || composition.height <= 0) throw const FormatException('Composition must include title, width, and height.');
  if (composition.layers.isEmpty) throw const FormatException('Composition must include at least one layer.');
  return composition;
}

String sanitizeComponentName(String title) {
  final parts = title.replaceAll(RegExp(r'[^a-zA-Z0-9 ]'), '').split(' ').where((part) => part.isNotEmpty).map((part) => '${part[0].toUpperCase()}${part.substring(1)}').join();
  return parts.isEmpty ? 'ClipchopComposition' : parts;
}

String sanitizeFileName(String value) {
  final sanitized = value.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  return sanitized.isEmpty ? 'clipchop-render' : sanitized;
}

extension CompactDouble on double {
  String get g => truncateToDouble() == this ? toInt().toString() : toStringAsFixed(2);
}

Future<bool>? _permissionFuture;

// 🔑 FIX: Make absolutely sure this says Future<bool> and not Future<void>
Future<bool> requestStoragePermission() async {
  if (Platform.isAndroid) {
    if (_permissionFuture != null) return await _permissionFuture!;

    _permissionFuture = () async {
      try {
        if (await Permission.storage.isGranted || await Permission.videos.isGranted) return true;
        Map<Permission, PermissionStatus> statuses = await [
          Permission.storage, Permission.photos, Permission.videos, Permission.audio
        ].request();

        return statuses.values.any((status) => status == PermissionStatus.granted);
      } catch (e) {
        // 🔑 FIX: Catch PlatformExceptions during automated tests
        return true;
      } finally {
        _permissionFuture = null;
      }
    }();

    return await _permissionFuture!;
  }
  return true;
}

// ==========================================
// SECTION 5: SHARED UI WIDGETS
// ==========================================
class StudioCard extends StatelessWidget {
  const StudioCard({required this.child, this.frameless = false, super.key});
  final Widget child;
  final bool frameless;

  @override
  Widget build(BuildContext context) {
    if (frameless) return child;
    return Container(
      padding: const EdgeInsets.all(Gap.sm),
      decoration: BoxDecoration(boxShadow: [BoxShadow(color: AppColors.shadow(0.22), blurRadius: 22, offset: const Offset(0, 10))]),
      child: child,
    );
  }
}

class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(), style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1));
}

class TextEdit extends StatelessWidget {
  const TextEdit({required this.label, required this.value, required this.onChanged, this.maxLines = 1, super.key});
  final String label, value;
  final ValueChanged<String> onChanged;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.md),
      child: TextFormField(initialValue: value, minLines: 1, maxLines: maxLines, decoration: InputDecoration(labelText: label), onChanged: onChanged),
    );
  }
}

class TabPill extends StatelessWidget {
  const TabPill({required this.label, required this.selected, required this.onTap, super.key});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.pill),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: Gap.xs, horizontal: Gap.xs),
          decoration: BoxDecoration(gradient: selected ? AppColors.primaryGradient : null, boxShadow: selected ? AppColors.glow(0.6) : null, borderRadius: BorderRadius.circular(Radii.pill)),
          child: Text(label, textAlign: TextAlign.center, style: TextStyle(color: selected ? AppColors.text : AppColors.textMuted, fontWeight: FontWeight.w200, letterSpacing: 0.6, fontSize: 13)),
        ),
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  const StatCard({required this.value, required this.label, super.key});
  final String value, label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(Gap.sm),
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [AppColors.surfaceSoft, AppColors.backgroundAlt]), border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(Radii.md), boxShadow: [BoxShadow(color: AppColors.shadow(0.35), blurRadius: 18, offset: const Offset(0, 10)), BoxShadow(color: AppColors.primary.withValues(alpha: 0.06), blurRadius: 24)]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
          const SizedBox(height: Gap.xs),
          Text(label.toUpperCase(), style: TextStyle(color: AppColors.textMuted, fontSize: 10, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class Glow extends StatelessWidget {
  const Glow({required this.color, required this.opacity, required this.size, super.key});
  final Color color;
  final double opacity, size;

  @override
  Widget build(BuildContext context) => Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: opacity)));
}

class NumberField extends StatefulWidget {
  const NumberField({required this.label, required this.value, required this.onChanged, super.key});
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<NumberField> {
  late TextEditingController _controller;

  String _format(double val) {
    String formatted = val.toStringAsFixed(2);
    if (formatted.endsWith('.00')) return val.toInt().toString();
    if (formatted.endsWith('0')) return formatted.substring(0, formatted.length - 1);
    return formatted;
  }

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _format(widget.value));
  }

  @override
  void didUpdateWidget(NumberField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      final parsedCurrent = double.tryParse(_controller.text);
      if (parsedCurrent != widget.value) {
        final newText = _format(widget.value);
        _controller.value = TextEditingValue(text: newText, selection: TextSelection.collapsed(offset: newText.length));
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 132,
      child: TextFormField(
        controller: _controller,
        decoration: InputDecoration(labelText: widget.label),
        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
        onChanged: (text) {
          final val = double.tryParse(text);
          if (val != null) widget.onChanged(val);
        },
      ),
    );
  }
}

class SliderField extends StatefulWidget {
  const SliderField({required this.label, required this.value, required this.min, required this.max, required this.onChanged, super.key});
  final String label;
  final double value, min, max;
  final ValueChanged<double> onChanged;

  @override
  State<SliderField> createState() => _SliderFieldState();
}

class _SliderFieldState extends State<SliderField> {
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _format(widget.value));
  }

  @override
  void didUpdateWidget(SliderField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      final newText = _format(widget.value);
      if (_controller.text != newText && double.tryParse(_controller.text) != widget.value) {
        _controller.text = newText;
      }
    }
  }

  String _format(double val) => val.toStringAsFixed(val == val.roundToDouble() ? 0 : 2);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.label, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
          Row(
            children: [
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(trackHeight: 1.0, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.0), overlayShape: const RoundSliderOverlayShape(overlayRadius: 0.0)),
                  child: Slider(value: widget.value.clamp(widget.min, widget.max), min: widget.min, max: widget.max, onChanged: widget.onChanged, activeColor: AppColors.primary),
                ),
              ),
              SizedBox(
                width: 60,
                child: TextField(
                  controller: _controller,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  textAlign: TextAlign.center,
                  decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(vertical: 8, horizontal: 4)),
                  onChanged: (text) {
                    final val = double.tryParse(text);
                    if (val != null) widget.onChanged(val);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class ColorPickerField extends StatefulWidget {
  final String selectedColor;
  final ValueChanged<String> onChanged;
  final String label;

  const ColorPickerField({required this.selectedColor, required this.onChanged, this.label = 'Color (Hex)', super.key});

  @override
  State<ColorPickerField> createState() => _ColorPickerFieldState();
}

class _ColorPickerFieldState extends State<ColorPickerField> {
  late TextEditingController _controller;
  String? _customColorHex;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.selectedColor);
  }

  @override
  void didUpdateWidget(ColorPickerField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedColor != widget.selectedColor) {
      _controller.text = widget.selectedColor;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _showCustomColorPicker() async {
    Color pickerColor = _customColorHex != null ? colorFromHex(_customColorHex!) : colorFromHex(widget.selectedColor);
    if (pickerColor == Colors.transparent) pickerColor = Colors.white;

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('Pick Custom Color', style: TextStyle(color: AppColors.text)),
        content: SingleChildScrollView(
          child: ColorPicker(
            pickerColor: pickerColor,
            onColorChanged: (color) => pickerColor = color,
            pickerAreaHeightPercent: 0.8,
            enableAlpha: true,
            displayThumbColor: true,
            paletteType: PaletteType.hsvWithHue,
            labelTypes: const [],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel', style: TextStyle(color: AppColors.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: () {
              final hex = '#${pickerColor.value.toRadixString(16).padLeft(8, '0').toUpperCase()}';
              setState(() => _customColorHex = hex);
              widget.onChanged(hex);
              Navigator.pop(context);
            },
            child: const Text('Select', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _showPicker(BuildContext context) async {
    final swatches = ['#ef4444', '#f97316', '#facc15', '#22c55e', '#06b6d4', '#3b82f6', '#8b5cf6', '#d946ef', '#ffffff', '#070B16', '#00000000'];

    await showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('Pick Color', style: TextStyle(color: AppColors.text)),
        content: Wrap(
          spacing: 12, runSpacing: 12,
          children: [
            ...swatches.map((hex) => GestureDetector(
              onTap: () { widget.onChanged(hex); Navigator.pop(dialogContext); },
              child: Container(
                width: 48, height: 48,
                decoration: BoxDecoration(color: hex == '#00000000' ? Colors.black38 : colorFromHex(hex), shape: BoxShape.circle, border: Border.all(color: AppColors.text.withValues(alpha: 0.24))),
                child: hex == '#00000000' ? Icon(Icons.block, color: AppColors.text.withValues(alpha: 0.24)) : null,
              ),
            )),
            // 🔑 Custom Palette Button
            GestureDetector(
              onTap: () {
                Navigator.pop(dialogContext); // Close swatches dialog
                _showCustomColorPicker();     // Open full palette
              },
              child: Container(
                width: 48, height: 48,
                decoration: BoxDecoration(
                  color: _customColorHex != null ? colorFromHex(_customColorHex!) : AppColors.surfaceSoft,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.text.withValues(alpha: 0.24)),
                ),
                child: Icon(Icons.add, color: AppColors.text),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.md),
      child: Row(
        children: [
          Expanded(child: TextFormField(controller: _controller, decoration: InputDecoration(labelText: widget.label), onChanged: widget.onChanged)),
          const SizedBox(width: Gap.sm),
          IconButton(
            onPressed: () => _showPicker(context),
            icon: Container(width: 24, height: 24, decoration: BoxDecoration(color: widget.selectedColor == '#00000000' || widget.selectedColor == 'transparent' ? Colors.transparent : colorFromHex(widget.selectedColor), shape: BoxShape.circle, border: Border.all(color: AppColors.border))),
          )
        ],
      ),
    );
  }
}

class SizeTemplateChip extends StatelessWidget {
  const SizeTemplateChip({required this.label, required this.selected, required this.onTap, super.key});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ChoiceChip(label: Text(label), selected: selected, onSelected: (_) => onTap());
}




class MediaThumbnail extends StatefulWidget {
  final File file;
  const MediaThumbnail({required this.file, super.key});

  @override
  State<MediaThumbnail> createState() => _MediaThumbnailState();
}

class _MediaThumbnailState extends State<MediaThumbnail> {
  Future<Uint8List?>? _thumbFuture;

  @override
  void initState() {
    super.initState();
    _initThumbnail();
  }

  @override
  void didUpdateWidget(MediaThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file.path != widget.file.path) {
      _initThumbnail();
    }
  }

  void _initThumbnail() {
    final ext = widget.file.path.toLowerCase();
    final isVideo = ext.endsWith('.mp4') || ext.endsWith('.mov') || ext.endsWith('.mkv') || ext.endsWith('.avi');
    if (isVideo) {
      // 🔑 FIX: Added a timeout so corrupted files or tricky codecs don't freeze the loading UI forever
      _thumbFuture = VideoThumbnail.thumbnailData(video: widget.file.path, maxWidth: 128, quality: 50)
          .timeout(const Duration(seconds: 4), onTimeout: () => null);
    } else {
      _thumbFuture = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ext = widget.file.path.toLowerCase();
    final isVideo = ext.endsWith('.mp4') || ext.endsWith('.mov') || ext.endsWith('.mkv') || ext.endsWith('.avi');

    if (!isVideo) {
      return Image.file(
        widget.file,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => Container(
          color: AppColors.surfaceSoft,
          child: Center(child: Icon(Icons.broken_image, color: AppColors.textMuted, size: 24)),
        ),
      );
    }

    return FutureBuilder<Uint8List?>(
      future: _thumbFuture, // 🔑 Cached future prevents infinite loading
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
        if (!snapshot.hasData || snapshot.data == null) {
          return Container(color: AppColors.surfaceSoft, child: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.broken_image, color: AppColors.textMuted, size: 24), SizedBox(height: 4), Text('No Preview', style: TextStyle(color: AppColors.textMuted, fontSize: 10))])));
        }
        return Container(decoration: BoxDecoration(image: DecorationImage(image: MemoryImage(snapshot.data!), fit: BoxFit.cover)), child: const Center(child: Icon(Icons.play_circle, color: Colors.white)));
      },
    );
  }
}





// WITH THIS:
class CodeHighlightController extends TextEditingController {
  TextSelection? _highlight;
  List<TextSelection> extraHighlights = []; // Supports multiple disconnected highlights

  set highlight(TextSelection? newHighlight) {
    _highlight = newHighlight;
    notifyListeners();
  }
  TextSelection? get highlight => _highlight;

  @override
  set value(TextEditingValue newValue) {
    // 🔑 If the user clicks, drags, or moves the cursor, the native selection changes.
    // If the new selection no longer matches our exact painted highlight block, clear the visual highlights.
    if (value.selection != newValue.selection) {
      if (_highlight != null && newValue.selection != _highlight) {
        _highlight = null;
        extraHighlights.clear();
      }
    }
    super.value = newValue;
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    List<TextSelection> all = [...extraHighlights];
    if (_highlight != null && _highlight!.isValid) all.add(_highlight!);

    if (all.isEmpty) return super.buildTextSpan(context: context, style: style, withComposing: withComposing);

    // 🔑 FIX: Normalize backwards selections (where base > extent) from the timeline layer picker
    List<TextSelection> normalized = all.map((h) {
      final start = math.min(h.baseOffset, h.extentOffset);
      final end = math.max(h.baseOffset, h.extentOffset);
      return TextSelection(baseOffset: start, extentOffset: end);
    }).toList();

    // Sort by starting position
    normalized.sort((a, b) => a.baseOffset.compareTo(b.baseOffset));

    // Merge overlapping highlights so the text renderer doesn't crash
    List<TextSelection> merged = [];
    for (var h in normalized) {
      if (merged.isEmpty) {
        merged.add(h);
      } else {
        var last = merged.last;
        if (h.baseOffset <= last.extentOffset) {
          merged[merged.length - 1] = TextSelection(baseOffset: last.baseOffset, extentOffset: math.max(last.extentOffset, h.extentOffset));
        } else {
          merged.add(h);
        }
      }
    }

    // Tokenize the text into standard and highlighted chunks
    List<TextSpan> spans = [];
    int current = 0;
    final highlightStyle = style?.copyWith(backgroundColor: AppColors.primarySoft.withValues(alpha: 0.6)) ?? TextStyle(backgroundColor: AppColors.primarySoft);

    for (var h in merged) {
      final start = math.max(0, h.baseOffset);
      final end = math.min(text.length, h.extentOffset);
      if (start >= end) continue; // Safety check

      if (current < start) spans.add(TextSpan(text: text.substring(current, start)));
      spans.add(TextSpan(text: text.substring(start, end), style: highlightStyle));
      current = end;
    }

    if (current < text.length) spans.add(TextSpan(text: text.substring(current)));

    return TextSpan(style: style, children: spans);
  }
}

// ==========================================
// AI UI COMPONENTS: BYOK & PROMPT SHEET
// ==========================================
// WITH THIS ENHANCED CLASS:
class GeminiApiKeyDialog extends StatefulWidget {
  /// AI voices and auto-captions need Gemini itself (audio), so those open it on Gemini only.
  final bool geminiOnly;
  const GeminiApiKeyDialog({super.key, this.geminiOnly = false});

  @override
  State<GeminiApiKeyDialog> createState() => _GeminiApiKeyDialogState();
}

class _GeminiApiKeyDialogState extends State<GeminiApiKeyDialog> with WidgetsBindingObserver {
  final TextEditingController _keyController = TextEditingController();
  bool _isValidating = false;
  String? _error;
  bool _autoDetected = false;

  bool _thinkingMode = false;
  bool _contextMode = false;
  
  List<Map<String, dynamic>> _availableModels = [];
  String? _selectedModelName;
  List<String> _savedKeys = []; // 🔑 NEW: List of saved keys
  String _provider = 'gemini'; // Gemini, Groq, OpenRouter, OpenAI or Claude

  CloudProvider get _prov => cloudProvider(_provider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeData();
  }

  Future<void> _initializeData() async {
    _provider = widget.geminiOnly ? 'gemini' : await getActiveAiProvider();
    final keys = await getStoredProviderKeys(_provider);
    if (mounted) setState(() => _savedKeys = keys);

    final models = await getStoredProviderModels(_provider);
    final selectedModel = await getStoredProviderSelectedModel(_provider);

    final tm = await getGeminiThinkingMode();
    final cm = await getGeminiContextMode();
    if (mounted) {
      setState(() {
        _availableModels = models;
        _selectedModelName = selectedModel ?? (models.isNotEmpty ? models.first['name'] : null);
        _thinkingMode = tm;
        _contextMode = cm;
      });
    }

    await _checkClipboard();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _keyController.dispose();
    super.dispose();
  }

  // 🔑 Auto-detects key when user returns from browser
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkClipboard();
    }
  }

  Future<void> _checkClipboard() async {
    await Future.delayed(const Duration(milliseconds: 500)); 
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      
      // 🔑 FIX: Extremely lax Regex. 
      // \S matches ANY character that is not a space. 
      // This accepts dots, underscores, base64 padding, etc., as long as it's a single 30+ character string.
      final isLikelyApiKey = RegExp(r'^\S{30,}$').hasMatch(text);
      
      if (isLikelyApiKey) {
        if (mounted && _keyController.text != text) {
          setState(() {
            _keyController.value = TextEditingValue(
              text: text,
              selection: TextSelection.collapsed(offset: text.length),
            );
            _autoDetected = true;
            _error = null;
          });
        }
      }
    } catch (_) {}
  }


  Future<void> _switchProvider(String id) async {
    setState(() { _provider = id; _keyController.clear(); _autoDetected = false; _error = null; });
    final keys = await getStoredProviderKeys(id);
    final models = await getStoredProviderModels(id);
    final selected = await getStoredProviderSelectedModel(id);
    if (!mounted || _provider != id) return;
    setState(() {
      _savedKeys = keys;
      _availableModels = models;
      _selectedModelName = models.any((m) => m['name'] == selected) ? selected : (models.isNotEmpty ? models.first['name'] as String : null);
    });
  }

  Future<void> _openGoogleAiStudio() async {
    final uri = Uri.parse(_prov.keyUrl);
    try {
      // 🔑 FIX: Use inAppBrowserView to keep the user inside ClipChop's ecosystem.
      // This opens an overlay (SafariViewController on iOS / Chrome Custom Tabs on Android).
      // When they close it, the app instantly detects the copied key!
      await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open browser. Please visit ${_prov.keyUrl} manually.')),
        );
      }
    }
  }

  Future<void> _addKey() async {
    final key = _keyController.text.trim();
    if (key.isEmpty) return;
    if (_savedKeys.contains(key)) {
      setState(() { _keyController.clear(); _autoDetected = false; });
      return;
    }

    setState(() { _isValidating = true; _error = null; });
    final models = _provider == 'gemini' ? await validateAndFetchBestModels(key) : await fetchProviderModels(_provider, key);
    if (!mounted) return;

    if (models != null && models.isNotEmpty) {
      setState(() {
        _savedKeys.add(key);
        _keyController.clear();
        _autoDetected = false;
        _availableModels = models;
        if (_selectedModelName == null || !models.any((m) => m['name'] == _selectedModelName)) {
          _selectedModelName = models.first['name'] as String;
        }
      });
      await storeProviderKeys(_provider, _savedKeys, models);
      await setStoredProviderSelectedModel(_provider, _selectedModelName!);
    } else {
      setState(() => _error = 'Invalid API key or no supported models found.');
    }
    setState(() => _isValidating = false);
  }

  Future<void> _handleSave() async {
    if (_keyController.text.trim().isNotEmpty) {
      await _addKey();
      if (_error != null) return; // Halt close if invalid key typed
    } else if (_savedKeys.isNotEmpty) {
      await storeProviderKeys(_provider, _savedKeys, _availableModels);
    }
    if (!widget.geminiOnly) await setActiveAiProvider(_provider);
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      title: Row(
        children: [
          Icon(Icons.auto_awesome, color: AppColors.primary, size: 22),
          SizedBox(width: 8),
          Text('Setup AI API', style: TextStyle(color: AppColors.text, fontSize: 18, fontWeight: FontWeight.bold)),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.geminiOnly
                  ? 'AI voices and auto-captions use your free Gemini API key.'
                  : 'ClipChop uses your own API key to edit and generate video code. Gemini, Groq and OpenRouter give free keys.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: Gap.md),

            if (!widget.geminiOnly) ...[
              const Eyebrow('Provider'),
              const SizedBox(height: Gap.sm),
              Wrap(
                spacing: 6, runSpacing: 6,
                children: [
                  for (final c in cloudProviders)
                    ChoiceChip(
                      selected: _provider == c.id,
                      onSelected: (_) => _switchProvider(c.id),
                      backgroundColor: AppColors.surfaceSoft,
                      selectedColor: AppColors.primary.withValues(alpha: 0.3),
                      side: BorderSide(color: _provider == c.id ? AppColors.primary : AppColors.border),
                      showCheckmark: false,
                      label: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(c.name, style: TextStyle(color: AppColors.text, fontSize: 12)),
                        if (c.free) ...[
                          const SizedBox(width: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(color: AppColors.success, borderRadius: BorderRadius.circular(6)),
                            child: const Text('FREE', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800)),
                          ),
                        ],
                      ]),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(_prov.blurb, style: TextStyle(color: AppColors.textMuted, fontSize: 12, height: 1.35)),
              const SizedBox(height: Gap.md),
            ],

            const Eyebrow('Connect'),
            const SizedBox(height: Gap.sm),

            // Step 1: Action Button to Open Google AI Studio
            Container(
              padding: const EdgeInsets.all(Gap.md),
              decoration: BoxDecoration(
                color: AppColors.surfaceSoft,
                borderRadius: BorderRadius.circular(Radii.md),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Step 1: Get your ${_prov.free ? 'free ' : ''}key', style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w700, fontSize: 13)),
                  const SizedBox(height: 4),
                  Text(_provider == 'gemini' ? 'Create a key in 1 click using your Google account.' : 'Sign in at ${_prov.site}, create a key and copy it.',
                      style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                  const SizedBox(height: Gap.sm),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: Icon(Icons.open_in_new, size: 16, color: AppColors.primary),
                      label: Text(_provider == 'gemini' ? 'Open Google AI Studio' : 'Open ${_prov.name}', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold, fontSize: 13)),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: AppColors.primary),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onPressed: _openGoogleAiStudio,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: Gap.md),

            // Step 2: Paste & Connect
            Text('Step 2: Paste API Key', style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w700, fontSize: 13)),
            const SizedBox(height: Gap.xs),

            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _keyController,
                    style: TextStyle(color: AppColors.text, fontSize: 13, fontFamily: 'monospace'),
                    onChanged: (val) {
                      if (_autoDetected) setState(() => _autoDetected = false);
                      if (_error != null) setState(() => _error = null);
                    },
                    decoration: InputDecoration(
                      hintText: 'Paste ${_prov.keyHint} key here',
                      hintStyle: TextStyle(color: AppColors.textMuted, fontSize: 12),
                      errorText: _error,
                      filled: true,
                      fillColor: AppColors.surfaceSoft,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.sm), borderSide: BorderSide.none),
                      contentPadding: const EdgeInsets.only(left: 12, right: 8, top: 14, bottom: 14),
                      suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0), // 🔑 Destroys Flutter's default 48px padding
                      suffixIcon: Padding(
                        padding: const EdgeInsets.only(right: 6.0),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => setState(() { _keyController.clear(); _autoDetected = false; _error = null; }),
                              child: Padding(
                                padding: EdgeInsets.all(4.0),
                                child: Icon(Icons.close, color: AppColors.textMuted, size: 16),
                              ),
                            ),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () async {
                                final data = await Clipboard.getData(Clipboard.kTextPlain);
                                final text = data?.text?.trim() ?? '';
                                if (text.isNotEmpty) {
                                  setState(() {
                                    _keyController.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
                                    _autoDetected = false; _error = null;
                                  });
                                }
                              },
                              child: Padding(
                                padding: EdgeInsets.all(4.0),
                                child: Icon(Icons.content_paste, color: AppColors.primary, size: 15),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: Gap.sm),
                Container(
                  height: 48,
                  decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(Radii.sm)),
                  child: IconButton(
                    icon: _isValidating
                        ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary))
                        : Icon(Icons.check, color: AppColors.primary),
                    onPressed: _isValidating ? null : _addKey,
                    tooltip: 'Add Key',
                  ),
                ),
              ],
            ),

            if (_autoDetected) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(Icons.check_circle_outline, color: AppColors.success, size: 14),
                  SizedBox(width: 4),
                  Text('Key auto-detected from clipboard!', style: TextStyle(color: AppColors.success, fontSize: 11, fontWeight: FontWeight.w600)),
                ],
              ),
            ],

            if (_savedKeys.isNotEmpty) ...[
              const SizedBox(height: Gap.md),
              Wrap(
                spacing: 8, runSpacing: 8,
                children: _savedKeys.map((k) {
                  final displayKey = k.length > 15 ? '${k.substring(0, 8)}...${k.substring(k.length - 4)}' : k;
                  return Container(
                    width: 140, // 🔑 Strict fixed width
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), // Replicates chip padding
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSoft,
                      borderRadius: BorderRadius.circular(Radii.pill),
                      border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            displayKey,
                            style: TextStyle(color: AppColors.text, fontSize: 12),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 4),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            setState(() => _savedKeys.remove(k));
                            storeProviderKeys(_provider, _savedKeys, _availableModels);
                          },
                          child: Icon(Icons.close, size: 14, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ],

            const SizedBox(height: Gap.lg),
            const Eyebrow('Settings'),
            const SizedBox(height: Gap.sm),

            Builder(
              builder: (context) {
                bool canThink = true;
                bool canContext = true;
                if (_selectedModelName != null && _availableModels.isNotEmpty) {
                  final currentModelObj = _availableModels.firstWhere(
                    (m) => m['name'] == _selectedModelName, 
                    orElse: () => _availableModels.first
                  );
                  canThink = currentModelObj['supportsThinking'] == true;
                  canContext = currentModelObj['supportsContext'] == true;
                }

                if (_provider == 'gemini' && !canThink && _thinkingMode) {
                  _thinkingMode = false;
                  setGeminiThinkingMode(false);
                }
                if (!canContext && _contextMode) {
                  _contextMode = false;
                  setGeminiContextMode(false);
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Model', style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w700, fontSize: 13)),
                    const SizedBox(height: Gap.xs),
                    DropdownButtonFormField<String>(
                      key: ValueKey('model_$_provider'),
                      value: _availableModels.any((m) => m['name'] == _selectedModelName) ? _selectedModelName : null,
                      isExpanded: true,
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: AppColors.surfaceSoft,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.sm), borderSide: BorderSide.none),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                      dropdownColor: AppColors.surface,
                      style: TextStyle(color: AppColors.text, fontSize: 13),
                      items: _availableModels.map((m) {
                        return DropdownMenuItem<String>(
                          value: m['name'] as String,
                          child: Text(m['displayName'] as String, overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => _selectedModelName = val);
                          setStoredProviderSelectedModel(_provider, val);
                        }
                      },
                    ),
                    const SizedBox(height: Gap.md),

                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Transform.scale(
                        scale: 0.8,
                        child: Switch(
                          value: _thinkingMode,
                          onChanged: canThink ? (val) {
                            setState(() => _thinkingMode = val);
                            setGeminiThinkingMode(val);
                          } : null,
                        ),
                      ),
                      title: Text('Thinking Mode', style: TextStyle(color: canThink ? AppColors.text : AppColors.textMuted, fontSize: 13)),
                      subtitle: Text(canThink ? 'Better reasoning, slower generation (5-8s)' : 'Not supported by this model', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
                      onTap: canThink ? () {
                        setState(() => _thinkingMode = !_thinkingMode);
                        setGeminiThinkingMode(_thinkingMode);
                      } : null,
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Transform.scale(
                        scale: 0.8,
                        child: Switch(
                          value: _contextMode,
                          onChanged: canContext ? (val) {
                            setState(() => _contextMode = val);
                            setGeminiContextMode(val); 
                          } : null,
                        ),
                      ),
                      title: Text('Context Mode', style: TextStyle(color: canContext ? AppColors.text : AppColors.textMuted, fontSize: 13)),
                      subtitle: Text(canContext ? 'Multi-turn chat memory, strictly limits speed' : 'Not supported by this model', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
                      onTap: canContext ? () {
                        setState(() => _contextMode = !_contextMode);
                        setGeminiContextMode(_contextMode);
                      } : null,
                    ),
                  ],
                );
              }
            ),

          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text('Cancel', style: TextStyle(color: AppColors.textMuted)),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.pill)),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          ),
          onPressed: _isValidating ? null : _handleSave,
          child: _isValidating
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Save & Connect', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}

class FloatingAiPromptSheet extends StatefulWidget {
  const FloatingAiPromptSheet({
    required this.projectId,
    required this.initialMode,
    required this.targetLayerName,
    required this.getTargetCode, // <-- NEW
    required this.onCodeGenerated, // <-- NEW
    this.graphicType,
    this.restrictToLayer = false,
    super.key,
  });

  final String projectId;
  final AiTargetMode initialMode;
  final String targetLayerName;
  final String Function(AiTargetMode) getTargetCode; // <-- NEW
  final String? graphicType;
  final bool restrictToLayer;
  final void Function(String, AiTargetMode) onCodeGenerated; // <-- NEW

  @override
  State<FloatingAiPromptSheet> createState() => _FloatingAiPromptSheetState();
}

class _FloatingAiPromptSheetState extends State<FloatingAiPromptSheet> {
  final TextEditingController _promptController = TextEditingController();
  late AiTargetMode _selectedMode;
  bool _isGenerating = false;
  bool _useContext = false; // 🔑 ADDED: Tracks context toggle state
  String? _errorMessage; // 🔑 ADDED: To show errors cleanly above the text field
  late http.Client _activeClient; // 🔑 Persistent client

  // 🔑 Voice Input State
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isListening = false;

  @override
  void initState() {
    super.initState();
    _selectedMode = widget.initialMode;
    _activeClient = http.Client(); // 🔑 Initialize once
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final ctx = await getGeminiContextMode();
    if (mounted) setState(() => _useContext = ctx);
  }

  @override
  void dispose() {
    _speech.stop();
    _promptController.dispose();
    _activeClient.close(); // 🔑 Close once
    super.dispose();
  }

  void _cancelGeneration() {
    // 🔑 We don't close the client anymore to keep the connection alive.
    // We just flip the flag to ignore the incoming response.
    setState(() => _isGenerating = false);
  }

  // 🔑 Live Voice Input Logic
  Future<void> _toggleListening() async {
    if (_isListening) {
      _speech.stop();
      setState(() => _isListening = false);
    } else {
      bool available = await _speech.initialize(
        onStatus: (status) {
          if (mounted && (status == 'done' || status == 'notListening')) {
            setState(() => _isListening = false);
          }
        },
        onError: (errorNotification) {
          if (mounted) setState(() => _isListening = false);
        },
      );

      if (available) {
        setState(() => _isListening = true);
        _speech.listen(
          onResult: (result) {
            if (mounted) {
              setState(() {
                _promptController.text = result.recognizedWords;
                // 🔑 Automatically reset the button when the OS finalizes the sentence
                if (result.finalResult) {
                  _isListening = false;
                }
              });
            }
          },
        );
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Speech recognition unavailable. Check microphone permissions.')),
          );
        }
      }
    }
  }

  Future<void> _submitQuery() async {
    final userQuery = _promptController.text.trim();
    if (userQuery.isEmpty) return;

    var aiProvider = await getActiveAiProvider();
    var activeKeys = await getStoredProviderKeys(aiProvider);
    if (activeKeys.isEmpty) {
      if (!mounted) return;
      final connected = await showDialog<bool>(context: context, builder: (_) => const GeminiApiKeyDialog());
      if (connected != true) return;
      aiProvider = await getActiveAiProvider();
      activeKeys = await getStoredProviderKeys(aiProvider);
      if (activeKeys.isEmpty) return;
    }

    final useThinking = await getGeminiThinkingMode();

    if (_isListening) {
      _speech.stop();
      setState(() => _isListening = false);
    }

    setState(() {
      _isGenerating = true;
      _errorMessage = null; // Clear previous errors
    });
    FocusScope.of(context).unfocus();

    try {
      final history = globalProjectAiHistories.putIfAbsent(widget.projectId, () => []);

      String modeInstruction = "";
      if (_selectedMode == AiTargetMode.wholeCode) {
        modeInstruction = "Target: Full Remotion Video Code. Return ONLY the entire updated TSX code.";
      } else if (_selectedMode == AiTargetMode.layerJson) {
        modeInstruction = "Target: Composition Layer JSON (${widget.targetLayerName}). Return ONLY the entire updated JSON object.";
      } else if (_selectedMode == AiTargetMode.graphicSource) {
        modeInstruction = "Target: Remotion React Template Component (${widget.graphicType ?? 'Template'}). Return ONLY the entire updated TSX function.";
      }

      final currentCode = widget.getTargetCode(_selectedMode);
      final fullPrompt = "$modeInstruction\n\nCurrent Code:\n$currentCode\n\nUser Request: $userQuery";

      final List<Map<String, dynamic>> contentsPayload = [
        if (_useContext) // 🔑 Only pass history if the toggle is ON
          ...history.map((turn) => {
            "role": turn.role,
            "parts": [{"text": turn.text}]
          }),
        {
          "role": "user",
          "parts": [{"text": fullPrompt}]
        }
      ];

      final candidateModels = await getStoredProviderModels(aiProvider);
      final selectedModelName = await getStoredProviderSelectedModel(aiProvider);
      http.Response? response;
      String? lastResponseBody;

      final modelsToTry = <String>[];
      if (selectedModelName != null) {
        modelsToTry.add(selectedModelName);
      }
      for (final m in candidateModels) {
        if (m['name'] != selectedModelName) modelsToTry.add(m['name'] as String);
      }

      bool requestSuccess = false;

      // Groq, OpenRouter, OpenAI or Claude: ask it, then hand the answer on as if Gemini had sent it.
      if (aiProvider != 'gemini') {
        requestSuccess = true; // skips the Gemini loop below
        try {
          final reply = await CloudAi.complete(
            provider: aiProvider,
            keys: activeKeys,
            models: modelsToTry.take(3).toList(),
            system: kAiPreamble,
            temperature: 0.2,
            json: _selectedMode == AiTargetMode.layerJson,
            turns: [
              if (_useContext) for (final t in history) (t.role == 'user', t.text),
              (true, fullPrompt),
            ],
          );
          response = http.Response(
            jsonEncode({'candidates': [{'content': {'parts': [{'text': reply}]}}]}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        } catch (e) {
          lastResponseBody = '$e'.replaceFirst('Exception: ', '');
        }
      }
      for (final key in activeKeys) {
        if (requestSuccess || !_isGenerating) break;

        for (final model in modelsToTry) {
          if (!_isGenerating) break; 

          final cleanModel = model.replaceAll('[', '').replaceAll(']', '').replaceAll('"', '').trim();
          if (cleanModel.isEmpty) continue;

          final uri = Uri.parse('https://generativelanguage.googleapis.com/v1beta/$cleanModel:generateContent?key=$key');

          try {
            final res = await _activeClient.post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                "system_instruction": {
                  "parts": [{"text": kAiPreamble}]
                },
                "contents": contentsPayload,
                "generationConfig": {
                  "temperature": 0.2,
                  if (!useThinking) "thinkingConfig": { "thinkingBudget": 0 },
                  if (_selectedMode == AiTargetMode.layerJson)
                    "response_mime_type": "application/json"
                }

              }),
            );

            if (res.statusCode == 200) {
              response = res;
              requestSuccess = true;
              break;
            } else if (res.statusCode == 503 || res.statusCode == 429) {
              lastResponseBody = "${res.statusCode} - ${res.body}";
              continue; 
            } else {
              response = res;
              requestSuccess = true; 
              break; 
            }
          } catch (_) {
            continue; 
          }
        }
      }

      if (response != null && response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final rawReply = data['candidates']?[0]?['content']?[0]?['text'] ?? data['candidates']?[0]?['content']?['parts']?[0]?['text'] ?? '';
        final cleanCode = cleanAiCodeOutput(rawReply.toString());

        if (cleanCode.isNotEmpty && _isGenerating) {
          history.add(AiChatTurn(role: 'user', text: userQuery));
          history.add(AiChatTurn(role: 'model', text: "Code successfully updated according to user request."));

          if (history.length > 20) {
            history.removeRange(0, history.length - 20);
          }

          widget.onCodeGenerated(cleanCode, _selectedMode);
          if (mounted) Navigator.pop(context);
        }
      } else {
        throw Exception("API Error: ${response?.statusCode ?? 503} - ${response?.body ?? lastResponseBody ?? 'Servers busy'}");
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'AI Generation Failed: $e');
      }
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        padding: const EdgeInsets.all(Gap.md),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.lg)),
          border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
          boxShadow: [
            BoxShadow(color: AppColors.primary.withValues(alpha: 0.15), blurRadius: 20, offset: const Offset(0, -5))
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(Icons.auto_awesome, color: AppColors.primary, size: 18),
                      const SizedBox(width: 8),
                      Text('Targeting:   ', style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
                      Expanded(
                        child: Builder(
                          builder: (buttonContext) => InkWell(
                            onTap: () async {
                              // 1. Force the keyboard to close and wait for the bottom sheet to slide down
                              if (FocusScope.of(context).hasFocus) {
                                FocusScope.of(context).unfocus();
                                await Future.delayed(const Duration(milliseconds: 250));
                              }
                              if (!mounted) return;

                              // 2. Calculate the button's location AFTER the slide animation finishes
                              final RenderBox box = buttonContext.findRenderObject() as RenderBox;
                              final Offset offset = box.localToGlobal(Offset.zero);

                              // 3. Show the menu anchored perfectly to the new resting position
                              final selected = await showMenu<AiTargetMode>(
                                context: context,
                                color: AppColors.surfaceSoft,
                                position: RelativeRect.fromLTRB(
                                    offset.dx,
                                    offset.dy + box.size.height,
                                    offset.dx + box.size.width,
                                    offset.dy
                                ),
                                items: [
                                  if (!widget.restrictToLayer)
                                    PopupMenuItem(value: AiTargetMode.wholeCode, child: Text('Whole Video', style: TextStyle(color: AppColors.text, fontSize: 13, fontWeight: FontWeight.bold))),
                                  if (widget.targetLayerName.isNotEmpty && !(widget.restrictToLayer && widget.initialMode == AiTargetMode.graphicSource))
                                    PopupMenuItem(value: AiTargetMode.layerJson, child: Text(widget.targetLayerName, style: TextStyle(color: AppColors.text, fontSize: 13, fontWeight: FontWeight.bold))),
                                  if (widget.graphicType != null)
                                    PopupMenuItem(value: AiTargetMode.graphicSource, child: Text('Template code (${widget.graphicType})', style: TextStyle(color: AppColors.text, fontSize: 13, fontWeight: FontWeight.bold))),
                                ],
                              );

                              if (selected != null && mounted) {
                                setState(() => _selectedMode = selected);
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8.0),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _selectedMode == AiTargetMode.wholeCode
                                          ? 'Whole Video'
                                          : (_selectedMode == AiTargetMode.layerJson
                                          ? widget.targetLayerName
                                          : 'Template (${widget.graphicType})'),
                                      style: TextStyle(color: AppColors.text, fontSize: 13, fontWeight: FontWeight.bold),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Icon(Icons.arrow_drop_down, color: AppColors.text.withValues(alpha: 0.70)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_isGenerating)
                      TextButton.icon(
                        onPressed: _cancelGeneration,
                        icon: const Icon(Icons.stop_circle, color: Colors.redAccent, size: 16),
                        label: const Text('Stop', style: TextStyle(color: Colors.redAccent, fontSize: 12)),
                      ),
                    IconButton(
                      icon: Icon(Icons.settings, color: AppColors.textMuted, size: 24),
                      tooltip: 'AI API Settings',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => showDialog(context: context, builder: (_) => const GeminiApiKeyDialog()),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: Gap.xs),

            // 🔑 NEW: Inline error container
            if (_errorMessage != null)
              Container(
                margin: const EdgeInsets.only(bottom: Gap.sm),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(Radii.sm),
                  border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.error_outline, color: Colors.redAccent, size: 16),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_errorMessage!, style: const TextStyle(color: Colors.redAccent, fontSize: 12, height: 1.4))),
                    GestureDetector(
                      onTap: () => setState(() => _errorMessage = null),
                      child: const Icon(Icons.close, color: Colors.redAccent, size: 16),
                    )
                  ],
                ),
              ),

            Row(
              children: [
                IconButton(
                  icon: Icon(
                    _isListening ? Icons.stop : Icons.mic,
                    color: _isListening ? Colors.redAccent : AppColors.primary,
                  ),
                  tooltip: _isListening ? 'Stop Listening' : 'Voice Input',
                  onPressed: _toggleListening,
                ),
                Expanded(
                  child: TextField(
                    controller: _promptController,
                    enabled: !_isGenerating,
                    autofocus: true,
                    minLines: 1,
                    maxLines: 5,
                    keyboardType: TextInputType.multiline,
                    style: TextStyle(color: AppColors.text, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: _isGenerating ? 'AI is generating changes...' : 'Ask AI to change styling, timing, animation...',
                      hintStyle: TextStyle(color: AppColors.textMuted, fontSize: 13),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide.none),
                      filled: true,
                      fillColor: AppColors.surfaceSoft,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: Gap.sm),
                IconButton(
                  style: IconButton.styleFrom(backgroundColor: AppColors.primary),
                  icon: _isGenerating
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.send, color: Colors.white, size: 18),
                  onPressed: _isGenerating ? null : _submitQuery,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ==========================================
// SECTION 6: WEBVIEW & REACT PREVIEW
// ==========================================
class RemotionPreviewView extends StatefulWidget {
  final String generatedReactCode;
  final int currentFrame;
  final String layerId;

  const RemotionPreviewView({required this.generatedReactCode, required this.currentFrame, required this.layerId, super.key});

  @override
  State<RemotionPreviewView> createState() => _RemotionPreviewViewState();
}

class _RemotionPreviewViewState extends State<RemotionPreviewView> {
  late WebViewController _controller;
  bool _isLoading = true;

  @override
  void didUpdateWidget(RemotionPreviewView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.generatedReactCode != widget.generatedReactCode) {
      _injectCode();
    } else if (oldWidget.currentFrame != widget.currentFrame && !_isLoading) {
      _controller.runJavaScript("window.updateFrame(${widget.currentFrame});");
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..setOnConsoleMessage((message) {})
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            _injectCode();
            setState(() => _isLoading = false);
          },
        ),
      )
      ..loadFlutterAsset('assets/remotion/preview.html');
    globalTestWebViewController = _controller;
    Future.delayed(const Duration(seconds: 1), _finalizeLoading);
  }

  void _finalizeLoading() {
    if (!mounted) return; // 🔑 FIX: Prevents setState crash if test ends before 1 second
    if (_isLoading) {
      _injectCode();
      setState(() => _isLoading = false);
    }
  }

  static final RegExp _importRegex = RegExp(r"from\s+['""]\.\/templates\/([^'""]+)['""]");

  Future<void> _injectCode() async {
    final matches = _importRegex.allMatches(widget.generatedReactCode);
    final usedTypes = matches.map((m) => m.group(1)!).toSet();

    Map<String, String> preloadedTemplates = {};
    for (final type in usedTypes) {
      final path = 'lib/templates/$type.tsx';
      try {
        preloadedTemplates['./templates/$type'] = await rootBundle.loadString(path);
      } catch (_) {}
    }

    try {
      final preloadedJson = jsonEncode(preloadedTemplates);
      await _controller.runJavaScript("window.__PRELOADED_TEMPLATES__ = $preloadedJson;");
    } catch (_) {}

    try {
      final escaped = widget.generatedReactCode
          .replaceAll('\\', '\\\\')
          .replaceAll("'", "\\'")
          .replaceAll('\n', '\\n')
          .replaceAll('\r', '')
          .replaceAll(r'$', r'\$');

      await _controller.runJavaScript(
          "window.__IS_FLUTTER_PREVIEW = true; "
              "window.__PREVIEW_LAYER_ID = '${widget.layerId}'; "
              "window.renderGeneratedCode('$escaped');"
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        WebViewWidget(controller: _controller),
        if (_isLoading) const Center(child: CircularProgressIndicator()),
      ],
    );
  }
}

// ==========================================
// SECTION 7: EDITORS & DIALOGS
// ==========================================
class MediaPreviewEditor extends StatelessWidget {
  final CompositionLayer layer;
  final Function(CompositionLayer) onSave;

  const MediaPreviewEditor({required this.layer, required this.onSave, super.key});

  @override
  Widget build(BuildContext context) {
    if (layer.kind == LayerKind.image) {
      return ImageEditorScreen(
        file: File(layer.content),
        layer: layer,
        onSave: (path) {
          layer.content = path;
          onSave(layer);
        },
      );
    } else if (layer.kind == LayerKind.video || layer.kind == LayerKind.audio) {
      return ProMediaEditorScreen(
        file: File(layer.content),
        layer: layer,
        onSave: (path) {
          layer.content = path;
          onSave(layer);
        },
      );
    }
    return const SizedBox.shrink();
  }
}

class ImageEditorScreen extends StatefulWidget {
  final File file;
  final CompositionLayer layer;
  final Function(String) onSave;

  const ImageEditorScreen({required this.file, required this.layer, required this.onSave, super.key});

  @override
  State<ImageEditorScreen> createState() => _ImageEditorScreenState();
}

class _ImageEditorScreenState extends State<ImageEditorScreen> {
  bool _isInitialized = false;
  bool _isCropping = true;
  double _aspectRatio = 1.0;
  Offset _minCrop = const Offset(0, 0);
  Offset _maxCrop = const Offset(1, 1);

  @override
  void initState() {
    super.initState();
    _minCrop = widget.layer.style.minCrop;
    _maxCrop = widget.layer.style.maxCrop;
    _initImage();
  }

  Future<void> _initImage() async {
    final isAsset = widget.file.path.startsWith('assets/');
    final provider = isAsset ? AssetImage(widget.file.path) : FileImage(widget.file) as ImageProvider;

    provider.resolve(const ImageConfiguration()).addListener(
      ImageStreamListener(
              (info, _) {
            if (mounted) {
              setState(() {
                _aspectRatio = info.image.width / info.image.height;
                _isInitialized = true;
              });
            }
          },
          // 🔑 FIX: Catch decoder errors inside the editor
          onError: (dynamic exception, StackTrace? stackTrace) {
            if (mounted) {
              setState(() {
                _aspectRatio = 1.0;
                _isInitialized = true;
              });
            }
          }
      ),
    );
  }
  

  void _updateCrop(int corner, Offset delta, Size size) {
    final dx = delta.dx / size.width;
    final dy = delta.dy / size.height;

    setState(() {
      if (corner == 0) {
        _minCrop = Offset((_minCrop.dx + dx).clamp(0.0, _maxCrop.dx - 0.1), (_minCrop.dy + dy).clamp(0.0, _maxCrop.dy - 0.1));
      } else if (corner == 1) {
        _maxCrop = Offset((_maxCrop.dx + dx).clamp(_minCrop.dx + 0.1, 1.0), _maxCrop.dy);
        _minCrop = Offset(_minCrop.dx, (_minCrop.dy + dy).clamp(0.0, _maxCrop.dy - 0.1));
      } else if (corner == 2) {
        _minCrop = Offset((_minCrop.dx + dx).clamp(0.0, _maxCrop.dx - 0.1), _minCrop.dy);
        _maxCrop = Offset(_maxCrop.dx, (_maxCrop.dy + dy).clamp(_minCrop.dy + 0.1, 1.0));
      } else if (corner == 3) {
        _maxCrop = Offset((_maxCrop.dx + dx).clamp(_minCrop.dx + 0.1, 1.0), (_maxCrop.dy + dy).clamp(_minCrop.dy + 0.1, 1.0));
      }
    });
  }

  Widget _buildCropHandle(int corner, double x, double y, double w, double h) {
    return Positioned(
      left: x - 30, top: y - 30,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) {},
        onPanUpdate: (d) => _updateCrop(corner, d.delta, Size(w, h)),
        child: Container(
          width: 60, height: 60,
          color: Colors.transparent,
          alignment: Alignment.center,
          child: Container(
            width: 20, height: 20,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 4)],
            ),
          ),
        ),
      ),
    );
  }

  void _saveEdits() {
    widget.layer.style.minCrop = _minCrop;
    widget.layer.style.maxCrop = _maxCrop;
    widget.onSave(widget.file.path);
    Navigator.pop(context, widget.file.path);
  }

  @override
  Widget build(BuildContext context) {
    if (!_isInitialized) {
      return Scaffold(backgroundColor: AppColors.background, body: Center(child: CircularProgressIndicator(color: AppColors.primary)));
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text('Edit Photo', style: TextStyle(color: AppColors.text, fontSize: 20)),
        leading: IconButton(icon: Icon(Icons.close, color: AppColors.text), onPressed: () => Navigator.pop(context)),
        actions: [
          IconButton(
            icon: Icon(_isCropping ? Icons.crop_free : Icons.crop, color: _isCropping ? AppColors.primary : AppColors.text),
            onPressed: () => setState(() => _isCropping = !_isCropping),
          ),
          IconButton(icon: Icon(Icons.check, color: AppColors.text), onPressed: _saveEdits),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final h = constraints.maxHeight;
              final isAsset = widget.file.path.startsWith('assets/');

              // 🔑 FIX: 32px math padding guarantees the Stack captures all edge gestures
              const pad = 32.0;
              final availW = w - pad * 2;
              final availH = h - pad * 2;

              double actualW = availW;
              double actualH = availW / _aspectRatio;
              if (actualH > availH) {
                actualH = availH;
                actualW = availH * _aspectRatio;
              }

              final offsetX = pad + (availW - actualW) / 2;
              final offsetY = pad + (availH - actualH) / 2;

              return SizedBox(
                width: w,
                height: h,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: offsetX, top: offsetY, width: actualW, height: actualH,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(Radii.md),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            isAsset ? Image.asset(widget.file.path, fit: BoxFit.fill) : Image.file(widget.file, fit: BoxFit.fill),
                            if (_isCropping) ...[
                              Positioned(top: 0, left: 0, right: 0, height: _minCrop.dy * actualH, child: Container(color: Colors.black54)),
                              Positioned(bottom: 0, left: 0, right: 0, height: (1 - _maxCrop.dy) * actualH, child: Container(color: Colors.black54)),
                              Positioned(top: _minCrop.dy * actualH, bottom: (1 - _maxCrop.dy) * actualH, left: 0, width: _minCrop.dx * actualW, child: Container(color: Colors.black54)),
                              Positioned(top: _minCrop.dy * actualH, bottom: (1 - _maxCrop.dy) * actualH, right: 0, width: (1 - _maxCrop.dx) * actualW, child: Container(color: Colors.black54)),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (_isCropping) ...[
                      Positioned(
                        left: offsetX + _minCrop.dx * actualW, top: offsetY + _minCrop.dy * actualH,
                        width: actualW * (_maxCrop.dx - _minCrop.dx), height: actualH * (_maxCrop.dy - _minCrop.dy),
                        child: IgnorePointer(child: Container(decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 2)))),
                      ),
                      _buildCropHandle(0, offsetX + _minCrop.dx * actualW, offsetY + _minCrop.dy * actualH, actualW, actualH),
                      _buildCropHandle(1, offsetX + _maxCrop.dx * actualW, offsetY + _minCrop.dy * actualH, actualW, actualH),
                      _buildCropHandle(2, offsetX + _minCrop.dx * actualW, offsetY + _maxCrop.dy * actualH, actualW, actualH),
                      _buildCropHandle(3, offsetX + _maxCrop.dx * actualW, offsetY + _maxCrop.dy * actualH, actualW, actualH),
                    ],
                  ],
                ),
              );
            }
        ),
      ),
    );
  }
}

class ProMediaEditorScreen extends StatefulWidget {
  final File file;
  final CompositionLayer layer;
  final Function(String) onSave;

  const ProMediaEditorScreen({required this.file, required this.layer, required this.onSave, super.key});

  @override
  State<ProMediaEditorScreen> createState() => _ProMediaEditorScreenState();
}

class _ProMediaEditorScreenState extends State<ProMediaEditorScreen> {
  VideoPlayerController? _videoController;
  bool _isInitialized = false;
  bool _isExporting = false;
  bool _isCropping = false;

  double _totalDurationMs = 1.0;
  double _startMs = 0.0;
  double _endMs = 1.0;
  double _currentPositionMs = 0.0;
  bool _isDraggingPlayhead = false;

  Offset _minCrop = const Offset(0, 0);
  Offset _maxCrop = const Offset(1, 1);

  WaveformData? _waveform;
  List<Uint8List> _thumbnails = [];

  @override
  void initState() {
    super.initState();
    _initMedia();
  }

  Future<void> _initMedia() async {
    _videoController = VideoPlayerController.file(widget.file);
    await _videoController!.initialize();

    _totalDurationMs = _videoController!.value.duration.inMilliseconds.toDouble();
    _startMs = widget.layer.style.startTrimMs.toDouble().clamp(0.0, _totalDurationMs);
    _endMs = widget.layer.style.endTrimMs > 0 ? widget.layer.style.endTrimMs.toDouble().clamp(_startMs + 100, _totalDurationMs) : _totalDurationMs;

    _minCrop = widget.layer.style.minCrop;
    _maxCrop = widget.layer.style.maxCrop;

    _currentPositionMs = _startMs;
    await _videoController!.seekTo(Duration(milliseconds: _startMs.toInt()));

    if (mounted) setState(() => _isInitialized = true);

    _videoController!.addListener(_videoListener);

    final editorVideo = EditorVideo.file(widget.file);
    if (widget.layer.kind == LayerKind.audio) {
      try {
        final waveformData = await ProVideoEditor.instance.getWaveform(WaveformConfigs(video: editorVideo, resolution: WaveformResolution.medium));
        if (mounted) setState(() => _waveform = waveformData);
      } catch (_) {}
    } else if (widget.layer.kind == LayerKind.video) {
      try {
        final stepMs = _totalDurationMs / 7;
        final timestamps = List.generate(7, (i) => Duration(milliseconds: (i * stepMs).round()));
        final thumbs = await ProVideoEditor.instance.getThumbnails(ThumbnailConfigs(video: editorVideo, timestamps: timestamps, outputSize: const Size(120, 120), boxFit: ThumbnailBoxFit.cover));
        if (mounted) setState(() => _thumbnails = thumbs);
      } catch (_) {}
    }
  }

  void _videoListener() {
    if (_videoController == null || !_isInitialized) return;
    final pos = _videoController!.value.position.inMilliseconds.toDouble();

    if (_videoController!.value.isPlaying && pos >= _endMs) {
      _videoController!.pause();
      _videoController!.seekTo(Duration(milliseconds: _startMs.toInt()));
    }

    if (mounted && !_isDraggingPlayhead) {
      setState(() => _currentPositionMs = pos);
    }
  }

  Future<void> _togglePlay() async {
    if (_videoController == null || !_isInitialized) return;
    if (_videoController!.value.isPlaying) {
      _videoController!.pause();
    } else {
      final pos = _videoController!.value.position.inMilliseconds;
      if (pos >= _endMs.toInt() - 50 || pos < _startMs.toInt()) {
        await _videoController!.seekTo(Duration(milliseconds: _startMs.toInt()));
      }
      _videoController!.play();
    }
    setState(() {});
  }

  void _handleScrub(double dx, double trackWidth) {
    final percent = (dx / trackWidth).clamp(0.0, 1.0);
    final targetMs = (percent * _totalDurationMs).clamp(_startMs, _endMs);
    setState(() => _currentPositionMs = targetMs);
    _videoController?.seekTo(Duration(milliseconds: targetMs.toInt()));
  }

  void _updateCrop(int corner, Offset delta, Size size) {
    final dx = delta.dx / size.width;
    final dy = delta.dy / size.height;

    setState(() {
      if (corner == 0) {
        _minCrop = Offset((_minCrop.dx + dx).clamp(0.0, _maxCrop.dx - 0.1), (_minCrop.dy + dy).clamp(0.0, _maxCrop.dy - 0.1));
      } else if (corner == 1) {
        _maxCrop = Offset((_maxCrop.dx + dx).clamp(_minCrop.dx + 0.1, 1.0), _maxCrop.dy);
        _minCrop = Offset(_minCrop.dx, (_minCrop.dy + dy).clamp(0.0, _maxCrop.dy - 0.1));
      } else if (corner == 2) {
        _minCrop = Offset((_minCrop.dx + dx).clamp(0.0, _maxCrop.dx - 0.1), _minCrop.dy);
        _maxCrop = Offset(_maxCrop.dx, (_maxCrop.dy + dy).clamp(_minCrop.dy + 0.1, 1.0));
      } else if (corner == 3) {
        _maxCrop = Offset((_maxCrop.dx + dx).clamp(_minCrop.dx + 0.1, 1.0), (_maxCrop.dy + dy).clamp(_minCrop.dy + 0.1, 1.0));
      }
    });
  }

  Widget _buildCropHandle(int corner, double x, double y, double w, double h) {
    return Positioned(
      left: x - 30, top: y - 30,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) {},
        onPanUpdate: (d) => _updateCrop(corner, d.delta, Size(w, h)),
        child: Container(
          width: 60, height: 60,
          color: Colors.transparent,
          alignment: Alignment.center,
          child: Container(width: 20, height: 20, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 4)])),
        ),
      ),
    );
  }

  Future<void> _saveEdits() async {
    setState(() => _isExporting = true);
    widget.layer.style.startTrimMs = _startMs.toInt();
    widget.layer.style.endTrimMs = _endMs.toInt();
    widget.layer.style.minCrop = _minCrop;
    widget.layer.style.maxCrop = _maxCrop;

    widget.onSave(widget.file.path);
    if (mounted) Navigator.pop(context, widget.file.path);
  }

  @override
  void dispose() {
    _videoController?.removeListener(_videoListener);
    _videoController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isInitialized) return Scaffold(backgroundColor: AppColors.background, body: Center(child: CircularProgressIndicator(color: AppColors.primary)));
    final isAudio = widget.layer.kind == LayerKind.audio;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text(isAudio ? 'Edit Audio' : 'Edit Video', style: TextStyle(color: AppColors.text, fontSize: 20)),
        leading: IconButton(icon: Icon(Icons.close, color: AppColors.text), onPressed: () => Navigator.pop(context)),
        actions: [
          if (!isAudio)
            IconButton(
              icon: Icon(_isCropping ? Icons.crop_free : Icons.crop, color: _isCropping ? AppColors.primary : AppColors.text),
              onPressed: () {
                setState(() {
                  _isCropping = !_isCropping;
                  if (_isCropping && _videoController?.value.isPlaying == true) _videoController?.pause();
                });
              },
            ),
          if (_isExporting)
            Padding(padding: EdgeInsets.all(16.0), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.text)))
          else
            IconButton(icon: Icon(Icons.check, color: AppColors.text), onPressed: _saveEdits),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Gap.md),
          child: Column(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: _isCropping ? null : _togglePlay,
                  child: LayoutBuilder(
                      builder: (context, constraints) {
                        final w = constraints.maxWidth;
                        final h = constraints.maxHeight;

                        if (isAudio) {
                          return Container(
                            width: w,
                            decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(Radii.md)),
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.audiotrack, size: 64, color: AppColors.primary), SizedBox(height: Gap.md), Text('Audio Track', style: TextStyle(color: AppColors.textMuted))]),
                          );
                        }

                        // 🔑 FIX: 32px math padding guarantees the Stack captures all edge gestures
                        const pad = 32.0;
                        final availW = w - pad * 2;
                        final availH = h - pad * 2;

                        double actualW = availW;
                        double actualH = availW / _videoController!.value.aspectRatio;
                        if (actualH > availH) {
                          actualH = availH;
                          actualW = availH * _videoController!.value.aspectRatio;
                        }

                        final offsetX = pad + (availW - actualW) / 2;
                        final offsetY = pad + (availH - actualH) / 2;

                        return SizedBox(
                          width: w, height: h,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                left: offsetX, top: offsetY, width: actualW, height: actualH,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(Radii.md),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      VideoPlayer(_videoController!),
                                      if (_isCropping) ...[
                                        Positioned(top: 0, left: 0, right: 0, height: _minCrop.dy * actualH, child: Container(color: Colors.black54)),
                                        Positioned(bottom: 0, left: 0, right: 0, height: (1 - _maxCrop.dy) * actualH, child: Container(color: Colors.black54)),
                                        Positioned(top: _minCrop.dy * actualH, bottom: (1 - _maxCrop.dy) * actualH, left: 0, width: _minCrop.dx * actualW, child: Container(color: Colors.black54)),
                                        Positioned(top: _minCrop.dy * actualH, bottom: (1 - _maxCrop.dy) * actualH, right: 0, width: (1 - _maxCrop.dx) * actualW, child: Container(color: Colors.black54)),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                              if (_isCropping) ...[
                                Positioned(
                                  left: offsetX + _minCrop.dx * actualW, top: offsetY + _minCrop.dy * actualH,
                                  width: actualW * (_maxCrop.dx - _minCrop.dx), height: actualH * (_maxCrop.dy - _minCrop.dy),
                                  child: IgnorePointer(child: Container(decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 2)))),
                                ),
                                _buildCropHandle(0, offsetX + _minCrop.dx * actualW, offsetY + _minCrop.dy * actualH, actualW, actualH),
                                _buildCropHandle(1, offsetX + _maxCrop.dx * actualW, offsetY + _minCrop.dy * actualH, actualW, actualH),
                                _buildCropHandle(2, offsetX + _minCrop.dx * actualW, offsetY + _maxCrop.dy * actualH, actualW, actualH),
                                _buildCropHandle(3, offsetX + _maxCrop.dx * actualW, offsetY + _maxCrop.dy * actualH, actualW, actualH),
                              ],
                              if (!_isCropping && !_videoController!.value.isPlaying)
                                const Center(child: Icon(Icons.play_circle_fill, size: 64, color: Colors.white70)),
                            ],
                          ),
                        );
                      }
                  ),
                ),
              ),
              const SizedBox(height: Gap.lg),
              LayoutBuilder(
                builder: (context, constraints) {
                  final trackWidth = constraints.maxWidth;
                  final playheadPos = _totalDurationMs > 0 ? (_currentPositionMs / _totalDurationMs) * trackWidth : 0.0;
                  final startDimWidth = _totalDurationMs > 0 ? (_startMs / _totalDurationMs) * trackWidth : 0.0;
                  final endDimPos = _totalDurationMs > 0 ? (_endMs / _totalDurationMs) * trackWidth : trackWidth;

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) => _handleScrub(details.localPosition.dx, trackWidth),
                    onHorizontalDragStart: (details) {
                      _isDraggingPlayhead = true;
                      _videoController?.pause();
                      _handleScrub(details.localPosition.dx, trackWidth);
                    },
                    onHorizontalDragUpdate: (details) => _handleScrub(details.localPosition.dx, trackWidth),
                    onHorizontalDragEnd: (details) => setState(() => _isDraggingPlayhead = false),
                    child: Stack(
                      children: [
                        Container(
                          height: 60, width: double.infinity,
                          decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(Radii.sm)),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(Radii.sm),
                            child: isAudio
                                ? (_waveform != null ? AudioWaveform(waveform: _waveform!, style: WaveformStyle(height: 60, waveColor: AppColors.primary, backgroundColor: Colors.transparent)) : Center(child: Icon(Icons.graphic_eq, color: AppColors.textMuted)))
                                : (_thumbnails.isNotEmpty ? Row(children: _thumbnails.map((t) => Expanded(child: Image.memory(t, fit: BoxFit.cover, height: 60))).toList()) : Container(color: AppColors.surface)),
                          ),
                        ),
                        Positioned(left: 0, width: startDimWidth, top: 0, bottom: 0, child: Container(color: Colors.black.withValues(alpha: 0.6))),
                        Positioned(left: endDimPos, right: 0, top: 0, bottom: 0, child: Container(color: Colors.black.withValues(alpha: 0.6))),
                        Positioned(left: playheadPos.clamp(0.0, trackWidth - 3.0), top: 0, bottom: 0, child: Container(width: 3, decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 4)]))),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: Gap.sm),
              RangeSlider(
                values: RangeValues(_startMs, _endMs),
                min: 0.0, max: _totalDurationMs, activeColor: AppColors.primary, inactiveColor: AppColors.border,
                onChanged: (RangeValues values) {
                  setState(() {
                    _startMs = values.start;
                    _endMs = values.end;
                    if (_currentPositionMs < _startMs) _currentPositionMs = _startMs;
                    if (_currentPositionMs > _endMs) _currentPositionMs = _endMs;
                  });
                  _videoController?.seekTo(Duration(milliseconds: _currentPositionMs.toInt()));
                },
              ),
              Text('Trim: ${(_startMs / 1000).toStringAsFixed(2)}s - ${(_endMs / 1000).toStringAsFixed(2)}s (${((_endMs - _startMs) / 1000).toStringAsFixed(2)}s)', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
              const SizedBox(height: Gap.md),
            ],
          ),
        ),
      ),
    );
  }
}

class MediaPickerDialog extends StatefulWidget {
  final LayerKind layerKind;
  final String? initialTtsText;
  final String initialOrigin;
  final String initialQuery;
  final String initialTtsPresetId;
  final String? initialFilePath;
  final String? initialSourceUrl; // 🔑 Used to pass the unbaked raw audio path
  const MediaPickerDialog({required this.layerKind, this.initialTtsText, this.initialOrigin = 'local', this.initialQuery = '', this.initialTtsPresetId = 'standard', this.initialFilePath, this.initialSourceUrl, super.key});

  @override
  State<MediaPickerDialog> createState() => _MediaPickerDialogState();
}

class _MediaPickerDialogState extends State<MediaPickerDialog> with SingleTickerProviderStateMixin, PauseWhenCovered {
  @override
  void pauseWhenCovered() {
    // Song / video previews and the voice preview stop when another window opens on top.
    if (_previewPlayerController?.value.isPlaying == true) { _previewPlayerController?.pause(); if (mounted) setState(() {}); }
    if (_ttsPlayerController?.value.isPlaying == true) { _ttsPlayerController?.pause(); if (mounted) setState(() {}); }
  }

  late TabController _tabController;
  List<File> _localMedia = [];
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  bool _isSearching = false;
  List<dynamic> _searchResults = [];

  // 🔑 NEW: Youtube Search State Variables
  bool _isYoutubeSearching = false;
  List<dynamic> _youtubeResults = [];

  final FlutterTts _flutterTts = FlutterTts();
  final TextEditingController _ttsController = TextEditingController();
  String? _generatedFilePath;
  bool _isTtsGenerating = false;
  VideoPlayerController? _ttsPlayerController;
  String _lastSynthesizedText = '';
  String _selectedVoicePreset = 'standard';
  bool _useAiVoice = false;

  // 🔑 NEW: Track speed and generation tokens
  double _playbackSpeed = 1.0;
  int _generationToken = 0;

  VideoPlayerController? _previewPlayerController;
  String? _playingPreviewUrl;

  //KLIPY KEY: eHOETriZlpnaxpSY75TqUTCS4GJjon45LHoI4agae5qSFFQh8ecLk11AOdsTsmxa

  // 🔑 NEW: KLIPY State and Methods
  bool _isKlipySearching = false;
  List<dynamic> _klipyGifs = [];
  List<dynamic> _klipyEmojis = [];

  Future<void> _performKlipySearch(String query) async {
    if (query.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _isKlipySearching = true);

    try {
      final encodedQuery = Uri.encodeComponent(query.trim());

      // ⚠️ IMPORTANT: Get your free API key from https://klipy.com/developers
      // Either run your app with: flutter run --dart-define=KLIPY_API_KEY=your_key_here
      // OR directly paste your key below replacing 'YOUR_KLIPY_API_KEY'
      const apiKey = String.fromEnvironment('KLIPY_API_KEY', defaultValue: 'eHOETriZlpnaxpSY75TqUTCS4GJjon45LHoI4agae5qSFFQh8ecLk11AOdsTsmxa');

      final gifRes = await http.get(Uri.parse('https://api.klipy.com/api/v1/$apiKey/gifs/search?q=$encodedQuery'));
      final emojiRes = await http.get(Uri.parse('https://api.klipy.com/api/v1/$apiKey/stickers/search?q=$encodedQuery'));

      setState(() {
        // 🔑 FIX: Klipy nests the actual results inside a double "data" object: json['data']['data']
        if (gifRes.statusCode == 200) {
          final parsed = json.decode(gifRes.body);
          _klipyGifs = parsed['data']?['data'] ?? [];
        } else {
          _klipyGifs = [];
          debugPrint('Klipy GIF Error: ${gifRes.statusCode} - ${gifRes.body}');
        }

        if (emojiRes.statusCode == 200) {
          final parsed = json.decode(emojiRes.body);
          _klipyEmojis = parsed['data']?['data'] ?? [];
        } else {
          _klipyEmojis = [];
          debugPrint('Klipy Sticker Error: ${emojiRes.statusCode} - ${emojiRes.body}');
        }
      });
    } catch (e) {
      debugPrint('Klipy search error: $e');
    } finally {
      if (mounted) setState(() => _isKlipySearching = false);
    }
  }

  String _extractKlipyUrl(dynamic item) {
    if (item == null) return '';

    try {
      // 1. Try standard Klipy structure
      if (item['files'] != null && item['files'] is Map) {
        final Map files = item['files'];
        if (files['original'] != null) return files['original']['url']?.toString() ?? '';
        if (files['small'] != null) return files['small']['url']?.toString() ?? '';
        if (files.values.isNotEmpty) return files.values.first['url']?.toString() ?? '';
      }
      // 2. Try Tenor-fallback structure
      if (item['media_formats'] != null && item['media_formats']['gif'] != null) {
        return item['media_formats']['gif']['url']?.toString() ?? '';
      }
    } catch (e) {
      debugPrint("Extract URL error: $e");
    }

    // 🔑 THE BULLETPROOF FALLBACK: Regex extract the first image/gif URL found anywhere in the JSON object!
    // This guarantees we never return an empty string if Klipy changes their nested object structure again.
    final stringified = jsonEncode(item);
    final match = RegExp(r'"(https?:\/\/[^"]+\.(?:gif|png|webp|jpg))"').firstMatch(stringified);
    if (match != null) return match.group(1) ?? '';

    // Secondary fallback for URLs without standard extensions
    final anyUrlMatch = RegExp(r'"(https?:\/\/[^"]+klipy[^"]+)"').firstMatch(stringified);
    if (anyUrlMatch != null) return anyUrlMatch.group(1) ?? '';

    return '';
  }


  Widget _buildKlipySearchTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(Gap.md),
          child: Column(
            children: [
              TextField(controller: _searchController, decoration: _inputDecor('Search Stickers & Emojis...'), onSubmitted: _performKlipySearch),
              const SizedBox(height: Gap.md),
              SizedBox(child: OutlinedButton(style: _btnStyle, onPressed: () => _performKlipySearch(_searchController.text), child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text('Search')))),
            ],
          ),
        ),
        Expanded(
          child: _isKlipySearching
              ? const Center(child: CircularProgressIndicator())
              : CustomScrollView(
            slivers: [
              if (_klipyGifs.isNotEmpty) ...[
                const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(Gap.md), child: Text('GIFs', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)))),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: Gap.md),
                  sliver: SliverGrid(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: Gap.sm, mainAxisSpacing: Gap.sm),
                    delegate: SliverChildBuilderDelegate((ctx, i) {
                      final url = _extractKlipyUrl(_klipyGifs[i]);

                      // 🔑 FIX: Safety check to prevent the file:/// ArgumentError crash
                      if (url.isEmpty) return const SizedBox.shrink();

                      return InkWell(
                        onTap: () => Navigator.pop(context, {'path': url, 'origin': 'stock', 'query': _searchController.text}),
                        child: Container(decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(Radii.sm)), child: ClipRRect(borderRadius: BorderRadius.circular(Radii.sm), child: Image.network(url, fit: BoxFit.cover))),
                      );
                    }, childCount: _klipyGifs.length),
                  ),
                ),
              ],
              if (_klipyEmojis.isNotEmpty) ...[
                const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(Gap.md), child: Text('Emojis', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)))),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: Gap.md),
                  sliver: SliverGrid(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, crossAxisSpacing: Gap.sm, mainAxisSpacing: Gap.sm),
                    delegate: SliverChildBuilderDelegate((ctx, i) {
                      final url = _extractKlipyUrl(_klipyEmojis[i]);

                      // 🔑 FIX: Safety check to prevent the file:/// ArgumentError crash
                      if (url.isEmpty) return const SizedBox.shrink();

                      return InkWell(
                        onTap: () => Navigator.pop(context, {'path': url, 'origin': 'stock', 'query': _searchController.text}),
                        child: Container(decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(Radii.sm)), child: ClipRRect(borderRadius: BorderRadius.circular(Radii.sm), child: Image.network(url, fit: BoxFit.contain))),
                      );
                    }, childCount: _klipyEmojis.length),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // 🔑 NEW: Youtube Search Function
  Future<void> _performYoutubeSearch(String query) async {
    if (query.trim().isEmpty) return;
    FocusScope.of(context).unfocus();

    // If it's a direct URL, bypass search and return it immediately for download
    if (query.contains('youtube.com/') || query.contains('youtu.be/')) {
      Navigator.pop(context, {'path': query.trim(), 'origin': 'youtube', 'query': query.trim()});
      return;
    }

    setState(() => _isYoutubeSearching = true);
    try {
      final yt = YoutubeExplode();
      final searchList = await yt.search.search(query); // Natively searches YouTube!
      if (mounted) {
        setState(() {
          _youtubeResults = searchList.toList();
        });
      }
      yt.close();
    } catch (e) {
      debugPrint("YouTube search failed: $e");
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Search failed: $e', style: const TextStyle(color: Colors.white)), backgroundColor: AppColors.warning));
    } finally {
      if (mounted) setState(() => _isYoutubeSearching = false);
    }
  }


  Future<void> _togglePreview(String url) async {
    if (_playingPreviewUrl == url && _previewPlayerController != null) {
      if (_previewPlayerController!.value.isPlaying) {
        _previewPlayerController!.pause();
      } else {
        _previewPlayerController!.play();
      }
      setState(() {});
      return;
    }
    _previewPlayerController?.pause();
    _previewPlayerController?.dispose();
    setState(() => _playingPreviewUrl = url);

    _previewPlayerController = VideoPlayerController.networkUrl(Uri.parse(url));
    await _previewPlayerController!.initialize();
    _previewPlayerController!.addListener(() { if (mounted) setState(() {}); });
    _previewPlayerController!.play();
    setState(() {});
  }


  @override
  void dispose() {
    _flutterTts.stop(); // 🔑 RESTORED
    _ttsController.dispose();
    _ttsPlayerController?.dispose();
    _previewPlayerController?.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final minutes = twoDigits(d.inMinutes.remainder(60));
    final seconds = twoDigits(d.inSeconds.remainder(60));
    return "$minutes:$seconds";
  }

  Future<void> _handlePlayPause() async {
    final currentText = _ttsController.text.trim();
    if (currentText.isEmpty) return;

    if (_ttsPlayerController != null && currentText == _lastSynthesizedText) {
      if (_ttsPlayerController!.value.isPlaying) {
        _ttsPlayerController!.pause();
      } else {
        if (_ttsPlayerController!.value.position >= _ttsPlayerController!.value.duration) {
          await _ttsPlayerController!.seekTo(Duration.zero);
        }
        _ttsPlayerController!.play();
      }
      setState(() {});
      return;
    }

    await _generateSpeech();

    if (_generatedFilePath != null) {
      _lastSynthesizedText = currentText;
      _ttsPlayerController?.dispose();
      _ttsPlayerController = VideoPlayerController.file(File(_generatedFilePath!));
      await _ttsPlayerController!.initialize();
      _ttsPlayerController!.addListener(() { if (mounted) setState(() {}); });
      _ttsPlayerController!.play();
      setState(() {});
    }
  }

  void _cancelTts() {
    _flutterTts.stop();
    _ttsPlayerController?.pause();
    _ttsPlayerController?.seekTo(Duration.zero);

    // 🔑 FIX: Actually delete the file to save device storage
    if (_generatedFilePath != null) {
      try { File(_generatedFilePath!).deleteSync(); } catch (_) {}
    }

    setState(() {
      _generatedFilePath = null;
      _lastSynthesizedText = '';
      _isTtsGenerating = false;
      _generationToken++; // 🔑 Instantly aborts any background AI generations!
    });
  }

  ButtonStyle get _btnStyle => ElevatedButton.styleFrom(padding: EdgeInsets.zero, minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.pill)));

  InputDecoration _inputDecor(String label) => InputDecoration(labelText: label, border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide.none));

  @override
  void initState() {
    super.initState();
    final bool showYoutube = widget.layerKind == LayerKind.video || widget.layerKind == LayerKind.audio;

    int startingTab = 0;
    if (widget.initialOrigin == 'youtube' && showYoutube) {
      startingTab = 1;
      _urlController.text = widget.initialQuery;
    } else if (widget.initialOrigin == 'stock') {
      // 🔑 FIX: Shift index back by 1 if YouTube tab is hidden
      startingTab = showYoutube ? 2 : 1;
      _searchController.text = widget.initialQuery;
    } else if (widget.initialOrigin == 'speech' && widget.layerKind == LayerKind.audio) {
      startingTab = 3;
    }

    _ttsController.text = widget.initialTtsText ?? '';
    _selectedVoicePreset = widget.initialTtsPresetId;

    if (widget.initialOrigin == 'speech') {
      // Loads the safe unbaked 1.0x file (or falls back to whatever was saved)
      final unbaked = widget.initialSourceUrl ?? widget.initialFilePath;
      if (unbaked != null && unbaked.isNotEmpty) {
        final file = File(unbaked);
        if (file.existsSync()) {
          _generatedFilePath = unbaked;
          _lastSynthesizedText = _ttsController.text;
          _playbackSpeed = double.tryParse(widget.initialQuery) ?? 1.0;

          if (unbaked.contains('gemini_tts') || _selectedVoicePreset != 'standard') {
            _useAiVoice = true;
          }

          _ttsPlayerController = VideoPlayerController.file(file)
            ..initialize().then((_) {
              if (mounted) {
                _ttsPlayerController!.setPlaybackSpeed(_playbackSpeed);
                _ttsPlayerController!.addListener(() { if (mounted) setState(() {}); });
                setState(() {});
              }
            });
        }
      }
    }

    // 🔑 FIX: Dynamic tab length (Audio: 4, Video: 3, Image: 2)
    final int tabLength = widget.layerKind == LayerKind.sticker ? 1 : (widget.layerKind == LayerKind.audio ? 4 : (showYoutube ? 3 : 2));
    if (widget.layerKind == LayerKind.sticker) startingTab = 0;

    _tabController = TabController(length: tabLength, vsync: this, initialIndex: startingTab);

    _loadLocalMedia();
  }

  bool _isExtracting = false;

  Future<void> _handleFileSelection(String path) async {
    if (widget.layerKind == LayerKind.audio) {
      final lowerPath = path.toLowerCase();
      // 🔑 If they pick a video for an audio layer, extract the sound natively!
      if (lowerPath.endsWith('.mp4') || lowerPath.endsWith('.mov') || lowerPath.endsWith('.avi') || lowerPath.endsWith('.mkv')) {
        setState(() => _isExtracting = true);
        try {
          final tempDir = await getTemporaryDirectory();
          final outPath = '${tempDir.path}/extracted_audio_${DateTime.now().millisecondsSinceEpoch}.m4a';
          
          // Re-encode to standard AAC to ensure maximum compatibility in the React/Remotion web player
          final session = await FFmpegKit.execute("-y -i '$path' -vn -c:a aac -b:a 128k '$outPath'");
          final returnCode = await session.getReturnCode();
          
          if (returnCode?.isValueSuccess() == true) {
            if (mounted) Navigator.pop(context, {'path': outPath, 'origin': 'local', 'query': ''});
            return;
          } else {
            final logs = await session.getLogsAsString();
            throw Exception(logs);
          }
        } catch (e) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Audio extraction failed: $e', style: const TextStyle(color: Colors.white)), backgroundColor: AppColors.warning));
          return; // Don't pop if extraction failed
        } finally {
          if (mounted) setState(() => _isExtracting = false);
        }
      }
    }
    
    // Normal pass-through for images, raw audio, and standard video layers
    if (mounted) Navigator.pop(context, {'path': path, 'origin': 'local', 'query': ''});
  }

  Future<void> _loadLocalMedia() async {
    final dir = await getAppMediaDirectory();
    if (await dir.exists()) {
      final allFiles = await dir.list().toList();
      setState(() {
        _localMedia = allFiles.whereType<File>().where((f) {
          final path = f.path.toLowerCase();
          if (widget.layerKind == LayerKind.video) return path.endsWith('.mp4');
          if (widget.layerKind == LayerKind.image) return path.endsWith('.jpg') || path.endsWith('.png') || path.endsWith('.jpeg') || path.endsWith('.webp') || path.endsWith('.gif');
          // 🔑 Allow video files to show up when picking audio!
          if (widget.layerKind == LayerKind.audio) return path.endsWith('.mp3') || path.endsWith('.m4a') || path.endsWith('.wav') || path.endsWith('.mp4') || path.endsWith('.mov') || path.endsWith('.mkv') || path.endsWith('.avi');
          return false;
        }).toList();
      });
    }
  }

  Future<void> _performStockSearch(String query) async {
    if (query.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _isSearching = true);
    try {
      final encodedQuery = Uri.encodeComponent(query.trim());
      String url = '';
      Map<String, String> headers = {};
      if (widget.layerKind == LayerKind.audio) {
        url = 'https://itunes.apple.com/search?term=$encodedQuery&media=music&entity=song&limit=30';
      } else {
        url = widget.layerKind == LayerKind.image ? 'https://api.pexels.com/v1/search?query=$encodedQuery&per_page=30' : 'https://api.pexels.com/videos/search?query=$encodedQuery&per_page=30';
        //headers = {'Authorization': 'IDGLuEISwOpr0pvQk9cvRzWtBlWxgWtLOWH5Rq0m8nQ61QjlYfQBfbhk'};
        headers = {'Authorization': const String.fromEnvironment('PEXELS_API_KEY', defaultValue: '')};
      }
      final response = await http.get(Uri.parse(url), headers: headers);
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        setState(() {
          if (widget.layerKind == LayerKind.audio) {
            _searchResults = data['results'] ?? [];
          } else {
            _searchResults = data['photos'] ?? data['videos'] ?? [];
          }
        });
      }
    } finally { setState(() => _isSearching = false); }
  }

  // 🔑 NEW: The Gemini API returns raw PCM bytes. This instantly wraps them in a playable .wav file header!
  Uint8List _buildWavHeader(Uint8List pcmBytes) {
    final channels = 1;
    final sampleRate = 24000;
    final byteRate = sampleRate * channels * 2; // 16-bit audio

    final header = ByteData(44);
    header.setUint32(0, 0x52494646, Endian.big); // "RIFF"
    header.setUint32(4, 36 + pcmBytes.length, Endian.little);
    header.setUint32(8, 0x57415645, Endian.big); // "WAVE"
    header.setUint32(12, 0x666D7420, Endian.big); // "fmt "
    header.setUint32(16, 16, Endian.little); // Subchunk1Size
    header.setUint16(20, 1, Endian.little); // AudioFormat
    header.setUint16(22, channels, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, byteRate, Endian.little);
    header.setUint16(32, channels * 2, Endian.little); // BlockAlign
    header.setUint16(34, 16, Endian.little); // BitsPerSample
    header.setUint32(36, 0x64617461, Endian.big); // "data"
    header.setUint32(40, pcmBytes.length, Endian.little);

    final builder = BytesBuilder();
    builder.add(header.buffer.asUint8List());
    builder.add(pcmBytes);
    return builder.toBytes();
  }

  Future<void> _generateSpeech() async {
    if (_ttsController.text.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    
    final currentToken = ++_generationToken; // 🔑 Track this specific request
    
    // 🔑 Reset speed to 1x for new audio generations
    setState(() { _isTtsGenerating = true; _playbackSpeed = 1.0; }); 

    try {
      final dir = await getAppMediaDirectory();
      if (!await dir.exists()) await dir.create(recursive: true);

      // ==========================================
      // BRANCH 1: PREMIUM GEMINI API VOICES
      // ==========================================
      if (_useAiVoice) {
        final activeKeys = await getStoredGeminiKeys();
        if (activeKeys.isEmpty) throw Exception("Gemini API Key missing.");

        final preset = VoicePreset.roster.firstWhere((p) => p.id == _selectedVoicePreset, orElse: () => VoicePreset.roster.first);
        final promptText = _ttsController.text.trim();

        List<String> ttsModels = [];
        try {
          final modelsRes = await http.get(Uri.parse('https://generativelanguage.googleapis.com/v1beta/models?key=${activeKeys.first}')).timeout(const Duration(seconds: 5));
          if (modelsRes.statusCode == 200) {
            final data = jsonDecode(modelsRes.body);
            final allModels = data['models'] as List<dynamic>? ?? [];
            ttsModels = allModels.map((m) => m['name'] as String).where((name) => name.toLowerCase().contains('tts')).toList();
            ttsModels.sort((a, b) => b.compareTo(a)); 
          }
        } catch (_) {}
        if (ttsModels.isEmpty) {
          ttsModels = ['models/gemini-3.1-flash-tts-preview', 'models/gemini-3.0-flash-tts-preview'];
        }

        http.Response? response;
        String? lastErrorBody;
        bool requestSuccess = false;

        for (final key in activeKeys) {
          if (requestSuccess || !_isTtsGenerating || currentToken != _generationToken) break;

          for (final model in ttsModels) {
            if (!_isTtsGenerating || currentToken != _generationToken) break; 
            final cleanModel = model.replaceAll('[', '').replaceAll(']', '').replaceAll('"', '').trim();
            final uri = Uri.parse('https://generativelanguage.googleapis.com/v1beta/$cleanModel:generateContent?key=$key');

            try {
              final res = await http.post(
                uri,
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode({
                  "contents": [{"parts": [{"text": promptText}]}],
                  "generationConfig": {
                    "responseModalities": ["AUDIO"],
                    "speechConfig": {"voiceConfig": {"prebuiltVoiceConfig": {"voiceName": preset.voiceName}}}
                  }
                }),
              );

              if (res.statusCode == 200) {
                response = res;
                requestSuccess = true;
                break;
              } else if (res.statusCode == 503 || res.statusCode == 429) {
                lastErrorBody = "${res.statusCode} - ${res.body}";
                continue; 
              } else {
                response = res;
                requestSuccess = true; 
                break; 
              }
            } catch (_) {
              continue; 
            }
          }
        }

        if (response != null && response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final parts = data['candidates']?[0]?['content']?['parts'] as List<dynamic>?;
          if (parts == null || parts.isEmpty || parts[0]['inlineData'] == null) throw Exception("No audio data returned.");

          final rawBase64 = parts[0]['inlineData']['data'] as String;
          final pcmBytes = base64Decode(rawBase64);
          final wavBytes = _buildWavHeader(pcmBytes);

          final fileName = 'gemini_tts_${DateTime.now().millisecondsSinceEpoch}.wav';
          final targetFile = File('${dir.path}/$fileName');

          await targetFile.writeAsBytes(wavBytes);
          if (currentToken != _generationToken) return; // 🔑 Abort if user hit cancel!
          setState(() { _generatedFilePath = targetFile.path; _isTtsGenerating = false; });
        } else {
          throw Exception("API Error: ${response?.statusCode ?? 503} - ${response?.body ?? lastErrorBody ?? 'Servers busy'}");
        }
      }
      // ==========================================
      // BRANCH 2: FREE ON-DEVICE FALLBACK
      // ==========================================
      else {
        final ext = Platform.isIOS ? 'caf' : 'wav';
        final fileName = 'tts_${DateTime.now().millisecondsSinceEpoch}.$ext';
        final finalTargetFile = File('${dir.path}/$fileName');

        await _flutterTts.setLanguage('en-US');
        await _flutterTts.setSpeechRate(0.45);
        await _flutterTts.setPitch(1.0);
        await _flutterTts.awaitSynthCompletion(true);

        if (Platform.isIOS) {
          await _flutterTts.setSharedInstance(true);
        }

        final result = await _flutterTts.synthesizeToFile(
            _ttsController.text,
            Platform.isIOS ? finalTargetFile.path : fileName
        );

        if (result == 0) throw Exception("Standard TTS Engine failed to queue synthesis.");

        bool isReady = false;
        File? foundFile;

        if (Platform.isIOS) {
          foundFile = finalTargetFile;
          for (int i = 0; i < 40; i++) {
            await Future.delayed(const Duration(milliseconds: 250));
            if (await foundFile.exists() && await foundFile.length() > 0) {
              isReady = true;
              break;
            }
          }
        } else {
          final possibleDirs = ['/storage/emulated/0/Music', '/storage/emulated/0/Download', '/storage/emulated/0', (await getExternalStorageDirectory())?.path];
          for (int i = 0; i < 40; i++) {
            await Future.delayed(const Duration(milliseconds: 250));
            for (String? searchDir in possibleDirs) {
              if (searchDir == null) continue;
              final testFile = File('$searchDir/$fileName');
              if (await testFile.exists()) {
                final length = await testFile.length();
                if (length > 0) {
                  await Future.delayed(const Duration(milliseconds: 500));
                  isReady = true;
                  foundFile = testFile;
                  break;
                }
              }
            }
            if (isReady) break;
          }
        }

        if (isReady && foundFile != null) {
          if (foundFile.path != finalTargetFile.path) {
            final bytes = await foundFile.readAsBytes();
            await finalTargetFile.writeAsBytes(bytes);
            try { await foundFile.delete(); } catch (_) {}
          }
          if (currentToken != _generationToken) return; // 🔑 Abort if user hit cancel!
          setState(() { _generatedFilePath = finalTargetFile.path; _isTtsGenerating = false; });
        } else {
          throw Exception("Standard TTS generation timed out.");
        }
      }
    } catch (e) {
      setState(() => _isTtsGenerating = false);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('TTS Failed: $e', style: const TextStyle(color: Colors.white)), backgroundColor: Colors.red));
    }
  }

  Future<void> _saveTts() async {
    _flutterTts.stop();
    if (_generatedFilePath != null) {
      String finalPath = _generatedFilePath!;
      
      // 🔑 Bake the speed into the audio file permanently via FFmpeg
      if (_playbackSpeed != 1.0) {
        setState(() => _isTtsGenerating = true);
        try {
          final dir = await getAppMediaDirectory();
          final speedPath = '${dir.path}/tts_speed_${DateTime.now().millisecondsSinceEpoch}.wav';
          
          // FFmpeg atempo natively accepts 0.5x to 2.0x, so we pass it straight through
          final session = await FFmpegKit.execute("-y -i '$finalPath' -filter:a \"atempo=$_playbackSpeed\" '$speedPath'");
          
          if ((await session.getReturnCode())!.isValueSuccess()) {
            finalPath = speedPath;
          }
        } finally {
          if (mounted) setState(() => _isTtsGenerating = false);
        }
      }

      final duration = _ttsPlayerController?.value.duration ?? Duration.zero;
      final finalDurationMs = (duration.inMilliseconds / _playbackSpeed).round(); // Adjust timeline duration based on speed

      if (mounted) {
        Navigator.pop(context, {
          'path': finalPath,
          'duration': finalDurationMs,
          'text': _ttsController.text,
          'origin': 'speech',
          'query': _playbackSpeed.toString(), // 🔑 Stores speed
          'unbakedPath': _generatedFilePath,  // 🔑 Returns the clean 1.0x audio file
          'ttsPresetId': _useAiVoice ? _selectedVoicePreset : 'standard'
        });
      }
    }

  }

  Future<void> _openNativeCapture(LayerKind kind) async {
    if (kind == LayerKind.image || kind == LayerKind.video) {
      final picker = ImagePicker();
      final XFile? file = kind == LayerKind.video
          ? await picker.pickVideo(source: ImageSource.camera)
          : await picker.pickImage(source: ImageSource.camera);

      if (file != null && mounted) {
        Navigator.pop(context, {'path': file.path, 'origin': 'local', 'query': ''});
      }
    } else if (kind == LayerKind.audio) {
      // Inline recorder dialog since iOS/Android lack a unified audio capture intent
      final record = AudioRecorder();
      if (await record.hasPermission()) {
        final dir = await getTemporaryDirectory();
        final path = '${dir.path}/recorded_audio_${DateTime.now().millisecondsSinceEpoch}.m4a';

        if (!mounted) return;
        showDialog(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => AlertDialog(
                backgroundColor: AppColors.surface,
                title: Row(children: [Icon(Icons.mic, color: Colors.redAccent), SizedBox(width: 8), Text('Recording...', style: TextStyle(color: AppColors.text))]),
                content: const LinearProgressIndicator(color: Colors.redAccent),
                actions: [
                  TextButton(
                      onPressed: () async {
                        await record.stop();
                        record.dispose();
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: Text('Cancel', style: TextStyle(color: AppColors.textMuted))
                  ),
                  ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                      onPressed: () async {
                        final savedPath = await record.stop();
                        record.dispose();
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (savedPath != null && mounted) {
                          Navigator.pop(context, {'path': savedPath, 'origin': 'local', 'query': ''});
                        }
                      },
                      child: const Text('Stop & Save', style: TextStyle(color: Colors.white))
                  )
                ]
            )
        );

        await record.start(const RecordConfig(), path: path);
      }
    }
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text("Pick Media", style: TextStyle(color: AppColors.text, fontSize: 20)),
        leading: IconButton(
          icon: Icon(Icons.close, color: AppColors.text),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Stack(
        children: [
      Column(
      children: [
      TabBar(
      controller: _tabController,
        // 🔑 FIX: Render 1 tab for Stickers, standard tabs for everything else
        tabs: widget.layerKind == LayerKind.sticker ? [
              const Tab(text: 'Stickers')
            ] : [
              const Tab(text: 'File'),
              if (widget.layerKind == LayerKind.video || widget.layerKind == LayerKind.audio)
                const Tab(text: 'Youtube'),
              if (widget.layerKind == LayerKind.audio) const Tab(text: 'Songs') else const Tab(text: 'Stock'),
              if (widget.layerKind == LayerKind.audio) const Tab(text: 'Speech'),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              // 🔑 FIX: Return the Klipy UI for stickers, old UI for everything else
              children: widget.layerKind == LayerKind.sticker ? [
                _buildKlipySearchTab()
              ] : [
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: Gap.xl * 2),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (widget.layerKind == LayerKind.video || widget.layerKind == LayerKind.image || widget.layerKind == LayerKind.audio)
                            Padding(
                              padding: const EdgeInsets.only(right: Gap.sm),
                              child: OutlinedButton.icon(
                                style: _btnStyle,
                                //icon: Icon(widget.layerKind == LayerKind.audio ? Icons.mic : Icons.camera_alt, size: 16),
                                label: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  child: Text(widget.layerKind == LayerKind.audio ? 'Open Recorder' : 'Open Camera'),
                                ),
                                onPressed: () => _openNativeCapture(widget.layerKind),
                              ),
                            ),
                          OutlinedButton.icon(
                            style: _btnStyle,
                            label: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text('Open Explorer')),
                            onPressed: () async {
                              final type = widget.layerKind == LayerKind.video ? FileType.video : (widget.layerKind == LayerKind.image ? FileType.image : FileType.custom);
                              // 🔑 Allow video formats in the file picker when Audio is selected
                              final allowed = widget.layerKind == LayerKind.audio ? ['mp3', 'm4a', 'wav', 'aac', 'mp4', 'mov', 'avi', 'mkv'] : null;
                              final res = await FilePicker.platform.pickFiles(type: type, allowedExtensions: allowed);
                              if (res != null && res.files.single.path != null) await _handleFileSelection(res.files.single.path!);
                            },
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: GridView.builder(
                        padding: const EdgeInsets.all(Gap.md),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 4, mainAxisSpacing: 4),
                        itemCount: _localMedia.length,
                        // 🔑 Pass through the extraction handler instead of popping immediately
                        itemBuilder: (context, i) => InkWell(onTap: () => _handleFileSelection(_localMedia[i].path), child: MediaThumbnail(file: _localMedia[i])),
                      ),
                    ),
                  ],
                ),
                // 2. YOUTUBE TAB CONTENT
                // 🔑 FIX: Add this IF statement right above the YouTube column!
                if (widget.layerKind == LayerKind.video || widget.layerKind == LayerKind.audio)

                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(Gap.md),
                        child: Column(
                          children: [
                            TextField(
                                controller: _urlController,
                                decoration: _inputDecor('Search or paste YouTube URL...'),
                                onSubmitted: _performYoutubeSearch
                            ),
                            const SizedBox(height: Gap.md),
                            SizedBox(
                                child: OutlinedButton(
                                    style: _btnStyle,
                                    onPressed: () => _performYoutubeSearch(_urlController.text),
                                    child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text('Search'))
                                )
                            ),
                          ],
                        ),
                      ),


                      Expanded(
                        child: _isYoutubeSearching
                            ? const Center(child: CircularProgressIndicator())
                        // 🔑 FIX: Removed the empty text placeholder so it matches the Songs tab behavior exactly
                            : GridView.builder(
                          padding: const EdgeInsets.all(Gap.md),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: Gap.sm, mainAxisSpacing: Gap.sm, childAspectRatio: 16/9),
                          itemCount: _youtubeResults.length,
                          itemBuilder: (context, i) {
                            final video = _youtubeResults[i];
                            return InkWell(
                              onTap: () {
                                Navigator.pop(context, {'path': video.url, 'origin': 'youtube', 'query': _urlController.text});
                              },
                              child: Container(
                                decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(Radii.sm)),
                                // 🔑 FIX: UI structure is now identical to the Songs tab (icon, play button, text, subtext)
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        ClipRRect(
                                            borderRadius: BorderRadius.circular(8),
                                            child: Image.network(
                                              'https://img.youtube.com/vi/${video.id.toString()}/mqdefault.jpg',
                                              width: 48, height: 48, fit: BoxFit.cover,
                                              errorBuilder: (_, __, ___) => Icon(Icons.broken_image, size: 48, color: AppColors.text.withValues(alpha: 0.54)),
                                            )
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 4.0),
                                        child: Text(video.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: AppColors.text, fontWeight: FontWeight.bold))
                                    ),
                                    Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 4.0),
                                        child: Text(video.author, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: AppColors.textMuted))
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),


                    ],
                  ),
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(Gap.md),
                      child: Column(
                        children: [
                          TextField(controller: _searchController, decoration: _inputDecor('Search...'), onSubmitted: _performStockSearch),
                          const SizedBox(height: Gap.md),
                          SizedBox(child: OutlinedButton(style: _btnStyle, onPressed: () => _performStockSearch(_searchController.text), child: const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text('Search')))),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _isSearching
                          ? const Center(child: CircularProgressIndicator())
                          : GridView.builder(
                        padding: const EdgeInsets.all(Gap.md),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: Gap.sm, mainAxisSpacing: Gap.sm, childAspectRatio: 16/9),
                        itemCount: _searchResults.length,
                        itemBuilder: (context, i) {
                          final item = _searchResults[i];
                          final isVideo = widget.layerKind == LayerKind.video;
                          final isAudio = widget.layerKind == LayerKind.audio;
                          String downloadUrl = '';
                          if (isAudio) {
                            downloadUrl = item['previewUrl'] ?? '';
                          } else {
                            downloadUrl = isVideo ? item['video_files'].first['link'] : item['src']['original'];
                          }

                          return InkWell(
                            onTap: () {
                              if (downloadUrl.isNotEmpty) {
                                _previewPlayerController?.pause();
                                Navigator.pop(context, {'path': downloadUrl, 'origin': 'stock', 'query': _searchController.text});
                              }
                            },
                            child: Container(
                              decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(Radii.sm)),
                              child: isAudio
                                  ? Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      if (item['artworkUrl100'] != null) ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.network(item['artworkUrl100'], width: 48, height: 48)),
                                      GestureDetector(
                                        onTap: () => _togglePreview(downloadUrl),
                                        child: Container(width: 32, height: 32, decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle), child: Icon(_playingPreviewUrl == downloadUrl && (_previewPlayerController?.value.isPlaying ?? false) ? Icons.pause : Icons.play_arrow, color: Colors.white, size: 20)),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Padding(padding: const EdgeInsets.symmetric(horizontal: 4.0), child: Text(item['trackName'] ?? 'Unknown Track', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: AppColors.text, fontWeight: FontWeight.bold))),
                                  Padding(padding: const EdgeInsets.symmetric(horizontal: 4.0), child: Text(item['artistName'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: AppColors.textMuted))),
                                ],
                              )
                                  : Image.network(isVideo ? item['image'] : item['src']['medium'], fit: BoxFit.cover),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
                if (widget.layerKind == LayerKind.audio)
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(Gap.lg),
                      child: Column(
                        children: [
                          TextField(
                            controller: _ttsController, decoration: _inputDecor('Enter text to convert to speech'), maxLines: 4, maxLength: 500,
                            onChanged: (val) { if (_ttsPlayerController?.value.isPlaying == true) _ttsPlayerController?.pause(); },
                          ),
                          const SizedBox(height: Gap.md),
                          
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('AI Voice Characters', style: TextStyle(color: AppColors.text, fontSize: 13, fontWeight: FontWeight.w600)),
                              Transform.scale(
                                scale: 0.8,
                                child: Switch(
                                  value: _useAiVoice,
                                  onChanged: (val) async {
                                    if (val) {
                                      final keys = await getStoredGeminiKeys();
                                      if (keys.isEmpty) {
                                        final connected = await showDialog<bool>(context: context, builder: (_) => const GeminiApiKeyDialog(geminiOnly: true));
                                        if (connected != true) return; 
                                      }
                                    }
                                    setState(() => _useAiVoice = val);
                                  },
                                ),
                              ),
                            ],
                          ),
                          
                          if (_useAiVoice) ...[
                            const SizedBox(height: Gap.sm),
                            // 🔑 FIX: Uses a horizontal scroller to prevent keyboard overflow issues
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  // 🔑 Map the first 4 top voices directly as ChoiceChips
                                  ...VoicePreset.roster.take(4).map((preset) {
                                    final isSelected = _selectedVoicePreset == preset.id;
                                    return Padding(
                                      padding: const EdgeInsets.only(right: Gap.sm),
                                      child: ChoiceChip(
                                        label: Text(preset.label, style: TextStyle(color: isSelected ? Colors.white : AppColors.textMuted, fontSize: 12)),
                                        selected: isSelected,
                                        selectedColor: AppColors.primary,
                                        backgroundColor: AppColors.surfaceSoft,
                                        showCheckmark: false,
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm), side: BorderSide(color: isSelected ? AppColors.primary : AppColors.border)),
                                        onSelected: (selected) {
                                          if (selected) setState(() => _selectedVoicePreset = preset.id);
                                        },
                                      ),
                                    );
                                  }),
                                  // 🔑 The remaining 6 voices grouped inside a neat dropdown
                                  PopupMenuButton<String>(
                                    color: AppColors.surface,
                                    offset: const Offset(0, 40),
                                    child: Chip(
                                      label: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(VoicePreset.roster.skip(4).any((p) => p.id == _selectedVoicePreset) 
                                               ? VoicePreset.roster.firstWhere((p) => p.id == _selectedVoicePreset).label 
                                               : 'More', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                                          const SizedBox(width: 4),
                                          Icon(Icons.arrow_drop_down, color: AppColors.textMuted, size: 16),
                                        ]
                                      ),
                                      backgroundColor: AppColors.surfaceSoft,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm), side: BorderSide(color: VoicePreset.roster.skip(4).any((p) => p.id == _selectedVoicePreset) ? AppColors.primary : AppColors.border)),
                                    ),
                                    onSelected: (val) async {
                                      // ClipChop Pro: premium voices unlock in place and are selected right after purchase.
                                      if (kProVoicePresets.contains(val) && !await ProGate.ensure(context, ProFeature.voice)) return;
                                      if (mounted) setState(() => _selectedVoicePreset = val);
                                    },
                                    itemBuilder: (context) => VoicePreset.roster.skip(4).map((preset) {
                                      return PopupMenuItem<String>(
                                        value: preset.id,
                                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                                          Text(preset.label, style: TextStyle(color: AppColors.text, fontSize: 13)),
                                          if (kProVoicePresets.contains(preset.id)) ...[const SizedBox(width: 6), const ProBadge(small: true)],
                                        ]),
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: Gap.lg),
                          Container(
                            padding: const EdgeInsets.all(Gap.md),
                            decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(Radii.md), border: Border.all(color: AppColors.border)),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Text(_formatDuration(_ttsPlayerController?.value.position ?? Duration.zero), style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                                    Expanded(
                                      child: SliderTheme(
                                        data: SliderTheme.of(context).copyWith(trackHeight: 2.0, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.0)),
                                        child: Slider(value: (_ttsPlayerController?.value.position.inMilliseconds.toDouble() ?? 0.0).clamp(0.0, _ttsPlayerController?.value.duration.inMilliseconds.toDouble() ?? 0.0), min: 0.0, max: (_ttsPlayerController?.value.duration.inMilliseconds.toDouble() ?? 1.0).clamp(1.0, double.infinity), activeColor: AppColors.primary, inactiveColor: AppColors.border, onChanged: (val) { _ttsPlayerController?.seekTo(Duration(milliseconds: val.toInt())); }),
                                      ),
                                    ),
                                    Text(_formatDuration(_ttsPlayerController?.value.duration ?? Duration.zero), style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                                  ],
                                ),
                                const SizedBox(height: Gap.md),
                                
                                // 🔑 Speed tracking text
                                Text('Speed: ${_playbackSpeed.toStringAsFixed(2)}x', style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.bold)),
                                const SizedBox(height: Gap.xs),
                                
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    // 🔑 Cross (Cancel) Button
                                    Container(decoration: BoxDecoration(color: Colors.red.withValues(alpha: 0.1), shape: BoxShape.circle), child: IconButton(icon: const Icon(Icons.close, color: Colors.red), onPressed: _cancelTts)),
                                    const SizedBox(width: Gap.sm),
                                    
                                    // 🔑 Speed Down Button (-) styled identically
                                    Container(decoration: BoxDecoration(color: AppColors.text.withValues(alpha: 0.08), shape: BoxShape.circle), child: IconButton(icon: Icon(Icons.remove, color: AppColors.text), onPressed: () {
                                        setState(() => _playbackSpeed = (_playbackSpeed - 0.25).clamp(0.25, 2.0));
                                        _ttsPlayerController?.setPlaybackSpeed(_playbackSpeed);
                                      }
                                    )),
                                    const SizedBox(width: Gap.md),
                                    
                                    // 🔑 Play/Pause (Center)
                                    Container(decoration: BoxDecoration(color: AppColors.primary, shape: BoxShape.circle), child: IconButton(icon: _isTtsGenerating ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Icon((_ttsPlayerController?.value.isPlaying ?? false) ? Icons.pause : Icons.play_arrow, color: Colors.white, size: 28), onPressed: _isTtsGenerating ? null : _handlePlayPause)),
                                    const SizedBox(width: Gap.md),
                                    
                                    // 🔑 Speed Up Button (+) styled identically
                                    Container(decoration: BoxDecoration(color: AppColors.text.withValues(alpha: 0.08), shape: BoxShape.circle), child: IconButton(icon: Icon(Icons.add, color: AppColors.text), onPressed: () {
                                        setState(() => _playbackSpeed = (_playbackSpeed + 0.25).clamp(0.25, 2.0));
                                        _ttsPlayerController?.setPlaybackSpeed(_playbackSpeed);
                                      }
                                    )),
                                    const SizedBox(width: Gap.sm),
                                    
                                    // 🔑 Tick (Save) Button
                                    Container(decoration: BoxDecoration(color: AppColors.success.withValues(alpha: 0.1), shape: BoxShape.circle), child: IconButton(icon: Icon(Icons.check, color: AppColors.success), onPressed: (_generatedFilePath == null || _isTtsGenerating) ? null : _saveTts)),
                                  ],
                                ),
                              ],
                            ),
                          )
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      if (_isExtracting)
        Positioned.fill(
          child: Container(
            color: AppColors.isDark ? Colors.black.withValues(alpha: 0.85) : AppColors.background.withValues(alpha: 0.94),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: AppColors.primary),
                  SizedBox(height: Gap.lg),
                  Text('Extracting audio from video...', style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w400, letterSpacing: 1.0)),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
    );
  }
}

class LayerEditorSheet extends StatefulWidget {
  const LayerEditorSheet({this.initialPath, required this.layer, required this.fps, required this.onSave, required this.onUpdateDuration, this.isNew = false, this.onOpenCode, super.key});
  final String? initialPath;
  final CompositionLayer layer;
  final int fps;
  final bool isNew;
  final ValueChanged<CompositionLayer> onSave;
  final Function(CompositionLayer) onUpdateDuration;
  final VoidCallback? onOpenCode; // NEW callback

  @override
  State<LayerEditorSheet> createState() => _LayerEditorSheetState();
}

class _LayerEditorSheetState extends State<LayerEditorSheet> {
  int _proResetTick = 0; // ClipChop Pro: resets the caption style picker if an upgrade is dismissed
  bool _isDownloading = false;
  bool _isExtractingAudio = false; // Kept for TikTok Audio Extraction

  @override
  void initState() {
    super.initState();
    if (widget.isNew && widget.initialPath == null && (widget.layer.kind == LayerKind.video || widget.layer.kind == LayerKind.image || widget.layer.kind == LayerKind.audio || widget.layer.kind == LayerKind.sticker)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openMediaPicker());
    }
  }

  Future<void> _openMediaPicker() async {
    final dynamic result = await Navigator.push<dynamic>(
      context,
      MaterialPageRoute(
        builder: (context) => Scaffold(
          backgroundColor: AppColors.surface,
          body: MediaPickerDialog(
            layerKind: widget.layer.kind,
            initialTtsText: widget.layer.ttsText,
            initialOrigin: widget.layer.mediaOrigin,
            initialQuery: widget.layer.mediaQuery,
            initialTtsPresetId: widget.layer.ttsPresetId,
            initialFilePath: widget.layer.content,
            initialSourceUrl: widget.layer.sourceUrl, // 🔑 Send the unbaked path
          ),
        ),
      ),
    );

    if (result != null) {
      final String oldContent = widget.layer.content;
      if (result is Map) {
        String path = result['path'];

        // 🔑 NEW: TikTok Audio Extraction logic!
        // If the user picks a video file for an AUDIO layer, extract the sound instantly.
        if (widget.layer.kind == LayerKind.audio && (path.toLowerCase().endsWith('.mp4') || path.toLowerCase().endsWith('.mov') || path.toLowerCase().endsWith('.mkv'))) {
          setState(() => _isExtractingAudio = true);
          try {
            // 🔑 FIX 1: Probe the file first to guarantee it actually has an audio stream!
            final probe = await FFprobeKit.execute(
              "-v error -select_streams a:0 -show_entries stream=codec_name -of default=noprint_wrappers=1:nokey=1 '$path'"
            );
            final out = await probe.getOutput();
            if (out == null || out.trim().isEmpty) {
              throw Exception("This video does not contain an audio track.");
            }

            final dir = await getAppMediaDirectory();
            final extPath = '${dir.path}/extracted_audio_${DateTime.now().millisecondsSinceEpoch}.m4a';
            
            // 🔑 FIX 2: Added -hide_banner just in case it fails for another reason, 
            // so we don't get the giant orange wall of text!
            final session = await FFmpegKit.execute("-y -hide_banner -i '$path' -vn -c:a aac -b:a 128k '$extPath'");
            
            if ((await session.getReturnCode())!.isValueSuccess()) {
              path = extPath; 
              result['origin'] = 'extracted';
            } else {
              final logs = await session.getLogsAsString() ?? '';
              throw Exception(logs.trim().isNotEmpty ? logs.trim() : "Audio extraction process failed.");
            }
          } catch (e) {
            // Cleaned up the SnackBar text so it just prints the exact Exception string
            if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e', style: const TextStyle(color: Colors.white)), backgroundColor: AppColors.warning));
          } finally {
            if (mounted) setState(() => _isExtractingAudio = false);
          }
        }

        setState(() {
          if (result.containsKey('text')) widget.layer.ttsText = result['text'];
          if (result.containsKey('ttsPresetId')) widget.layer.ttsPresetId = result['ttsPresetId']; 
          if (result.containsKey('origin')) widget.layer.mediaOrigin = result['origin'];
          if (result.containsKey('query')) widget.layer.mediaQuery = result['query'];
          if (result.containsKey('unbakedPath')) widget.layer.sourceUrl = result['unbakedPath']; // 🔑 Stores raw audio safely
          if (result.containsKey('duration')) {
            widget.layer.durationInFrames = ((result['duration'] as int) / 1000 * widget.fps).round();
          }
        });

        if (path.startsWith('http')) {
          _downloadFromUrl(path);
        } else {
          setState(() {
            if (!result.containsKey('text')) widget.layer.ttsText = null;
            widget.layer.content = path;
          });
          await widget.onUpdateDuration(widget.layer);
          widget.onSave(widget.layer);
          setState(() {});
        }
      }

      if (oldContent.isNotEmpty && oldContent != widget.layer.content && oldContent.contains('tts_')) {
        try { File(oldContent).delete(); } catch (_) {}
      }
    }
  }

  Future<void> _showTemplateCodeEditor() async {
    final type = jsonDecode(widget.layer.content)['type'];
    await showDialog<void>(
      context: context,
      builder: (context) => CodeEditorDialog(
        title: 'Graphic Source Code',
        graphicType: type,
        restrictToLayer: true,
        initialCode: _globalGraphicCodeRegistry[type] ?? '',
        highlightVariables: true,
        onChanged: (val) { setState(() { _globalGraphicCodeRegistry[type] = val; }); },
        onSaveCode: () { Navigator.pop(context); },
      ),
    );
  }

  Future<void> _downloadFromUrl(String url) async {
    final hasPermission = await requestStoragePermission();
    if (!hasPermission) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Storage permission denied.')));
      return;
    }

    setState(() => _isDownloading = true);

    try {
      final Directory downloadDir = await getAppMediaDirectory();
      if (!await downloadDir.exists()) await downloadDir.create(recursive: true);

      final urlHash = base64Url.encode(utf8.encode(url)).replaceAll('=', '');
      File file;

      if (widget.layer.kind == LayerKind.image || widget.layer.kind == LayerKind.sticker) {
        String ext = 'jpg';
        if (url.toLowerCase().endsWith('.png')) ext = 'png';
        else if (url.toLowerCase().endsWith('.gif')) ext = 'gif';
        else if (url.toLowerCase().endsWith('.webp')) ext = 'webp';

        final fileName = 'image_$urlHash.$ext';
        file = File('${downloadDir.path}/$fileName');

        if (!await file.exists()) {
          final response = await http.get(Uri.parse(url));
          if (response.statusCode == 200) {
            await file.writeAsBytes(response.bodyBytes);
          } else {
            throw Exception('Failed to download image');
          }
        }
      } else {
        final ext = widget.layer.kind == LayerKind.audio ? 'mp3' : 'mp4';
        final fileName = 'media_$urlHash.$ext';
        file = File('${downloadDir.path}/$fileName');

        if (!await file.exists()) {
          if (url.contains('youtube.com') || url.contains('youtu.be')) {
            final yt = YoutubeExplode();
            try {
              final manifest = await yt.videos.streamsClient.getManifest(url);
              final streamInfo = manifest.muxed.withHighestBitrate();
              final stream = yt.videos.streamsClient.get(streamInfo);
              final fileStream = file.openWrite();
              await stream.pipe(fileStream);
              await fileStream.flush();
              await fileStream.close();
            } finally {
              yt.close();
            }
          } else {
            final response = await http.get(Uri.parse(url));
            if (response.statusCode == 200) {
              await file.writeAsBytes(response.bodyBytes);
            } else {
              throw Exception('Failed to download direct video');
            }
          }
        }
      }

      setState(() {
        widget.layer.content = file.path;
        widget.layer.sourceUrl = url;
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Download failed: $e'), backgroundColor: AppColors.warning));
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  Future<void> _editCurrentMedia() async {
    final file = File(widget.layer.content);
    final exists = await file.exists();
    if (!exists) return;

    if (mounted) {
      final result = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (_) => MediaPreviewEditor(layer: widget.layer, onSave: widget.onSave),
        ),
      );
      if (result != null) {
        setState(() => widget.layer.content = result);
        await widget.onUpdateDuration(widget.layer);
        setState(() {});
      }
    }
  }
/*
  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      builder: (context, controller) => Stack(
        children: [
          ListView(
            controller: controller,
            padding: EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, MediaQuery.viewInsetsOf(context).bottom + Gap.lg),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.isNew) Container(margin: const EdgeInsets.only(right: Gap.sm), decoration: BoxDecoration(color: AppColors.surfaceSoft.withValues(alpha: 0.5), shape: BoxShape.circle), child: IconButton(onPressed: () => Navigator.pop(context, false), icon: const Icon(Icons.close, color: AppColors.text))),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Eyebrow('${widget.layer.kind.label} layer'),
                        Text(widget.isNew ? 'Add ${widget.layer.reactComponent}' : 'Edit ${widget.layer.reactComponent}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),

                  if (widget.onOpenCode != null)
                    Container(margin: const EdgeInsets.only(right: Gap.sm), decoration: BoxDecoration(color: AppColors.surfaceSoft.withValues(alpha: 0.5), shape: BoxShape.circle), child: IconButton(onPressed: widget.onOpenCode, tooltip: 'View Source Code', icon: const Icon(Icons.code, color: AppColors.text))),

                  Container(decoration: BoxDecoration(color: AppColors.primarySoft.withValues(alpha: 0.5), shape: BoxShape.circle), child: IconButton(onPressed: () => Navigator.pop(context, true), icon: const Icon(Icons.check, color: AppColors.primary))),
                ],
              ),
              const SizedBox(height: Gap.lg),
              if (widget.layer.kind == LayerKind.video || widget.layer.kind == LayerKind.audio || widget.layer.kind == LayerKind.image || widget.layer.kind == LayerKind.sticker)
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: widget.layer.content.isEmpty || widget.layer.kind == LayerKind.sticker ? null : _editCurrentMedia,
                        child: Text(
                          widget.layer.content.isEmpty ? 'No file selected' : widget.layer.content.split('/').last,
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: AppColors.primary, decoration: TextDecoration.underline, fontSize: 13),
                        ),
                      ),
                    ),
                    const SizedBox(width: Gap.sm),
                    // 🔑 FIX: Hide the Edit button specifically for stickers
                    if (widget.layer.content.isNotEmpty && widget.layer.kind != LayerKind.sticker) ...[
                      OutlinedButton(onPressed: _editCurrentMedia, child: const Text('Edit')),
                      const SizedBox(width: Gap.sm),
                    ],
                    OutlinedButton(onPressed: _isDownloading ? null : _openMediaPicker, child: const Text('Pick')),
                  ],
                )
              else if (widget.layer.kind == LayerKind.template)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: double.infinity, child: OutlinedButton.icon(icon: const Icon(Icons.code, size: 18), label: const Text('Edit Graphic Source Code'), onPressed: _showTemplateCodeEditor)),
                    const SizedBox(height: Gap.md),
                  ],
                )
              else
                TextEdit(label: widget.layer.kind == LayerKind.text ? 'Text content' : 'Asset/source details', value: widget.layer.content, onChanged: (value) => setState(() => widget.layer.content = value), maxLines: 3),

              TextEdit(label: 'Name', value: widget.layer.name, onChanged: (value) => setState(() => widget.layer.name = value)),
              const SizedBox(height: Gap.lg),

              Row(
                children: [
                  Expanded(child: NumberField(label: 'Start (s)', value: widget.layer.startFrame / widget.fps, onChanged: (value) { setState(() { widget.layer.startFrame = (value * widget.fps).round(); }); widget.onSave(widget.layer); })),
                  const SizedBox(width: Gap.sm),
                  Expanded(child: NumberField(label: 'Duration (s)', value: widget.layer.durationInFrames / widget.fps, onChanged: (value) { setState(() { widget.layer.durationInFrames = math.max(1, (value * widget.fps).round()); }); widget.onSave(widget.layer); })),
                  const SizedBox(width: Gap.sm),
                  Expanded(child: NumberField(label: 'End (s)', value: (widget.layer.startFrame + widget.layer.durationInFrames) / widget.fps, onChanged: (value) { setState(() { int newEndFrame = (value * widget.fps).round(); int newDuration = newEndFrame - widget.layer.startFrame; widget.layer.durationInFrames = math.max(1, newDuration); }); widget.onSave(widget.layer); })),
                ],
              ),
              const SizedBox(height: Gap.md),

              if (widget.layer.kind != LayerKind.audio) ...[
                ColorPickerField(label: 'Background Color (Hex)', selectedColor: widget.layer.color, onChanged: (hex) => setState(() => widget.layer.color = hex)),
              ],

              if (widget.layer.kind != LayerKind.audio)
                Row(
                  children: [
                    Expanded(child: SliderField(label: 'Opacity', value: widget.layer.style.opacity, min: 0.0, max: 1.0, onChanged: (val) => setState(() => widget.layer.style.opacity = val))),
                    const SizedBox(width: Gap.md),
                    Expanded(child: SliderField(label: 'Border Radius', value: widget.layer.style.borderRadius, min: 0.0, max: 100.0, onChanged: (val) => setState(() => widget.layer.style.borderRadius = val))),
                  ],
                ),

              if (widget.layer.kind != LayerKind.audio) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: ColorPickerField(
                          label: 'Border Color',
                          selectedColor: widget.layer.style.borderColor,
                          onChanged: (hex) {
                            setState(() => widget.layer.style.borderColor = hex);
                            widget.onSave(widget.layer);
                          }
                      ),
                    ),
                    const SizedBox(width: Gap.md),
                    Expanded(
                      child: SliderField(
                          label: 'Border Width',
                          value: widget.layer.style.borderWidth,
                          min: 0.0, max: 50.0,
                          onChanged: (val) {
                            setState(() => widget.layer.style.borderWidth = val);
                            widget.onSave(widget.layer);
                          }
                      ),
                    ),
                  ],
                ),
              ],

              if (widget.layer.kind == LayerKind.text) ...[
                const SizedBox(height: Gap.lg),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: SliderField(label: 'Font Size', value: widget.layer.style.fontSize, min: 10, max: 200, onChanged: (val) => setState(() => widget.layer.style.fontSize = val))),
                    const SizedBox(width: Gap.md),
                    Expanded(
                        child: DropdownButtonFormField<String>(
                          value: widget.layer.style.fontStyle, decoration: const InputDecoration(labelText: 'Font Style'), dropdownColor: AppColors.surface, style: const TextStyle(color: AppColors.text),
                          items: const [DropdownMenuItem(value: 'normal', child: Text('Normal')), DropdownMenuItem(value: 'bold', child: Text('Bold')), DropdownMenuItem(value: 'italic', child: Text('Italic'))],
                          onChanged: (val) { if (val != null) setState(() => widget.layer.style.fontStyle = val); widget.onSave(widget.layer); },
                        )
                    ),
                  ],
                ),
                const SizedBox(height: Gap.md),
                ColorPickerField(label: 'Font Color', selectedColor: widget.layer.style.fontColor, onChanged: (hex) { setState(() => widget.layer.style.fontColor = hex); widget.onSave(widget.layer); }),
              ],

              if (widget.layer.kind == LayerKind.audio || widget.layer.kind == LayerKind.video) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: SliderField(label: 'Volume', value: widget.layer.style.volume, min: 0.0, max: 1.0, onChanged: (val) => setState(() => widget.layer.style.volume = val))),
                    const SizedBox(width: Gap.md),
                    Padding(
                      padding: const EdgeInsets.only(top: 4.0),
                      child: Container(
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(8)),
                        child: IconButton(
                          icon: Icon(widget.layer.style.isMuted ? Icons.volume_off : Icons.volume_up, color: widget.layer.style.isMuted ? Colors.red : AppColors.text),
                          tooltip: widget.layer.style.isMuted ? 'Unmute track' : 'Mute track',
                          onPressed: () { setState(() => widget.layer.style.isMuted = !widget.layer.style.isMuted); widget.onSave(widget.layer); },
                        ),
                      ),
                    ),
                  ],
                ),
              ],

              if (widget.layer.kind != LayerKind.audio) ...[
                const SizedBox(height: Gap.lg),
                const Divider(color: AppColors.border),
                const SizedBox(height: Gap.lg),
                Row(
                  children: [
                    Expanded(child: SliderField(label: 'Rotation', value: widget.layer.style.rotation, min: 0.0, max: 360.0, onChanged: (val) => setState(() => widget.layer.style.rotation = val))),
                    const SizedBox(width: Gap.md),
                    Expanded(child: SliderField(label: 'Scale', value: widget.layer.style.scale, min: 0.0, max: 5.0, onChanged: (val) => setState(() => widget.layer.style.scale = val))),
                  ],
                ),
                const SizedBox(height: Gap.md),
                Wrap(
                  spacing: Gap.md, runSpacing: Gap.md,
                  children: [
                    NumberField(label: 'X %', value: widget.layer.style.x, onChanged: (value) => setState(() => widget.layer.style.x = value)),
                    NumberField(label: 'Y %', value: widget.layer.style.y, onChanged: (value) => setState(() => widget.layer.style.y = value)),
                    NumberField(label: 'Width %', value: widget.layer.style.width, onChanged: (value) => setState(() => widget.layer.style.width = value)),
                    NumberField(label: 'Height %', value: widget.layer.style.height, onChanged: (value) => setState(() => widget.layer.style.height = value)),
                  ],
                ),
              ],
            ],
          ),

          // 🔑 FIX: Full-screen prominent overlay block that locks interactions while downloading
          if (_isDownloading || _isExtractingAudio)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.background.withValues(alpha: 0.85),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.lg)),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(color: AppColors.primary),
                      const SizedBox(height: Gap.lg),
                      Text(
                        _isExtractingAudio ? 'Extracting Audio Track...' : 'Downloading Media...',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.text, fontSize: 16, fontWeight: FontWeight.bold, height: 1.4),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }


 */


  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      builder: (context, controller) => Stack(
        children: [
          ListView(
            controller: controller,
            padding: EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, MediaQuery.viewInsetsOf(context).bottom + Gap.lg),
            children: [
              // ==========================================
              // HEADER
              // ==========================================
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.isNew) Container(margin: const EdgeInsets.only(right: Gap.sm), decoration: BoxDecoration(color: AppColors.surfaceSoft.withValues(alpha: 0.5), shape: BoxShape.circle), child: IconButton(onPressed: () => Navigator.pop(context, false), icon: Icon(Icons.close, color: AppColors.text))),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Eyebrow('${widget.layer.kind.label} layer'),
                        Text(widget.isNew ? 'Add ${widget.layer.reactComponent}' : 'Edit ${widget.layer.reactComponent}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),




                  ////////////////////////////////
                  // WITH THIS:
                  if (kEnableAiFeatures)
                    Container(
                      margin: const EdgeInsets.only(right: Gap.sm),
                      decoration: BoxDecoration(color: AppColors.primarySoft.withValues(alpha: 0.3), shape: BoxShape.circle),
                      child: IconButton(
                        tooltip: 'Ask AI to edit layer',
                        icon: Icon(Icons.auto_awesome, color: AppColors.primary, size: 18),
                        onPressed: () {
                          // <-- ADDED: Identify if it's a graphic layer
                          final isGraphic = widget.layer.kind == LayerKind.graphic;
                          final graphicType = isGraphic ? jsonDecode(widget.layer.content)['type'] as String : null;

                          showModalBottomSheet(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: Colors.transparent,
                            builder: (_) => FloatingAiPromptSheet(
                              projectId: widget.layer.id,
                              initialMode: AiTargetMode.layerJson,
                              restrictToLayer: true,
                              targetLayerName: widget.layer.name,
                              graphicType: graphicType,
                              getTargetCode: (mode) {
                                if (mode == AiTargetMode.graphicSource && graphicType != null) {
                                  return _globalGraphicCodeRegistry[graphicType] ?? '';
                                }
                                return jsonEncode(widget.layer.toJson());
                              },
                              onCodeGenerated: (newCode, mode) {
                                if (mode == AiTargetMode.graphicSource && graphicType != null) {
                                  _globalGraphicCodeRegistry[graphicType] = newCode;
                                  widget.onSave(widget.layer); // Propagates graphic save to timeline
                                } else {
                                  try {
                                    final updated = CompositionLayer.fromJson(jsonDecode(newCode));
                                    setState(() {
                                      widget.layer.style = updated.style;
                                      widget.layer.name = updated.name;
                                      widget.layer.color = updated.color;
                                      widget.layer.content = updated.content;
                                      widget.layer.introAnimation = updated.introAnimation;
                                      widget.layer.outroAnimation = updated.outroAnimation;
                                      widget.layer.introDurationSeconds = updated.introDurationSeconds;
                                      widget.layer.outroDurationSeconds = updated.outroDurationSeconds;
                                      applyLayerTransitions(widget.layer, widget.fps);
                                    });
                                    widget.onSave(widget.layer);
                                  } catch (e) {
                                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to apply AI layer: $e'), backgroundColor: AppColors.warning));
                                  }
                                }
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  if (widget.onOpenCode != null)
                    Container(margin: const EdgeInsets.only(right: Gap.sm), decoration: BoxDecoration(color: AppColors.surfaceSoft.withValues(alpha: 0.5), shape: BoxShape.circle), child: IconButton(onPressed: widget.onOpenCode, tooltip: 'View Source Code', icon: Icon(Icons.code, color: AppColors.text))),

                  Container(decoration: BoxDecoration(color: AppColors.primarySoft.withValues(alpha: 0.5), shape: BoxShape.circle), child: IconButton(onPressed: () => Navigator.pop(context, true), icon: Icon(Icons.check, color: AppColors.primary))),
                  ///////////////////////
                ],
              ),

              // ==========================================
              // 1. MEDIA & CONTENT
              // ==========================================
              const SizedBox(height: Gap.lg),
              const Eyebrow('Media & Content'),
              const SizedBox(height: Gap.md),

              if (widget.layer.kind == LayerKind.video || widget.layer.kind == LayerKind.audio || widget.layer.kind == LayerKind.image || widget.layer.kind == LayerKind.sticker)
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: widget.layer.content.isEmpty || widget.layer.kind == LayerKind.sticker ? null : _editCurrentMedia,
                        child: Text(
                          widget.layer.content.isEmpty ? 'No file selected' : widget.layer.content.split('/').last,
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: AppColors.text, fontSize: 13),
                        ),
                      ),
                    ),
                    const SizedBox(width: Gap.sm),
                    if (widget.layer.content.isNotEmpty && widget.layer.kind != LayerKind.sticker) ...[
                      OutlinedButton(onPressed: _editCurrentMedia, child: const Text('Edit')),
                      const SizedBox(width: Gap.sm),
                    ],
                    OutlinedButton(onPressed: _isDownloading ? null : _openMediaPicker, child: const Text('Pick')),
                  ],
                )
    else if (widget.layer.kind == LayerKind.graphic)
    // 🔑 Button is now always visible regardless of developer mode
    Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
    SizedBox(width: double.infinity, child: OutlinedButton.icon(icon: const Icon(Icons.code, size: 18), label: const Text('Edit Graphic Source Code'), onPressed: _showTemplateCodeEditor)),
    const SizedBox(height: Gap.md),
    ],
    )
    else if (widget.layer.kind == LayerKind.filter)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gap.md),
                    child: DropdownButtonFormField<String>(
                      value: widget.layer.content,
                      decoration: const InputDecoration(labelText: 'Select Filter'),
                      dropdownColor: AppColors.surface,
                      style: TextStyle(color: AppColors.text),
                      items: const [
                        DropdownMenuItem(value: 'Grayscale', child: Text('Black & White (Grayscale)')),
                        DropdownMenuItem(value: 'Sepia', child: Text('Vintage (Sepia)')),
                        DropdownMenuItem(value: 'Invert', child: Text('Negative (Invert)')),
                        DropdownMenuItem(value: 'Blur', child: Text('Gaussian Blur')),
                        DropdownMenuItem(value: 'Retro', child: Text('Retro Camera')),
                        DropdownMenuItem(value: 'Clarendon', child: Text('Clarendon (Cool & High Contrast)')),
                        DropdownMenuItem(value: 'Gingham', child: Text('Gingham (Faded Vintage)')),
                        DropdownMenuItem(value: 'Juno', child: Text('Juno (Warm & Rich)')),
                        DropdownMenuItem(value: 'Lark', child: Text('Lark (Cool Greens & Blues)')),
                        DropdownMenuItem(value: 'Valencia', child: Text('Valencia (Warm Fade)')),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => widget.layer.content = val);
                          widget.onSave(widget.layer);
                        }
                      },
                    ),
                  )
                else if (widget.layer.kind == LayerKind.autocap)
                    Builder(builder: (context) {
                      Map<String, dynamic> cfg = {};
                      try { cfg = jsonDecode(widget.layer.content); } catch (_) {}
                      final currentStyle = cfg['style'] ?? 'hormozi';
                      final count = (cfg['captions'] as List<dynamic>?)?.length ?? 0;

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          DropdownButtonFormField<String>(
                            key: ValueKey('caption-style-$currentStyle-$_proResetTick'),
                            value: currentStyle,
                            decoration: const InputDecoration(labelText: 'Caption Style (Instagram / TikTok)'),
                            dropdownColor: AppColors.surface,
                            style: TextStyle(color: AppColors.text),
                            items: [
                              for (final opt in const [
                                ('hormozi', 'Hormozi (Bold Neon Yellow)'),
                                ('karaoke', 'Karaoke (Green Active Highlight)'),
                                ('minimal', 'Minimalist (Dark Box Background)'),
                                ('classic', 'Classic (White & Shadow)'),
                              ])
                                DropdownMenuItem(value: opt.$1, child: Row(mainAxisSize: MainAxisSize.min, children: [
                                  Text(opt.$2),
                                  if (kProCaptionStyles.contains(opt.$1)) ...[const SizedBox(width: 6), const ProBadge(small: true)],
                                ])),
                            ],
                            onChanged: (val) async {
                              // ClipChop Pro: premium styles unlock in place and apply right after purchase.
                              if (val != null && kProCaptionStyles.contains(val) && !await ProGate.ensure(context, ProFeature.captionStyle)) {
                                if (mounted) setState(() => _proResetTick++);
                                return;
                              }
                              if (!mounted) return;
                              if (val != null) {
                                cfg['style'] = val;
                                setState(() => widget.layer.content = jsonEncode(cfg));
                                widget.onSave(widget.layer);
                              }
                            },
                          ),
                          const SizedBox(height: Gap.md),
                          Text('Detected $count words in layer window.', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                          const SizedBox(height: Gap.sm),
                        ],
                      );
                    })
                else
                  TextEdit(label: widget.layer.kind == LayerKind.text ? 'Text content' : 'Asset/source details', value: widget.layer.content, onChanged: (value) => setState(() => widget.layer.content = value), maxLines: 3),

              TextEdit(label: 'Name', value: widget.layer.name, onChanged: (value) => setState(() => widget.layer.name = value)),

              // ==========================================
              // 2. TIMING
              // ==========================================
              const SizedBox(height: Gap.sm),
              Divider(color: AppColors.border),
              const SizedBox(height: Gap.lg),
              const Eyebrow('Timing'),
              const SizedBox(height: Gap.md),

              Row(
                children: [
                  Expanded(child: NumberField(label: 'Start (s)', value: widget.layer.startFrame / widget.fps, onChanged: (value) { setState(() { widget.layer.startFrame = (value * widget.fps).round(); applyLayerTransitions(widget.layer, widget.fps); }); widget.onSave(widget.layer); })),
                  const SizedBox(width: Gap.sm),
                  Expanded(child: NumberField(label: 'Duration (s)', value: widget.layer.durationInFrames / widget.fps, onChanged: (value) { setState(() { widget.layer.durationInFrames = math.max(1, (value * widget.fps).round()); applyLayerTransitions(widget.layer, widget.fps); }); widget.onSave(widget.layer); })),
                  const SizedBox(width: Gap.sm),
                  Expanded(child: NumberField(label: 'End (s)', value: (widget.layer.startFrame + widget.layer.durationInFrames) / widget.fps, onChanged: (value) { setState(() { int newEndFrame = (value * widget.fps).round(); int newDuration = newEndFrame - widget.layer.startFrame; widget.layer.durationInFrames = math.max(1, newDuration); applyLayerTransitions(widget.layer, widget.fps); }); widget.onSave(widget.layer); })),
                ],
              ),

              // ==========================================
              // 3. APPEARANCE
              // ==========================================
              if (widget.layer.kind != LayerKind.audio) ...[
                const SizedBox(height: Gap.sm),
                Divider(color: AppColors.border),
                const SizedBox(height: Gap.lg),
                const Eyebrow('Appearance'),
                const SizedBox(height: Gap.md),

                ColorPickerField(label: 'Background Color (Hex)', selectedColor: widget.layer.color, onChanged: (hex) => setState(() => widget.layer.color = hex)),

                Row(
                  children: [
                    Expanded(child: SliderField(label: 'Opacity', value: widget.layer.style.opacity, min: 0.0, max: 1.0, onChanged: (val) => setState(() => widget.layer.style.opacity = val))),
                    const SizedBox(width: Gap.md),
                    Expanded(child: SliderField(label: 'Border Radius', value: widget.layer.style.borderRadius, min: 0.0, max: 100.0, onChanged: (val) => setState(() => widget.layer.style.borderRadius = val))),
                  ],
                ),

                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: ColorPickerField(
                          label: 'Border Color',
                          selectedColor: widget.layer.style.borderColor,
                          onChanged: (hex) {
                            setState(() => widget.layer.style.borderColor = hex);
                            widget.onSave(widget.layer);
                          }
                      ),
                    ),
                    const SizedBox(width: Gap.md),
                    Expanded(
                      child: SliderField(
                          label: 'Border Width',
                          value: widget.layer.style.borderWidth,
                          min: 0.0, max: 50.0,
                          onChanged: (val) {
                            setState(() => widget.layer.style.borderWidth = val);
                            widget.onSave(widget.layer);
                          }
                      ),
                    ),
                  ],
                ),
              ],

              // ==========================================
              // 4. FONT (Text & Autocap specific fields)
              // ==========================================
              if (widget.layer.kind == LayerKind.text || widget.layer.kind == LayerKind.autocap) ...[
                const SizedBox(height: Gap.sm),
                Divider(color: AppColors.border),
                const SizedBox(height: Gap.lg),
                const Eyebrow('Font'),
                const SizedBox(height: Gap.md),

                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: SliderField(label: 'Font Size', value: widget.layer.style.fontSize, min: 10, max: 200, onChanged: (val) => setState(() => widget.layer.style.fontSize = val))),
                    const SizedBox(width: Gap.md),
                    Expanded(
                        child: DropdownButtonFormField<String>(
                          value: widget.layer.style.fontStyle, decoration: const InputDecoration(labelText: 'Font Style'), dropdownColor: AppColors.surface, style: TextStyle(color: AppColors.text),
                          items: const [DropdownMenuItem(value: 'normal', child: Text('Normal')), DropdownMenuItem(value: 'bold', child: Text('Bold')), DropdownMenuItem(value: 'italic', child: Text('Italic'))],
                          onChanged: (val) { if (val != null) setState(() => widget.layer.style.fontStyle = val); widget.onSave(widget.layer); },
                        )
                    ),
                  ],
                ),
                const SizedBox(height: Gap.md),
                ColorPickerField(label: 'Font Color', selectedColor: widget.layer.style.fontColor, onChanged: (hex) { setState(() => widget.layer.style.fontColor = hex); widget.onSave(widget.layer); }),
              ],

              // ==========================================
              // 5. AUDIO
              // ==========================================
              if (widget.layer.kind == LayerKind.audio || widget.layer.kind == LayerKind.video) ...[
                const SizedBox(height: Gap.sm),
                Divider(color: AppColors.border),
                const SizedBox(height: Gap.lg),
                const Eyebrow('Audio'),
                const SizedBox(height: Gap.md),

                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: SliderField(label: 'Volume', value: widget.layer.style.volume, min: 0.0, max: 1.0, onChanged: (val) => setState(() => widget.layer.style.volume = val))),
                    const SizedBox(width: Gap.md),
                    Padding(
                      padding: const EdgeInsets.only(top: 4.0),
                      child: Container(
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(8)),
                        child: IconButton(
                          icon: Icon(widget.layer.style.isMuted ? Icons.volume_off : Icons.volume_up, color: widget.layer.style.isMuted ? Colors.red : AppColors.text),
                          tooltip: widget.layer.style.isMuted ? 'Unmute track' : 'Mute track',
                          onPressed: () { setState(() => widget.layer.style.isMuted = !widget.layer.style.isMuted); widget.onSave(widget.layer); },
                        ),
                      ),
                    ),
                  ],
                ),
              ],

              // ==========================================
              // 6. TRANSITIONS & ANIMATIONS
              // ==========================================
              if (widget.layer.kind != LayerKind.audio) ...[
                const SizedBox(height: Gap.sm),
                Divider(color: AppColors.border),
                const SizedBox(height: Gap.lg),
                const Eyebrow('Transitions & Animations'),
                const SizedBox(height: Gap.md),

                // INTRO ROW
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: widget.layer.introAnimation,
                        decoration: const InputDecoration(labelText: 'Intro Animation'),
                        dropdownColor: AppColors.surface,
                        style: TextStyle(color: AppColors.text),
                        items: const [
                          DropdownMenuItem(value: 'None', child: Text('None')),
                          DropdownMenuItem(value: 'Snap Zoom', child: Text('Snap Zoom')),
                          DropdownMenuItem(value: 'Camera Shake', child: Text('Camera Shake')),
                          DropdownMenuItem(value: 'Whip Spin', child: Text('Whip Spin')),
                          DropdownMenuItem(value: 'Whip Slide (Up)', child: Text('Whip Slide (Up)')),
                          DropdownMenuItem(value: 'Whip Slide (Down)', child: Text('Whip Slide (Down)')),
                          DropdownMenuItem(value: 'Tilt Pop', child: Text('Tilt Pop')),
                          DropdownMenuItem(value: 'Fade In', child: Text('Fade In')),
                          DropdownMenuItem(value: 'Slide In (Left)', child: Text('Slide In (Left)')),
                          DropdownMenuItem(value: 'Slide In (Right)', child: Text('Slide In (Right)')),
                          DropdownMenuItem(value: 'Zoom In', child: Text('Zoom In')),
                          DropdownMenuItem(value: 'Crash Zoom', child: Text('Crash Zoom')),
                          DropdownMenuItem(value: 'Bounce In', child: Text('Bounce In')),
                          DropdownMenuItem(value: 'Glitch', child: Text('Glitch')),
                          DropdownMenuItem(value: 'Film Flash', child: Text('Film Flash')),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => widget.layer.introAnimation = val);
                            applyLayerTransitions(widget.layer, widget.fps);
                            widget.onSave(widget.layer);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: Gap.md),
                    SizedBox(
                      width: 120,
                      child: NumberField(
                        label: 'Duration (s)',
                        value: widget.layer.introDurationSeconds,
                        onChanged: (val) {
                          setState(() => widget.layer.introDurationSeconds = val.clamp(0.1, 5.0));
                          applyLayerTransitions(widget.layer, widget.fps);
                          widget.onSave(widget.layer);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Gap.md),

                // OUTRO ROW
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: widget.layer.outroAnimation,
                        decoration: const InputDecoration(labelText: 'Outro Animation'),
                        dropdownColor: AppColors.surface,
                        style: TextStyle(color: AppColors.text),
                        items: const [
                          DropdownMenuItem(value: 'None', child: Text('None')),
                          DropdownMenuItem(value: 'Snap Zoom Out', child: Text('Snap Zoom Out')),
                          DropdownMenuItem(value: 'Camera Shake Out', child: Text('Camera Shake Out')),
                          DropdownMenuItem(value: 'Whip Spin Out', child: Text('Whip Spin Out')),
                          DropdownMenuItem(value: 'Whip Slide Out (Up)', child: Text('Whip Slide Out (Up)')),
                          DropdownMenuItem(value: 'Whip Slide Out (Down)', child: Text('Whip Slide Out (Down)')),
                          DropdownMenuItem(value: 'Tilt Drop Out', child: Text('Tilt Drop Out')),
                          DropdownMenuItem(value: 'Fade Out', child: Text('Fade Out')),
                          DropdownMenuItem(value: 'Slide Out (Left)', child: Text('Slide Out (Left)')),
                          DropdownMenuItem(value: 'Slide Out (Right)', child: Text('Slide Out (Right)')),
                          DropdownMenuItem(value: 'Zoom Out', child: Text('Zoom Out')),
                          DropdownMenuItem(value: 'Crash Zoom Out', child: Text('Crash Zoom Out')),
                          DropdownMenuItem(value: 'Bounce Out', child: Text('Bounce Out')),
                          DropdownMenuItem(value: 'Glitch Out', child: Text('Glitch Out')),
                          DropdownMenuItem(value: 'Film Flash Out', child: Text('Film Flash Out')),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => widget.layer.outroAnimation = val);
                            applyLayerTransitions(widget.layer, widget.fps);
                            widget.onSave(widget.layer);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: Gap.md),
                    SizedBox(
                      width: 120,
                      child: NumberField(
                        label: 'Duration (s)',
                        value: widget.layer.outroDurationSeconds,
                        onChanged: (val) {
                          setState(() => widget.layer.outroDurationSeconds = val.clamp(0.1, 5.0));
                          applyLayerTransitions(widget.layer, widget.fps);
                          widget.onSave(widget.layer);
                        },
                      ),
                    ),
                  ],
                ),
              ],

              // ==========================================
              // 7. LAYOUT & TRANSFORM
              // ==========================================
              if (widget.layer.kind != LayerKind.audio) ...[
                const SizedBox(height: Gap.sm),
                Divider(color: AppColors.border),
                const SizedBox(height: Gap.lg),
                const Eyebrow('Layout & Transform'),
                const SizedBox(height: Gap.md),

                Row(
                  children: [
                    Expanded(child: SliderField(label: 'Rotation', value: widget.layer.style.rotation, min: 0.0, max: 360.0, onChanged: (val) => setState(() => widget.layer.style.rotation = val))),
                    const SizedBox(width: Gap.md),
                    Expanded(child: SliderField(label: 'Scale', value: widget.layer.style.scale, min: 0.0, max: 5.0, onChanged: (val) => setState(() => widget.layer.style.scale = val))),
                  ],
                ),
                const SizedBox(height: Gap.md),
                Wrap(
                  spacing: Gap.md, runSpacing: Gap.md,
                  children: [
                    NumberField(label: 'X %', value: widget.layer.style.x, onChanged: (value) => setState(() => widget.layer.style.x = value)),
                    NumberField(label: 'Y %', value: widget.layer.style.y, onChanged: (value) => setState(() => widget.layer.style.y = value)),
                    NumberField(label: 'Width %', value: widget.layer.style.width, onChanged: (value) => setState(() => widget.layer.style.width = value)),
                    NumberField(label: 'Height %', value: widget.layer.style.height, onChanged: (value) => setState(() => widget.layer.style.height = value)),
                  ],
                ),
              ],


              // ==========================================
              // 8. SAVE BUTTON (Bottom)
              // ==========================================
              const SizedBox(height: Gap.xxl),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text('Save Layer'),
                  onPressed: () => Navigator.pop(context, true),
                ),
              ),
              const SizedBox(height: Gap.xl),



            ],
          ),

          if (_isDownloading || _isExtractingAudio)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.background.withValues(alpha: 0.85),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.lg)),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: AppColors.primary),
                      const SizedBox(height: Gap.lg),
                      Text(
                        _isExtractingAudio ? 'Extracting Audio Track...' : 'Downloading Media...',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.text, fontSize: 16, fontWeight: FontWeight.bold, height: 1.4),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
  
  
  
  
  
  

}

class CodeEditorDialog extends StatefulWidget {
  final String initialCode;
  final TextSelection? initialHighlight;
  final bool highlightVariables;
  final ValueChanged<String> onChanged;
  final VoidCallback onSaveCode;
  final String title;
  final bool autoOpenAi;
  final String? targetLayerName;
  final String? graphicType;
  final bool restrictToLayer;

  const CodeEditorDialog({
    required this.initialCode,
    this.initialHighlight,
    this.highlightVariables = false,
    required this.onChanged,
    required this.onSaveCode,
    this.title = 'Source Code',
    this.autoOpenAi = false,
    this.targetLayerName,
    this.graphicType,
    this.restrictToLayer = false,
    super.key
  });

  @override
  State<CodeEditorDialog> createState() => _CodeEditorDialogState();
}

class _CodeEditorDialogState extends State<CodeEditorDialog> {
  late CodeHighlightController _codeController;
  final ScrollController _scrollController = ScrollController();
  bool _isSearching = false;
  bool _showReplace = false;
  String _searchQuery = '';
  String _replaceQuery = '';
  int _currentMatchIndex = 0;
  List<int> _matchIndices = [];

  @override
  void initState() {
    super.initState();
    _codeController = CodeHighlightController()..text = widget.initialCode;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.highlightVariables) {
        _highlightGraphicVariables();
      } else if (widget.initialHighlight != null) {
        _codeController.highlight = widget.initialHighlight;
        _codeController.selection = widget.initialHighlight!;
        _scrollToSelection(widget.initialHighlight!);
      }

      // <-- ADDED: Automatically open AI prompt when triggered from timeline
      if (widget.autoOpenAi && kEnableAiFeatures) {
        _openAiPrompt();
      }
    });
  }

  void _openAiPrompt() {
    final isEditingGraphicSource = widget.title.contains('Graphic Source Code') || widget.highlightVariables;
    final isLayerSelected = widget.targetLayerName != null && _codeController.selection.isValid && !_codeController.selection.isCollapsed;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FloatingAiPromptSheet(
        projectId: 'code_dialog',
        initialMode: isEditingGraphicSource
            ? AiTargetMode.graphicSource
            : (isLayerSelected ? AiTargetMode.layerJson : AiTargetMode.wholeCode),
        restrictToLayer: isEditingGraphicSource || widget.restrictToLayer,
        targetLayerName: widget.targetLayerName ?? 'Highlighted Code',
        graphicType: widget.graphicType,
        getTargetCode: (mode) {
          if (mode == AiTargetMode.layerJson && _codeController.selection.isValid && !_codeController.selection.isCollapsed) {
            return _codeController.text.substring(_codeController.selection.start, _codeController.selection.end);
          }
          return _codeController.text;
        },
        onCodeGenerated: (newCode, mode) {
          setState(() {
            if (mode == AiTargetMode.layerJson && _codeController.selection.isValid && !_codeController.selection.isCollapsed) {
              final replaced = _codeController.text.replaceRange(_codeController.selection.start, _codeController.selection.end, newCode);
              _codeController.text = replaced;
              widget.onChanged(replaced);
            } else {
              _codeController.text = newCode;
              widget.onChanged(newCode);
            }
          });
        },
      ),
    );
  }




  void _highlightGraphicVariables() {
    final code = _codeController.text;
    final funcMatch = RegExp(r'function\s+\w+\s*\(\)\s*\{').firstMatch(code);
    final renderStart = code.indexOf('return (');

    if (funcMatch != null && renderStart != -1) {
      int start = funcMatch.end;
      int end = renderStart;

      if (end> start) {
        // Trim leading/trailing whitespaces and newlines from the main variables block
        final mainSection = code.substring(start, end);
        if (mainSection.trim().isNotEmpty) {
          final adjustedStart = start + mainSection.indexOf(RegExp(r'\S'));
          final adjustedEnd = start + mainSection.lastIndexOf(RegExp(r'\S')) + 1;
          start = adjustedStart;
          end = adjustedEnd;
        } else {
          start = end;
        }

        final List<TextSelection> extras = [];

        // 🔑 FIX: Negative lookahead (?!<\/?div) ensures we ONLY grab the innermost divs
        // by forbidding the inner text from containing another <div or </div!
        final tagsMatch = RegExp(r'<div[^>]*>((?:(?!<\/?div)[\s\S])*?)<\/div>', caseSensitive: false).allMatches(code);

        for (final m in tagsMatch) {
          final innerText = m.group(1)!;
          if (innerText.trim().isNotEmpty) {

            // Calculate exact start index of inner text: (Total Match) - (length of '</div>') - (length of inner text)
            final startOfText = m.start + (m.group(0)!.length - 6 - innerText.length);

            final startTrim = startOfText + innerText.indexOf(RegExp(r'\S'));
            final endTrim = startOfText + innerText.lastIndexOf(RegExp(r'\S')) + 1;

            extras.add(TextSelection(baseOffset: startTrim, extentOffset: endTrim));
          }
        }

        setState(() {
          _codeController.extraHighlights = extras;
          _codeController.highlight = TextSelection(baseOffset: start, extentOffset: end);
          _codeController.selection = TextSelection(baseOffset: start, extentOffset: end);
        });

        if (start < end) {
          _scrollToSelection(_codeController.highlight!);
        }
      }
    }
  }





  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  void _updateSearch(String query) {
    setState(() {
      _searchQuery = query;
      if (query.isEmpty) {
        _matchIndices = [];
        _codeController.highlight = null;
        return;
      }
      _matchIndices = [];
      int index = _codeController.text.toLowerCase().indexOf(query.toLowerCase());
      while (index != -1) {
        _matchIndices.add(index);
        index = _codeController.text.toLowerCase().indexOf(query.toLowerCase(), index + query.length);
      }
      if (_matchIndices.isNotEmpty) {
        if (_currentMatchIndex >= _matchIndices.length) _currentMatchIndex = 0;
        _highlightCurrentMatch();
      } else {
        _codeController.highlight = null;
      }
    });
  }

  void _nextMatch() {
    if (_matchIndices.isEmpty) return;
    setState(() { _currentMatchIndex = (_currentMatchIndex + 1) % _matchIndices.length; _highlightCurrentMatch(); });
  }

  void _prevMatch() {
    if (_matchIndices.isEmpty) return;
    setState(() { _currentMatchIndex = (_currentMatchIndex - 1 + _matchIndices.length) % _matchIndices.length; _highlightCurrentMatch(); });
  }

  void _scrollToSelection(TextSelection selection) {
    final lineCount = _codeController.text.substring(0, selection.baseOffset).split('\n').length;
    final double offset = (lineCount - 8) * (12 * 1.5);
    if (_scrollController.hasClients) {
      _scrollController.animateTo(offset.clamp(0.0, _scrollController.position.maxScrollExtent), duration: const Duration(milliseconds: 200), curve: Curves.easeInOut);
    }
  }

  void _highlightCurrentMatch() {
    final start = _matchIndices[_currentMatchIndex];
    final end = start + _searchQuery.length;
    _codeController.highlight = TextSelection(baseOffset: start, extentOffset: end);
    _codeController.selection = TextSelection(baseOffset: start, extentOffset: end);
    WidgetsBinding.instance.addPostFrameCallback((_) { _scrollToSelection(_codeController.selection); });
  }

  void _replaceCurrent() {
    if (_matchIndices.isEmpty || _searchQuery.isEmpty) return;
    final start = _matchIndices[_currentMatchIndex];
    final end = start + _searchQuery.length;
    final newText = _codeController.text.replaceRange(start, end, _replaceQuery);
    _codeController.text = newText;
    widget.onChanged(newText);
    _updateSearch(_searchQuery);
  }

  void _replaceAll() {
    if (_searchQuery.isEmpty) return;
    final newText = _codeController.text.replaceAll(_searchQuery, _replaceQuery);
    _codeController.text = newText;
    widget.onChanged(newText);
    _updateSearch(_searchQuery);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: AppColors.background,
      child: Column(
        children: [
          // NEW: AppBar-style header to match Image/Video/Audio editors
          Container(
            color: AppColors.surface,
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: 56, // Standard AppBar height
                child: Row(
                  children: [
                    const SizedBox(width: 4),
                    // BACK / CLOSE BUTTON (Top Left)
                    IconButton(
                      icon: Icon(Icons.close, color: AppColors.text),
                      tooltip: 'Close without saving',
                      onPressed: () => Navigator.pop(context),
                    ),
                    const SizedBox(width: 8),
                    // 🔑 FIX: Use the dynamic title passed to the widget
                    // 🔑 FIX: Wrap in Expanded and add overflow protection so it never crashes on small screens
                    Expanded(
                      child: Text(
                        widget.title,
                        style: TextStyle(color: AppColors.text, fontSize: 18), // Slightly smaller font
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis, // Adds "..." if it doesn't fit
                      ),
                    ),

                    if (kEnableAiFeatures)
                      IconButton(
                        icon: Icon(Icons.auto_awesome, color: AppColors.primary),
                        tooltip: 'Ask AI',
                        onPressed: _openAiPrompt, // <-- Cleanly reuses the new method
                      ),

                    // SEARCH BUTTON (Just left of Save)
                    IconButton(
                      icon: Icon(_isSearching ? Icons.search_off : Icons.search, color: AppColors.text),
                      tooltip: 'Search',
                      onPressed: () {
                        setState(() {
                          _isSearching = !_isSearching;
                          if (!_isSearching) {
                            _searchQuery = ''; _showReplace = false; _matchIndices = []; _codeController.highlight = null;
                          }
                        });
                      },
                    ),

                    // SAVE BUTTON (Top Right)
                    IconButton(
                      icon: Icon(Icons.check, color: AppColors.text),
                      tooltip: 'Save Code & Update',
                      onPressed: widget.onSaveCode,
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
          ),

          if (_isSearching)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.xs),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: TextField(autofocus: true, decoration: InputDecoration(hintText: 'Search code...', isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), filled: true, fillColor: AppColors.surfaceSoft, border: OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: BorderSide.none)), onChanged: _updateSearch)),
                      if (_matchIndices.isNotEmpty) ...[
                        const SizedBox(width: Gap.sm),
                        Text('${_currentMatchIndex + 1}/${_matchIndices.length}', style: TextStyle(color: AppColors.textMuted)),
                        IconButton(icon: const Icon(Icons.keyboard_arrow_up), onPressed: _prevMatch),
                        IconButton(icon: const Icon(Icons.keyboard_arrow_down), onPressed: _nextMatch),
                      ] else if (_searchQuery.isNotEmpty) ...[
                        const SizedBox(width: Gap.sm),
                        Text('0/0', style: TextStyle(color: AppColors.textMuted)),
                      ],
                      IconButton(icon: Icon(_showReplace ? Icons.arrow_upward : Icons.arrow_downward, color: AppColors.text), onPressed: () => setState(() => _showReplace = !_showReplace), tooltip: 'Toggle Replace'),
                    ],
                  ),
                  if (_showReplace) ...[
                    const SizedBox(height: Gap.xs),
                    Row(
                      children: [
                        Expanded(child: TextField(decoration: InputDecoration(hintText: 'Replace...', isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), filled: true, fillColor: AppColors.surfaceSoft, border: OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: BorderSide.none)), onChanged: (val) => _replaceQuery = val)),
                        const SizedBox(width: Gap.sm),
                        TextButton(onPressed: _replaceCurrent, child: const Text('Replace')),
                        TextButton(onPressed: _replaceAll, child: const Text('All')),
                        const SizedBox(width: 48),
                      ],
                    ),
                  ]
                ],
              ),
            ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.sm),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: 2500,
                  child: TextField(
                    controller: _codeController, scrollController: _scrollController, maxLines: null, expands: true, textAlignVertical: TextAlignVertical.top,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12, color: Color(0xFFD1FAE5), height: 1.5),
                    decoration: const InputDecoration(filled: true, fillColor: Color(0xFF020617), contentPadding: EdgeInsets.all(12), border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none),
                    onChanged: (val) { widget.onChanged(val); if (_isSearching) _updateSearch(_searchQuery); },
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: Gap.lg),
        ],
      ),
    );
  }
}

class CodeEditorPanel extends StatelessWidget {
  const CodeEditorPanel({
    required this.controller, required this.error, required this.focusNode,
    required this.onApplyCode, required this.onChanged, required this.onResetCode,
    required this.onFullscreen, required this.onSaveCode, this.onEditGraphic,
    this.onAiFullscreen, this.scrollController, 
    super.key
  });

  final TextEditingController controller;
  final ScrollController? scrollController;
  final String? error;
  final FocusNode focusNode;
  final VoidCallback onApplyCode, onResetCode, onFullscreen, onSaveCode;
  final ValueChanged<String> onChanged;
  final VoidCallback? onEditGraphic;
  final VoidCallback? onAiFullscreen; // <-- ADDED

  // 🔑 FIX: Added optional bgColor and iconColor to easily style the new button
  Widget buildFloatingButton({required IconData icon, required VoidCallback onPressed, required String tooltip, Color? bgColor, Color? iconColor}) {
    return Container(
      height: 32, width: 32, decoration: BoxDecoration(color: bgColor ?? AppColors.surfaceSoft.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(60), border: Border.all(color: AppColors.border)),
      child: IconButton(padding: EdgeInsets.zero, constraints: const BoxConstraints(), icon: Center(child: Icon(icon, color: iconColor ?? AppColors.text, size: 18)), onPressed: onPressed, tooltip: tooltip),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 280,
          child: Stack(
            children: [
              TextField(
                controller: controller, scrollController: scrollController, autocorrect: false, expands: true, focusNode: focusNode, keyboardType: TextInputType.multiline, maxLines: null, minLines: null, onChanged: onChanged, textAlignVertical: TextAlignVertical.top,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12, color: Color(0xFFD1FAE5), height: 1.5),
                decoration: InputDecoration(filled: true, fillColor: Color(0xFF020617), enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: AppColors.border)), focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppColors.primary))),
              ),

              // 🔑 FIX: Grouped all editor buttons into a dynamic row on the top right
              Positioned(
                top: 8, right: 8,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (kEnableAiFeatures) ...[
                      buildFloatingButton(
                        icon: Icons.auto_awesome,
                        onPressed: onAiFullscreen ?? onFullscreen, // <-- UPDATED
                        tooltip: 'AI Edit Code',
                        bgColor: AppColors.primarySoft.withValues(alpha: 0.3),
                        iconColor: AppColors.primary,
                      ),
                      const SizedBox(width: Gap.sm),
                    ],
                    buildFloatingButton(icon: Icons.save, onPressed: onSaveCode, tooltip: 'Save Code & Update Timeline'),
                    if (onEditGraphic != null) ...[
                      const SizedBox(width: Gap.sm),
                      buildFloatingButton(
                          icon: Icons.code,
                          onPressed: onEditGraphic!,
                          tooltip: 'Edit Graphic Source Code',
                          bgColor: Colors.blue.withValues(alpha: 0.15),
                          iconColor: Colors.blueAccent
                      ),
                    ],

                    const SizedBox(width: Gap.sm),
                    buildFloatingButton(icon: Icons.fullscreen, onPressed: onFullscreen, tooltip: 'Full Screen Code Editor'),
                  ],
                ),
              ),

            ],
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: Gap.sm),
          Text(error!, style: TextStyle(color: AppColors.warning, fontWeight: FontWeight.w700)),
        ],
        const SizedBox(height: Gap.sm),
      ],
    );
  }
}

class ProjectSettingsPanel extends StatefulWidget {
  const ProjectSettingsPanel({required this.composition, required this.onChanged, super.key});
  final CompositionTemplate composition;
  final ValueChanged<CompositionTemplate> onChanged;

  @override
  State<ProjectSettingsPanel> createState() => _ProjectSettingsPanelState();
}

class _ProjectSettingsPanelState extends State<ProjectSettingsPanel> {
  late CompositionTemplate draft;

  @override
  void initState() {
    super.initState();
    draft = widget.composition.clone();
  }

  void update(VoidCallback change) {
    setState(() {
      change();
      draft.fps = 30; // 🔑 Hardcode to 30 FPS globally
      draft.durationInFrames = (draft.fps * draft.durationSeconds).round().clamp(1, 100000).toInt();
      widget.onChanged(draft);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Eyebrow('Settings'),
        const Text('Video Setup', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: Gap.lg),
        TextFormField(initialValue: draft.title, decoration: const InputDecoration(labelText: 'Video title'), onChanged: (value) => update(() => draft.title = value)),
        const SizedBox(height: Gap.md),
        Wrap(
          spacing: Gap.sm,
          children: [
            SizeTemplateChip(label: 'Vertical 9:16', selected: draft.aspectRatio == '9:16', onTap: () => update(() { draft.aspectRatio = '9:16'; draft.width = 1080; draft.height = 1920; })),
            SizeTemplateChip(label: 'Square 1:1', selected: draft.aspectRatio == '1:1', onTap: () => update(() { draft.aspectRatio = '1:1'; draft.width = 1080; draft.height = 1080; })),
            SizeTemplateChip(label: 'Landscape 16:9', selected: draft.aspectRatio == '16:9', onTap: () => update(() { draft.aspectRatio = '16:9'; draft.width = 1920; draft.height = 1080; })),
          ],
        ),
        const SizedBox(height: Gap.md),
        Wrap(
          spacing: Gap.md, runSpacing: Gap.md,
          children: [
            NumberField(label: 'Width', value: draft.width.toDouble(), onChanged: (value) => update(() { draft.aspectRatio = 'custom'; draft.width = value.round(); })),
            NumberField(label: 'Height', value: draft.height.toDouble(), onChanged: (value) => update(() { draft.aspectRatio = 'custom'; draft.height = value.round(); })),
            NumberField(label: 'Length (sec)', value: draft.durationSeconds, onChanged: (value) => update(() => draft.durationSeconds = value)),
            // 🔑 Commented out FPS field to strictly enforce 30 FPS
            // NumberField(label: 'FPS', value: draft.fps.toDouble(), onChanged: (value) => update(() => draft.fps = value.round())),
          ],
        ),

        const SizedBox(height: Gap.lg),

        ColorPickerField(
            label: 'Background Color (Hex)',
            selectedColor: draft.backgroundColor,
            onChanged: (hex) => update(() => draft.backgroundColor = hex)
        ),

      ],
    );
  }
}

class RenderPanel extends StatelessWidget {
  const RenderPanel({
    required this.jobs,
    required this.onTemplateSelected,
    required this.onQueueRender,
    required this.templates,
    required this.selectedTemplateId,
    required this.onStopJob,
    required this.onRetryJob,
    super.key,
  });

  final List<RenderJob> jobs;
  final ValueChanged<String> onTemplateSelected;
  final VoidCallback onQueueRender;
  final List<RenderTemplate> templates;
  final String selectedTemplateId;
  final ValueChanged<RenderJob> onStopJob;
  final ValueChanged<RenderJob> onRetryJob;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 620),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Eyebrow('Save & Share Video'),
            const SizedBox(height: Gap.md),
            LayoutBuilder(
                builder: (context, constraints) {
                  // 🔑 Dynamically calculate exactly 50% width minus the spacing gap
                  final itemWidth = (constraints.maxWidth - Gap.md) / 2.01;
                  return Wrap(
                    spacing: Gap.sm, runSpacing: Gap.sm,
                    children: templates.map((template) => InkWell(
                      onTap: () => onTemplateSelected(template.id),
                      borderRadius: BorderRadius.circular(Radii.md),
                      child: Container(
                        width: itemWidth,
                        padding: const EdgeInsets.all(Gap.md), // 🔑 Tighter padding to prevent text overflow
                        decoration: BoxDecoration(color: AppColors.surfaceSoft, border: Border.all(color: template.id == selectedTemplateId ? AppColors.primary : AppColors.border), borderRadius: BorderRadius.circular(Radii.md)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Flexible(child: Text(template.label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis)),
                              if (renderTemplateNeedsPro(template)) ...[const SizedBox(width: 4), const ProBadge(small: true)],
                            ]),
                            const SizedBox(height: 2),
                            Text('${template.resolution} · ${template.codec.toUpperCase()}', style: TextStyle(color: AppColors.textMuted, fontSize: 10)),
                          ],
                        ),
                      ),
                    )).toList(),
                  );
                }
            ),
            // ClipChop Pro: free exports carry a watermark; one tap to remove it.
            ValueListenableBuilder<bool>(
              valueListenable: ProService.instance.isProNotifier,
              builder: (context, isPro, _) => isPro ? const SizedBox.shrink() : Padding(
                padding: const EdgeInsets.only(top: Gap.md),
                child: Row(children: [
                  const Icon(Icons.water_drop_outlined, size: 16, color: AppColors.textMuted),
                  const SizedBox(width: 6),
                  const Expanded(child: Text('Free exports include a small "Made with ClipChop" watermark.', style: TextStyle(color: AppColors.textMuted, fontSize: 11))),
                  TextButton(
                    onPressed: () => showProPaywall(context, feature: ProFeature.noWatermark),
                    style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), visualDensity: VisualDensity.compact),
                    child: const Text('Remove', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: Gap.lg),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md))
                  ),
                  onPressed: onQueueRender,
                  icon: const Icon(Icons.add_to_queue, size: 18),
                  label: const Text('Add to Render Queue', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14))
              ),
            ),
            const SizedBox(height: Gap.xl),
            const Eyebrow('Render Queue'),
            const SizedBox(height: Gap.md),
            if (jobs.isEmpty)
              Text('No renders queued yet. Pick a template and start a render.', style: TextStyle(color: AppColors.textMuted))
            else
              for (final job in jobs)
                Padding(
                  padding: const EdgeInsets.only(bottom: Gap.sm),
                  child: GestureDetector(
                    onLongPressStart: (details) async {
                      if (job.status != RenderStatus.rendering && job.status != RenderStatus.failed) return;
                      final position = details.globalPosition;
                      final action = await showMenu<String>(
                        context: context,
                        color: AppColors.surface,
                        position: RelativeRect.fromLTRB(position.dx, position.dy, position.dx + 1.0, position.dy + 1.0),
                        items: [
                          if (job.status == RenderStatus.rendering)
                            const PopupMenuItem<String>(
                              value: 'stop',
                              child: Row(
                                children: [
                                  Icon(Icons.stop_circle_outlined, color: Colors.red, size: 20),
                                  SizedBox(width: 8),
                                  Text('Stop Render', style: TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
                                ],
                              ),
                            ),
                          if (job.status == RenderStatus.failed)
                            PopupMenuItem<String>(
                              value: 'retry',
                              child: Row(
                                children: [
                                  Icon(Icons.replay, color: AppColors.primary, size: 20),
                                  SizedBox(width: 8),
                                  Text('Retry Render', style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w600)),
                                ],
                              ),
                            ),
                        ],
                      );

                      if (action == 'stop') {
                        onStopJob(job);
                      } else if (action == 'retry') {
                        onRetryJob(job);
                      }
                    },
                    child: InkWell(
                      borderRadius: BorderRadius.circular(Radii.md),
                      onTap: job.savedUri == null ? null : () async {
                        final path = Uri.parse(job.savedUri!).path;
                        await OpenFilex.open(path);
                      },
                      child: Container(
                        padding: const EdgeInsets.all(Gap.md),
                        decoration: BoxDecoration(color: AppColors.backgroundAlt, border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(Radii.md)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(child: Text(job.templateTitle, style: const TextStyle(fontWeight: FontWeight.w800), maxLines: 1, overflow: TextOverflow.ellipsis)),
                                Text(job.status.name.toUpperCase(), style: TextStyle(color: job.status == RenderStatus.failed ? Colors.redAccent : AppColors.success, fontSize: 11, fontWeight: FontWeight.w700)),
                              ],
                            ),
                            Text(job.templateLabel, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                            const SizedBox(height: Gap.sm),
                            LinearProgressIndicator(value: job.progress / 100, color: job.status == RenderStatus.failed ? Colors.redAccent : AppColors.success, backgroundColor: AppColors.surfaceSoft),
                            const SizedBox(height: Gap.xs),
                            if (job.savedUri != null)
                              Row(
                                children: [
                                  Expanded(child: Text('Saved to ${job.directoryLabel}: ${job.savedUri}', style: TextStyle(color: AppColors.textMuted, fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis)),


                                  IconButton(
                                    icon: Icon(Icons.share, color: AppColors.primary, size: 20),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    tooltip: 'Share Video',
                                    onPressed: () async {
                                      final path = Uri.parse(job.savedUri!).path;
                                      await Share.shareXFiles([XFile(path)], text: 'Check out my video created with ClipChop!');
                                    },
                                  ),
                                  /*
                                  PopupMenuButton<String>(
                                    icon: const Icon(Icons.share, color: AppColors.primary, size: 20),
                                    padding: EdgeInsets.zero,
                                    tooltip: 'Share Options',
                                    color: AppColors.surfaceSoft,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
                                    onSelected: (value) async {
                                      final path = Uri.parse(job.savedUri!).path;
                                      if (value == 'standard') {
                                        // Standard video MIME type for Instagram, TikTok, etc.
                                        await Share.shareXFiles([XFile(path, mimeType: 'video/mp4')], text: 'Check out my video created with ClipChop!');
                                      } else if (value == 'document') {
                                        // Generic raw data MIME type forces WhatsApp/Email to treat it as a file attachment
                                        await Share.shareXFiles([XFile(path, mimeType: 'application/octet-stream')], text: 'Check out my video created with ClipChop!');
                                      }
                                    },
                                    itemBuilder: (context) => const [
                                      PopupMenuItem(value: 'standard', child: Row(children: [Icon(Icons.video_library, color: AppColors.text, size: 18), SizedBox(width: 8), Text('Share Video (Standard)')])),
                                      PopupMenuItem(value: 'document', child: Row(children: [Icon(Icons.insert_drive_file, color: AppColors.text, size: 18), SizedBox(width: 8), Text('Share as Document (HQ)')])),
                                    ],
                                  ),
                                   */
                                ],
                              ),
                            if (job.error != null) Text(job.error!, style: TextStyle(color: AppColors.warning, fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

}

// ==========================================
// SECTION 8: STUDIO SCREEN & TIMELINE
// ==========================================



class VideoTemplatesScreen extends StatefulWidget {
  final List<CompositionTemplate> templates;
  final ValueChanged<CompositionTemplate> onTemplateSelected;
  final bool isLibraryMode;
  final ValueChanged<CompositionTemplate>? onDelete;
  final ValueChanged<CompositionTemplate>? onInsert; // 🔑 NEW: Insert callback

  const VideoTemplatesScreen({
    required this.templates,
    required this.onTemplateSelected,
    this.isLibraryMode = false,
    this.onDelete,
    this.onInsert, // 🔑 NEW
    super.key,
  });

  @override
  State<VideoTemplatesScreen> createState() => _VideoTemplatesScreenState();
}

class _VideoTemplatesScreenState extends State<VideoTemplatesScreen> {
  late final ScrollController _scrollController;
  int _focusedIndex = 0;
  late List<CompositionTemplate> _displayList; // 🔑 Tracks deletions instantly

  @override
  void initState() {
    super.initState();
    _displayList = List.from(widget.templates);
    _scrollController = ScrollController();
    _scrollController.addListener(_onScroll);
  }
  void _onScroll() {
    if (!_scrollController.hasClients) return;
    int maxIndex = _displayList.isEmpty ? 0 : _displayList.length - 1;
    // 🔑 FIX: Subtract ~80px from the offset to account for the new header height so auto-play math remains perfect
    double cardOffset = math.max(0, _scrollController.offset - 80);
    int calculated = (cardOffset / 520).round().clamp(0, maxIndex);
    if (calculated != _focusedIndex) {
      setState(() => _focusedIndex = calculated);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: AppColors.background,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Stack(
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(Gap.md, Gap.lg, Gap.md, Gap.lg),
                    // 🔑 FIX: Add +1 to length to accommodate the new header at index 0
                    itemCount: _displayList.isEmpty ? 2 : _displayList.length + 1,
                    itemBuilder: (context, index) {

                      // 🔑 NEW: Scrollable Header
                      if (index == 0) {
                        return Padding(
                          // Indented exactly 54px to clear the floating back button perfectly
                          padding: const EdgeInsets.only(bottom: Gap.lg, top: Gap.xs, left: 60),
                          child: Text(
                            widget.isLibraryMode ? 'Browse Library' : 'Browse Templates',
                            style: TextStyle(color: AppColors.text, fontSize: 22, fontWeight: FontWeight.w100, letterSpacing: 0.5),
                          ),
                        );
                      }

                      if (_displayList.isEmpty) {
                        return Padding(
                          padding: EdgeInsets.only(top: 40),
                          child: Center(child: Text("No videos found.", style: TextStyle(color: AppColors.textMuted))),
                        );
                      }

                      // 🔑 Offset by 1 for the actual cards
                      final templateIndex = index - 1;
                      final template = _displayList[templateIndex];

                      return SampleFeedCard(
                        key: ValueKey(template.id), // 🔑 FIX: This forces Flutter to destroy the deleted item's state instead of giving it to the next video!
                        composition: template,
                        isFocused: templateIndex == _focusedIndex,
                        isLibraryMode: widget.isLibraryMode,
                        onSelect: (hydratedComp) => widget.onTemplateSelected(hydratedComp),
                        onInsert: widget.isLibraryMode ? (hydratedComp) => widget.onInsert?.call(hydratedComp) : null,
                        onDelete: widget.isLibraryMode ? () {
                          widget.onDelete?.call(template);
                          setState(() {
                            _displayList.removeWhere((c) => c.id == template.id);
                            if (_focusedIndex >= _displayList.length && _focusedIndex > 0) _focusedIndex--;
                          });
                        } : null,
                      );
                    },
                  ),
                ),
              ),
              Positioned(
                top: 22,
                left: 22,
                child: SizedBox(
                  width: 36,
                  height: 36,
                  child: Material(
                    color: AppColors.surface,
                    shape: CircleBorder(side: BorderSide(color: AppColors.border, width: 1)),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Navigator.of(context).pop(),
                      child: Center(child: Icon(Icons.arrow_back, color: AppColors.text, size: 16)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}



class _CustomPickerDelegate extends DefaultAssetPickerBuilderDelegate {
  _CustomPickerDelegate({required super.provider, required super.initialPermission});

  @override
  SpecialItemPosition get specialItemPosition => SpecialItemPosition.prepend;

  @override
  Widget? specialItemBuilder(BuildContext context, AssetPathEntity? path, int length) {
    if (path?.isAll != true) return const SizedBox.shrink();
    return InkWell(
      onTap: () async => await PhotoManager.presentLimited(),
      child: ColoredBox(
        color: AppColors.text.withValues(alpha: 0.12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add_to_photos, color: AppColors.text, size: 32),
            SizedBox(height: 8),
            Text('Add More', style: TextStyle(color: AppColors.text, fontSize: 13, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }
}







class AutoPlayVideoPreview extends StatefulWidget {
  final String url;
  const AutoPlayVideoPreview({required this.url, super.key});

  @override
  State<AutoPlayVideoPreview> createState() => _AutoPlayVideoPreviewState();
}

class _AutoPlayVideoPreviewState extends State<AutoPlayVideoPreview> {
  late VideoPlayerController _controller;
  bool _isInitialized = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _controller.initialize().then((_) {
      if (mounted) {
        _controller.setVolume(0); // Silent preview
        _controller.setLooping(true);
        _controller.play();
        setState(() => _isInitialized = true);
      }
    }).catchError((_) {
      // Fail silently if URL is broken
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isInitialized) return Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.border)));
    return VideoPlayer(_controller);
  }
}








class LiveGraphicIconPreview extends StatefulWidget {
  final String baseType;
  const LiveGraphicIconPreview({required this.baseType, super.key});

  @override
  State<LiveGraphicIconPreview> createState() => _LiveGraphicIconPreviewState();
}

class _LiveGraphicIconPreviewState extends State<LiveGraphicIconPreview> {
  bool _isLoading = true;
  String _generatedCode = '';
  final String _layerId = 'preview_layer';
  int _frame = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _loadCode();
  }

  Future<void> _loadCode() async {
    try {
      // 1. Add a slight staggered delay to prevent the UI from freezing when GridView spawns 9 webviews at once
      await Future.delayed(const Duration(milliseconds: 150));
      if (!mounted) return;

      // 2. Load and clean the raw TSX component code
      final initialCode = await rootBundle.loadString('lib/templates/${widget.baseType}.tsx');
      String cleanedCode = initialCode.replaceAll(RegExp(r'/\*\*[\s\S]*?\*/'), '').replaceAll(RegExp(r'import[\s\S]*?;'), '').replaceAll('"use client";', '').replaceAll("'use client';", '').replaceAll('export default function', 'function').replaceAll('export default', '');
      cleanedCode = cleanedCode.replaceAll(RegExp(r'\n\s*\n\s*\n'), '\n\n').trim();

      // 3. Temporarily cache it in the global registry so the compiler finds it
      _globalGraphicCodeRegistry[widget.baseType] = cleanedCode;

      // 🔑 FIX: Set a tight 90-frame duration so the animation naturally loops every 3 seconds instead of sitting still for 10 seconds!
      const int loopFrames = 90;

      // 4. Create a dummy composition tailored exactly for this thumbnail
      final dummyLayer = CompositionLayer(
          id: _layerId, name: 'dummy', kind: LayerKind.graphic, color: '#00000000',
          content: jsonEncode({"type": widget.baseType}), reactComponent: 'DummyComponent',
          startFrame: 0, durationInFrames: loopFrames, lane: 0,
          style: LayerStyleModel(x: 0, y: 0, width: 100, height: 100, opacity: 1, scale: 1, rotation: 0, fontSize: 24, borderRadius: 0, borderWidth: 0, volume: 0),
          keyframes: []
      );

      final dummyComp = CompositionTemplate(
          id: 'dummy-${widget.baseType}', title: 'dummy', description: '', aspectRatio: '1:1',
          width: 400, height: 400, fps: 30, durationSeconds: loopFrames / 30, durationInFrames: loopFrames,
          palette: const ['#FFFFFF'], layers: [dummyLayer]
      );

      // 5. Compile!
      _generatedCode = generateCompositionCode(dummyComp);

      if (mounted) {
        setState(() => _isLoading = false);
        // Run the thumbnail animation at 15 FPS (skipping by 2) to save battery and prevent lag
        _timer = Timer.periodic(const Duration(milliseconds: 66), (_) {
          if (mounted) setState(() => _frame = (_frame + 2) % loopFrames); // 🔑 Loops cleanly back to 0 every 90 frames
        });
      }
    } catch (_) {
      // Fails silently if the .tsx file is missing
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.border)));

    // AbsorbPointer prevents the user from accidentally swiping/clicking inside the tiny WebView!
    return AbsorbPointer(
      child: RemotionPreviewView(generatedReactCode: _generatedCode, currentFrame: _frame, layerId: _layerId),
    );
  }
}









class StudioScreen extends StatefulWidget {
  const StudioScreen({super.key});

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}


class _StudioScreenState extends State<StudioScreen> with WidgetsBindingObserver, PauseWhenCovered {
  late List<CompositionTemplate> compositions;
  late String selectedCompositionId;
  String? selectedLayerId;
  String selectedTemplateId = 'mobile-fast';
  int currentFrame = 0;
  bool isPlaying = false;
  bool showLayers = true;
  String? codeError;
  bool _isCanvasEditing = false;
  bool _isTimelineVisible = false;
  bool _showReorderArrows = false; // 🔑 Controls visibility of timeline reorder arrows

  final codeController = CodeHighlightController();
  final timelineScrollController = ScrollController();
  final codeScrollController = ScrollController();
  final codeFocusNode = FocusNode();
  final renderRevision = ValueNotifier<int>(0);
  final jobs = <RenderJob>[];
  Timer? codeHighlightClearTimer;
  Timer? playbackTimer;
  Timer? renderTimer;
  Timer? _codeDebounceTimer;

  final List<CompositionTemplate> _undoStack = [];
  final List<CompositionTemplate> _redoStack = [];
  final mainScrollController = ScrollController();

  bool _isHydrating = false;
  bool _isProcessingProject = false;
  String? _processingMessage; // optional custom text for the processing overlay
  int _mediaRefreshKey = 0;
  bool _isDeveloperMode = false; // 🔑 NEW: Controls complexity toggle

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>(); // 🔑 NEW: Controls left sliding bar
  final GlobalKey _renderBoundaryKey = GlobalKey();
  // 🔑 FIX 1: Isolate background state from the main UI
  final ValueNotifier<int> _backgroundFrameNotifier = ValueNotifier<int>(0);
  RenderJob? _activeRenderJob;

  String? _movingLayerId;

  StreamSubscription<SharedMedia>? _intentSubscription; // 🔑 FIX: Updated Type

  // Onboarding walkthrough: keys on the controls it spotlights.
  final GlobalKey _tourMenuKey = GlobalKey(debugLabel: 'tour_menu');
  final GlobalKey _tourTitleKey = GlobalKey(debugLabel: 'tour_title');
  final GlobalKey _tourStatsKey = GlobalKey(debugLabel: 'tour_stats');
  final GlobalKey _tourAiKey = GlobalKey(debugLabel: 'tour_ai');
  final GlobalKey _tourSaveKey = GlobalKey(debugLabel: 'tour_save');
  final GlobalKey _tourCreateKey = GlobalKey(debugLabel: 'tour_create');
  final CompositionPreviewWalkthroughKeys _tourPreviewKeys = CompositionPreviewWalkthroughKeys();
  Timer? _tourStartTimer;
  Timer? _proPromptTimer;

  // 🔑 NEW: Stop an active or rendering job
  void _stopJob(RenderJob job) {
    setState(() {
      if (_activeRenderJob?.id == job.id) {
        _activeRenderJob = null;
      }
      job.status = RenderStatus.failed;
      job.error = 'Render stopped by user.';
    });
    notifyRenderChanged(); // 🔑 FIX: Force the dialog to rebuild!
    _persistRenderJobs();
    _processRenderQueue();
  }

  // 🔑 NEW: Retry a failed job
  void _retryJob(RenderJob job) {
    setState(() {
      job.status = RenderStatus.queued;
      job.error = null;
      job.progress = 0;
    });
    notifyRenderChanged(); // 🔑 FIX: Force the dialog to rebuild!
    _persistRenderJobs();
    _processRenderQueue();
  }

  // 🔑 FIX: Target and delete any render folder that doesn't belong to an active or failed job
  Future<void> _cleanupStaleRenders() async {
    try {
      final mediaDir = await getAppMediaDirectory();
      if (!await mediaDir.exists()) return;
      final entities = await mediaDir.list().toList();

      // Get IDs of all jobs that are still pending, rendering, or failed (so they can be retried)
      final activeJobIds = jobs.where((j) => j.status != RenderStatus.done).map((j) => j.id).toList();

      for (final entity in entities) {
        if (entity is Directory && entity.path.contains('clipchop_renders_')) {
          // If the folder doesn't match a currently active/failed job ID, nuke it!
          bool isNeeded = activeJobIds.any((activeId) => entity.path.contains(activeId));

          if (!isNeeded) {
            try { await entity.delete(recursive: true); } catch (_) {} // 🔑 FIX: Silently ignore OS locks
          }
        }
      }
    } catch (e) {
      debugPrint('Cleanup error: $e');
    }
  }

  // 🔑 NEW: Saves the render queue to disk
  Future<void> _persistRenderJobs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('clipchop_render_jobs', jsonEncode(jobs.map((j) => j.toJson()).toList()));
    } catch (e) {
      debugPrint('Failed to save jobs: $e');
    }
  }

  void _updateLayerTiming(String layerId, int startFrame, int durationInFrames) {
    final next = selectedComposition.clone();
    final layer = next.layers.firstWhere((l) => l.id == layerId);
    layer.startFrame = startFrame;
    layer.durationInFrames = durationInFrames;
    applyLayerTransitions(layer, next.fps); // 🔑 Automatically recalibrates intro/outro keyframes!
    setState(() => compositions = compositions.map((c) => c.id == next.id ? next : c).toList());
    syncCodeFromComposition();
  }

  CompositionTemplate get selectedComposition => compositions.firstWhere((c) => c.id == selectedCompositionId, orElse: () => compositions.first);

  RenderTemplate get selectedTemplate {
    if (selectedTemplateId == 'custom') {
      return RenderTemplate(id: 'custom', label: 'Template', resolution: '${selectedComposition.width}x${selectedComposition.height}', codec: 'h264', bitrate: '');
    }
    return renderTemplates.firstWhere((template) => template.id == selectedTemplateId, orElse: () => renderTemplates.first);
  }


  Future<void> _promptTemplateInsertOrCreate(CompositionTemplate remixedTemplate) async {
    final double initialStartSec = currentFrame / selectedComposition.fps;
    final startCtrl = TextEditingController(text: initialStartSec.toStringAsFixed(2));

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
        title: Text('Create New Video?', style: TextStyle(color: AppColors.text, fontSize: 18, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: startCtrl,
              decoration: const InputDecoration(labelText: 'Insert at (s)'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: TextStyle(color: AppColors.text),
            ),
            const SizedBox(height: Gap.md),
            Row(
              children: [
                GestureDetector(
                  onTap: () => startCtrl.text = '0.00',
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(Radii.pill)),
                    child: Text('Start', style: TextStyle(color: AppColors.text, fontSize: 11)),
                  ),
                ),
                const SizedBox(width: Gap.sm),
                GestureDetector(
                  // 🔑 FIX: Dynamically calculate the end time based on current frame length
                  onTap: () => startCtrl.text = (selectedComposition.durationInFrames / selectedComposition.fps).toStringAsFixed(2),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(Radii.pill)),
                    child: Text('End', style: TextStyle(color: AppColors.text, fontSize: 11)),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx, 'insert');
            },
            child: Text('Insert', style: TextStyle(color: AppColors.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: () {
              Navigator.pop(ctx, 'create');
            },
            child: const Text('Create', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (result == 'create') {
      _undoStack.clear(); _redoStack.clear();
      final duplicate = remixedTemplate.clone();
      duplicate.id = 'custom-${DateTime.now().millisecondsSinceEpoch}';
      duplicate.title = _getUniqueTitle(remixedTemplate.title);

      setState(() {
        compositions = [duplicate, ...compositions];
        selectedCompositionId = duplicate.id;
        selectedLayerId = duplicate.layers.isEmpty ? null : duplicate.layers.first.id;
        currentFrame = 0; isPlaying = false; _isCanvasEditing = false;
        playbackTimer?.cancel(); playbackTimer = null;
        syncCodeFromComposition();
      });
      _hydrateComposition(selectedComposition);
      _persistState();
    } else if (result == 'insert') {
      final double insertSec = double.tryParse(startCtrl.text) ?? initialStartSec;
      final int offsetFrames = (insertSec * selectedComposition.fps).round();
      final String uniqueBatchId = DateTime.now().millisecondsSinceEpoch.toString();

      final next = selectedComposition.clone();
      int maxEndFrame = next.durationInFrames;

      for (var layer in remixedTemplate.layers) {
        final newLayer = layer.clone();
        newLayer.startFrame += offsetFrames;
        newLayer.id = '${newLayer.id}-$uniqueBatchId';
        newLayer.lane = next.layers.length;
        next.layers.add(newLayer);

        if (newLayer.startFrame + newLayer.durationInFrames > maxEndFrame) {
          maxEndFrame = newLayer.startFrame + newLayer.durationInFrames;
        }
      }

      if (maxEndFrame > next.durationInFrames) {
        next.durationInFrames = maxEndFrame;
        next.durationSeconds = maxEndFrame / next.fps;
      }

      updateSelectedComposition(next);
      if (remixedTemplate.layers.isNotEmpty) {
        setState(() => selectedLayerId = remixedTemplate.layers.first.id + '-$uniqueBatchId');
      }
      _hydrateComposition(selectedComposition);
    }
  }
  
  
  
  
  
  

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);


    compositions = [];
    compositions.add(createBlankComposition(_getUniqueTitle('Untitled Video'), 1080, 1920, 30, 10, '9:16'));
    selectedCompositionId = compositions.first.id;
    selectedLayerId = compositions.first.layers.isEmpty ? null : compositions.first.layers.first.id;
    codeController.text = generateCompositionCode(selectedComposition);

    _loadLocalState().then((_) async {
      if (mounted) {
        await _showQuickStartMenu();
        _maybeStartWalkthrough();
        _maybeShowProTasteEnded();
      }
    });

    // 🔑 FIX: Trigger the asset extraction exactly once on boot!
    _copyAssetsToMediaFolder();
  }

  // Shows the onboarding walkthrough once, the first time the studio is idle and on top.
  Future<void> _maybeStartWalkthrough() async {
    if (await OnboardingWalkthrough.hasCompleted()) return;
    _tourStartTimer?.cancel();
    _tourStartTimer = Timer.periodic(const Duration(milliseconds: 600), (timer) {
      if (!mounted) { timer.cancel(); return; }
      final isOnTop = ModalRoute.of(context)?.isCurrent ?? false;
      final drawerOpen = _scaffoldKey.currentState?.isDrawerOpen ?? false;
      if (!isOnTop || drawerOpen || _isHydrating || _isProcessingProject) return;
      timer.cancel();
      _startWalkthrough();
    });
  }

  // ClipChop Pro (subscription builds): once the free Pro days are over, offer Pro once,
  // as soon as the studio is idle and on top.
  Future<void> _maybeShowProTasteEnded() async {
    if (!await ProService.instance.consumeTasteEndedPrompt()) return;
    _proPromptTimer?.cancel();
    _proPromptTimer = Timer.periodic(const Duration(milliseconds: 700), (timer) {
      if (!mounted) { timer.cancel(); return; }
      final isOnTop = ModalRoute.of(context)?.isCurrent ?? false;
      final drawerOpen = _scaffoldKey.currentState?.isDrawerOpen ?? false;
      if (!isOnTop || drawerOpen || OnboardingWalkthrough.isShowing || _isHydrating || _isProcessingProject) return;
      timer.cancel();
      showProPaywall(context, feature: ProFeature.tasteEnded);
    });
  }

  void _startWalkthrough() {
    if (!mounted || OnboardingWalkthrough.isShowing) return;
    if (mainScrollController.hasClients) mainScrollController.jumpTo(0);
    OnboardingWalkthrough.show(context, accent: AppColors.primary, surface: AppColors.surface, steps: [
      const WalkthroughStep(icon: Icons.waving_hand, title: 'Welcome to ClipChop', body: "Here's a one-minute tour of what ClipChop can do for you."),
      WalkthroughStep(targetKey: _tourCreateKey, icon: Icons.auto_fix_high, circular: true, title: 'Reverse Engineer & Reelify', body: 'Copy any viral edit: Reverse Engineer finds every cut so you can drop in your own clips. Or Reelify: pick your clips and get a reel in seconds. Templates live here too.'),
      WalkthroughStep(targetKey: _tourPreviewKeys.remix, icon: Icons.add_photo_alternate, circular: true, title: 'Remix With Your Media', body: 'Swap every photo and video in a template or remake for your own, in one go.'),
      WalkthroughStep(targetKey: _tourPreviewKeys.addLayer, icon: Icons.add, circular: true, title: 'Graphics, Captions & Voices', body: '80+ animated titles, logo reveals and transitions, auto-captions in viral styles, AI voiceovers, music, text, stickers and filters.'),
      if (kEnableAiFeatures)
        WalkthroughStep(targetKey: _tourAiKey, icon: Icons.auto_awesome, circular: true, title: 'AI Assistant', body: 'Just describe the edit and the AI does it, for the whole video or the selected layer.'),
      WalkthroughStep(targetKey: _tourPreviewKeys.stage, icon: Icons.touch_app, spotlightPadding: 2, title: 'Edit Right on the Video', body: 'Long-press a layer to edit it on the canvas: drag to move, pinch to resize and twist to rotate.'),
      WalkthroughStep(targetKey: _tourPreviewKeys.timelineToggle, icon: Icons.view_timeline, title: 'Timeline', body: 'Trim, split, duplicate and reorder layers. Tap a layer to edit it, long-press for more.'),
      WalkthroughStep(targetKey: _tourSaveKey, icon: Icons.reply, circular: true, title: 'Export Up to 4K', body: 'Pick a quality and save your video to your phone. Exports keep going in the background.'),
      const WalkthroughStep(icon: Icons.rocket_launch, title: "You're All Set!", body: 'Start creating. Dark Mode and this tour are in the side menu.'),
    ]);
  }

  Future<void> _showQuickStartMenu() async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
        child: Padding(
          padding: const EdgeInsets.all(Gap.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.auto_awesome, color: AppColors.primary, size: 48),
              const SizedBox(height: Gap.md),
              Text('Welcome to ClipChop', style: TextStyle(color: AppColors.text, fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: Gap.sm),
              Text('What would you like to create today?', textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
              const SizedBox(height: Gap.xl),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md))
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _quickCreateReel();
                  },
                  icon: const Icon(Icons.video_library, color: Colors.white),
                  label: const Text('Reelify', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(height: Gap.md),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      side: BorderSide(color: AppColors.primary.withValues(alpha: 0.5)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md))
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _reverseEngineerVideo();
                  },
                  icon: Icon(Icons.auto_fix_high, color: AppColors.primary),
                  label: Text('Reverse Engineer', style: TextStyle(color: AppColors.primary, fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(height: Gap.md),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      side: BorderSide(color: AppColors.primary.withValues(alpha: 0.5)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md))
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    showVideoTemplatesDialog();
                  },
                  icon: Icon(Icons.movie_creation_outlined, color: AppColors.primary),
                  label: Text('Browse Templates', style: TextStyle(color: AppColors.primary, fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(height: Gap.lg),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Skip for now', style: TextStyle(color: AppColors.textMuted, fontSize: 14)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _quickCreateReel() async {
    _undoStack.clear(); _redoStack.clear();
    final composition = createBlankComposition(_getUniqueTitle('Reelify'), 1080, 1920, 30, 6, '9:16');
    setState(() {
      compositions = [composition, ...compositions];
      selectedCompositionId = composition.id;
      selectedLayerId = null;
      currentFrame = 0; isPlaying = false; _isCanvasEditing = false;
      playbackTimer?.cancel(); playbackTimer = null;
      syncCodeFromComposition();
    });
    _hydrateComposition(selectedComposition);
    _persistState();

    await _addMediaGallery(popDialog: false);






    // 🔑 FIX: sharedMediaStream is a getter (no parentheses)
    _intentSubscription = ShareHandlerPlatform.instance.sharedMediaStream.listen((SharedMedia media) {
      if (media.attachments != null) {
        // 🔑 FIX: Safely cast the list to remove any nulls
        final validAttachments = media.attachments!.whereType<SharedAttachment>().toList();
        if (validAttachments.isNotEmpty) {
          _handleSharedMedia(validAttachments);
        }
      }
    });

    // 🔑 FIX: The correct method name is getInitialSharedMedia()
    ShareHandlerPlatform.instance.getInitialSharedMedia().then((SharedMedia? media) {
      if (media != null && media.attachments != null) {
        // 🔑 FIX: Safely cast the list
        final validAttachments = media.attachments!.whereType<SharedAttachment>().toList();
        if (validAttachments.isNotEmpty) {
          _handleSharedMedia(validAttachments);
        }
      }
    });






  }

  @override
  void dispose() {
    _tourStartTimer?.cancel();
    _proPromptTimer?.cancel();
    _backgroundFrameNotifier.dispose(); // 🔑 Add this
    _intentSubscription?.cancel(); // 🔑 ADD THIS
    WidgetsBinding.instance.removeObserver(this);
    _codeDebounceTimer?.cancel();
    timelineScrollController.dispose();
    codeScrollController.dispose();
    codeHighlightClearTimer?.cancel();
    playbackTimer?.cancel();
    renderTimer?.cancel();
    renderRevision.dispose();
    codeFocusNode.dispose();
    codeController.dispose();
    mainScrollController.dispose();
    super.dispose();
  }

  Future<void> _handleSharedMedia(List<SharedAttachment> sharedFiles) async {
    if (sharedFiles.isEmpty) return;

    // 🔑 Create a fresh video project automatically
    _undoStack.clear(); _redoStack.clear();
    final composition = createBlankComposition(_getUniqueTitle('Shared Media'), 1080, 1920, 30, 10, '9:16');
    setState(() {
      compositions = [composition, ...compositions];
      selectedCompositionId = composition.id;
      selectedLayerId = null;
      currentFrame = 0; isPlaying = false; _isCanvasEditing = false;
      playbackTimer?.cancel(); playbackTimer = null;
      syncCodeFromComposition();
    });
    _persistState();

    if (sharedFiles.length == 1) {
      // SCENARIO 1: Single Media Shared -> Add directly to timeline
      final path = sharedFiles.first.path;
      final ext = path.split('.').last.toLowerCase();
      LayerKind kind = LayerKind.image;
      if (['mp4', 'mov', 'avi', 'mkv'].contains(ext)) kind = LayerKind.video;
      else if (['mp3', 'wav', 'm4a', 'aac'].contains(ext)) kind = LayerKind.audio;

      setState(() => _isProcessingProject = true);
      final layer = createLayer(kind, composition.layers.length, composition.durationInFrames);
      layer.content = path;

      // Calculate video/audio length automatically
      if (kind == LayerKind.video || kind == LayerKind.audio) {
        final controller = VideoPlayerController.file(File(path));
        try {
          await controller.initialize();
          layer.durationInFrames = ((controller.value.duration.inMilliseconds / 1000) * composition.fps).round();
        } catch (_) {} finally { controller.dispose(); }
      }
      setState(() => _isProcessingProject = false);

      final next = composition.clone();
      next.layers.add(layer);
      updateSelectedComposition(next);
      setState(() => selectedLayerId = layer.id);

      // Open the editor overlay for them instantly
      showLayerEditor(layer);

    } else {
      // SCENARIO 2: Multiple Media Shared -> Auto-Create Reel
      setState(() => _isProcessingProject = true);
      List<File> files = [];
      List<double> durations = [];

      for (var shared in sharedFiles) {
        final path = shared.path;
        final ext = path.split('.').last.toLowerCase();
        if (['mp3', 'wav', 'm4a', 'aac'].contains(ext)) continue; // Ignore audio in reels

        files.add(File(path));
        double duration = 0;
        if (['mp4', 'mov', 'avi', 'mkv'].contains(ext)) {
          final controller = VideoPlayerController.file(File(path));
          try {
            await controller.initialize();
            duration = controller.value.duration.inMilliseconds / 1000.0;
          } catch (_) {} finally { controller.dispose(); }
        }
        durations.add(duration);
      }
      setState(() => _isProcessingProject = false);

      if (files.isEmpty) return;

      final dynamic result = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => ReelPreviewScreen(
            files: files,
            durations: durations,
            fps: selectedComposition.fps,
            currentFrame: currentFrame,
            stageWidth: selectedComposition.width,
            stageHeight: selectedComposition.height,
            // 🔑 FIX: Added missing property here so shared media also gets the correct End time!
            parentDurationSeconds: selectedComposition.durationInFrames / selectedComposition.fps,
          ),
        ),
      );

      if (result == null || result is! Map) return;

      final action = result['action'] as String;
      final finalLayers = result['layers'] as List<CompositionLayer>;
      if (finalLayers.isEmpty) return;

      setState(() => _isProcessingProject = true);
      try {
        CompositionTemplate next;

        if (action == 'create') {
          _undoStack.clear(); _redoStack.clear();
          next = createBlankComposition(_getUniqueTitle('Reelify'), selectedComposition.width, selectedComposition.height, selectedComposition.fps, 6, selectedComposition.aspectRatio);
        } else {
          next = selectedComposition.clone();
        }

        int maxDuration = next.durationInFrames;

        for (var layer in finalLayers) {
          layer.lane = next.layers.length;
          next.layers.add(layer);
          if (layer.startFrame + layer.durationInFrames > maxDuration) {
            maxDuration = layer.startFrame + layer.durationInFrames;
          }
        }

        if (maxDuration > next.durationInFrames) {
          next.durationInFrames = maxDuration;
          next.durationSeconds = maxDuration / next.fps;
        }

        if (action == 'create') {
          setState(() {
            compositions = [next, ...compositions];
            selectedCompositionId = next.id;
            selectedLayerId = next.layers.last.id;
            currentFrame = 0; isPlaying = false; _isCanvasEditing = false;
            playbackTimer?.cancel(); playbackTimer = null;
          });
          syncCodeFromComposition();
          _persistState();
        } else {
          updateSelectedComposition(next);
          setState(() => selectedLayerId = next.layers.last.id);
        }
      } finally {
        setState(() => _isProcessingProject = false);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      selectedComposition.fullSourceCode = codeController.text;
      _persistState();
    }
  }

  Future<void> _persistState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('clipchop_compositions', jsonEncode(compositions.map((c) => c.toJson()).toList()));
      await prefs.setString('clipchop_selected_id', selectedCompositionId);
      await prefs.setString('clipchop_graphic_registry', jsonEncode(_globalGraphicCodeRegistry));
    } catch (e) {
      debugPrint('Failed to save state: $e');
    }
  }

  Future<void> _loadLocalState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final compsJson = prefs.getString('clipchop_compositions');
      final selectedId = prefs.getString('clipchop_selected_id');
      final registryJson = prefs.getString('clipchop_graphic_registry');

      // 🔑 NEW: Load render queue and safely resume stuck jobs
      final jobsJson = prefs.getString('clipchop_render_jobs');
      if (jobsJson != null) {
        final List<dynamic> decodedJobs = jsonDecode(jobsJson);
        jobs.addAll(decodedJobs.map((e) => RenderJob.fromJson(e)).toList());
        for (var job in jobs) {
          if (job.status == RenderStatus.rendering || job.status == RenderStatus.saving) {
            job.status = RenderStatus.queued;
            //job.progress = 0;
          }
        }
        if (jobs.any((j) => j.status == RenderStatus.queued)) {
          _processRenderQueue();
        }
        notifyRenderChanged();
      }

      _isDeveloperMode = prefs.getBool('clipchop_developer_mode') ?? false; // 🔑 Load toggle state

      // 🔑 FIX: Run cleanup right here, exactly when the app knows which jobs are active!
      _cleanupStaleRenders();

      if (registryJson != null) {
        final decodedMap = jsonDecode(registryJson) as Map<String, dynamic>;
        _globalGraphicCodeRegistry.clear();
        decodedMap.forEach((key, value) { _globalGraphicCodeRegistry[key] = value.toString(); });
      }

      if (compsJson != null) {
        final List<dynamic> decoded = jsonDecode(compsJson);
        final loadedComps = decoded.map((e) => CompositionTemplate.fromJson(e)).toList();

        if (loadedComps.isNotEmpty && mounted) {
          setState(() {
            compositions = loadedComps;
            bool idExists = loadedComps.any((c) => c.id == selectedId);
            selectedCompositionId = idExists ? selectedId! : loadedComps.first.id;
            selectedLayerId = selectedComposition.layers.isEmpty ? null : selectedComposition.layers.first.id;
            codeController.text = selectedComposition.fullSourceCode.isNotEmpty ? selectedComposition.fullSourceCode : generateCompositionCode(selectedComposition);
          });
          syncCodeFromComposition();
          _hydrateComposition(selectedComposition);
        }
      }
    } catch (e) {
      debugPrint('Failed to load state: $e');
    }
  }

  // 🔑 FIX: Unpack bundled template media into the local storage folder for testing
  Future<void> _copyAssetsToMediaFolder() async {
    final hasPermission = await requestStoragePermission();
    if (!hasPermission) return;


    try {
      final dir = await getAppMediaDirectory();
      if (!await dir.exists()) await dir.create(recursive: true);

      final assets = [
        'ambient_bed.mp3',
        'brand_card.jpg',
        'island_aerial.mp4',
        'space_loop.mp4',
        'tech_bg.mp4'
      ];

      for (final asset in assets) {
        final file = File('${dir.path}/$asset');
        if (!await file.exists()) {
          final byteData = await rootBundle.load('assets/$asset');
          await file.writeAsBytes(byteData.buffer.asUint8List(byteData.offsetInBytes, byteData.lengthInBytes));
        }
      }
    } catch (e) {
      debugPrint('Asset copy error: $e');
    }
  }

  String _getUniqueTitle(String baseTitle) {
    int maxSuffix = 0;
    bool exactExists = false;

    for (var comp in compositions) {
      if (comp.title == baseTitle) {
        exactExists = true;
      } else if (comp.title.startsWith('$baseTitle ')) {
        final number = int.tryParse(comp.title.substring(baseTitle.length + 1));
        if (number != null && number > maxSuffix) maxSuffix = number;
      }
    }
    if (!exactExists && maxSuffix == 0) return baseTitle;
    return '$baseTitle ${maxSuffix > 0 ? maxSuffix + 1 : 2}';
  }

  Future<void> _updateLayerDuration(CompositionLayer layer) async {
    if (layer.kind != LayerKind.audio && layer.kind != LayerKind.video) return;

    if (layer.style.endTrimMs > layer.style.startTrimMs) {
      setState(() => layer.durationInFrames = (((layer.style.endTrimMs - layer.style.startTrimMs) / 1000) * selectedComposition.fps).round());
      saveLayer(layer);
      return;
    }

    final controller = VideoPlayerController.file(File(layer.content));
    try {
      await controller.initialize();
      setState(() => layer.durationInFrames = ((controller.value.duration.inMilliseconds / 1000) * selectedComposition.fps).round());
      saveLayer(layer);
    } catch (_) {
    } finally {
      controller.dispose();
    }
  }

  Future<void> _deleteUnusedMedia(CompositionTemplate compToDelete) async {
    for (var layer in compToDelete.layers) {
      if (layer.content.isNotEmpty && File(layer.content).existsSync()) {
        final path = layer.content;
        bool isUsedElsewhere = false;
        for (var comp in compositions) {
          if (comp.id == compToDelete.id) continue;
          if (comp.layers.any((l) => l.content == path)) {
            isUsedElsewhere = true;
            break;
          }
        }
        if (!isUsedElsewhere) {
          try { await File(path).delete(); } catch (_) {}
        }
      }
    }
  }

  Future<void> _exportProject() async {
    await Future.delayed(const Duration(milliseconds: 300));
    final hasPermission = await requestStoragePermission();
    if (!hasPermission) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Storage permission denied.')));
      return;
    }

    setState(() => _isProcessingProject = true);

    try {
      final draft = selectedComposition.clone();
      final archive = Archive();
      final clipchopDir = await getAppMediaDirectory();
      if (!await clipchopDir.exists()) await clipchopDir.create(recursive: true);

      draft.projectTemplateRegistry = {};
      final usedTypes = draft.layers.where((l) => l.kind == LayerKind.graphic).map((l) => jsonDecode(l.content)['type'] as String);
      for (final type in usedTypes) {
        if (_globalGraphicCodeRegistry.containsKey(type)) draft.projectTemplateRegistry[type] = _globalGraphicCodeRegistry[type]!;
      }

      bool realCompositionUpdated = false;

      for (var layer in draft.layers) {
        final isMedia = (layer.kind == LayerKind.video || layer.kind == LayerKind.audio || layer.kind == LayerKind.image) && !layer.content.startsWith('assets/');
        if (isMedia && layer.mediaOrigin == 'local') {
          File file = File(layer.content);
          if (file.existsSync()) {
            if (!file.path.contains('clipchop_media')) {
              final newPath = '${clipchopDir.path}/${file.path.split('/').last}';
              await file.copy(newPath);
              file = File(newPath);
              layer.content = newPath;
              final realLayer = selectedComposition.layers.firstWhere((l) => l.id == layer.id);
              realLayer.content = newPath;
              realCompositionUpdated = true;
            }
            final fileName = file.path.split('/').last;
            final fileBytes = await file.readAsBytes();
            archive.addFile(ArchiveFile('media/$fileName', fileBytes.length, fileBytes));
            layer.content = 'media/$fileName';
          }
        }
      }

      if (realCompositionUpdated) {
        syncCodeFromComposition();
        _persistState();
      }

      final jsonStr = jsonEncode(draft.toJson());
      final jsonBytes = utf8.encode(jsonStr);
      archive.addFile(ArchiveFile('project.json', jsonBytes.length, jsonBytes));

      final zipData = ZipEncoder().encode(archive);
      if (zipData == null) throw Exception("Failed to encode zip");

      final Directory exportDir = Platform.isAndroid
          ? Directory('/storage/emulated/0/Download')
          : await getApplicationDocumentsDirectory();
      final zipName = 'clipchop_${sanitizeFileName(draft.title)}_export_${DateTime.now().millisecondsSinceEpoch}.zip';
      await File('${exportDir.path}/$zipName').writeAsBytes(zipData);

      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Exported: $zipName'), backgroundColor: AppColors.success));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Export failed: $e'), backgroundColor: AppColors.warning));
    } finally {
      if (mounted) setState(() => _isProcessingProject = false);
    }
  }



  Future<void> _importProject() async {
    await Future.delayed(const Duration(milliseconds: 300));
    final hasPermission = await requestStoragePermission();
    if (!hasPermission) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Storage permission denied.')));
      return;
    }

    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['zip']);
      if (result == null || result.files.single.path == null) return;

      setState(() => _isProcessingProject = true);
      final bytes = await File(result.files.single.path!).readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);

      final projectFile = archive.findFile('project.json');
      if (projectFile == null) throw Exception("Invalid bundle: missing project.json");

      final jsonStr = utf8.decode(projectFile.content as List<int>);
      final importedComp = CompositionTemplate.fromJson(jsonDecode(jsonStr) as Map<String, dynamic>);
      importedComp.id = 'imported-${DateTime.now().millisecondsSinceEpoch}';

      importedComp.projectTemplateRegistry.forEach((type, code) { _globalGraphicCodeRegistry[type] = code; });

      String baseTitle = importedComp.title;
      final importMatch = RegExp(r'(.*?)( import(?: \d+)?)$').firstMatch(baseTitle);
      if (importMatch != null) baseTitle = importMatch.group(1)!;
      importedComp.title = _getUniqueTitle('$baseTitle import');

      // 🔑 FIX 1: Save to the proper media directory so FFmpeg can see it
      final docDir = await getAppMediaDirectory();

      // 🔑 FIX 2: Append a unique timestamp to prevent file clashing between imports
      final String importId = DateTime.now().millisecondsSinceEpoch.toString();
      final Map<String, String> extractedPaths = {};

      for (final file in archive) {
        if (file.isFile && file.name.startsWith('media/')) {
          final originalName = file.name.split('/').last;
          final nameParts = originalName.split('.');
          final ext = nameParts.length > 1 ? nameParts.last : '';
          final base = nameParts.length > 1 ? nameParts.sublist(0, nameParts.length - 1).join('.') : originalName;

          final newFileName = '${base}_$importId.$ext';
          final newPath = '${docDir.path}/$newFileName';

          await File(newPath).writeAsBytes(file.content as List<int>);
          extractedPaths[file.name] = newPath; // Remember the mapping!
        }
      }

      // 🔑 FIX 3: Map the JSON's "media/..." strings to the newly extracted absolute paths
      for (var layer in importedComp.layers) {
        if (layer.content.startsWith('media/')) {
          layer.content = extractedPaths[layer.content] ?? layer.content;
        }
      }

      setState(() {
        compositions = [importedComp, ...compositions];
        selectedCompositionId = importedComp.id;
        selectedLayerId = importedComp.layers.isEmpty ? null : importedComp.layers.first.id;
        syncCodeFromComposition();
        playbackTimer?.cancel();
        playbackTimer = null;
      });

      _hydrateComposition(importedComp);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Project imported!'), backgroundColor: AppColors.success));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Import failed: $e'), backgroundColor: AppColors.warning));
    } finally {
      if (mounted) setState(() => _isProcessingProject = false);
    }
  }





/*
  Future<void> _hydrateComposition(CompositionTemplate comp) async {
    final hasPermission = await requestStoragePermission();
    if (!hasPermission) return;

    setState(() => _isHydrating = true);
    final draft = comp.clone();
    bool requiresUpdate = false;
    bool newlyDownloaded = false;

    try {
      final Directory downloadDir = await getAppMediaDirectory();
      if (!await downloadDir.exists()) await downloadDir.create(recursive: true);

      for (var layer in draft.layers) {
        final isMedia = (layer.kind == LayerKind.video || layer.kind == LayerKind.audio || layer.kind == LayerKind.image) && !layer.content.startsWith('assets/');
        if (!isMedia) continue;

        final file = File(layer.content);
        if (!await file.exists()) {
          if (layer.sourceUrl != null && layer.sourceUrl!.isNotEmpty) {
            final url = layer.sourceUrl!;
            final urlHash = base64Url.encode(utf8.encode(url)).replaceAll('=', '');
            final isImage = layer.kind == LayerKind.image;
            String ext = 'jpg';
            if (url.toLowerCase().endsWith('.png')) ext = 'png';
            else if (url.toLowerCase().endsWith('.gif')) ext = 'gif';
            else if (url.toLowerCase().endsWith('.webp')) ext = 'webp';

            final fileName = isImage ? 'image_$urlHash.$ext' : (layer.kind == LayerKind.audio ? 'media_$urlHash.mp3' : 'media_$urlHash.mp4');
            final targetFile = File('${downloadDir.path}/$fileName');

            if (!await targetFile.exists()) {
              if (isImage || (!url.contains('youtube.com') && !url.contains('youtu.be'))) {
                final response = await http.get(Uri.parse(url));
                if (response.statusCode == 200) await targetFile.writeAsBytes(response.bodyBytes);
              } else {
                final yt = YoutubeExplode();
                try {
                  final manifest = await yt.videos.streamsClient.getManifest(url);
                  final streamInfo = manifest.muxed.withHighestBitrate();
                  final stream = yt.videos.streamsClient.get(streamInfo);
                  final fileStream = targetFile.openWrite();
                  await stream.pipe(fileStream);
                  await fileStream.flush();
                  await fileStream.close();
                } finally { yt.close(); }
              }
            }
            if (await targetFile.exists()) {
              layer.content = targetFile.path;
              requiresUpdate = true;
              newlyDownloaded = true;
            }
          } else if (layer.mediaOrigin == 'speech' && layer.ttsText != null && layer.ttsText!.isNotEmpty) {
            final flutterTts = FlutterTts();
            await flutterTts.setLanguage("en-GB");
            await flutterTts.setSpeechRate(0.45);
            await flutterTts.setPitch(0.15);

            final fileName = 'tts_regen_${DateTime.now().millisecondsSinceEpoch}.wav';
            final targetFile = File('${downloadDir.path}/$fileName');

            if (await flutterTts.synthesizeToFile(layer.ttsText!, fileName) == 1) {
              final possibleDirs = ['/storage/emulated/0/Music', '/storage/emulated/0', '/storage/emulated/0/Download', (await getExternalStorageDirectory())?.path];
              bool isReady = false;
              File? foundFile;

              for (int i = 0; i < 40; i++) {
                await Future.delayed(const Duration(milliseconds: 250));
                for (String? searchDir in possibleDirs) {
                  if (searchDir == null) continue;
                  final testFile = File('$searchDir/$fileName');
                  if (await testFile.exists() && await testFile.length() > 0) {
                    await Future.delayed(const Duration(milliseconds: 500));
                    isReady = true; foundFile = testFile; break;
                  }
                }
                if (isReady) break;
              }

              if (isReady && foundFile != null) {
                await targetFile.writeAsBytes(await foundFile.readAsBytes());
                try { await foundFile.delete(); } catch (_) {}
                layer.content = targetFile.path;
                requiresUpdate = true;
                newlyDownloaded = true;
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Hydration Error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isHydrating = false;
          if (newlyDownloaded) _mediaRefreshKey++;
          if (requiresUpdate) compositions = compositions.map((c) => c.id == draft.id ? draft : c).toList();
        });
        if (requiresUpdate) {
          syncCodeFromComposition();
          _persistState();
        }
      }
    }
  }


 */

  Future<void> _hydrateComposition(CompositionTemplate comp) async {
    if (_isHydrating) return; // Prevent double-clicks triggering duplicate downloads
    final hasPermission = await requestStoragePermission();
    if (!hasPermission) return;

    setState(() => _isHydrating = true);
    final draft = comp.clone();
    bool requiresUpdate = false;
    bool newlyDownloaded = false;

    try {
      final Directory downloadDir = await getAppMediaDirectory();
      if (!await downloadDir.exists()) await downloadDir.create(recursive: true);

      // 🔑 FIX 1: Map over layers and process them in PARALLEL
      await Future.wait(draft.layers.map((layer) async {

        final isNetworkMedia = (layer.kind == LayerKind.video || layer.kind == LayerKind.audio || layer.kind == LayerKind.image) && !layer.content.startsWith('assets/');
        final isTTS = layer.mediaOrigin == 'speech' && layer.ttsText != null && layer.ttsText!.isNotEmpty;

        // Skip layers that don't need downloading or generating
        if (!isNetworkMedia && !isTTS) return;

        // If content is already a valid local file path, skip
        final file = File(layer.content.split('||').first.trim());
        if (await file.exists()) return;

        // --- 1. HANDLE REMOTE MEDIA DOWNLOADS ---
        if (isNetworkMedia && layer.sourceUrl != null && layer.sourceUrl!.isNotEmpty) {
          final fallbackUrls = layer.sourceUrl!.split('||');
          bool downloadSuccess = false;

          for (String url in fallbackUrls) {
            url = url.trim();
            if (url.isEmpty) continue;

            final urlHash = base64Url.encode(utf8.encode(url)).replaceAll('=', '');
            final isImage = layer.kind == LayerKind.image;
            String ext = 'jpg';
            if (url.toLowerCase().endsWith('.png')) ext = 'png';
            else if (url.toLowerCase().endsWith('.gif')) ext = 'gif';
            else if (url.toLowerCase().endsWith('.webp')) ext = 'webp';
            else if (layer.kind == LayerKind.audio) ext = 'mp3';
            else if (layer.kind == LayerKind.video) ext = 'mp4';

            final fileName = isImage ? 'image_$urlHash.$ext' : 'media_$urlHash.$ext';
            final targetFile = File('${downloadDir.path}/$fileName');

            if (!await targetFile.exists()) {
              try {
                if (isImage || (!url.contains('youtube.com') && !url.contains('youtu.be'))) {
                  final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
                  if (response.statusCode == 200) {
                    await targetFile.writeAsBytes(response.bodyBytes);
                    downloadSuccess = true;
                  }
                } else {
                  final yt = YoutubeExplode();
                  try {
                    final manifest = await yt.videos.streamsClient.getManifest(url);

                    // 🔑 FIX 2: Download audio-only stream for audio layers! (Saves massive bandwidth)
                    final streamInfo = layer.kind == LayerKind.audio
                        ? manifest.audioOnly.withHighestBitrate()
                        : manifest.muxed.withHighestBitrate();

                    final stream = yt.videos.streamsClient.get(streamInfo);
                    final fileStream = targetFile.openWrite();
                    await stream.pipe(fileStream);
                    await fileStream.flush();
                    await fileStream.close();
                    downloadSuccess = true;
                  } finally { yt.close(); }
                }
              } catch (e) {
                debugPrint('Failed to download $url, trying next fallback...');
                continue; // Move to the next URL in the || list
              }
            } else {
              downloadSuccess = true; // Already exists locally
            }

            if (downloadSuccess) {
              layer.content = targetFile.path;
              layer.sourceUrl = url;
              requiresUpdate = true;
              newlyDownloaded = true;
              break;
            }
          }
        }

        // --- 2. HANDLE TTS GENERATION ---
        // --- 2. HANDLE TTS GENERATION ---
        else if (isTTS) {
          bool aiSuccess = false;
          final ext = Platform.isIOS ? 'caf' : 'wav';
          final fileName = 'tts_regen_${layer.id}_${DateTime.now().millisecondsSinceEpoch}.$ext';
          final targetFile = File('${downloadDir.path}/$fileName');

          // 🔑 FIX: Robust multi-model AI Voice Hydration
          if (layer.ttsPresetId != 'standard') {
            try {
              final activeKeys = await getStoredGeminiKeys();
              if (activeKeys.isNotEmpty) {
                final preset = VoicePreset.roster.firstWhere((p) => p.id == layer.ttsPresetId, orElse: () => VoicePreset.roster.first);

                // Only pass the exact text to be spoken!
                final promptText = layer.ttsText!;

                // Loop through models so if one is busy/rate-limited, it tries the next!
                final modelsToTry = ['gemini-2.5-flash', 'gemini-2.0-flash', 'gemini-3.1-flash-tts-preview', 'gemini-1.5-flash'];

                for (final model in modelsToTry) {
                  if (aiSuccess) break;

                  final uri = Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${activeKeys.first}');
                  final res = await http.post(
                    uri, headers: {'Content-Type': 'application/json'},
                    body: jsonEncode({
                      "contents": [{"parts": [{"text": promptText}]}],
                      "generationConfig": {
                        "responseModalities": ["AUDIO"],
                        "speechConfig": {"voiceConfig": {"prebuiltVoiceConfig": {"voiceName": preset.voiceName}}}
                      }
                    }),
                  );

                  if (res.statusCode == 200) {
                    final data = jsonDecode(res.body);
                    final parts = data['candidates']?[0]?['content']?['parts'] as List<dynamic>?;
                    if (parts != null && parts.isNotEmpty && parts[0]['inlineData'] != null) {
                      final pcmBytes = base64Decode(parts[0]['inlineData']['data']);

                      // Convert raw PCM to playable WAV
                      final header = ByteData(44);
                      header.setUint32(0, 0x52494646, Endian.big);
                      header.setUint32(4, 36 + pcmBytes.length, Endian.little);
                      header.setUint32(8, 0x57415645, Endian.big);
                      header.setUint32(12, 0x666D7420, Endian.big);
                      header.setUint32(16, 16, Endian.little);
                      header.setUint16(20, 1, Endian.little);
                      header.setUint16(22, 1, Endian.little);
                      header.setUint32(24, 24000, Endian.little);
                      header.setUint32(28, 48000, Endian.little);
                      header.setUint16(32, 2, Endian.little);
                      header.setUint16(34, 16, Endian.little);
                      header.setUint32(36, 0x64617461, Endian.big);
                      header.setUint32(40, pcmBytes.length, Endian.little);

                      final builder = BytesBuilder();
                      builder.add(header.buffer.asUint8List());
                      builder.add(pcmBytes);

                      await targetFile.writeAsBytes(builder.toBytes());
                      aiSuccess = true;
                    }
                  } else {
                    debugPrint('Hydration AI Model $model failed: ${res.statusCode}');
                  }
                }
              }
            } catch (e) {
              debugPrint('AI TTS Hydration failed entirely: $e');
            }
          }

          if (aiSuccess) {
            layer.content = targetFile.path;
            requiresUpdate = true;
            newlyDownloaded = true;
          } else {
            // FALLBACK TO NON-AI IF GEMINI IS DOWN
            final flutterTts = FlutterTts();
            await flutterTts.setLanguage("en-US");
            await flutterTts.setSpeechRate(0.45);
            await flutterTts.setPitch(1.0);

            if (Platform.isIOS) await flutterTts.setSharedInstance(true);

            if (await flutterTts.synthesizeToFile(layer.ttsText!, Platform.isIOS ? targetFile.path : fileName) == 1) {
              bool isReady = false;
              File? foundFile;

              if (Platform.isIOS) {
                foundFile = targetFile;
                for (int i = 0; i < 40; i++) {
                  await Future.delayed(const Duration(milliseconds: 250));
                  if (await foundFile.exists() && await foundFile.length() > 0) {
                    isReady = true; break;
                  }
                }
              } else {
                final possibleDirs = ['/storage/emulated/0/Music', '/storage/emulated/0', '/storage/emulated/0/Download', (await getExternalStorageDirectory())?.path];
                for (int i = 0; i < 40; i++) {
                  await Future.delayed(const Duration(milliseconds: 250));
                  for (String? searchDir in possibleDirs) {
                    if (searchDir == null) continue;
                    final testFile = File('$searchDir/$fileName');
                    if (await testFile.exists() && await testFile.length() > 0) {
                      await Future.delayed(const Duration(milliseconds: 500));
                      isReady = true; foundFile = testFile; break;
                    }
                  }
                  if (isReady) break;
                }
              }

              if (isReady && foundFile != null) {
                if (foundFile.path != targetFile.path) {
                  await targetFile.writeAsBytes(await foundFile.readAsBytes());
                  try { await foundFile.delete(); } catch (_) {}
                }
                layer.content = targetFile.path;
                requiresUpdate = true;
                newlyDownloaded = true;
              }
            }
          }
        }

      })); // End of Future.wait map

    } catch (e) {
      debugPrint('Hydration Error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isHydrating = false;
          if (newlyDownloaded) _mediaRefreshKey++;
          if (requiresUpdate) compositions = compositions.map((c) => c.id == draft.id ? draft : c).toList();
        });
        if (requiresUpdate) {
          syncCodeFromComposition();
          _persistState();
        }
      }
    }
  }


  void _onCodeChanged(String text) {
    if (codeController.highlight != null) codeController.highlight = null;
  }

  void _saveCode() {

    final savedFrame = currentFrame; // 🔑 1. Capture

    codeFocusNode.unfocus();
    final text = codeController.text;

    try {
      final parsed = parseCompositionCode(text);
      parsed.durationInFrames = (parsed.durationSeconds * parsed.fps).round().clamp(1, 100000).toInt();
      _saveStateToUndo();
      parsed.fullSourceCode = text;

      // 🔑 FIX: Automatically copy any remote URLs into sourceUrl so hydration downloads them!
      for (var layer in parsed.layers) {
        if ((layer.kind == LayerKind.video || layer.kind == LayerKind.image || layer.kind == LayerKind.audio) &&
            layer.content.startsWith('http') &&
            (layer.sourceUrl == null || layer.sourceUrl!.isEmpty)) {
          layer.sourceUrl = layer.content;
        }
      }

      setState(() {
        final exists = compositions.any((c) => c.id == parsed.id);
        compositions = exists ? compositions.map((c) => c.id == parsed.id ? parsed : c).toList() : [parsed, ...compositions];
        selectedCompositionId = parsed.id;
        codeError = null;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Code saved to timeline!'), backgroundColor: AppColors.success, duration: Duration(seconds: 1)));
      });

      _hydrateComposition(selectedComposition);
      _persistState();
    } catch (error) {
      setState(() => codeError = error.toString());
    }

    // 🔑 2. Restore
    Future.delayed(const Duration(milliseconds: 400), () {
      if (mounted) setFrame(savedFrame);
    });

  }

  void _saveStateToUndo() {
    setState(() {
      _undoStack.add(selectedComposition.clone());
      if (_undoStack.length > 50) _undoStack.removeAt(0);
      _redoStack.clear();
    });
  }

  void undo() {
    if (_undoStack.isEmpty) return;
    _codeDebounceTimer?.cancel();
    setState(() {
      _redoStack.add(selectedComposition.clone());
      final prev = _undoStack.removeLast();
      compositions = compositions.map((c) => c.id == prev.id ? prev.clone() : c).toList();
      selectedCompositionId = prev.id;
      syncCodeFromComposition();
      _verifyEditingState();
    });
    _persistState();
  }

  void redo() {
    if (_redoStack.isEmpty) return;
    _codeDebounceTimer?.cancel();
    setState(() {
      _undoStack.add(selectedComposition.clone());
      final next = _redoStack.removeLast();
      compositions = compositions.map((c) => c.id == next.id ? next.clone() : c).toList();
      selectedCompositionId = next.id;
      syncCodeFromComposition();
      _verifyEditingState();
    });
    _persistState();
  }

  void _commitCanvasEdits() {
    if (selectedLayerId != null) {
      final activeLayer = selectedComposition.layers.where((l) => l.id == selectedLayerId).firstOrNull;
      if (activeLayer != null) saveLayer(activeLayer);
    }
  }

  void moveLayer(String layerId, int direction) {
    final next = selectedComposition.clone();
    final index = next.layers.indexWhere((l) => l.id == layerId);
    if (index < 0 || index + direction < 0 || index + direction >= next.layers.length) return;
    final layer = next.layers.removeAt(index);
    next.layers.insert(index + direction, layer);
    updateSelectedComposition(next);
  }

  void _verifyEditingState() {
    if (_isCanvasEditing && selectedLayerId != null) {
      final matches = selectedComposition.layers.where((l) => l.id == selectedLayerId);
      if (matches.isEmpty || !getLayerFrameState(matches.first, currentFrame).isVisible) _isCanvasEditing = false;
    }
  }

  void syncCodeFromComposition() {
    codeController.highlight = null;
    String newCode = selectedComposition.fullSourceCode;
    if (newCode.trim().isEmpty) newCode = generateCompositionCode(selectedComposition);
    final json = const JsonEncoder.withIndent('  ').convert(selectedComposition.toJson());

    if (newCode.contains(startMarker) && newCode.contains(endMarker)) {
      final start = newCode.indexOf(startMarker);
      final end = newCode.indexOf(endMarker) + endMarker.length;
      newCode = newCode.replaceRange(start, end, '$startMarker\n$json\n$endMarker');
    } else {
      newCode = generateCompositionCode(selectedComposition);
    }

    if (newCode.contains(graphicsStartMarker) && newCode.contains(graphicsEndMarker)) {
      final usedTypes = selectedComposition.layers.where((l) => l.kind == LayerKind.graphic).map((l) => jsonDecode(l.content)['type'] as String).toSet();
      String injectedTemplates = "";
      String registryEntries = "";

      for (var type in usedTypes) {
        final pascalName = type.split('-').map((s) => s.isEmpty ? '' : s[0].toUpperCase() + s.substring(1)).join() + "Component";
        String sanitizedCode = (_globalGraphicCodeRegistry[type] ?? '').split('\n').where((line) => !line.trim().startsWith('import')).where((line) => !line.trim().startsWith('"use client"')).where((line) => !line.trim().startsWith("'use client'")).join('\n').replaceAll('export default function', 'function').replaceAll('export default', '');

        if (sanitizedCode.trim().isEmpty) sanitizedCode = "function MissingTemplate() { return React.createElement('div', {style:{color:'red', padding:'20px'}}, 'Template missing: $type'); }";

        final funcMatch = RegExp(r'function\s+([A-Za-z0-9_]+)').firstMatch(sanitizedCode);
        final internalName = funcMatch != null ? funcMatch.group(1) : pascalName.replaceAll('Component', '');

        injectedTemplates += "const $pascalName = (() => { $sanitizedCode; return $internalName; })();\n";
        registryEntries += "  '$type': $pascalName,\n";
      }

      final templatesBlock = '$graphicsStartMarker\n$injectedTemplates\nexport const TemplateRegistry = {\n$registryEntries\n};\n$graphicsEndMarker';
      final tStart = newCode.indexOf(graphicsStartMarker);
      final tEnd = newCode.indexOf(graphicsEndMarker) + graphicsEndMarker.length;
      newCode = newCode.replaceRange(tStart, tEnd, templatesBlock);
    }

    selectedComposition.fullSourceCode = newCode;
    codeController.text = newCode;
    codeError = null;
  }

  void selectComposition(String id) {
    setState(() {
      _undoStack.clear(); _redoStack.clear();
      selectedCompositionId = id;
      selectedLayerId = selectedComposition.layers.isEmpty ? null : selectedComposition.layers.first.id;
      currentFrame = 0; isPlaying = false; _isCanvasEditing = false;
      syncCodeFromComposition();
      playbackTimer?.cancel(); playbackTimer = null;
    });
    _hydrateComposition(selectedComposition);
    _persistState();
  }

  void updateSelectedComposition(CompositionTemplate next) {
    _saveStateToUndo();
    setState(() {
      compositions = compositions.map((composition) => composition.id == selectedComposition.id ? next.clone() : composition).toList();
      _verifyEditingState();
    });
    _persistState();
  }
/*
  Future<void> addLayer(LayerKind kind) async {
    final layer = createLayer(kind, selectedComposition.layers.length, selectedComposition.durationInFrames, fps: selectedComposition.fps);
    final next = selectedComposition.clone();

    if (kind == LayerKind.filter) {
      next.layers.add(layer);
    } else if (kind == LayerKind.autocap) {
      // Autocap goes directly below top-most filter layers, above all media
      int insertIndex = next.layers.length;
      while (insertIndex > 0 && next.layers[insertIndex - 1].kind == LayerKind.filter) {
        insertIndex--;
      }
      next.layers.insert(insertIndex, layer);
    } else {
      // Standard media goes below both filters and autocap layers
      int insertIndex = next.layers.length;
      while (insertIndex > 0 &&
            (next.layers[insertIndex - 1].kind == LayerKind.filter ||
             next.layers[insertIndex - 1].kind == LayerKind.autocap)) {
        insertIndex--;
      }
      next.layers.insert(insertIndex, layer);
    }

    for (int i = 0; i < next.layers.length; i++) {
      next.layers[i].lane = i;
    }

    updateSelectedComposition(next);
    setState(() => selectedLayerId = layer.id);
    Navigator.of(context).pop();

    if (kind == LayerKind.autocap) {
      await _generateAutoCaptions(layer);
    } else {
      showLayerEditor(layer, isNew: true);
    }
  }


 */

  Future<void> addLayer(LayerKind kind) async {
    final layer = createLayer(kind, selectedComposition.layers.length, selectedComposition.durationInFrames, fps: selectedComposition.fps);
    final next = selectedComposition.clone();

    // 🔑 FIX: Removed the restrictive while-loops that shoved standard media under filters.
    // Now, every new layer simply stacks on top, and users can freely reorder them using the timeline arrows!
    next.layers.add(layer);

    for (int i = 0; i < next.layers.length; i++) {
      next.layers[i].lane = i;
    }

    updateSelectedComposition(next);
    setState(() => selectedLayerId = layer.id);
    Navigator.of(context).pop();

    if (kind == LayerKind.autocap) {
      await _generateAutoCaptions(layer);
    } else {
      showLayerEditor(layer, isNew: true);
    }
  }


  void saveLayer(CompositionLayer layer) {

    final savedFrame = currentFrame; // 🔑 1. Capture

    final next = selectedComposition.clone();
    next.layers = next.layers.map((current) => current.id == layer.id ? layer.clone() : current).toList();
    updateSelectedComposition(next);
    setState(() { compositions = compositions.map((c) => c.id == next.id ? next : c).toList(); });
    syncCodeFromComposition();

    // 🔑 2. Restore
    Future.delayed(const Duration(milliseconds: 400), () {
      if (mounted) setFrame(savedFrame);
    });

  }

  void deleteLayer(String layerId) {
    final layerToDelete = selectedComposition.layers.firstWhere((l) => l.id == layerId);
    final next = selectedComposition.clone();
    next.layers.removeWhere((layer) => layer.id == layerId);
    updateSelectedComposition(next);
    setState(() => selectedLayerId = next.layers.isEmpty ? null : next.layers.first.id);
    _deleteUnusedMedia(CompositionTemplate(id: 'temp', title: '', description: '', aspectRatio: '', width: 0, height: 0, fps: 0, durationSeconds: 0, durationInFrames: 0, palette: [], layers: [layerToDelete]));
  }

  void duplicateLayer(String layerId) {
    final next = selectedComposition.clone();
    final index = next.layers.indexWhere((l) => l.id == layerId);
    if (index < 0) return;

    final original = next.layers[index];
    final duplicate = original.clone();
    duplicate.id = '${original.kind.name}-${DateTime.now().millisecondsSinceEpoch}';
    duplicate.name = '${original.name} copy';

    if (duplicate.kind == LayerKind.graphic) {
      final oldType = jsonDecode(original.content)['type'] as String;
      final baseType = oldType.split('-graphic').first;
      final uniqueSuffix = duplicate.id.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
      final newType = '$baseType-$uniqueSuffix';
      duplicate.content = jsonEncode({"type": newType});
      if (_globalGraphicCodeRegistry.containsKey(oldType)) _globalGraphicCodeRegistry[newType] = _globalGraphicCodeRegistry[oldType]!;
    }

    next.layers.insert(index + 1, duplicate);
    updateSelectedComposition(next);
    setState(() => selectedLayerId = duplicate.id);
  }

  void splitLayer(String layerId) {
    final next = selectedComposition.clone();
    final index = next.layers.indexWhere((l) => l.id == layerId);
    if (index < 0) return;

    final original = next.layers[index];
    final originalEnd = original.startFrame + original.durationInFrames;
    if (currentFrame <= original.startFrame || currentFrame >= originalEnd) return;

    final fps = selectedComposition.fps;
    final splitDurationFrames = currentFrame - original.startFrame;
    final newDurationFrames = originalEnd - currentFrame;
    original.durationInFrames = splitDurationFrames;

    final secondHalf = original.clone();
    secondHalf.id = '${original.kind.name}-${DateTime.now().millisecondsSinceEpoch}';
    secondHalf.name = '${original.name} (split)';
    secondHalf.startFrame = currentFrame;
    secondHalf.durationInFrames = newDurationFrames;

    if (original.kind == LayerKind.video || original.kind == LayerKind.audio) {
      final splitOffsetMs = ((splitDurationFrames / fps) * 1000).round();
      original.style.endTrimMs = original.style.startTrimMs + splitOffsetMs;
      secondHalf.style.startTrimMs = original.style.endTrimMs;
    }

    if (secondHalf.kind == LayerKind.graphic) {
      final oldType = jsonDecode(original.content)['type'] as String;
      final baseType = oldType.split('-graphic').first;
      final uniqueSuffix = secondHalf.id.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
      final newType = '$baseType-$uniqueSuffix';
      secondHalf.content = jsonEncode({"type": newType});
      if (_globalGraphicCodeRegistry.containsKey(oldType)) _globalGraphicCodeRegistry[newType] = _globalGraphicCodeRegistry[oldType]!;
    }

    next.layers.insert(index + 1, secondHalf);
    updateSelectedComposition(next);
    setState(() => selectedLayerId = secondHalf.id);
  }

  void moveLayerToExtreme(String layerId, bool toTop) {
    final next = selectedComposition.clone();
    final index = next.layers.indexWhere((l) => l.id == layerId);
    if (index < 0) return;

    final layer = next.layers.removeAt(index);
    if (toTop) next.layers.insert(0, layer);
    else next.layers.add(layer);
    updateSelectedComposition(next);
  }

  void createVideo() {
    _undoStack.clear(); _redoStack.clear();
    final composition = createBlankComposition(_getUniqueTitle('Untitled Video'), 1080, 1920, 30, 6, '9:16');
    setState(() {
      compositions = [composition, ...compositions];
      selectedCompositionId = composition.id;
      selectedLayerId = composition.layers.isEmpty ? null : composition.layers.first.id;
      currentFrame = 0; isPlaying = false; _isCanvasEditing = false;
      playbackTimer?.cancel(); playbackTimer = null;
      syncCodeFromComposition();
    });
    _hydrateComposition(selectedComposition);
    _persistState();

    // 🔑 FIX: Automatically open the Add Layer dialog the moment the new video is ready!
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showAddLayerDialog();
    });
  }

  // Reverse Engineer: pick a video, detect its scene cuts and open it as a new editable video
  // (one video layer per scene + the original audio), ready to remix with the user's own media.
  Future<void> _reverseEngineerVideo() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.video);
    final path = picked?.files.single.path;
    if (path == null || !mounted) return;

    setState(() { _isProcessingProject = true; _processingMessage = 'Reading video…'; });
    try {
      final name = path.split('/').last.split('.').first;
      final composition = await reverseEngineerVideo(
        path,
        title: 'Remake of $name',
        onStatus: (status) { if (mounted) setState(() => _processingMessage = status); },
      );
      if (!mounted) return;
      setState(() { _isProcessingProject = false; _processingMessage = null; });

      final scenes = composition.layers.where((l) => l.kind == LayerKind.video).length;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Found $scenes ${scenes == 1 ? 'scene' : 'scenes'}. Swap in your own media, then tap ✓.', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        backgroundColor: AppColors.primary,
      ));

      // Same flow as templates: Remix Media first, then ask Insert / Create.
      final result = await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => RemixMediaScreen(template: composition, currentFrame: 0)),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      if (result != null && result is CompositionTemplate) {
        await _promptTemplateInsertOrCreate(result);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text("Couldn't reverse engineer this video: ${e.toString().replaceFirst('Exception: ', '')}", style: const TextStyle(color: Colors.white)),
          backgroundColor: AppColors.warning,
        ));
      }
    } finally {
      if (mounted) setState(() { _isProcessingProject = false; _processingMessage = null; });
    }
  }

  void duplicateVideo() {
    _undoStack.clear(); _redoStack.clear();
    final duplicate = selectedComposition.clone();
    duplicate.id = 'custom-${DateTime.now().millisecondsSinceEpoch}';

    String baseTitle = selectedComposition.title;
    final copyMatch = RegExp(r'(.*?)( copy(?: \d+)?)$').firstMatch(baseTitle);
    if (copyMatch != null) baseTitle = copyMatch.group(1)!;
    duplicate.title = _getUniqueTitle('$baseTitle copy');

    setState(() {
      compositions = [duplicate, ...compositions];
      selectedCompositionId = duplicate.id;
      selectedLayerId = duplicate.layers.isEmpty ? null : duplicate.layers.first.id;
      currentFrame = 0; isPlaying = false; _isCanvasEditing = false;
      playbackTimer?.cancel(); playbackTimer = null;
      syncCodeFromComposition();
    });
    _hydrateComposition(selectedComposition);
    _persistState();
  }

  void applyCode() {
    _codeDebounceTimer?.cancel();
    try {
      final parsed = parseCompositionCode(codeController.text);
      parsed.durationInFrames = (parsed.durationSeconds * parsed.fps).round().clamp(1, 100000).toInt();
      _saveStateToUndo();
      parsed.fullSourceCode = codeController.text;
      setState(() {
        final exists = compositions.any((composition) => composition.id == parsed.id);
        compositions = exists ? compositions.map((composition) => composition.id == parsed.id ? parsed : composition).toList() : [parsed, ...compositions];
        selectedCompositionId = parsed.id;
        selectedLayerId = parsed.layers.isEmpty ? null : parsed.layers.first.id;
        currentFrame = 0; codeError = null;
      });
      _persistState();
    } catch (error) {
      setState(() => codeError = error.toString());
    }
  }

  void _refreshPreview() {
    setState(() {
      currentFrame = 0;
      _mediaRefreshKey++;
      if (isPlaying) {
        playbackTimer?.cancel();
        playbackTimer = null;
        isPlaying = false;
      }
    });
    syncCodeFromComposition();
  }

  Future<void> _showGraphicCodeEditorForLayer(CompositionLayer layer) async {
    final type = jsonDecode(layer.content)['type'];
    await showDialog<void>(
      context: context,
      builder: (context) => CodeEditorDialog(
        title: 'Graphic Source Code',
        graphicType: type,
        restrictToLayer: true,
        initialCode: _globalGraphicCodeRegistry[type] ?? '',
        highlightVariables: true,
        onChanged: (val) {
          setState(() {
            _globalGraphicCodeRegistry[type] = val;
          });
        },
        onSaveCode: () {
          Navigator.pop(context);
          syncCodeFromComposition();
          _persistState();
        },
      ),
    );
  }

  @override
  void pauseWhenCovered() {
    if (isPlaying) togglePlayback();
  }

  void togglePlayback() {
    if (isPlaying) {
      playbackTimer?.cancel();
      playbackTimer = null;
      setState(() => isPlaying = false);
      return;
    }
    setState(() => isPlaying = true);
    playbackTimer = Timer.periodic(Duration(milliseconds: (1000 / selectedComposition.fps).round()), (_) {
      setState(() {
        currentFrame = currentFrame >= selectedComposition.durationInFrames ? 0 : currentFrame + 1;
        _verifyEditingState();
      });
    });
  }

  void setFrame(int frame) {
    setState(() {
      currentFrame = frame.clamp(0, selectedComposition.durationInFrames).toInt();
      _verifyEditingState();
    });
  }
/*
  void selectPreviewLayer(String layerId) {
    if (_isCanvasEditing) return;
    setState(() => selectedLayerId = layerId);
    if (showLayers) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final context = GlobalObjectKey(layerId).currentContext;
        if (context != null) Scrollable.ensureVisible(context, duration: const Duration(milliseconds: 400), alignment: 0.5);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final context = GlobalObjectKey(layerId).currentContext;
        if (context != null) {
          final renderObject = context.findRenderObject();
          if (renderObject != null && timelineScrollController.hasClients) timelineScrollController.position.ensureVisible(renderObject, alignment: 0.5, duration: const Duration(milliseconds: 300));
        }
      });
      return;
    }

    final selection = findLayerCodeSelection(layerId);
    if (selection == null) return;
    codeHighlightClearTimer?.cancel();
    codeFocusNode.unfocus();
    codeController.highlight = selection;
    Future.delayed(const Duration(milliseconds: 50), () {
      if (!mounted) return;
      codeController.selection = selection;
      codeFocusNode.requestFocus();
      Future.delayed(const Duration(milliseconds: 5), () { codeFocusNode.unfocus(); });
    });
  }


 */

  void selectPreviewLayer(String layerId) {
    if (_isCanvasEditing) return;
    setState(() => selectedLayerId = layerId.isEmpty ? null : layerId);
    if (layerId.isEmpty) return; // Exit if clearing selection

    if (showLayers) {
      if (_isTimelineVisible && mainScrollController.hasClients) {
        mainScrollController.animateTo(
          mainScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        final context = GlobalObjectKey(layerId).currentContext;
        if (context != null) {
          final renderObject = context.findRenderObject();
          if (renderObject != null && timelineScrollController.hasClients) {
            timelineScrollController.position.ensureVisible(renderObject, alignment: 0.5, duration: const Duration(milliseconds: 300));
          }
        }
      });
      return;
    }

// WITH THIS:
    final selection = findLayerCodeSelection(layerId);
    if (selection == null) return;
    codeHighlightClearTimer?.cancel();
    codeFocusNode.unfocus();
    codeController.highlight = selection;
    Future.delayed(const Duration(milliseconds: 50), () {
      if (!mounted) return;
      codeController.selection = selection;
      
      final lineCount = codeController.text.substring(0, selection.baseOffset).split('\n').length;
      final double offset = (lineCount - 8) * (12 * 1.5);
      if (codeScrollController.hasClients) {
        codeScrollController.animateTo(offset.clamp(0.0, codeScrollController.position.maxScrollExtent), duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
      }
    });
  }

  TextSelection? findLayerCodeSelection(String layerId) {
    final code = codeController.text;
    final idStart = code.indexOf('"id": "$layerId"');
    if (idStart == -1) return null;
    var start = idStart;
    while (start > 0 && code[start] != '{') start--;
    if (code[start] != '{') return null;
    var depth = 0, inString = false, isEscaped = false;
    for (var index = start; index < code.length; index++) {
      final char = code[index];
      if (isEscaped) { isEscaped = false; continue; }
      if (char.codeUnitAt(0) == 92) { isEscaped = true; continue; }
      if (char == '"') { inString = !inString; continue; }
      if (inString) continue;
      if (char == '{') depth++;
      if (char == '}') {
        depth--;
        if (depth == 0) return TextSelection(baseOffset: index + 1, extentOffset: start);
      }
    }
    return null;
  }

  Future<void> queueRender() async {
    // ClipChop Pro: unlock 4K right here; the render continues automatically after purchase.
    if (renderTemplateNeedsPro(selectedTemplate) && !await ProGate.ensure(context, ProFeature.export4k)) return;
    if (!mounted) return;
    final snapshot = selectedComposition.clone();
    if (selectedTemplateId == 'mobile-fast') {
      if (snapshot.width >= snapshot.height) { snapshot.width = 1280; snapshot.height = (1280 / (snapshot.width / snapshot.height)).round(); }
      else { snapshot.height = 1280; snapshot.width = (1280 * (snapshot.width / snapshot.height)).round(); }
    } else if (selectedTemplateId == 'social-hq') {
      if (snapshot.width >= snapshot.height) { snapshot.width = 1920; snapshot.height = 1080; }
      else { snapshot.width = 1080; snapshot.height = 1920; }
    } else if (selectedTemplateId == 'archive') {
      if (snapshot.width >= snapshot.height) { snapshot.width = 3840; snapshot.height = 2160; }
      else { snapshot.width = 2160; snapshot.height = 3840; }
    }

    final newJob = RenderJob(id: '${snapshot.id}-${selectedTemplate.id}-${DateTime.now().millisecondsSinceEpoch}', templateTitle: snapshot.title, templateLabel: selectedTemplate.label, progress: 0, status: RenderStatus.queued, compositionSnapshot: snapshot, codeSnapshot: generateCompositionCode(snapshot), templateSnapshot: selectedTemplate, watermark: !ProService.instance.isPro);
    setState(() { jobs.insert(0, newJob); if (jobs.length > 5) jobs.removeLast(); });
    notifyRenderChanged();
    _persistRenderJobs(); // 🔑 NEW: Save when queued
    _processRenderQueue();
  }

  Future<void> _processRenderQueue() async {
    if (_activeRenderJob != null) return;
    final nextJob = jobs.where((j) => j.status == RenderStatus.queued).firstOrNull;
    if (nextJob == null) return;

    //setState(() { _activeRenderJob = nextJob; _activeRenderJob!.status = RenderStatus.rendering; _renderBackgroundFrame = 0; });
    setState(() { _activeRenderJob = nextJob; _activeRenderJob!.status = RenderStatus.rendering; });
    _backgroundFrameNotifier.value = 0; // 🔑 FIX: Reset using the new notifier
    notifyRenderChanged();
    _persistRenderJobs(); // 🔑 NEW: Save when starting

    Directory? renderDir;
    try {
      final hasPermission = await requestStoragePermission();
      if (!hasPermission) throw Exception("Storage permission denied");

// 🔑 FIX: Use deterministic folder per unique job ID
      final mediaDir = await getAppMediaDirectory();
      final dir = Directory('${mediaDir.path}/clipchop_renders_${nextJob.id}');
      renderDir = dir;
      if (!await dir.exists()) await dir.create(recursive: true);


      // 🔑 FIX: Scan directory for existing rendered frames to resume from
      int startFrame = 0;
      final existingFiles = await dir.list().toList();
      final frameFiles = existingFiles.where((f) => f.path.contains('frame_') && f.path.endsWith('.png')).toList();

      if (frameFiles.isNotEmpty) {
        int maxFrame = 0;
        for (var f in frameFiles) {
          final name = f.path.split('/').last;
          final numStr = name.replaceAll(RegExp(r'[^0-9]'), '');
          final frameNum = int.tryParse(numStr) ?? 0;
          if (frameNum > maxFrame) maxFrame = frameNum;
        }

        // 🔑 FIX: Changed rollback from 5 frames to 50 frames for maximum safety
        startFrame = math.max(0, maxFrame - 50);

        // Delete the potentially corrupted tail frames so we cleanly regenerate them
        for (int i = startFrame; i <= maxFrame; i++) {
          final oldFrame = File('${dir.path}/frame_${i.toString().padLeft(5, '0')}.png');
          if (await oldFrame.exists()) {
            try { await oldFrame.delete(); } catch (_) {}
          }
        }

        if (startFrame > nextJob.compositionSnapshot.durationInFrames) {
          startFrame = nextJob.compositionSnapshot.durationInFrames;
        }
      }


/*
      final hasVideoTrack = nextJob.compositionSnapshot.layers.any((l) => l.kind == LayerKind.video);
      // 🔑 FIX: Increased base time. 45ms is too fast for native hardware decoders to seek frame-by-frame.
      final frameWaitMs = hasVideoTrack ? 120 : 15;
      final List<Future<void>> _writeTasks = [];

      // 🔑 FIX: Start loop from `startFrame` instead of 0
      for (int i = startFrame; i <= nextJob.compositionSnapshot.durationInFrames; i++) {
        if (!mounted || _activeRenderJob == null || _activeRenderJob!.status != RenderStatus.rendering) break; // 🔑 Stop loop if canceled

        _backgroundFrameNotifier.value = i;

        // 🔑 FIX: Give the native OS video decoder extra time to mount the texture when a video layer FIRST appears.
        // This guarantees the video is fully painted before Flutter takes the snapshot, eliminating blank gaps!
        bool isVideoStarting = nextJob.compositionSnapshot.layers.any((l) => l.kind == LayerKind.video && l.startFrame == i);
        int actualWaitMs = isVideoStarting ? 600 : frameWaitMs;

        await Future.delayed(Duration(milliseconds: frameWaitMs));


 */


      final hasVideoTrack = nextJob.compositionSnapshot.layers.any((l) => l.kind == LayerKind.video);

      // 🔑 FIX 1: iOS (especially the Simulator) takes significantly longer to decode frames and seek video.
      final int baseWaitMs = Platform.isIOS ? 250 : 120;
      final int frameWaitMs = hasVideoTrack ? baseWaitMs : 30;
      final List<Future<void>> _writeTasks = [];

      for (int i = startFrame; i <= nextJob.compositionSnapshot.durationInFrames; i++) {
        if (!mounted || _activeRenderJob == null || _activeRenderJob!.status != RenderStatus.rendering) break;

        _backgroundFrameNotifier.value = i;

        // 🔑 FIX 2: Account for the VERY FIRST frame (i == startFrame) and ALL media types starting, not just video.
        bool isLayerStarting = i == startFrame || nextJob.compositionSnapshot.layers.any((l) => l.startFrame == i);

        // 🔑 FIX 3: Give massive grace periods when mounting new textures to prevent the "thrashing loading icon"
        int actualWaitMs = isLayerStarting ? (Platform.isIOS ? 1800 : 800) : frameWaitMs;

        // 🔑 FIX 4: Actually USE the calculated variable! (Previously it mistakenly hardcoded frameWaitMs here)
        await Future.delayed(Duration(milliseconds: actualWaitMs));



        final boundary = _renderBoundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
        if (boundary != null) {
          int paintRetries = 0;
          while (paintRetries < 20) {
            bool needsPaint = false;
            assert(() {
              needsPaint = boundary.debugNeedsPaint;
              return true;
            }());
            if (!needsPaint) break;
            await Future.delayed(const Duration(milliseconds: 15));
            paintRetries++;
          }

          try {
            final exactRatio = nextJob.compositionSnapshot.width.toDouble() / boundary.size.width;
            final image = await boundary.toImage(pixelRatio: exactRatio);
            final byteData = await image.toByteData(format: ui.ImageByteFormat.png);

            if (byteData != null) {
              final file = File('${dir.path}/frame_${i.toString().padLeft(5, '0')}.png');
              _writeTasks.add(file.writeAsBytes(byteData.buffer.asUint8List()));
              if (_writeTasks.length >= 15) { await Future.wait(_writeTasks); _writeTasks.clear(); }
            }
          } catch (e) {
            debugPrint("Skipped frame capture to prevent crash: $e");
          }
        }
        nextJob.progress = ((i / nextJob.compositionSnapshot.durationInFrames) * 90).toInt();
        notifyRenderChanged();
        if (i % 30 == 0) _persistRenderJobs();
      }

      if (_writeTasks.isNotEmpty) await Future.wait(_writeTasks);

      // 🔑 FIX: Abort the FFmpeg compilation completely if the user stopped the job!
      if (!mounted || _activeRenderJob == null || nextJob.status == RenderStatus.failed) {
        throw Exception("Render stopped by user.");
      }

      if (mounted) { setState(() => nextJob.status = RenderStatus.saving); notifyRenderChanged(); _persistRenderJobs(); } // 🔑 NEW

      final fps = nextJob.compositionSnapshot.fps;
      final Directory exportDir = Platform.isAndroid
          ? Directory('/storage/emulated/0/Download')
          : await getApplicationDocumentsDirectory();
      final finalOutPath = '${exportDir.path}/${sanitizeFileName(nextJob.templateTitle)}_${DateTime.now().millisecondsSinceEpoch}.mp4';

      final validAudioLayers = <CompositionLayer>[];
      /*
      for (var l in nextJob.compositionSnapshot.layers) {
        if ((l.kind == LayerKind.audio || l.kind == LayerKind.video) && !l.style.isMuted && l.style.volume > 0) {
          if (l.kind == LayerKind.video) {
            final session = await FFprobeKit.execute("-v error -select_streams a:0 -show_entries stream=codec_name -of default=noprint_wrappers=1:nokey=1 '${l.content}'");
            final out = await session.getOutput();
            if (out != null && out.trim().isNotEmpty) validAudioLayers.add(l);
          } else {
            validAudioLayers.add(l);
          }
        }
      }

      String ffmpegCommand = "-y -framerate $fps -i '${dir.path}/frame_%05d.png' ";
      final String safeScaleFilter = "-vf \"scale=trunc(iw/2)*2:trunc(ih/2)*2\"";
      final compDuration = nextJob.compositionSnapshot.durationSeconds;

      if (validAudioLayers.isEmpty) {
        ffmpegCommand += "$safeScaleFilter -c:v libx264 -preset ultrafast -tune zerolatency -threads 0 -pix_fmt yuv420p -t $compDuration '$finalOutPath'";
      } else {
        String audioInputs = "";
        String filterComplex = "";
        List<String> audioLabels = [];
        for (int i = 0; i < validAudioLayers.length; i++) {
          final layer = validAudioLayers[i];
          audioInputs += "-i '${layer.content}' ";
          final delayMs = (layer.startFrame / fps) * 1000.0;
          final startTrim = layer.style.startTrimMs / 1000.0;
          final playDuration = layer.durationInFrames / fps;
          final endTrim = startTrim + playDuration;
          final volume = layer.style.volume;

          filterComplex += "[${i+1}:a]atrim=start=$startTrim:end=$endTrim,asetpts=PTS-STARTPTS,adelay=${delayMs.toInt()}|${delayMs.toInt()},volume=$volume[a$i]; ";
          audioLabels.add("[a$i]");
        }
        filterComplex += "${audioLabels.join('')}amix=inputs=${audioLabels.length}:duration=longest,pan=stereo|c0=c0|c1=c1[aout]";
        ffmpegCommand += "$audioInputs -filter_complex \"$filterComplex\" -map 0:v -map \"[aout]\" $safeScaleFilter -c:v libx264 -preset ultrafast -tune zerolatency -threads 0 -pix_fmt yuv420p -c:a aac -t $compDuration '$finalOutPath'";
      }
       */
      // Helper to fix stale iOS sandbox container UUIDs across app re-launches
      Future<String> resolveCurrentPath(String path) async {
        if (Platform.isIOS && path.contains('clipchop_media/')) {
          final fileName = path.split('clipchop_media/').last;
          final currentMediaDir = await getAppMediaDirectory();
          final resolvedFile = File('${currentMediaDir.path}/$fileName');
          if (await resolvedFile.exists()) {
            return resolvedFile.path;
          }
        }
        return path;
      }

      for (var l in nextJob.compositionSnapshot.layers) {
        if ((l.kind == LayerKind.audio || l.kind == LayerKind.video) && !l.style.isMuted && l.style.volume > 0) {
          // Resolve current sandbox path
          final resolvedPath = await resolveCurrentPath(l.content);
          l.content = resolvedPath;

          if (await File(resolvedPath).exists()) {
            if (l.kind == LayerKind.video) {
              final session = await FFprobeKit.execute("-v error -select_streams a:0 -show_entries stream=codec_name -of default=noprint_wrappers=1:nokey=1 '$resolvedPath'");
              final out = await session.getOutput();
              if (out != null && out.trim().isNotEmpty) validAudioLayers.add(l);
            } else {
              validAudioLayers.add(l);
            }
          }
        }
      }

      String ffmpegCommand = "-y -framerate $fps -i '${dir.path}/frame_%05d.png' ";
      final String safeScaleFilter = "-vf \"scale=trunc(iw/2)*2:trunc(ih/2)*2\"";
      final compDuration = nextJob.compositionSnapshot.durationSeconds;

      if (validAudioLayers.isEmpty) {
        ffmpegCommand += "$safeScaleFilter -c:v libx264 -preset ultrafast -tune zerolatency -threads 0 -pix_fmt yuv420p -t $compDuration '$finalOutPath'";
      } else {
        String audioInputs = "";
        String filterComplex = "";
        List<String> audioLabels = [];
        for (int i = 0; i < validAudioLayers.length; i++) {
          final layer = validAudioLayers[i];
          final resolvedAudioPath = await resolveCurrentPath(layer.content);
          audioInputs += "-i '$resolvedAudioPath' ";
          final delayMs = (layer.startFrame / fps) * 1000.0;
          final startTrim = layer.style.startTrimMs / 1000.0;
          final playDuration = layer.durationInFrames / fps;
          final endTrim = startTrim + playDuration;
          final volume = layer.style.volume;

          filterComplex += "[${i+1}:a]atrim=start=$startTrim:end=$endTrim,asetpts=PTS-STARTPTS,adelay=${delayMs.toInt()}|${delayMs.toInt()},volume=$volume[a$i]; ";
          audioLabels.add("[a$i]");
        }
        filterComplex += "${audioLabels.join('')}amix=inputs=${audioLabels.length}:duration=longest,pan=stereo|c0=c0|c1=c1[aout]";
        ffmpegCommand += "$audioInputs -filter_complex \"$filterComplex\" -map 0:v -map \"[aout]\" $safeScaleFilter -c:v libx264 -preset ultrafast -tune zerolatency -threads 0 -pix_fmt yuv420p -c:a aac -t $compDuration '$finalOutPath'";
      }

      final session = await FFmpegKit.execute(ffmpegCommand);
      final returnCode = await session.getReturnCode(); // 🔑 FIX: Await the ReturnCode first!

      if (returnCode?.isValueSuccess() == true) {
        if (mounted) {
          setState(() {
            nextJob.status = RenderStatus.done;
            nextJob.progress = 100;
            nextJob.savedUri = finalOutPath;
            nextJob.directoryLabel = 'Downloads';
          });
          notifyRenderChanged();
          _persistRenderJobs(); // 🔑 NEW
        }
      } else {
        throw Exception("FFmpeg compile failed: ${await session.getLogsAsString()}");
      }
    } catch (e) {
      if (mounted) {
        setState(() { nextJob.status = RenderStatus.failed; nextJob.error = e.toString(); });
        notifyRenderChanged();
        _persistRenderJobs(); // 🔑 NEW
      }
    } finally {
      if (renderDir != null) { try { if (await renderDir.exists()) await renderDir.delete(recursive: true); } catch (_) {} }
      if (mounted) { setState(() => _activeRenderJob = null); _processRenderQueue(); }
    }
  }

  void notifyRenderChanged() { renderRevision.value++; }

  @override
  Widget build(BuildContext context) {
    if (_isCanvasEditing && selectedLayerId != null) {
      final activeLayer = selectedComposition.layers.where((l) => l.id == selectedLayerId).firstOrNull;
      if (activeLayer == null || !getLayerFrameState(activeLayer, currentFrame).isVisible) {
        _isCanvasEditing = false;
        WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) setState(() => _isCanvasEditing = false); });
      }
    }

    final isWide = MediaQuery.sizeOf(context).width >= 900;

    return Scaffold(
      key: _scaffoldKey, // 🔑 Attach drawer controller
      onDrawerChanged: (open) { if (open) pauseWhenCovered(); },
      drawer: Drawer(
        backgroundColor: AppColors.surface,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            DrawerHeader(
              decoration: BoxDecoration(color: AppColors.backgroundAlt),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: AspectRatio(
                        aspectRatio: 1.0,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: Image.asset('assets/icons/app_icon.png', fit: BoxFit.cover),
                        ),
                      ),
                    ),
                    const SizedBox(height: Gap.md),
                    Text('ClipChop', style: TextStyle(color: AppColors.text, fontSize: 18, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: AppTheme.isDark,
              builder: (context, dark, _) => ListTile(
                leading: Icon(dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined, color: AppColors.primary),
                title: Text('Dark Mode', style: TextStyle(color: AppColors.text)),
                subtitle: Text(dark ? 'On' : 'Off · Light mode', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                trailing: Transform.scale(scale: 0.8, child: Switch(value: dark, onChanged: (v) => AppTheme.setDark(v))),
                onTap: () => AppTheme.setDark(!dark),
              ),
            ),
            ListTile(
              leading: Icon(Icons.code, color: AppColors.primary),
              title: Text('Developer Mode', style: TextStyle(color: AppColors.text)),
              subtitle: Text('Show code editor, JSON layers, and raw React templates.', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
              trailing: Transform.scale(
                scale: 0.8,
                child: Switch(
                  value: _isDeveloperMode,
                  onChanged: (val) async {
                    setState(() {
                      _isDeveloperMode = val;
                      if (!val) {
                        showLayers = true; 
                        syncCodeFromComposition();
                      }
                    });
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setBool('clipchop_developer_mode', val);
                  },
                ),
              ),
              onTap: () async {
                final val = !_isDeveloperMode;
                setState(() {
                  _isDeveloperMode = val;
                  if (!val) {
                    showLayers = true;
                    syncCodeFromComposition();
                  }
                });
                final prefs = await SharedPreferences.getInstance();
                await prefs.setBool('clipchop_developer_mode', val);
              },
            ),
            const ProDrawerTile(),
            ListTile(
              leading: Icon(Icons.school_outlined, color: AppColors.primary),
              title: Text('App Tour', style: TextStyle(color: AppColors.text)),
              subtitle: Text('Replay the walkthrough of the studio.', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
              onTap: () {
                _scaffoldKey.currentState?.closeDrawer();
                Future.delayed(const Duration(milliseconds: 300), _startWalkthrough);
              },
            ),
          ],
        ),
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [AppColors.backgroundAlt, AppColors.background, AppColors.isDark ? const Color(0xFF04050F) : AppColors.background])),
        child: SafeArea(
          child: Stack(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () {
                  setState(() {
                    _isCanvasEditing = false;
                    selectedLayerId = null;
                    _movingLayerId = null;
                    _showReorderArrows = false; // 🔑 Hide arrows on outside tap
                  });
                },
                child: SingleChildScrollView(
                  controller: mainScrollController,
                  physics: _isCanvasEditing ? const NeverScrollableScrollPhysics() : null,
                  padding: const EdgeInsets.all(Gap.md),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 980),
                      child: Column(
                        children: [
                          buildCompositionHeader(),
                          const SizedBox(height: Gap.sm),
                          buildStats(),
                          const SizedBox(height: Gap.sm),
                          if (isWide) Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: buildStudioBody())]) else buildStudioBody(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (_isHydrating || _isProcessingProject)
                Positioned.fill(
                  child: Container(
                    color: AppColors.isDark ? Colors.black.withValues(alpha: 0.85) : AppColors.background.withValues(alpha: 0.94),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(color: AppColors.primary),
                          const SizedBox(height: Gap.lg),
                          Text(_processingMessage ?? (_isProcessingProject ? "Loading media..." : "Downloading media..."), style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w400, letterSpacing: 1.0)),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_activeRenderJob != null)
                Positioned(
                    left: 0, right: 0, top: 0,
                    child: IgnorePointer(
                        child: Opacity(
                            opacity: 0.01,



                            // 🔑 FIX 4: Wrap in ValueListenableBuilder so it updates silently in the background
                            child: ValueListenableBuilder<int>(
                                valueListenable: _backgroundFrameNotifier,
                                builder: (context, bgFrame, _) {
                                  return CompositionPreview(
                                    renderKey: _renderBoundaryKey, isExporting: true, currentFrame: bgFrame,
                                    showWatermark: _activeRenderJob!.watermark,
                                    template: _activeRenderJob!.compositionSnapshot, currentCode: _activeRenderJob!.codeSnapshot,
                                    selectedLayerId: null, isPlaying: false, parentIsEditing: false, isTimelineVisible: false,
                                    mediaRefreshKey: 0,
                                    onSelectLayer: (_) {}, onEditingChange: (_, __) {}, onAddLayerPress: () {},
                                    onRenderPress: () {}, onTogglePlayback: () {}, onToggleTimeline: () {},
                                    onUndoPress: () {}, onRedoPress: () {}, onEditStart: () {},
                                    canUndo: false, canRedo: false, onEditEnd: _commitCanvasEdits, onScrubFrame: setFrame,
                                    onDeleteLayer: (_) {},
                                  );
                                }
                            )


                        )
                    )
                )
            ],
          ),
        ),
      ),
    );
  }

  Widget buildStudioBody() {
    // 🔑 FIX: Identify if the currently selected layer is a graphic
    final activeLayer = selectedLayerId != null ? selectedComposition.layers.where((l) => l.id == selectedLayerId).firstOrNull : null;
    final isGraphic = activeLayer != null && activeLayer.kind == LayerKind.graphic;

    return Column(
      children: [
        StudioCard(
          frameless: true,
          child: Column(
            children: [
              CompositionPreview(
                currentFrame: currentFrame, selectedLayerId: selectedLayerId, template: selectedComposition, mediaRefreshKey: _mediaRefreshKey,
                currentCode: selectedComposition.fullSourceCode.isEmpty ? generateCompositionCode(selectedComposition) : selectedComposition.fullSourceCode,
                onSelectLayer: selectPreviewLayer, isPlaying: isPlaying, parentIsEditing: _isCanvasEditing, onAddLayerPress: showAddLayerDialog,
                onRenderPress: _refreshPreview, onTogglePlayback: togglePlayback, isTimelineVisible: _isTimelineVisible,
                onToggleTimeline: () => setState(() {
                  _isTimelineVisible = !_isTimelineVisible;
                  if (_isTimelineVisible) {
                    _isCanvasEditing = false;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mainScrollController.hasClients) mainScrollController.animateTo(mainScrollController.position.maxScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
                    });
                  }
                }),
                onEditingChange: (isEditing, layerId) => setState(() {
                  _isCanvasEditing = isEditing;
                  if (isEditing) { selectedLayerId = layerId; _isTimelineVisible = false; } else { selectedLayerId = null; }
                }),
                onUndoPress: undo, onRedoPress: redo, canUndo: _undoStack.isNotEmpty, canRedo: _redoStack.isNotEmpty, onEditStart: _saveStateToUndo, onEditEnd: _commitCanvasEdits, onScrubFrame: setFrame,
                onDeleteLayer: deleteLayer,
                walkthroughKeys: _tourPreviewKeys,
                // 🔑 ADD THIS: Opens the edit layer screen for the selected layer!
                onOpenEditor: (layerId) {
                  final layer = selectedComposition.layers.firstWhere((item) => item.id == layerId);
                  showLayerEditor(layer);
                },
                onRemixPress: () async {
                  if (!await ProGate.ensure(context, ProFeature.remix)) return;
                  if (!mounted) return;
                  final result = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RemixMediaScreen(template: selectedComposition.clone(), currentFrame: currentFrame)
                    )
                  );
                  if (result != null && result is CompositionTemplate) {
                    updateSelectedComposition(result);
                    setState(() => currentFrame = 0);
                    syncCodeFromComposition();
                    _hydrateComposition(selectedComposition);
                  }
                },
              ),
            ],
          ),
        ),
        if (_isTimelineVisible) ...[
          const SizedBox(height: Gap.md),
          buildTabs(),
          if (showLayers)
            StudioCard(

              child: TimelineEditor(
                scrollController: timelineScrollController, currentFrame: currentFrame, selectedLayerId: selectedLayerId, template: selectedComposition,
                onAddLayerPress: showAddLayerDialog, onMoveLayer: moveLayer, onScrubFrame: setFrame, onDeleteLayer: deleteLayer,
                onDuplicateLayer: duplicateLayer, onSplitLayer: splitLayer, onMoveLayerToExtreme: moveLayerToExtreme,
                onUpdateLayerTiming: _updateLayerTiming, movingLayerId: _movingLayerId, onSetMovingLayer: (id) => setState(() => _movingLayerId = id),
                onShowReorderArrows: (layerId) => setState(() { selectedLayerId = layerId; _showReorderArrows = true; }),
                onSelectLayer: (layerId) {
                  setState(() { selectedLayerId = layerId; _isCanvasEditing = false; _movingLayerId = null; _showReorderArrows = false; });
                  final layer = selectedComposition.layers.firstWhere((item) => item.id == layerId);
                  showLayerEditor(layer);
                },
              ),

            )
          else
            StudioCard(
              child: CodeEditorPanel(
                controller: codeController, scrollController: codeScrollController, error: codeError, focusNode: codeFocusNode, onApplyCode: applyCode, onChanged: _onCodeChanged, onResetCode: () => setState(syncCodeFromComposition), onSaveCode: _saveCode,

                // 🔑 FIX: Pass the callback if a graphic is selected
                onEditGraphic: isGraphic ? () => _showGraphicCodeEditorForLayer(activeLayer) : null,
                onAiFullscreen: () {
                  showDialog(
                      context: context,
                      builder: (context) => CodeEditorDialog(
                        title: 'Source Code',
                        targetLayerName: activeLayer?.name,
                        graphicType: isGraphic ? jsonDecode(activeLayer!.content)['type'] : null,
                        initialCode: codeController.text, initialHighlight: codeController.highlight, highlightVariables: false,
                        autoOpenAi: true,
                        onChanged: (val) { codeController.text = val; _onCodeChanged(val); },
                        onSaveCode: () {
                          Navigator.pop(context);
                          _saveCode();
                        },
                      )
                  );
                },
                onFullscreen: () {
                  showDialog(
                      context: context,
                      builder: (context) => CodeEditorDialog(
                        title: 'Source Code',
                        targetLayerName: activeLayer?.name,
                        graphicType: isGraphic ? jsonDecode(activeLayer!.content)['type'] : null,
                        initialCode: codeController.text, initialHighlight: codeController.highlight, highlightVariables: false,
                        onChanged: (val) { codeController.text = val; _onCodeChanged(val); },
                        onSaveCode: () {
                          Navigator.pop(context);
                          _saveCode();
                        },
                      )
                  );
                },

              ),
            ),
        ],
      ],
    );
  }

  Widget buildCompositionHeader() {
    return Container(
      //padding: const EdgeInsets.all(Gap.xs),
      child: Row(
        children: [
          walkthroughTarget(_tourMenuKey, IconButton(
            icon: Icon(Icons.menu, color: AppColors.text, size: 22), // 🔑 Reduced from 28 to 22
            padding: const EdgeInsets.all(4.0), // 🔑 Tightens the bounding box
            constraints: const BoxConstraints(), // 🔑 Removes default Flutter margins
            onPressed: () => _scaffoldKey.currentState?.openDrawer(),
          )),
          const SizedBox(width: Gap.xs),
          Expanded(
            child: walkthroughTarget(_tourTitleKey, InkWell(
              onTap: showSettingsDialog,
              borderRadius: BorderRadius.circular(Radii.sm),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Eyebrow('Editing video:'),
                    const SizedBox(height: Gap.xs),
                    Text(selectedComposition.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            )),
          ),
          // WITH THIS:
          Padding(
            padding: const EdgeInsets.only(right: 0),
            child: Row(
              children: [
                if (kEnableAiFeatures) ...[
                  walkthroughTarget(_tourAiKey, IconButton(
                    tooltip: 'AI Video Assistant',
                    onPressed: () {
                      final activeLayer = selectedLayerId != null
                          ? selectedComposition.layers.where((l) => l.id == selectedLayerId).firstOrNull
                          : null;
                      final isGraphic = activeLayer != null && activeLayer.kind == LayerKind.graphic;
                      final graphicType = isGraphic ? jsonDecode(activeLayer.content)['type'] as String : null;

                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => FloatingAiPromptSheet(
                          projectId: selectedComposition.id,
                          initialMode: activeLayer != null ? AiTargetMode.layerJson : AiTargetMode.wholeCode,
                          targetLayerName: activeLayer?.name ?? '',
                          graphicType: graphicType,
                          getTargetCode: (mode) {
                            if (mode == AiTargetMode.graphicSource && graphicType != null) {
                              return _globalGraphicCodeRegistry[graphicType] ?? '';
                            }
                            if (mode == AiTargetMode.layerJson && activeLayer != null) {
                              return jsonEncode(activeLayer.toJson());
                            }
                            return selectedComposition.fullSourceCode.isNotEmpty
                                ? selectedComposition.fullSourceCode
                                : generateCompositionCode(selectedComposition);
                          },
                          onCodeGenerated: (resultCode, mode) {
                            final savedFrame = currentFrame; // 🔑 1. Capture the exact frame before upgrading
                            _saveStateToUndo();

                            if (mode == AiTargetMode.graphicSource && graphicType != null) {
                              _globalGraphicCodeRegistry[graphicType] = resultCode;
                              syncCodeFromComposition();
                            } else if (mode == AiTargetMode.layerJson && activeLayer != null) {
                              try {
                                final updated = CompositionLayer.fromJson(jsonDecode(resultCode));
                                saveLayer(updated);
                              } catch (_) {}
                            } else {
                              try {
                                final parsed = parseCompositionCode(resultCode);
                                updateSelectedComposition(parsed);
                                syncCodeFromComposition();
                              } catch (_) {}
                            }

                            // 🔑 2. Restore the frame after a short delay so the player has time to parse the new code
                            Future.delayed(const Duration(milliseconds: 400), () {
                              if (mounted) setFrame(savedFrame);
                            });
                          },
                        ),
                      );
                    },
                    icon: Icon(Icons.auto_awesome, color: AppColors.primary, size: 17),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.surfaceSoft,
                      fixedSize: const Size(34, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: const CircleBorder(),
                      side: BorderSide(color: AppColors.border),
                    ),
                  )),
                  const SizedBox(width: Gap.sm),
                ],
                walkthroughTarget(_tourSaveKey, IconButton(
                  tooltip: 'Save',
                  onPressed: showRenderDialog,
                  icon: Transform.flip(
                    flipX: true, // Flips the arrow horizontally to face the left
                    child: Icon(Icons.reply, color: AppColors.text, size: 17),
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.surfaceSoft,
                    fixedSize: const Size(34, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: const CircleBorder(),
                    side: BorderSide(color: AppColors.border),
                  ),
                )),

                const SizedBox(width: Gap.sm),
                walkthroughTarget(_tourCreateKey, DecoratedBox(
                  decoration: BoxDecoration(color: AppColors.surfaceSoft, shape: BoxShape.circle, border: Border.all(color: AppColors.border)),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints.tightFor(width: 39, height: 39),
                    child: PopupMenuButton<String>(
                      color: AppColors.surface, padding: EdgeInsets.zero, iconSize: 21, icon: Icon(Icons.create, color: AppColors.primary),
                      onSelected: (value) {
                        if (value == 'new') createVideo();
                        if (value == 'templates') showVideoTemplatesDialog();
                        if (value == 'reverse') _reverseEngineerVideo();
                        if (value == 'reelify') _quickCreateReel();
                        if (value == 'open') showLibraryDialog();
                        if (value == 'duplicate') duplicateVideo();
                        if (value == 'import') _importProject();
                        if (value == 'export') _exportProject();
                      },
                      itemBuilder: (context) => const [
                        PopupMenuItem(value: 'new', child: Row(children: [Icon(Icons.add), SizedBox(width: 8), Text('New Video')])),
                        PopupMenuItem(value: 'open', child: Row(children: [Icon(Icons.folder_open), SizedBox(width: 8), Text('Open Video')])),
                        PopupMenuItem(value: 'templates', child: Row(children: [Icon(Icons.movie_creation_outlined), SizedBox(width: 8), Text('Templates')])),
                        PopupMenuItem(value: 'reelify', child: Row(children: [Icon(Icons.video_library), SizedBox(width: 8), Text('Reelify')])),
                        PopupMenuItem(value: 'reverse', child: Row(children: [Icon(Icons.auto_fix_high), SizedBox(width: 8), Text('Reverse Engineer')])),
                        PopupMenuDivider(),
                        PopupMenuItem(value: 'duplicate', child: Row(children: [Icon(Icons.copy), SizedBox(width: 8), Text('Duplicate Project')])),
                        PopupMenuItem(value: 'import', child: Row(children: [Icon(Icons.file_download), SizedBox(width: 8), Text('Import Project')])),
                        PopupMenuItem(value: 'export', child: Row(children: [Icon(Icons.file_upload), SizedBox(width: 8), Text('Export Project')])),
                      ],
                    ),
                  ),
                )),

              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget buildTabs() {
    if (!_isDeveloperMode) return const SizedBox.shrink(); // 🔑 Hides tabs for normal users
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.xs, vertical: Gap.xs),
      child: Row(
        children: [
          Visibility(
            visible: showLayers && _showReorderArrows,
            maintainSize: true, maintainAnimation: true, maintainState: true,
            child: IconButton(
              icon: Icon(Icons.arrow_upward, size: 20, color: AppColors.primary),
              onPressed: selectedLayerId != null ? () => moveLayer(selectedLayerId!, -1) : null,
            ),
          ),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                GestureDetector(
                  onTap: () {
                    setState(() { showLayers = true; _showReorderArrows = false; });
                  },
                  child: Text('LAYERS', style: TextStyle(fontSize: 13, fontWeight: showLayers ? FontWeight.w700 : FontWeight.w600, color: showLayers ? AppColors.text : AppColors.textMuted.withValues(alpha: 0.5), letterSpacing: 1.5)),
                ),
                const SizedBox(width: Gap.xxl),
                GestureDetector(
                  onTap: () {
                    setState(() { showLayers = false; _showReorderArrows = false; syncCodeFromComposition(); });
                    if (selectedLayerId != null) selectPreviewLayer(selectedLayerId!);
                  },
                  child: Text('CODE', style: TextStyle(fontSize: 13, fontWeight: !showLayers ? FontWeight.w700 : FontWeight.w600, color: !showLayers ? AppColors.text : AppColors.textMuted.withValues(alpha: 0.5), letterSpacing: 1.5)),
                ),
              ],
            ),
          ),
          Visibility(
            visible: showLayers && _showReorderArrows,
            maintainSize: true, maintainAnimation: true, maintainState: true,
            child: IconButton(
              icon: Icon(Icons.arrow_downward, size: 20, color: AppColors.primary),
              onPressed: selectedLayerId != null ? () => moveLayer(selectedLayerId!, 1) : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget buildStats() {
    return walkthroughTarget(_tourStatsKey, InkWell(
      borderRadius: BorderRadius.circular(Radii.md), onTap: showSettingsDialog,
      child: SizedBox(
        height: 52,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: StatCard(value: '${selectedComposition.width}x${selectedComposition.height}', label: 'video size')),
            const SizedBox(width: Gap.md),
            Expanded(child: StatCard(value: '${selectedComposition.durationSeconds.g}s', label: 'length')),
            const SizedBox(width: Gap.md),
            Expanded(child: StatCard(value: '${selectedComposition.layers.length}', label: 'layers')),
          ],
        ),
      ),
    ));
  }

  Future<void> showSettingsDialog() async {
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: AppColors.surface,
        child: Padding(
          padding: const EdgeInsets.all(Gap.lg),
          child: SingleChildScrollView(
            child: ProjectSettingsPanel(
              composition: selectedComposition.clone(),
              onChanged: (composition) => updateSelectedComposition(composition),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> showVideoTemplatesDialog() async {
    await showDialog<void>(
      context: context,
      builder: (context) => VideoTemplatesScreen(
        templates: templates,
        onTemplateSelected: (template) async {
          // ClipChop Pro: premium templates unlock in place and then open straight away.
          if (kProVideoTemplateIds.contains(template.id) && !await ProGate.ensure(context, ProFeature.template)) return;
          if (!context.mounted) return;
          // 1. Close the templates dialog
          Navigator.of(context).pop();

          // 2. Open Remix Media screen with the selected template
          final result = await Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => RemixMediaScreen(template: template.clone(), currentFrame: 0)
              )
          );

          // 3. If user clicked checkmark, trigger the insert/create popup
          if (result != null && result is CompositionTemplate) {
            await _promptTemplateInsertOrCreate(result);
          }
        },
      ),
    );
  }

  Future<void> showLibraryDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => VideoTemplatesScreen(
        templates: compositions,
        isLibraryMode: true,
        onTemplateSelected: (comp) {
          Navigator.of(dialogContext).pop();
          selectComposition(comp.id);
        },
        onDelete: (comp) async {
          await _deleteUnusedMedia(comp);
          setState(() {
            compositions = List.from(compositions)..removeWhere((c) => c.id == comp.id);
            if (compositions.isEmpty) {
              compositions = [createBlankComposition('Untitled Video', 1080, 1920, 30, 6, '9:16')];
            }
            if (selectedCompositionId == comp.id) {
              selectedCompositionId = compositions.first.id;
              selectedLayerId = compositions.first.layers.isEmpty ? null : compositions.first.layers.first.id;
              syncCodeFromComposition();
            }
          });
          _persistState();
        },
        onInsert: (comp) async {
          // 1. Open RemixMediaScreen first so the user can easily modify the media
          final remixedResult = await Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => RemixMediaScreen(template: comp.clone(), currentFrame: 0)
              )
          );

          // 2. Proceed only if the user clicked the checkmark (returns a CompositionTemplate)
          if (remixedResult != null && remixedResult is CompositionTemplate) {
            final double initialStartSec = currentFrame / selectedComposition.fps;
            final startCtrl = TextEditingController(text: initialStartSec.toStringAsFixed(2));

            final proceed = await showDialog<bool>(
              context: dialogContext,
              builder: (ctx) => AlertDialog(
                backgroundColor: AppColors.surface,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
                title: Text('Insert In Video', style: TextStyle(color: AppColors.text, fontSize: 18, fontWeight: FontWeight.bold)),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: startCtrl,
                      decoration: const InputDecoration(labelText: 'Insert at (s)'),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(color: AppColors.text),
                    ),
                    const SizedBox(height: Gap.md),
                    Row(
                      children: [
                        GestureDetector(
                          onTap: () => startCtrl.text = '0.00',
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(Radii.pill)),
                            child: Text('Start', style: TextStyle(color: AppColors.text, fontSize: 11)),
                          ),
                        ),
                        const SizedBox(width: Gap.sm),
                        GestureDetector(
                          // 🔑 FIX: Dynamically calculate the end time based on current frame length
                          onTap: () => startCtrl.text = (selectedComposition.durationInFrames / selectedComposition.fps).toStringAsFixed(2),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(Radii.pill)),
                            child: Text('End', style: TextStyle(color: AppColors.text, fontSize: 11)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text('Cancel', style: TextStyle(color: AppColors.textMuted)),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Insert', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            );

            if (proceed == true) {
              Navigator.of(dialogContext).pop(); // Close library screen
              final double insertSec = double.tryParse(startCtrl.text) ?? initialStartSec;
              final int offsetFrames = (insertSec * selectedComposition.fps).round();
              final String uniqueBatchId = DateTime.now().millisecondsSinceEpoch.toString();

              final next = selectedComposition.clone();
              int maxEndFrame = next.durationInFrames;

              // 🔑 Use the layers from the remixed result instead of the raw original
              for (var layer in remixedResult.layers) {
                final newLayer = layer.clone();
                newLayer.startFrame += offsetFrames;
                newLayer.id = '${newLayer.id}-$uniqueBatchId';
                newLayer.lane = next.layers.length;
                next.layers.add(newLayer);

                if (newLayer.startFrame + newLayer.durationInFrames > maxEndFrame) {
                  maxEndFrame = newLayer.startFrame + newLayer.durationInFrames;
                }
              }

              if (maxEndFrame > next.durationInFrames) {
                next.durationInFrames = maxEndFrame;
                next.durationSeconds = maxEndFrame / next.fps;
              }

              updateSelectedComposition(next);
              if (remixedResult.layers.isNotEmpty) {
                setState(() => selectedLayerId = '${remixedResult.layers.first.id}-$uniqueBatchId');
              }
              syncCodeFromComposition();
              _hydrateComposition(selectedComposition);
              _persistState();
            }
          }
        },
      ),
    );
  }

  void _showGraphicLibrary() {
    int expandedCategoryIndex = 0; // 🔑 Track the currently open accordion panel

    showModalBottomSheet(
      context: context, isScrollControlled: true, backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder( // 🔑 Required to update bottom sheet state
        builder: (context, setModalState) => DraggableScrollableSheet(
          expand: false, initialChildSize: 0.85, maxChildSize: 0.95,
          builder: (context, controller) => Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.lg)),
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(Gap.md),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text("Graphics Library", style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.text)),
                      IconButton(icon: Icon(Icons.close, color: AppColors.text), onPressed: () => Navigator.pop(context))
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    controller: controller, itemCount: hardcodedTemplates.length,
                    itemBuilder: (context, index) {
                      final category = hardcodedTemplates.keys.elementAt(index);
                      final items = hardcodedTemplates[category]!;

                      return ExpansionTile(
                        // 🔑 Key change forces the tile to rebuild if the active index changes
                        key: Key('category-$index-${expandedCategoryIndex == index}'),
                        initiallyExpanded: expandedCategoryIndex == index,
                        onExpansionChanged: (expanded) {
                          if (expanded) setModalState(() => expandedCategoryIndex = index);
                          else if (expandedCategoryIndex == index) setModalState(() => expandedCategoryIndex = -1);
                        },
                        title: Text(category, style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.text)),
                        collapsedIconColor: AppColors.text.withValues(alpha: 0.54),
                        iconColor: AppColors.primary,
                        children: [
                          GridView.builder(
                            padding: const EdgeInsets.symmetric(horizontal: Gap.md, vertical: Gap.sm),
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: Gap.md,
                              mainAxisSpacing: Gap.md,
                              childAspectRatio: 0.85,
                            ),
                            itemCount: items.length,
                            itemBuilder: (context, i) {
                              final t = items[i];
                              return InkWell(
                                borderRadius: BorderRadius.circular(Radii.sm),
                                onTap: () async {
                                  final baseType = json.decode(t.jsonConfig)['type'];
                                  // ClipChop Pro: premium graphics unlock in place and are added right after purchase.
                                  if (kProGraphicTypes.contains(baseType) && !await ProGate.ensure(context, ProFeature.graphic)) return;
                                  if (!context.mounted) return;
                                  final componentName = baseType.split('-').map((s) => s[0].toUpperCase() + s.substring(1)).join();
                                  final initialCode = await rootBundle.loadString('lib/templates/$baseType.tsx');
                                  String cleanedCode = initialCode.replaceAll(RegExp(r'/\*\*[\s\S]*?\*/'), '').replaceAll(RegExp(r'import[\s\S]*?;'), '').replaceAll('"use client";', '').replaceAll("'use client';", '').replaceAll('export default function', 'function').replaceAll('export default', '');
                                  cleanedCode = cleanedCode.replaceAll(RegExp(r'\n\s*\n\s*\n'), '\n\n').trim();

                                  final layer = createLayer(LayerKind.graphic, selectedComposition.layers.length, 300);
                                  final uniqueSuffix = layer.id.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
                                  final uniqueType = '$baseType-$uniqueSuffix';

                                  layer.content = jsonEncode({"type": uniqueType});
                                  layer.name = t.title;
                                  layer.reactComponent = componentName;
                                  _globalGraphicCodeRegistry[uniqueType] = cleanedCode;

                                  Navigator.pop(context);
                                  final next = selectedComposition.clone();
                                  next.layers.add(layer);
                                  updateSelectedComposition(next);
                                  setState(() => selectedLayerId = layer.id);
                                  showLayerEditor(layer, isNew: true);
                                },
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    // 1. The Live React Components Window
                                    Expanded(
                                      child: Center(
                                        child: AspectRatio(
                                          aspectRatio: 1.0, // 🔑 Forces the preview to be perfectly square, preventing letterboxing/squashing!
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: AppColors.backgroundAlt,
                                              borderRadius: BorderRadius.circular(Radii.sm),
                                              border: Border.all(color: AppColors.border),
                                            ),
                                            child: Stack(children: [
                                              Positioned.fill(child: ClipRRect(
                                                borderRadius: BorderRadius.circular(Radii.sm),
                                                child: LiveGraphicIconPreview(baseType: json.decode(t.jsonConfig)['type']),
                                              )),
                                              if (kProGraphicTypes.contains(json.decode(t.jsonConfig)['type'])) const Positioned(top: 4, right: 4, child: ProBadge(small: true)),
                                            ]),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),

                                    // 2. The Graphic Name Label
                                    Text(
                                      t.title,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted, height: 1.2),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> showRenderDialog() async {
    await showDialog<void>(
      context: context,
      builder: (context) => ValueListenableBuilder<int>(
        valueListenable: renderRevision,
        builder: (context, _, __) {
          final dynamicTemplates = [
            RenderTemplate(id: 'custom', label: 'Template', resolution: '${selectedComposition.width}x${selectedComposition.height}', codec: 'h264', bitrate: ''),
            ...renderTemplates,
          ];
          return Dialog(
            backgroundColor: AppColors.surface,
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24), // 🔑 Reclaims wasted margin space on Android
            child: Padding(
              padding: const EdgeInsets.all(Gap.md), // 🔑 Slightly tighter inner padding
              child: RenderPanel(
                jobs: jobs,
                templates: dynamicTemplates,
                selectedTemplateId: selectedTemplateId,
                onTemplateSelected: (id) { setState(() => selectedTemplateId = id); notifyRenderChanged(); },
                onQueueRender: queueRender,
                onStopJob: _stopJob,   // 🔑 NEW
                onRetryJob: _retryJob, // 🔑 NEW
              ),
            ),
          );
        },
      ),
    );
  }

  /*
  Future<void> _addMediaGallery() async {
    Navigator.of(context).pop();
    final ThemeData customTheme = AssetPicker.themeData(AppColors.primary, light: !AppColors.isDark).copyWith(scaffoldBackgroundColor: AppColors.background, appBarTheme: const AppBarTheme(backgroundColor: AppColors.surface, iconTheme: IconThemeData(color: AppColors.text), elevation: 0), bottomAppBarTheme: const BottomAppBarThemeData(color: AppColors.surface), canvasColor: AppColors.surface);
    final List<AssetEntity>? result = await AssetPicker.pickAssets(context, pickerConfig: AssetPickerConfig(requestType: RequestType.common, maxAssets: 50, pickerTheme: customTheme, textDelegate: const EnglishAssetPickerTextDelegate()));
    if (result == null || result.isEmpty) return;

    final fps = selectedComposition.fps;
    double startTimeSec = currentFrame / fps;
    double slideLengthSec = 1.5;

    bool? proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Reel Settings', style: TextStyle(color: AppColors.text, fontSize: 18, fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              NumberField(label: 'Start Time (s)', value: startTimeSec, onChanged: (v) => setDialogState(() => startTimeSec = v)),
              const SizedBox(height: Gap.md),
              NumberField(label: 'Slide Length (s)', value: slideLengthSec, onChanged: (v) => setDialogState(() => slideLengthSec = v)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel', style: TextStyle(color: AppColors.textMuted))),
            ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary), onPressed: () => Navigator.pop(ctx, true), child: const Text('Create Reel', style: TextStyle(color: Colors.white))),
          ],
        ),
      ),
    );



    if (proceed != true) return;

    // 🔑 FIX: Trigger the full-screen loading overlay while extracting files from the OS!
    setState(() => _isProcessingProject = true);

    try {
      final layerDuration = (slideLengthSec * fps).round();
      final next = selectedComposition.clone();
      int currentStart = (startTimeSec * fps).round();

      for (var asset in result) {
        final file = await asset.file; // This can take time for large/cloud videos!
        if (file == null) continue;
        final isVideo = asset.type == AssetType.video;
        final kind = isVideo ? LayerKind.video : LayerKind.image;
        final layer = createLayer(kind, next.layers.length, next.durationInFrames);

        layer.content = file.path;
        layer.startFrame = currentStart;
        layer.durationInFrames = layerDuration;
        layer.style.width = 98.0;
        layer.style.height = 98.0;
        layer.style.x = 1.0;
        layer.style.y = 1.0;
        layer.keyframes = [];

        next.layers.add(layer);
        currentStart += layerDuration;
      }

      if (currentStart > next.durationInFrames) {
        next.durationInFrames = currentStart;
        next.durationSeconds = currentStart / fps;
      }

      updateSelectedComposition(next);
      setState(() => selectedLayerId = next.layers.last.id);
    } finally {
      // 🔑 FIX: Ensure the loader goes away even if an error occurs
      setState(() => _isProcessingProject = false);
    }
  }


   */
  Future<void> _addMediaGallery({bool popDialog = true}) async {
    if (popDialog) {
      Navigator.of(context).pop(); // Close Add Layer dialog
      // 🔑 FIX 1: Wait for the dialog's closing animation to finish completely!
      // Pushing the heavy AssetPicker route while the dialog is still animating out causes the Navigator to freeze.
      await Future.delayed(const Duration(milliseconds: 300));
    }

    // 🔑 FIX 2: Drop keyboard focus to prevent layout-shift freezes
    FocusScope.of(context).unfocus();

    final ThemeData customTheme = AssetPicker.themeData(AppColors.primary, light: !AppColors.isDark).copyWith(scaffoldBackgroundColor: AppColors.background, appBarTheme: AppBarTheme(backgroundColor: AppColors.surface, iconTheme: IconThemeData(color: AppColors.text), elevation: 0), bottomAppBarTheme: BottomAppBarThemeData(color: AppColors.surface), canvasColor: AppColors.surface);
    
    final List<AssetEntity>? result = await AssetPicker.pickAssets(
      context, 
      useRootNavigator: true, // 🔑 FIX 3: Force picker to the root navigator so it always mounts cleanly
      pickerConfig: AssetPickerConfig(requestType: RequestType.common, maxAssets: 50, pickerTheme: customTheme, textDelegate: const EnglishAssetPickerTextDelegate())
    );
    
    if (result == null || result.isEmpty) return;

    setState(() => _isProcessingProject = true);
    List<File> files = [];
    List<double> durations = [];

    for (var asset in result) {
      final file = await asset.file;
      if (file != null) {
        files.add(file);
        durations.add(asset.videoDuration.inMilliseconds / 1000.0);
      }
    }
    
    // 🔑 Removed aggressive file cache clearing. Deleting the cache while the video player is trying to read from it causes native thread deadlocks!
    setState(() => _isProcessingProject = false);

    if (files.isEmpty) return;


    // Open the new Smart Reel Preview Screen
    final dynamic previewResult = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ReelPreviewScreen(
          files: files,
          durations: durations,
          fps: selectedComposition.fps,
          currentFrame: currentFrame,
          stageWidth: selectedComposition.width,
          stageHeight: selectedComposition.height,
          // 🔑 FIX: Calculate duration dynamically from frames to ensure perfect accuracy
          parentDurationSeconds: selectedComposition.durationInFrames / selectedComposition.fps,
        ),
      ),
    );

    if (previewResult == null || previewResult is! Map) return;

    final action = previewResult['action'] as String;
    final finalLayers = previewResult['layers'] as List<CompositionLayer>;
    if (finalLayers.isEmpty) return;

    setState(() => _isProcessingProject = true);
    try {
      CompositionTemplate next;

      if (action == 'create') {
        _undoStack.clear(); _redoStack.clear();
        next = createBlankComposition(_getUniqueTitle('Reelify'), selectedComposition.width, selectedComposition.height, selectedComposition.fps, 6, selectedComposition.aspectRatio);
      } else {
        next = selectedComposition.clone();
      }

      int maxDuration = next.durationInFrames;

      for (var layer in finalLayers) {
        layer.lane = next.layers.length;
        next.layers.add(layer);
        if (layer.startFrame + layer.durationInFrames > maxDuration) {
          maxDuration = layer.startFrame + layer.durationInFrames;
        }
      }

      if (maxDuration > next.durationInFrames) {
        next.durationInFrames = maxDuration;
        next.durationSeconds = maxDuration / next.fps;
      }

      if (action == 'create') {
        setState(() {
          compositions = [next, ...compositions];
          selectedCompositionId = next.id;
          selectedLayerId = next.layers.last.id;
          currentFrame = 0; isPlaying = false; _isCanvasEditing = false;
          playbackTimer?.cancel(); playbackTimer = null;
        });
        syncCodeFromComposition();
        _persistState();
      } else {
        updateSelectedComposition(next);
        setState(() => selectedLayerId = next.layers.last.id);
      }
    } finally {
      setState(() => _isProcessingProject = false);
    }
  }


  Future<void> showAddLayerDialog() async {
    const layerOrder = [LayerKind.video, LayerKind.image, LayerKind.sticker, LayerKind.filter, LayerKind.audio, LayerKind.autocap, LayerKind.text, LayerKind.shape];
    final standardButtonStyle = ElevatedButton.styleFrom(elevation: 1, shadowColor: Colors.black.withValues(alpha: 0.08), backgroundColor: Theme.of(context).colorScheme.surface, foregroundColor: Theme.of(context).colorScheme.onSurface, surfaceTintColor: Colors.transparent, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: Colors.grey.withValues(alpha: 0.25), width: 1.0)), textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0.3));
    final graphicButtonStyle = ElevatedButton.styleFrom(elevation: 1, shadowColor: Colors.black.withValues(alpha: 0.08), backgroundColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.04), foregroundColor: Theme.of(context).colorScheme.primary, surfaceTintColor: Colors.transparent, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3), width: 1.0)), textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.3));

    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: AppColors.surface, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(Gap.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Eyebrow('Layer Stack'),
              const Text('Add Layer', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: Gap.lg),
              Padding(padding: const EdgeInsets.only(bottom: Gap.sm), child: SizedBox(width: double.infinity, child: ElevatedButton(style: graphicButtonStyle, onPressed: _addMediaGallery, child: const Text('+ REEL')))),
              Padding(padding: const EdgeInsets.only(bottom: Gap.sm), child: SizedBox(width: double.infinity, child: ElevatedButton(style: graphicButtonStyle, onPressed: () { Navigator.of(context).pop(); _showGraphicLibrary(); }, child: const Text('+ GRAPHIC')))),
              for (final kind in layerOrder)
                Padding(padding: const EdgeInsets.only(bottom: Gap.sm), child: SizedBox(width: double.infinity, child: ElevatedButton(style: standardButtonStyle, onPressed: () => addLayer(kind), child: Text('+ ${kind.label}'.toUpperCase())))),
            ],
          ),
        ),
      ),
    );
  }


  Future<void> _generateAutoCaptions(CompositionLayer autocapLayer) async {
    var activeKeys = await getStoredGeminiKeys();
    if (activeKeys.isEmpty) {
      if (!mounted) return;
      final connected = await showDialog<bool>(context: context, builder: (_) => const GeminiApiKeyDialog(geminiOnly: true));
      if (connected != true) {
        deleteLayer(autocapLayer.id);
        return;
      }
      activeKeys = await getStoredGeminiKeys();
      if (activeKeys.isEmpty) return;
    }

    final myIndex = selectedComposition.layers.indexWhere((l) => l.id == autocapLayer.id);
    final fps = selectedComposition.fps;
    final startSec = autocapLayer.startFrame / fps;
    final endSec = (autocapLayer.startFrame + autocapLayer.durationInFrames) / fps;
    final windowDuration = math.max(0.1, endSec - startSec);

    // 1. Gather all unmuted audio/video layers underneath that overlap with this window
    final lowerLayers = selectedComposition.layers.sublist(0, math.max(0, myIndex));
    final targetMedia = lowerLayers.where((l) {
      if ((l.kind != LayerKind.video && l.kind != LayerKind.audio) || l.style.isMuted) return false;
      final lStart = l.startFrame / fps;
      final lEnd = (l.startFrame + l.durationInFrames) / fps;
      return lStart < endSec && lEnd > startSec && File(l.content).existsSync();
    }).toList();

    if (targetMedia.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No active audio or video media found below this autocap layer.'), backgroundColor: AppColors.warning),
        );
      }
      showLayerEditor(autocapLayer);
      return;
    }

    setState(() => _isProcessingProject = true);

    try {
      final tempDir = await getTemporaryDirectory();
      final audioOutputPath = '${tempDir.path}/autocap_extract_${DateTime.now().millisecondsSinceEpoch}.mp3';

      // 2. Exact FFmpeg Trimming (Slice each media strictly to the autocap window)
      String audioInputs = "";
      String filterComplex = "";
      List<String> audioLabels = [];

      int validInputs = 0;
      for (int i = 0; i < targetMedia.length; i++) {
        final l = targetMedia[i];
        final lStartSec = l.startFrame / fps;
        final lEndSec = lStartSec + (l.durationInFrames / fps);

        final overlapStart = math.max(startSec, lStartSec);
        final overlapEnd = math.min(endSec, lEndSec);
        if (overlapStart >= overlapEnd) continue;

        audioInputs += "-i '${l.content}' ";

        final mediaTrimStartSec = (l.style.startTrimMs / 1000.0) + (overlapStart - lStartSec);
        final mediaTrimEndSec = mediaTrimStartSec + (overlapEnd - overlapStart);
        final delayMs = (overlapStart - startSec) * 1000.0;
        final volume = l.style.volume;

        filterComplex += "[$validInputs:a]atrim=start=$mediaTrimStartSec:end=$mediaTrimEndSec,asetpts=PTS-STARTPTS,adelay=${delayMs.toInt()}|${delayMs.toInt()},volume=$volume[a$validInputs]; ";
        audioLabels.add("[a$validInputs]");
        validInputs++;
      }

      if (validInputs == 0) throw Exception("No overlapping audio generated.");

      filterComplex += "${audioLabels.join('')}amix=inputs=$validInputs:duration=longest[aout]";
      final ffmpegCmd = "-y $audioInputs -filter_complex \"$filterComplex\" -map \"[aout]\" -ac 1 -ar 16000 -b:a 48k '$audioOutputPath'";

      final session = await FFmpegKit.execute(ffmpegCmd);
      if (!(await session.getReturnCode())!.isValueSuccess()) {
        throw Exception("Audio extraction failed");
      }

      final audioBytes = await File(audioOutputPath).readAsBytes();
      final base64Audio = base64Encode(audioBytes);

      // 3. Request Float Seconds from Gemini
      final selectedModelName = await getStoredGeminiSelectedModel();
      final models = await getStoredGeminiModels();
      
      final modelsToTry = <String>[];
      if (selectedModelName != null) modelsToTry.add(selectedModelName);
      for (final m in models) {
        if (m['name'] != selectedModelName) modelsToTry.add(m['name'] as String);
      }
      if (modelsToTry.isEmpty) modelsToTry.add('models/gemini-2.5-flash');

      const prompt = 'Transcribe speech into short bite-sized caption chunks of 3 to 5 words max per item. Return ONLY a JSON array with schema: [{"start": 0.0, "end": 1.2, "text": "3 TO 5 WORDS"}]. Timestamps MUST be in SECONDS as floats.';

      http.Response? response;
      String? lastErrorBody;
      bool requestSuccess = false;

      for (final key in activeKeys) {
        if (requestSuccess) break;

        for (final model in modelsToTry) {
          final cleanModel = model.replaceAll('[', '').replaceAll(']', '').replaceAll('"', '').trim();
          if (cleanModel.isEmpty) continue;
          
          final uri = Uri.parse('https://generativelanguage.googleapis.com/v1beta/$cleanModel:generateContent?key=$key');
          
          try {
            final res = await http.post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                "system_instruction": {
                  "parts": [{"text": "You are a speech-to-text engine. Output strict raw JSON array only."}]
                },
                "contents": [
                  {
                    "parts": [
                      {"inline_data": {"mime_type": "audio/mp3", "data": base64Audio}},
                      {"text": prompt}
                    ]
                  }
                ],
                "generationConfig": {
                  "temperature": 0.1,
                  "thinkingConfig": {"thinkingBudget": 0},
                  "response_mime_type": "application/json"
                }
              }),
            );

            if (res.statusCode == 200) {
              response = res;
              requestSuccess = true;
              break;
            } else if (res.statusCode == 503 || res.statusCode == 429) {
              lastErrorBody = "${res.statusCode} - ${res.body}";
              continue; 
            } else {
              response = res;
              requestSuccess = true;
              break; 
            }
          } catch (_) {
            continue; 
          }
        }
      }

      if (response != null && response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final rawText = data['candidates']?[0]?['content']?[0]?['text'] ?? data['candidates']?[0]?['content']?['parts']?[0]?['text'] ?? '[]';
        final cleanedJson = cleanAiCodeOutput(rawText.toString());

        final List<dynamic> rawCaptions = jsonDecode(cleanedJson);
        final List<Map<String, dynamic>> parsedCaptions = [];

        // 4. Safely parse float seconds to integer milliseconds!
        for (var item in rawCaptions) {
          final num rawStart = item['start'] ?? item['startMs'] ?? 0;
          final num rawEnd = item['end'] ?? item['endMs'] ?? (rawStart + 1.0);
          final String text = (item['text'] ?? '').toString().trim();

          if (text.isEmpty) continue;

          // Convert to MS safely. If Gemini outputs 1.25, it becomes 1250.
          final int startMs = (rawStart < 1000) ? (rawStart * 1000).round() : rawStart.round();
          final int endMs = (rawEnd < 1000) ? (rawEnd * 1000).round() : rawEnd.round();

          parsedCaptions.add({
            'startMs': startMs,
            'endMs': math.max(startMs + 300, endMs), // Ensure minimum duration
            'text': text,
          });
        }

        // De-overlap logic to prevent flashing
        parsedCaptions.sort((a, b) => (a['startMs'] as int).compareTo(b['startMs'] as int));
        for (int i = 0; i < parsedCaptions.length - 1; i++) {
          if (parsedCaptions[i]['endMs'] > parsedCaptions[i + 1]['startMs']) {
            parsedCaptions[i]['endMs'] = parsedCaptions[i + 1]['startMs'];
          }
        }

        Map<String, dynamic> cfg = {};
        try { cfg = jsonDecode(autocapLayer.content); } catch (_) {}
        final selectedStyle = cfg['style'] ?? 'hormozi';

        autocapLayer.content = jsonEncode({
          'style': selectedStyle,
          'captions': parsedCaptions,
        });

        saveLayer(autocapLayer);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Captions generated and synced!'), backgroundColor: AppColors.success),
          );
        }
      } else {
        throw Exception("API Error: ${response?.statusCode ?? 503} - ${response?.body ?? lastErrorBody ?? 'Servers busy'}");
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Auto-caption failed: $e'), backgroundColor: AppColors.warning),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessingProject = false);
      showLayerEditor(autocapLayer);
    }
  }
  
  

  Future<void> showLayerEditor(CompositionLayer layer, {bool isNew = false, String? initialPath}) async {
    final draft = layer;

    // NEW: Open the code editor as a dialog on top of the bottom sheet
    void handleOpenCode() {
      saveLayer(draft); // Save any current edits from the sheet to the main state first
      final selection = findLayerCodeSelection(draft.id);
      if (selection != null) {
        codeController.highlight = selection;
        codeController.selection = selection;
      }

      showDialog(
          context: context,
          builder: (context) => CodeEditorDialog(
            title: 'Source Code',
            targetLayerName: draft.name,
            initialCode: codeController.text,
            initialHighlight: selection,
            highlightVariables: false,
            onChanged: (val) { codeController.text = val; _onCodeChanged(val); },
            onSaveCode: () {
              Navigator.pop(context); // Pops the CodeEditorDialog only
              _saveCode();
            },
          )
      );

    }

    final dynamic result = await showModalBottomSheet<dynamic>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.lg))
      ),
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: LayerEditorSheet(
          fps: selectedComposition.fps,
          layer: draft,
          isNew: isNew,
          onSave: saveLayer,
          initialPath: initialPath,
          onUpdateDuration: _updateLayerDuration,
          onOpenCode: _isDeveloperMode ? handleOpenCode : null, // 🔑 Hides code feature if dev mode is off
        ),
      ),
    );

    if (result != null) {
      if (result is Map) {
        draft.content = result['path'];
        draft.durationInFrames = ((result['duration'] as int) / 1000 * selectedComposition.fps).round();
      } else if (result is String) {
        draft.content = result;
        await _updateLayerDuration(draft);
      }
      saveLayer(draft);
    } else if (isNew) {
      deleteLayer(draft.id);
    }

    // We already saved the layer if it was open_code, but catch normal dismisses here
    if (isNew && result != true) deleteLayer(draft.id); else saveLayer(draft);
  }


}

class ReelPreviewScreen extends StatefulWidget {
  final List<File> files;
  final List<double> durations;
  final int fps;
  final int currentFrame;
  final int stageWidth;
  final int stageHeight;
  final double parentDurationSeconds; // 🔑 NEW

  const ReelPreviewScreen({
    required this.files,
    required this.durations,
    required this.fps,
    required this.currentFrame,
    required this.stageWidth,
    required this.stageHeight,
    this.parentDurationSeconds = 0.0, // 🔑 NEW
    super.key,
  });

  @override
  State<ReelPreviewScreen> createState() => _ReelPreviewScreenState();
}

class _ReelPreviewScreenState extends State<ReelPreviewScreen> with PauseWhenCovered {
  @override
  void pauseWhenCovered() {
    if (_isPlaying) _togglePlayback();
  }

  bool _isLoading = true;
  String _loadingStatus = "Preparing media..."; // 🔑 ADD THIS
  bool _isAudioExpanded = false;
  String _vibe = 'Pop';
  List<dynamic> _songs = [];
  dynamic _selectedSong;

  late double _startTimeSec;
  double? _fixedFrameLengthSec; // 🔑 Changed to optional fixed frame length

  CompositionTemplate? _previewTemplate;
  VideoPlayerController? _audioPlayer;

  final GlobalKey _renderBoundaryKey = GlobalKey();
  int _mediaRefreshKey = 0;
  int _previewFrame = 0;
  Timer? _playbackTimer;
  bool _isPlaying = true;
  bool _isMediaExpanded = false; // 🔑 NEW: Controls screen proportions

  // 🔑 FIX: Cache files on load so video players don't delay when beats change
  List<File> _resolvedFiles = [];
  List<double> _resolvedDurations = [];


  // 🔑 ADD THIS: Scroll controller for the audio list
  final ScrollController _songsScrollController = ScrollController();

  // 🔑 NEW: True Beat Sync State
  double _realBeatDurationSec = 0.6;

  Future<void> _detectBpmAndSync(String audioUrl) async {
    try {
      // 🔑 Use FFmpeg's native 'bpm' lavfi audio filter to detect the actual tempo of the song!
      final session = await FFmpegKit.execute("-i '$audioUrl' -af bpm -f null -");
      final logs = await session.getLogsAsString();
      final match = RegExp(r'BPM:\s*([\d\.]+)').firstMatch(logs ?? '');

      if (match != null) {
        final bpm = double.tryParse(match.group(1)!) ?? 120.0;
        double beatSec = 60.0 / bpm;
        // Normalize to a comfortable minimum clip length for fast Reels (between 0.4s and 1.0s)
        while (beatSec < 0.4) beatSec *= 2.0;
        while (beatSec > 1.2) beatSec /= 2.0;
        _realBeatDurationSec = beatSec;
      } else {
        _realBeatDurationSec = 0.6; // Fallback
      }
    } catch (_) {
      _realBeatDurationSec = 0.6;
    }
  }

  Future<void> _initReel() async {
    _resolvedFiles = widget.files;
    _resolvedDurations = widget.durations;

    if (mounted) setState(() { _loadingStatus = "Analyzing visual vibe..."; });
    await _analyzeMediaVibe();

    if (mounted) setState(() { _loadingStatus = "Finding matching songs..."; });
    await _fetchSongs();

    // 🔑 FIX: Bypassed FFmpeg network probing for the initial load!
    // Running FFmpeg directly on an iTunes remote URL is incredibly slow.
    // We set a default 0.6s (100 BPM) for the initial generation so the reel appears instantaneously.
    if (_selectedSong != null) {
      _realBeatDurationSec = 0.6;
    }

    _generatePreview(); // This sets _isLoading = false
    _startPlayback();
  }

/*
  Future<void> _analyzeMediaVibe() async {
    try {
      if (_resolvedFiles.isNotEmpty) {
        String pathToAnalyze = _resolvedFiles.first.path;

        if (pathToAnalyze.toLowerCase().endsWith('.mp4')) {
          final thumb = await VideoThumbnail.thumbnailFile(
            video: pathToAnalyze,
            imageFormat: ImageFormat.JPEG,
            maxWidth: 400,
            quality: 75,
          );
          if (thumb != null) pathToAnalyze = thumb;
        }

        final inputImage = InputImage.fromFilePath(pathToAnalyze);
        final imageLabeler = ImageLabeler(options: ImageLabelerOptions(confidenceThreshold: 0.6));
        final labels = await imageLabeler.processImage(inputImage);
        imageLabeler.close();

        final Set<String> labelTexts = labels.map((l) => l.label.toLowerCase()).toSet();

        if (labelTexts.intersection({'nature', 'tree', 'forest', 'mountain', 'water', 'sea', 'ocean', 'sky'}).isNotEmpty) {
          _vibe = 'Acoustic Chill';
        } else if (labelTexts.intersection({'night', 'city', 'neon', 'car', 'street', 'party', 'dance'}).isNotEmpty) {
          _vibe = 'Electronic Dance';
        } else if (labelTexts.intersection({'gym', 'workout', 'sport', 'running', 'fitness', 'action'}).isNotEmpty) {
          _vibe = 'Workout Bass';
        } else if (labelTexts.intersection({'food', 'restaurant', 'coffee', 'cafe', 'dessert', 'cake'}).isNotEmpty) {
          _vibe = 'Lo-Fi Jazz';
        } else if (labelTexts.intersection({'people', 'smile', 'portrait', 'friend', 'family', 'selfie'}).isNotEmpty) {
          _vibe = 'Happy Pop';
        } else {
          _vibe = 'Upbeat Trending';
        }
      }
    } catch (e) {
      debugPrint("ML Labeling failed: $e");
      _vibe = 'Upbeat Pop';
    }
  }


 */

  Future<void> _analyzeMediaVibe() async {
    try {
      if (_resolvedFiles.isNotEmpty) {
        // 🔑 FIX: Filter out generic/noisy UI or photography terms
        final ignoreWords = {'photo', 'photography', 'snapshot', 'image', 'daytime', 'light', 'sky', 'indoor', 'outdoor'};

        Map<String, double> aggregatedLabels = {};

        // 🔑 FIX: Only analyze the FIRST file instead of 3. Generating video thumbnails and running ML Kit models sequentially is the #1 cause of slow loading!
        final int maxFilesToAnalyze = math.min(1, _resolvedFiles.length);

        for (int i = 0; i < maxFilesToAnalyze; i++) {
          String pathToAnalyze = _resolvedFiles[i].path;

          if (pathToAnalyze.toLowerCase().endsWith('.mp4')) {
            // 🔑 FIX: Get the app's safe temporary directory so we don't trigger Android storage permission crashes
            final tempDir = await getTemporaryDirectory();
            final tempThumbPath = '${tempDir.path}/vibe_thumb_${i}_${DateTime.now().millisecondsSinceEpoch}.jpg';

            final thumb = await VideoThumbnail.thumbnailFile(
              video: pathToAnalyze,
              thumbnailPath: tempThumbPath, // 🔑 FIX: Explicitly tell it to write to the safe path
              imageFormat: ImageFormat.JPEG,
              maxWidth: 400,
              quality: 75,
            );
            if (thumb != null) pathToAnalyze = thumb;
          }

          final inputImage = InputImage.fromFilePath(pathToAnalyze);
          final imageLabeler = ImageLabeler(options: ImageLabelerOptions(confidenceThreshold: 0.5));
          final labels = await imageLabeler.processImage(inputImage);
          imageLabeler.close();

          for (var l in labels) {
            final labelText = l.label.toLowerCase().trim();
            if (!ignoreWords.contains(labelText)) {
              // 🔑 FIX: Add up the confidence scores from all analyzed clips
              aggregatedLabels[labelText] = (aggregatedLabels[labelText] ?? 0.0) + l.confidence;
            }
          }
        }

        if (aggregatedLabels.isNotEmpty) {
          // 🔑 FIX: Sort to find the most dominant label across all clips
          final sortedLabels = aggregatedLabels.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));

          final primaryLabel = sortedLabels.first.key;

          // Dynamically attach a mood modifier
          final modifiers = ['vibe', 'chill', 'upbeat', 'ambient', 'session', 'soundtrack'];
          final modifier = modifiers[primaryLabel.hashCode.abs() % modifiers.length];

          _vibe = '$primaryLabel $modifier';
        } else {
          _vibe = 'trending cinematic';
        }
      }
    } catch (e) {
      debugPrint("Dynamic ML Labeling failed: $e");
      _vibe = 'upbeat pop';
    }
  }


  @override
  void initState() {
    super.initState();
    _startTimeSec = 0.0; // 🔑 FIX: Defaults insertion time to 0.0s
    _initReel();
  }

  // 🔑 FIX: Downloads track securely and opens Pro Audio Editor
  Future<void> _editSelectedAudio() async {
    if (_selectedSong == null) return;

    setState(() {
      _isLoading = true;
      _loadingStatus = "Downloading audio for editor...";
    });

    String audioPath = _selectedSong['localPath'] ?? _selectedSong['previewUrl'];

    if (audioPath.startsWith('http')) {
      try {
        final directory = await getAppMediaDirectory();
        final urlHash = base64Url.encode(utf8.encode(audioPath)).replaceAll('=', '');
        final targetFile = File('${directory.path}/media_$urlHash.mp3');

        if (!await targetFile.exists()) {
          final response = await http.get(Uri.parse(audioPath));
          if (response.statusCode == 200) {
            await targetFile.writeAsBytes(response.bodyBytes);
          }
        }
        audioPath = targetFile.path;
        _selectedSong['localPath'] = audioPath;
      } catch (e) {
        debugPrint("Failed to download audio for edit: $e");
      }
    }

    setState(() => _isLoading = false);

    // Create a temporary layer to feed into your MediaPreviewEditor
    final tempLayer = createLayer(LayerKind.audio, 0, 1000);
    tempLayer.content = audioPath;
    tempLayer.style.startTrimMs = _selectedSong['startTrimMs'] ?? 0;
    tempLayer.style.endTrimMs = _selectedSong['endTrimMs'] ?? 0;

    _audioPlayer?.pause();

    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MediaPreviewEditor(
          layer: tempLayer,
          onSave: (_) {},
        ),
      ),
    );

    // If the user hit the checkmark in the editor, apply the new trims!
    if (result != null) {
      setState(() {
        _selectedSong['startTrimMs'] = tempLayer.style.startTrimMs;
        _selectedSong['endTrimMs'] = tempLayer.style.endTrimMs;

        // 🔑 FIX: Explicitly update the reference in the list to persist state between selections!
        final idx = _songs.indexOf(_selectedSong);
        if (idx != -1) _songs[idx] = _selectedSong;

      });
      await _playSelectedSong();
      _generatePreview(); // Regenerates cuts based on updated audio
    } else {
      if (_isPlaying) _audioPlayer?.play();
    }
  }



  String _mapVibeToMusicGenre(String rawVibe) {
    final v = rawVibe.toLowerCase();

    // Rich, diverse mood and genre pools
    final foodMoods = ['acoustic indie pop', 'lofi jazz cafe', 'cozy cooking acoustic', 'fresh brunch indie'];
    final natureMoods = ['ambient cinematic', 'acoustic chill', 'dreamy soundtrack', 'peaceful piano'];
    final actionMoods = ['workout bass', 'energetic electronic', 'gym phonk', 'high energy dance'];
    final urbanMoods = ['synthwave electronic', 'late night chill', 'dark cyber phonk', 'lofi hip hop'];
    final travelMoods = ['travel indie folk', 'adventure cinematic pop', 'road trip acoustic guitar', 'uplifting travel soundtrack'];
    final fashionMoods = ['chic deep house', 'aesthetic lofi beats', 'stylish runway electronic', 'minimalist chillhop'];
    final romanceMoods = ['romantic acoustic indie', 'dreamy love song', 'soft cinematic piano', 'tender vocal pop'];
    final partyMoods = ['party dance pop', 'upbeat club house', 'festival electronic', 'feel good indie pop'];
    final cinematicMoods = ['epic cinematic trailer', 'dramatic string score', 'suspenseful ambient', 'cinematic journey'];
    final defaultMoods = ['upbeat acoustic pop', 'indie chill vibes', 'happy pop session', 'feel good acoustic'];

    List<String> selectedPool = defaultMoods;

    if (v.contains('food') || v.contains('coffee') || v.contains('restaurant') || v.contains('dessert') || v.contains('meal') || v.contains('cooking')) {
      selectedPool = foodMoods;
    } else if (v.contains('nature') || v.contains('tree') || v.contains('mountain') || v.contains('water') || v.contains('sky') || v.contains('forest') || v.contains('outdoor')) {
      selectedPool = natureMoods;
    } else if (v.contains('gym') || v.contains('sport') || v.contains('action') || v.contains('fitness') || v.contains('workout') || v.contains('run')) {
      selectedPool = actionMoods;
    } else if (v.contains('travel') || v.contains('trip') || v.contains('adventure') || v.contains('explore') || v.contains('road') || v.contains('flight') || v.contains('vacation')) {
      selectedPool = travelMoods;
    } else if (v.contains('fashion') || v.contains('style') || v.contains('aesthetic') || v.contains('model') || v.contains('clothing') || v.contains('luxury')) {
      selectedPool = fashionMoods;
    } else if (v.contains('love') || v.contains('romance') || v.contains('couple') || v.contains('wedding') || v.contains('date')) {
      selectedPool = romanceMoods;
    } else if (v.contains('party') || v.contains('dance') || v.contains('friend') || v.contains('celebration') || v.contains('fun')) {
      selectedPool = partyMoods;
    } else if (v.contains('night') || v.contains('city') || v.contains('neon') || v.contains('car') || v.contains('street') || v.contains('urban')) {
      selectedPool = urbanMoods;
    } else if (v.contains('epic') || v.contains('dramatic') || v.contains('cinematic') || v.contains('story') || v.contains('film')) {
      selectedPool = cinematicMoods;
    }

    return selectedPool[v.hashCode.abs() % selectedPool.length];
  }


  Future<void> _fetchSongs() async {
    try {
      // 🔑 Map literal media labels to clean music genres/moods
      final musicSearchTerm = _mapVibeToMusicGenre(_vibe);
      final encodedQuery = Uri.encodeComponent(musicSearchTerm);

      final url = 'https://itunes.apple.com/search?term=$encodedQuery&media=music&entity=song&limit=15';
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (mounted) {
          setState(() {
            _songs = data['results'] ?? [];
            if (_songs.isNotEmpty) _selectedSong = _songs.first;
          });
          // 🔑 FIX: Removed 'await'. Initializing a network AudioPlayer takes 1-3 seconds.
          // We let the audio buffer in the background so the visual reel renders instantly!
          if (_selectedSong != null) _playSelectedSong();
        }
      }
    } catch (_) {}
  }



  Future<void> _playSelectedSong() async {
    _audioPlayer?.pause();
    _audioPlayer?.dispose();
    _audioPlayer = null;

    if (_selectedSong != null) {
      final path = _selectedSong['localPath'] ?? _selectedSong['previewUrl'];
      if (path != null) {
        _audioPlayer = path.startsWith('http')
            ? VideoPlayerController.networkUrl(Uri.parse(path))
            : VideoPlayerController.file(File(path));
        await _audioPlayer!.initialize();

        // 🔑 FIX: Seek to user's exact crop starting point safely
        final int startMs = (_selectedSong['startTrimMs'] as num?)?.toInt() ?? 0;
        if (startMs > 0) {
          await _audioPlayer!.seekTo(Duration(milliseconds: startMs));
        }

        // 🔑 FIX: Removed setLooping(true) because native looping ignores our custom startTrimMs!
        if (_isPlaying) _audioPlayer!.play();
      }
    }
  }
/*
  void _startPlayback() {
    _playbackTimer?.cancel();
    _playbackTimer = Timer.periodic(Duration(milliseconds: (1000 / widget.fps).round()), (_) {
      if (!_isPlaying || _previewTemplate == null) return;
      if (mounted) {
        setState(() {
          _previewFrame++;

          if (_previewFrame >= _previewTemplate!.durationInFrames) {
            _previewFrame = 0; // 🔑 FIX: Mini preview loops strictly from 0
            final startMs = _selectedSong?['startTrimMs'] ?? 0;
            _audioPlayer?.seekTo(Duration(milliseconds: startMs));
          } else if (_audioPlayer != null && _selectedSong?['endTrimMs'] != null && _selectedSong!['endTrimMs'] > 0) {
            // 🔑 FIX: Handle custom user audio crops seamlessly looping!
            if (_audioPlayer!.value.position.inMilliseconds >= _selectedSong!['endTrimMs']) {
              _audioPlayer!.seekTo(Duration(milliseconds: _selectedSong!['startTrimMs'] ?? 0));
            }
          }
        });
      }
    });
  }


 */

  void _startPlayback() {
    _playbackTimer?.cancel();
    _playbackTimer = Timer.periodic(Duration(milliseconds: (1000 / widget.fps).round()), (_) {
      if (!_isPlaying || _previewTemplate == null) return;
      if (mounted) {
        setState(() {
          _previewFrame++;
          final int startMs = (_selectedSong?['startTrimMs'] as num?)?.toInt() ?? 0;
          final int endMs = (_selectedSong?['endTrimMs'] as num?)?.toInt() ?? 0;

          if (_previewFrame >= _previewTemplate!.durationInFrames) {
            _previewFrame = 0;
            _audioPlayer?.seekTo(Duration(milliseconds: startMs));
          } else if (_audioPlayer != null) {
            // 🔑 FIX: Safely enforce both custom crop ends AND natural file endings to maintain the crop loop!
            final currentPos = _audioPlayer!.value.position.inMilliseconds;
            final totalDuration = _audioPlayer!.value.duration.inMilliseconds;
            final targetEndMs = (endMs > 0) ? endMs : totalDuration;

            if (currentPos >= targetEndMs - 50 && totalDuration > 0) {
              _audioPlayer!.seekTo(Duration(milliseconds: startMs));
              if (_isPlaying) _audioPlayer!.play();
            }
          }
        });
      }
    });
  }



  // Optional tracking variable for user-defined total duration
  double? _totalGeneratedLengthSec;
  bool _enableTransitions = true;

  void _generatePreview() {
    setState(() => _isLoading = true);

    final List<CompositionLayer> builtLayers = [];
    int currentStart = 0;

    final String uniqueString = _selectedSong != null ? (_selectedSong['previewUrl'] ?? _selectedSong['trackName'] ?? '123') : '123';
    final random = math.Random(uniqueString.hashCode); // Still needed for shuffling transitions

    // 🔑 FIX: Use the actual detected audio beats instead of pseudo-random math!
    final double beatDurationSec = _realBeatDurationSec;

    // First pass: Calculate initial raw durations for each layer
    List<double> rawDurations = [];
    for (int i = 0; i < _resolvedFiles.length; i++) {
      // 🔑 FIX: Determine file type from extension instead of AssetEntity
      final ext = _resolvedFiles[i].path.toLowerCase();
      final isVideo = ext.endsWith('.mp4') || ext.endsWith('.mov') || ext.endsWith('.avi') || ext.endsWith('.mkv');
      double layerDurationSec;

      if (_fixedFrameLengthSec != null && _fixedFrameLengthSec! > 0) {
        layerDurationSec = math.max(0.4, _fixedFrameLengthSec!);
        // 🔑 FIX: Clean boundary check
        if (isVideo && _resolvedDurations[i] > 0 && layerDurationSec > _resolvedDurations[i]) {
          layerDurationSec = _resolvedDurations[i];
        }
      } else {
        double maxAssetSec = isVideo ? _resolvedDurations[i] : 4.0;
        if (maxAssetSec <= 0.1) maxAssetSec = 4.0;

        // 🔑 FIX: Strict musical multipliers (half beat, full beat, 2 beats) for perfect mathematical sync
        List<double> possibleMultipliers = [0.5, 1.0, 2.0];
        List<double> validMultipliers = possibleMultipliers.where((m) {
          final len = beatDurationSec * m;
          return len <= maxAssetSec && len >= 0.4;
        }).toList();

        if (validMultipliers.isEmpty) {
          layerDurationSec = maxAssetSec < 0.4 ? maxAssetSec : math.max(0.4, math.min(beatDurationSec, maxAssetSec));
        } else {
          final double cutBeat = validMultipliers[random.nextInt(validMultipliers.length)];
          layerDurationSec = beatDurationSec * cutBeat;
        }
      }
      rawDurations.add(layerDurationSec);
    }

    double targetTotal = _totalGeneratedLengthSec ?? 0.0;
    double currentRawSum = rawDurations.fold(0.0, (a, b) => a + b);

    if (targetTotal <= 0 && currentRawSum < 10.0) {
      targetTotal = 10.0; // Auto generated reel should atleast be 10 seconds
    }


    if (targetTotal > 0 && currentRawSum > 0) {
      double scaleFactor = targetTotal / currentRawSum;
      for (int i = 0; i < rawDurations.length; i++) {
        rawDurations[i] = math.max(0.4, rawDurations[i] * scaleFactor);
      }
    }




// Second pass: Build composition layers using the finalized durations
    for (int i = 0; i < _resolvedFiles.length; i++) {
      final file = _resolvedFiles[i];
      final ext = file.path.toLowerCase();
      final isVideo = ext.endsWith('.mp4') || ext.endsWith('.mov') || ext.endsWith('.avi') || ext.endsWith('.mkv');
      final kind = isVideo ? LayerKind.video : LayerKind.image;
      final layer = createLayer(kind, builtLayers.length, 1000);

      layer.id = 'reel-asset-$i';
      double layerDurationSec = rawDurations[i];
      final int layerDuration = (layerDurationSec * widget.fps).round();

      layer.content = file.path;
      layer.startFrame = currentStart;
      layer.durationInFrames = layerDuration;
      layer.style.width = 98.0;
      layer.style.height = 98.0;
      layer.style.x = 1.0;
      layer.style.y = 1.0;

      // 🔑 FIX: Simplified, professional transition pools. Removed jarring/cringe animations.
      final lowerVibe = _vibe.toLowerCase();

      final introPool = (lowerVibe.contains('dance') || lowerVibe.contains('workout'))
          ? ['Fade In', 'Fade In', 'Slide In (Left)', 'Fade In', 'Fade In', 'Slide In (Right)', 'Fade In', 'Fade In'] // Clean dynamic movement, no chaotic glitching
          : (lowerVibe.contains('chill') || lowerVibe.contains('nature'))
          ? ['Fade In'] // Buttery smooth fades for relaxed content
          : ['Fade In', 'Fade In', 'Slide In (Left)', 'Fade In', 'Fade In']; // Standard, elegant defaults

      final outroPool = (lowerVibe.contains('dance') || lowerVibe.contains('workout'))
          ? ['Fade Out', 'Fade Out', 'Slide Out (Right)', 'Fade Out', 'Fade Out', 'Slide Out (Left)', 'Fade Out', 'Fade Out']
          : (lowerVibe.contains('chill') || lowerVibe.contains('nature'))
          ? ['Fade Out']
          : ['Fade Out', 'Fade Out', 'Slide Out (Right)', 'Fade Out', 'Fade Out'];

      // Assign a unique transition pair to this specific clip index
      if (_enableTransitions) {
        layer.introAnimation = introPool[i % introPool.length];
        layer.outroAnimation = outroPool[i % outroPool.length];
        layer.introDurationSeconds = 0.15;
        layer.outroDurationSeconds = 0.15;
      } else {
        layer.introAnimation = 'None';
        layer.outroAnimation = 'None';
        layer.introDurationSeconds = 0.0;
        layer.outroDurationSeconds = 0.0;
      }
      applyLayerTransitions(layer, widget.fps); // 🔑 Generates keyframes automatically


      if (isVideo) {
        layer.style.isMuted = true;
        layer.style.endTrimMs = (layerDurationSec * 1000).round();
      }

      builtLayers.add(layer);
      currentStart += layerDuration;
    }



    final template = CompositionTemplate(
      id: 'preview-${DateTime.now().millisecondsSinceEpoch}',
      title: 'Reel Preview',
      description: '',
      aspectRatio: '9:16',
      width: widget.stageWidth,
      height: widget.stageHeight,
      fps: widget.fps,
      durationInFrames: currentStart,
      durationSeconds: currentStart / widget.fps,
      palette: const ['#070B16', '#8B5CF6', '#06B6D4'],
      layers: builtLayers,
    );

    if (mounted) {
      setState(() {
        _previewTemplate = template;
        _isLoading = false;
        _previewFrame = 0;
      });
    }
  }



  void _togglePlayback() {
    setState(() {
      _isPlaying = !_isPlaying;
      if (_isPlaying) {
        _audioPlayer?.play();
      } else {
        _audioPlayer?.pause();
      }
    });
  }




  Future<void> _showVideoSettings() async {
    final lengthCtrl = TextEditingController(text: _fixedFrameLengthSec?.toStringAsFixed(2) ?? 'Auto (Beat synced)');
    final totalLenCtrl = TextEditingController(text: _totalGeneratedLengthSec?.toStringAsFixed(2) ?? (_previewTemplate?.durationSeconds.toStringAsFixed(2) ?? '0.00'));

    bool tempEnableTransitions = _enableTransitions;

    bool? proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: Text('Video Settings', style: TextStyle(color: AppColors.text, fontSize: 18, fontWeight: FontWeight.bold)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: lengthCtrl,
                  decoration: const InputDecoration(labelText: 'Set Fixed Frame Length (s)', hintText: 'Auto (Beat synced)'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                ),
                const SizedBox(height: Gap.md),
                TextFormField(
                  controller: totalLenCtrl,
                  decoration: const InputDecoration(labelText: 'Set Total Length (s)', hintText: 'Custom total duration'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                ),
                const SizedBox(height: Gap.md),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Transform.scale(
                    scale: 0.8,
                    child: Switch(
                      value: tempEnableTransitions,
                      onChanged: (val) => setDialogState(() => tempEnableTransitions = val),
                    ),
                  ),
                  title: Text('Transition Animations', style: TextStyle(color: AppColors.textMuted, fontSize: 15)),
                  onTap: () => setDialogState(() => tempEnableTransitions = !tempEnableTransitions),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel', style: TextStyle(color: AppColors.textMuted))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
              onPressed: () {
                _enableTransitions = tempEnableTransitions;
                final parsedFixed = double.tryParse(lengthCtrl.text);
                if (parsedFixed != null && parsedFixed > 0) {
                  _fixedFrameLengthSec = parsedFixed;
                  _totalGeneratedLengthSec = null;
                } else {
                  _fixedFrameLengthSec = null;
                  _totalGeneratedLengthSec = double.tryParse(totalLenCtrl.text);
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Apply', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );

    if (proceed == true) {
      _generatePreview();
    }
  }

  Future<void> _showCreateNewVideoDialog() async {
    final startCtrl = TextEditingController(text: _startTimeSec.toStringAsFixed(2));

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
        title: Text('Create New Video?', style: TextStyle(color: AppColors.text, fontSize: 18, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: startCtrl,
              decoration: const InputDecoration(labelText: 'Insert at (s)'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: TextStyle(color: AppColors.text),
            ),
            const SizedBox(height: Gap.md),
            Row(
              children: [
                GestureDetector(
                  onTap: () => startCtrl.text = '0.00',
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(Radii.pill)),
                    child: Text('Start', style: TextStyle(color: AppColors.text, fontSize: 11)),
                  ),
                ),
                const SizedBox(width: Gap.sm),
                GestureDetector(
                  onTap: () => startCtrl.text = widget.parentDurationSeconds.toStringAsFixed(2),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(Radii.pill)),
                    child: Text('End', style: TextStyle(color: AppColors.text, fontSize: 11)),
                  ),
                ),
              ],
            ),
          ],
        ),
        // 🔑 Removed Cancel button. With only 2 buttons, Flutter natively puts them on the same line.
        actions: [
          TextButton(
            onPressed: () {
              _startTimeSec = double.tryParse(startCtrl.text) ?? 0.0;
              Navigator.pop(ctx, 'insert');
            },
            child: Text('Insert', style: TextStyle(color: AppColors.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: () {
              // 🔑 Now honoring the Insert At value for Create
              _startTimeSec = double.tryParse(startCtrl.text) ?? 0.0;
              Navigator.pop(ctx, 'create');
            },
            child: const Text('Create', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (result == 'insert' || result == 'create') {
      await _confirmReel(result!);
    }
  }

  Future<void> _confirmReel(String action) async {
    setState(() {
      _isLoading = true;
      _loadingStatus = "Finalizing audio track...";
    });

    final List<CompositionLayer> finalLayers = List.from(_previewTemplate?.layers ?? []);
    final int offsetFrames = (_startTimeSec * widget.fps).round();
    final String uniqueBatchId = DateTime.now().millisecondsSinceEpoch.toString();

    for (var layer in finalLayers) {
      layer.startFrame += offsetFrames;
      layer.id = '${layer.id}-$uniqueBatchId';
    }

    if (_selectedSong != null && finalLayers.isNotEmpty) {
      int maxEndFrame = 0;
      for (var l in finalLayers) {
        if (l.startFrame + l.durationInFrames > maxEndFrame) maxEndFrame = l.startFrame + l.durationInFrames;
      }

      final audioLayer = createLayer(LayerKind.audio, finalLayers.length, maxEndFrame);
      audioLayer.id = 'reel-audio-$uniqueBatchId';

      String finalAudioPath = _selectedSong['localPath'] ?? _selectedSong['previewUrl'];

      if (finalAudioPath.startsWith('http')) {
        try {
          final directory = await getAppMediaDirectory();
          final urlHash = base64Url.encode(utf8.encode(finalAudioPath)).replaceAll('=', '');
          final targetFile = File('${directory.path}/media_$urlHash.mp3');

          if (!await targetFile.exists()) {
            final response = await http.get(Uri.parse(finalAudioPath));
            if (response.statusCode == 200) await targetFile.writeAsBytes(response.bodyBytes);
          }
          finalAudioPath = targetFile.path;
        } catch (e) {
          debugPrint("Failed to download reel audio: $e");
        }
      }

      audioLayer.content = finalAudioPath;
      audioLayer.sourceUrl = _selectedSong['previewUrl'];
      audioLayer.mediaOrigin = 'stock';
      audioLayer.name = _selectedSong['trackName'] ?? 'Reel Audio';
      audioLayer.startFrame = offsetFrames;
      audioLayer.durationInFrames = maxEndFrame - offsetFrames;
      audioLayer.style.startTrimMs = _selectedSong['startTrimMs'] ?? 0;
      audioLayer.style.endTrimMs = _selectedSong['endTrimMs'] ?? 0;

      finalLayers.add(audioLayer);
    }

    if (mounted) Navigator.pop(context, {
      'action': action,
      'layers': finalLayers,
    });
  }







  Future<void> _searchCustomAudio() async {
    final result = await Navigator.push(context, MaterialPageRoute(
        builder: (context) => Scaffold(
            backgroundColor: AppColors.surface,
            body: SafeArea(child: MediaPickerDialog(layerKind: LayerKind.audio, initialOrigin: 'stock'))
        )
    ));
    if (result != null && result is Map) {
      final customSong = {
        'trackName': result['query'].toString().isNotEmpty ? result['query'] : 'Custom Audio',
        'artistName': 'Imported from Search',
        'previewUrl': result['path'],
        'trackId': result['path'].hashCode,
      };
      setState(() {
        _songs.insert(0, customSong);
        _selectedSong = customSong;
        _fixedFrameLengthSec = null; // 🔑 FIX: Reset fixed length to re-enable beat sync
        // 🔑 FIX: Show loading overlay while audio buffers
        _isLoading = true;
        _loadingStatus = "Loading custom audio...";
      });

      // 🔑 FIX: Smoothly scroll back to the top so the new song is perfectly in view
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_songsScrollController.hasClients) {
          _songsScrollController.animateTo(0.0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
        }
      });


      await _playSelectedSong();
      _generatePreview(); // Regenerate cuts synced to the new song's hash
    }
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text("Reel Preview", style: TextStyle(color: AppColors.text, fontSize: 20)),
        leading: IconButton(
          icon: Icon(Icons.close, color: AppColors.text),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.check, color: AppColors.text),
            onPressed: _isLoading ? null : _showCreateNewVideoDialog,
          ),
        ],
      ),
      body: Column(
        children: [
          const SizedBox(height: Gap.sm),


          // Visual Preview Stage
          Expanded(
            flex: _isAudioExpanded ? 3 : 8,
            child: Stack(
              children: [
                // 🔑 FIX: Preview takes up the absolute maximum space available in the Stack
                Positioned.fill(
                  child: ClipRect(
                    child: Container(
                      width: double.infinity,
                      height: double.infinity,
                      color: AppColors.background,
                      child: _previewTemplate != null
                          ? CompositionPreview(
                        renderKey: _renderBoundaryKey,
                        currentFrame: _previewFrame,
                        template: _previewTemplate!,
                        isMiniPreview: true,
                        onSelectLayer: (_) {},
                        selectedLayerId: null,
                        onEditingChange: (_, __) {},
                        onEditStart: () {},
                        isPlaying: _isPlaying,
                        parentIsEditing: false,
                        onAddLayerPress: () {},
                        onRenderPress: () {},
                        onTogglePlayback: _togglePlayback,
                        isTimelineVisible: false,
                        onToggleTimeline: () {},
                        onUndoPress: () {},
                        onRedoPress: () {},
                        canUndo: false,
                        canRedo: false,
                        onEditEnd: () {},
                        currentCode: '',
                        mediaRefreshKey: _mediaRefreshKey,
                        onScrubFrame: (f) {
                          setState(() => _previewFrame = f);
                          if (_selectedSong != null) {
                            final int startMs = _selectedSong['startTrimMs'] ?? 0;
                            _audioPlayer?.seekTo(Duration(milliseconds: startMs + ((f / widget.fps) * 1000).toInt()));
                          }
                        },
                        onDeleteLayer: (_) {},
                      )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ),

                // 🔑 FIX: Edit button layered directly on top of the preview at bottom right
                if (!_isLoading)
                  Positioned(
                    right: 10,
                    bottom: 10,
                    child: SizedBox(
                      width: 36,
                      height: 36,
                      child: FloatingActionButton(
                        elevation: 4, // Slight shadow to ensure it stands out against video content
                        backgroundColor: AppColors.surfaceSoft,
                        shape: const CircleBorder(),
                        child: Icon(Icons.tune, color: AppColors.text, size: 22),
                        onPressed: _showVideoSettings,
                      ),
                    ),
                  ),

                // 🔑 FIX: Render the beautiful loading overlay
                if (_isLoading)
                  Positioned.fill(
                    child: Container(
                      color: AppColors.background,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(color: AppColors.primary),
                            const SizedBox(height: Gap.lg),
                            Text(
                                _loadingStatus,
                                style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w400, letterSpacing: 1.0)
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),


          const SizedBox(height: Gap.md),



          // Audio Selection Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: Gap.sm, vertical: Gap.xs),
            color: AppColors.surface,
            child: Row(
              children: [
                SizedBox(
                    width: 34, height: 34,
                    child: Container(
                        decoration: BoxDecoration(
                            color: _isAudioExpanded ? Colors.transparent : AppColors.primary.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                            border: Border.all(
                                color: _isAudioExpanded ? AppColors.text.withValues(alpha: 0.3) : AppColors.primary.withValues(alpha: 0.1),
                                width: 0.5
                            )
                        ),
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          icon: Icon(
                              _isAudioExpanded ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up,
                              color: AppColors.text,
                              size: 24
                          ),
                          onPressed: () {
                            setState(() {
                              _isAudioExpanded = !_isAudioExpanded;
                            });
                          },
                        )
                    )
                ),
                const SizedBox(width: Gap.sm),
                const Expanded(child: Text('Suggested Songs', style: TextStyle(fontWeight: FontWeight.bold))),
                IconButton(
                  icon: Icon(Icons.search, color: AppColors.primary),
                  onPressed: _searchCustomAudio,
                  tooltip: 'Search iTunes',
                ),
              ],
            ),
          ),


          // Audio Track List (Grid View)
          Expanded(
            flex: _isAudioExpanded ? 8 : 3,
            child: Container(
              color: AppColors.surface,
              child: _songs.isEmpty && !_isLoading
                  ? Center(child: Text('No songs found for this vibe.', style: TextStyle(color: AppColors.textMuted)))
                  : GridView.builder(
                controller: _songsScrollController,
                padding: const EdgeInsets.all(Gap.md),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3, // 🔑 3 Columns
                  crossAxisSpacing: Gap.sm,
                  mainAxisSpacing: Gap.sm,
                  childAspectRatio: 1.0, // Perfectly square items
                ),
                itemCount: _songs.length,
                itemBuilder: (context, index) {
                  final song = _songs[index];
                  final isSelected = _selectedSong == song;

                  return InkWell(
                    borderRadius: BorderRadius.circular(Radii.sm),
                    onTap: () async {
                      setState(() {
                        _selectedSong = song;
                        _fixedFrameLengthSec = null;
                        _isLoading = true;
                        _loadingStatus = "Analyzing audio beats...";
                      });
                      await _detectBpmAndSync(song['localPath'] ?? song['previewUrl']);
                      await _playSelectedSong();
                      _generatePreview();
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSoft,
                        borderRadius: BorderRadius.circular(Radii.sm),
                        border: Border.all(color: isSelected ? AppColors.primary : Colors.transparent, width: 2),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(Radii.sm - 2), // Minus 2 accommodates the border stroke
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // 1. Artwork Image Layer
                            if (song['artworkUrl100'] != null)
                              Image.network(song['artworkUrl100'], fit: BoxFit.cover)
                            else
                              Center(child: Icon(Icons.music_note, color: AppColors.text.withValues(alpha: 0.54), size: 32)),

                            // 2. Name Bar Layer (~25% height on top of image)
                            Align(
                              alignment: Alignment.bottomCenter,
                              child: FractionallySizedBox(
                                heightFactor: 0.25,
                                widthFactor: 1.0,
                                child: Container(
                                  color: Colors.black.withValues(alpha: 0.75),
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  child: Text(
                                    song['trackName'] ?? 'Unknown',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ),
                            ),

                            // 3. Selection & Edit Icons Layer (Top Corners)
                            if (isSelected)
                              Positioned(
                                top: 4, left: 4, right: 4,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    GestureDetector(
                                      onTap: _editSelectedAudio,
                                      child: Container(
                                        padding: const EdgeInsets.all(4),
                                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), shape: BoxShape.circle),
                                        child: const Icon(Icons.edit, color: Colors.white, size: 14),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(color: AppColors.success, shape: BoxShape.circle),
                                      child: const Icon(Icons.check, color: Colors.white, size: 14),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }



  @override
  void dispose() {
    _songsScrollController.dispose(); // 🔑 ADD THIS
    _playbackTimer?.cancel();
    _audioPlayer?.dispose();
    super.dispose();
  }


}





class RemixMediaScreen extends StatefulWidget {
  final CompositionTemplate template;
  final int currentFrame;

  const RemixMediaScreen({
    required this.template,
    required this.currentFrame,
    super.key,
  });

  @override
  State<RemixMediaScreen> createState() => _RemixMediaScreenState();
}

class _RemixMediaScreenState extends State<RemixMediaScreen> with PauseWhenCovered {
  @override
  void pauseWhenCovered() {
    if (_isPlaying) _togglePlayback();
  }

  bool _isLoading = false;
  String _loadingStatus = "";
  late CompositionTemplate _previewTemplate;

  final GlobalKey _renderBoundaryKey = GlobalKey();
  int _mediaRefreshKey = 0;
  int _previewFrame = 0;
  Timer? _playbackTimer;
  bool _isPlaying = true;
  bool _isMediaExpanded = false; // 🔑 NEW: Controls screen proportions

  @override
  void initState() {
    super.initState();
    _previewTemplate = widget.template.clone();
    _previewFrame = widget.currentFrame;
    _startPlayback();
  }

  void _startPlayback() {
    _playbackTimer?.cancel();
    _playbackTimer = Timer.periodic(Duration(milliseconds: (1000 / _previewTemplate.fps).round()), (_) {
      if (!_isPlaying) return;
      if (mounted) {
        setState(() {
          _previewFrame++;
          if (_previewFrame >= _previewTemplate.durationInFrames) {
            _previewFrame = 0;
          }
        });
      }
    });
  }

  void _togglePlayback() {
    setState(() => _isPlaying = !_isPlaying);
  }

  // 🔑 Multi-upload AI Vibe Matching Algorithm
  Future<void> _pickMultiMedia() async {
    // 🔑 FIX 1: Drop keyboard focus and let UI settle before launching picker
    FocusScope.of(context).unfocus();
    await Future.delayed(const Duration(milliseconds: 150));

    final ThemeData customTheme = AssetPicker.themeData(AppColors.primary, light: !AppColors.isDark).copyWith(scaffoldBackgroundColor: AppColors.background, appBarTheme: AppBarTheme(backgroundColor: AppColors.surface, iconTheme: IconThemeData(color: AppColors.text), elevation: 0), bottomAppBarTheme: BottomAppBarThemeData(color: AppColors.surface), canvasColor: AppColors.surface);
    
    final List<AssetEntity>? result = await AssetPicker.pickAssets(
      context, 
      useRootNavigator: true, // 🔑 FIX 2: Force picker to the root navigator
      pickerConfig: AssetPickerConfig(requestType: RequestType.common, maxAssets: 50, pickerTheme: customTheme)
    );
    
    if (result == null || result.isEmpty) return;

    setState(() {
      _isLoading = true;
      _loadingStatus = "Matching vibes and replacing media...";
    });

    try {
      final mediaLayers = _previewTemplate.layers.where((l) => l.kind == LayerKind.image || l.kind == LayerKind.video).toList();

      List<File> videos = [];
      List<File> images = [];
      for (var asset in result) {
        final f = await asset.file;
        if (f == null) continue;
        if (asset.type == AssetType.video) videos.add(f);
        else images.add(f);
      }
      
      // 🔑 Removed aggressive file cache clearing.
      // 🔑 Replace media layers dynamically. Best fit: videos to videos, images to images.
      for (var layer in mediaLayers) {
        bool replaced = false;
        if (layer.kind == LayerKind.video && videos.isNotEmpty) {
          layer.content = videos.removeAt(0).path;
          replaced = true;
        } else if (layer.kind == LayerKind.image && images.isNotEmpty) {
          layer.content = images.removeAt(0).path;
          replaced = true;
        } else if (videos.isNotEmpty) {
          layer.content = videos.removeAt(0).path;
          layer.kind = LayerKind.video;
          replaced = true;
        } else if (images.isNotEmpty) {
          layer.content = images.removeAt(0).path;
          layer.kind = LayerKind.image;
          replaced = true;
        }

        if (replaced && layer.kind == LayerKind.video) {
          final controller = VideoPlayerController.file(File(layer.content));
          try {
            await controller.initialize();
            layer.style.endTrimMs = controller.value.duration.inMilliseconds;
          } catch (_) {} finally {
            controller.dispose();
          }
        }
      }
    } finally {
      setState(() {
        _isLoading = false;
        _mediaRefreshKey++;
      });
    }
  }

  Future<void> _replaceSingleLayer(CompositionLayer layer) async {
    FocusScope.of(context).unfocus();
    await Future.delayed(const Duration(milliseconds: 150));
    final ThemeData customTheme = AssetPicker.themeData(AppColors.primary, light: !AppColors.isDark).copyWith(scaffoldBackgroundColor: AppColors.background, appBarTheme: AppBarTheme(backgroundColor: AppColors.surface, iconTheme: IconThemeData(color: AppColors.text), elevation: 0), bottomAppBarTheme: BottomAppBarThemeData(color: AppColors.surface), canvasColor: AppColors.surface);

    final List<AssetEntity>? result = await AssetPicker.pickAssets(
        context,
        useRootNavigator: true,
        pickerConfig: AssetPickerConfig(
            requestType: layer.kind == LayerKind.video ? RequestType.video : RequestType.image,
            maxAssets: 1,
            pickerTheme: customTheme
        )
    );

    if (result == null || result.isEmpty) return;

    final f = await result.first.file;
    if (f != null) {
      setState(() {
        layer.content = f.path;
        _mediaRefreshKey++;
      });
      if (layer.kind == LayerKind.video) {
        final controller = VideoPlayerController.file(f);
        try {
          await controller.initialize();
          setState(() => layer.style.endTrimMs = controller.value.duration.inMilliseconds);
        } catch (_) {} finally {
          controller.dispose();
        }
      }
    }
  }
  
  
  Future<void> _editSingleLayer(CompositionLayer layer) async {
    final result = await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => MediaPreviewEditor(layer: layer, onSave: (_) {}))
    );
    if (result != null) setState(() => _mediaRefreshKey++);
  }

  @override
  void dispose() {
    _playbackTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 🔑 Only display image and video layers in the replacement grid
    final mediaLayers = _previewTemplate.layers.where((l) => l.kind == LayerKind.image || l.kind == LayerKind.video).toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text("Replace Media", style: TextStyle(color: AppColors.text, fontSize: 20)),
        leading: IconButton(
          icon: Icon(Icons.close, color: AppColors.text),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.check, color: AppColors.text),
            onPressed: _isLoading ? null : () => Navigator.pop(context, _previewTemplate),
          ),
        ],
      ),
      body: Column(
        children: [
          const SizedBox(height: Gap.sm),





          // Preview Stage
          Expanded(
            flex: _isMediaExpanded ? 3 : 8, // 🔑 Dynamic Flex
            child: Stack(
              children: [
                Positioned.fill(
                  child: ClipRect(
                    child: Container(
                      width: double.infinity, height: double.infinity, color: AppColors.background,
                      child: CompositionPreview(
                        renderKey: _renderBoundaryKey, currentFrame: _previewFrame, template: _previewTemplate,
                        isMiniPreview: true, onSelectLayer: (_) {}, selectedLayerId: null,
                        onEditingChange: (_, __) {}, onEditStart: () {}, isPlaying: _isPlaying, parentIsEditing: false,
                        onAddLayerPress: () {}, onRenderPress: () {}, onTogglePlayback: _togglePlayback, isTimelineVisible: false,
                        onToggleTimeline: () {}, onUndoPress: () {}, onRedoPress: () {}, canUndo: false, canRedo: false,
                        onEditEnd: () {}, currentCode: '', mediaRefreshKey: _mediaRefreshKey,
                        onScrubFrame: (f) => setState(() => _previewFrame = f), onDeleteLayer: (_) {},
                      ),
                    ),
                  ),
                ),
                if (_isLoading)
                  Positioned.fill(
                    child: Container(
                      color: AppColors.background,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(color: AppColors.primary),
                            const SizedBox(height: Gap.lg),
                            Text(_loadingStatus, style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w400, letterSpacing: 1.0)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          const SizedBox(height: Gap.md),

          // Choose Media Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: Gap.sm, vertical: Gap.xs),
            color: AppColors.surface,
            child: Row(
              children: [
                // 🔑 Added the collapsing arrow exactly like the audio screen
                SizedBox(
                    width: 34, height: 34,
                    child: Container(
                        decoration: BoxDecoration(
                            color: _isMediaExpanded ? Colors.transparent : AppColors.primary.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                            border: Border.all(color: _isMediaExpanded ? AppColors.text.withValues(alpha: 0.3) : AppColors.primary.withValues(alpha: 0.1), width: 0.5)
                        ),
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          icon: Icon(_isMediaExpanded ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up, color: AppColors.text, size: 24),
                          onPressed: () => setState(() => _isMediaExpanded = !_isMediaExpanded),
                        )
                    )
                ),
                const SizedBox(width: Gap.sm),
                const Expanded(child: Text('Choose Media', style: TextStyle(fontWeight: FontWeight.bold))),
                IconButton(
                  // 🔑 Uses the special folder with a magic star to signify AI-assisted vibe matching
                  icon: Icon(Icons.folder_special, color: AppColors.primary),
                  onPressed: _pickMultiMedia,
                  tooltip: 'Auto-Match AI Media',
                ),
              ],
            ),
          ),

          // Media Replacement Grid
          Expanded(
            flex: _isMediaExpanded ? 8 : 3, // 🔑 Dynamic Flex
            child: Container(
              color: AppColors.surface,
              child: mediaLayers.isEmpty && !_isLoading
                  ? Center(child: Text('No images or videos found to replace.', style: TextStyle(color: AppColors.textMuted)))
                  : GridView.builder(
                padding: const EdgeInsets.all(Gap.md),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3, crossAxisSpacing: Gap.sm, mainAxisSpacing: Gap.sm, childAspectRatio: 1.0,
                ),
                itemCount: mediaLayers.length,
                itemBuilder: (context, index) {
                  final layer = mediaLayers[index];
                  final isPlayingNow = _previewFrame >= layer.startFrame && _previewFrame < (layer.startFrame + layer.durationInFrames);

                  return InkWell(
                    borderRadius: BorderRadius.circular(Radii.sm),
                    onTap: () => _replaceSingleLayer(layer),
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSoft,
                        borderRadius: BorderRadius.circular(Radii.sm),
                        border: Border.all(color: isPlayingNow ? AppColors.primary : Colors.transparent, width: 2),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(Radii.sm - 2),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // 1. Media Thumbnail (Restored actual previews)
                            layer.content.isNotEmpty
                                ? (layer.content.startsWith('http')
                                ? Image.network(layer.content, fit: BoxFit.cover, errorBuilder: (_,__,___) => const Icon(Icons.broken_image))
                                : MediaThumbnail(file: File(layer.content)))
                                : Center(child: Icon(Icons.broken_image, color: AppColors.text.withValues(alpha: 0.54), size: 32)),

                            // 2. Name Bar Layer
                            Align(
                              alignment: Alignment.bottomCenter,
                              child: FractionallySizedBox(
                                heightFactor: 0.25, widthFactor: 1.0,
                                child: Container(
                                  color: Colors.black.withValues(alpha: 0.75),
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  child: Text(
                                    layer.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold), textAlign: TextAlign.center,
                                  ),
                                ),
                              ),
                            ),

                            // 3. Selection Indicator
                            if (isPlayingNow)
                              Positioned(
                                top: 4, left: 4,
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(color: AppColors.success, shape: BoxShape.circle),
                                  child: const Icon(Icons.check, color: Colors.white, size: 14),
                                ),
                              ),

                            // 4. Editor Actions
                            Positioned(
                              top: 4, right: 4,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Only the Edit (Pencil) icon button remains
                                  GestureDetector(
                                    onTap: () => _editSingleLayer(layer),
                                    child: Container(
                                        padding: const EdgeInsets.all(4),
                                        decoration: BoxDecoration(
                                            color: Colors.black.withValues(alpha: 0.6),
                                            shape: BoxShape.circle
                                        ),
                                        child: const Icon(Icons.edit, color: Colors.white, size: 14)
                                    ),
                                  ),
                                ],
                              ),

                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          
          
          
          
          
        ],
      ),
    );
  }
}






class PreviewLayer extends StatefulWidget {
  const PreviewLayer({required this.template, required this.codeGenerator, required this.layer, required this.stageHeight, required this.stageWidth, required this.state, required this.selected, required this.zIndex, required this.onTap, required this.currentFrame, required this.fps, required this.onEditingChange, required this.onEditStart, required this.isPlaying, required this.parentIsEditing, required this.currentCode, super.key});
  final CompositionLayer layer; final double stageHeight, stageWidth; final FrameState state; final bool selected; final int zIndex; final VoidCallback onTap; final int currentFrame, fps; final bool isPlaying; final void Function(bool isEditing, String layerId) onEditingChange; final bool parentIsEditing; final VoidCallback onEditStart; final CompositionTemplate template; final String Function(CompositionTemplate) codeGenerator; final String currentCode;

  @override
  State<PreviewLayer> createState() => _PreviewLayerState();
}

class _PreviewLayerState extends State<PreviewLayer> {
  VideoPlayerController? _controller;
  GifController? _stickerController;
  bool _isInitialized = false;
  bool _isPlayerMounted = false; // 🔑 NEW
  double _initialScale = 1.0;
  double _initialRotation = 0.0;
  bool _isEditing = false;
  double _rawX = 0.0;
  double _rawY = 0.0;
  String _cachedContent = '';
  double? _imageWidth;
  double? _imageHeight;
  String? _autocapSource; // Perf: content string the cached autocap config was decoded from
  Map<String, dynamic> _autocapConfig = const {};

  @override
  void initState() {
    super.initState();
    if (widget.layer.kind == LayerKind.sticker) {
      _stickerController = GifController();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (widget.isPlaying && mounted) _stickerController?.play();
      });
    }
    _cachedContent = widget.layer.content;
    _managePlayerLifecycle(); // 🔑 Replaced _initializeMedia()
  }

  // 🔑 NEW: Resource Manager
  void _managePlayerLifecycle() {
    // Images and graphics don't hit hardware limits, initialize them normally
    if (widget.layer.kind != LayerKind.video && widget.layer.kind != LayerKind.audio) {
      if (!_isInitialized) _initializeMedia(shouldSnapAspect: false);
      return;
    }

    // Calculate proximity to the current playhead
    final int framesUntilVisible = widget.layer.startFrame - widget.currentFrame;
    final int framesSincePassed = widget.currentFrame - (widget.layer.startFrame + widget.layer.durationInFrames);

    // Load if visible, OR approaching within 2 seconds (60 frames), OR just passed (buffer 15 frames)
    final bool shouldBeMounted = widget.state.isVisible ||
        (framesUntilVisible > 0 && framesUntilVisible <= 60) ||
        (framesSincePassed > 0 && framesSincePassed <= 15);

    if (shouldBeMounted && !_isPlayerMounted) {
      _isPlayerMounted = true;
      _initializeMedia(shouldSnapAspect: false);
    } else if (!shouldBeMounted && _isPlayerMounted) {
      // 🔑 CRITICAL: Free the hardware decoder memory when off-screen!
      _isPlayerMounted = false;
      _controller?.dispose();
      _controller = null;
      _isInitialized = false;
    }
  }

  @override
  void didUpdateWidget(PreviewLayer oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.parentIsEditing && !widget.parentIsEditing && _isEditing) _isEditing = false;
    if (oldWidget.selected && !widget.selected && _isEditing) _isEditing = false;

    if (oldWidget.layer.id != widget.layer.id || _cachedContent != widget.layer.content || oldWidget.layer.kind != widget.layer.kind) {
      if (widget.layer.kind == LayerKind.sticker) {
        _stickerController = GifController();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (widget.isPlaying && mounted) _stickerController?.play();
        });
      }

      _cachedContent = widget.layer.content;
      _isPlayerMounted = false; // 🔑 Reset mount state
      _managePlayerLifecycle();
      return;
    }

    if (widget.layer.kind == LayerKind.sticker && _stickerController != null) {
      final isNowVisible = widget.state.isVisible && widget.currentFrame >= widget.layer.startFrame;
      if (widget.isPlaying && isNowVisible) {
        try { _stickerController!.play(); } catch (_) {}
      } else {
        try { _stickerController!.pause(); } catch (_) {}
      }

      if (oldWidget.currentFrame != widget.currentFrame) {
        bool isJump = (widget.currentFrame - oldWidget.currentFrame).abs() > 2;
        bool isStart = widget.currentFrame == widget.layer.startFrame || widget.currentFrame == 0;
        if (isJump || isStart || !isNowVisible) {
          try { _stickerController!.seek(0); } catch (_) {}
        }
      }
    }

    _managePlayerLifecycle(); // 🔑 Always check lifecycle on frame ticks

    if (!_isInitialized || _controller == null) return; // 🔑 Skip sync if currently unmounted

    if (_controller != null) {
      final effectiveVolume = widget.layer.style.isMuted ? 0.0 : widget.layer.style.volume.clamp(0, 1).toDouble();
      // Perf: skip the per-frame platform-channel call when the volume is already set.
      if (_controller!.value.volume != effectiveVolume) _controller!.setVolume(effectiveVolume);
    }

    if (oldWidget.layer.style.minCrop != widget.layer.style.minCrop || oldWidget.layer.style.maxCrop != widget.layer.style.maxCrop) {
      if (_controller != null) _adjustLayerToMediaAspect(_controller!.value.size.width, _controller!.value.size.height);
    }

    final playStateChanged = oldWidget.isPlaying != widget.isPlaying;
    final visibilityChanged = oldWidget.state.isVisible != widget.state.isVisible;
    final trimChanged = oldWidget.layer.style.startTrimMs != widget.layer.style.startTrimMs || oldWidget.layer.style.endTrimMs != widget.layer.style.endTrimMs;
    final frameChanged = oldWidget.currentFrame != widget.currentFrame;

    if (playStateChanged || visibilityChanged || trimChanged) {
      _syncToCurrentFrame();
    } else if (!widget.isPlaying && frameChanged) {
      _syncToCurrentFrame();
    } else if (widget.isPlaying && frameChanged) {
      final frameDelta = (widget.currentFrame - oldWidget.currentFrame).abs();
      if (frameDelta > 2) _syncToCurrentFrame();
    }
  }


  void _adjustLayerToMediaAspect(double mediaWidth, double mediaHeight) {
    if (mediaWidth <= 0 || mediaHeight <= 0) return;
    final cropW = (widget.layer.style.maxCrop.dx - widget.layer.style.minCrop.dx).clamp(0.001, 1.0);
    final cropH = (widget.layer.style.maxCrop.dy - widget.layer.style.minCrop.dy).clamp(0.001, 1.0);
    final cropAspect = (cropW * mediaWidth) / (cropH * mediaHeight);

    setState(() {
      final layerWidthPx = (widget.layer.style.width / 100) * widget.stageWidth;
      widget.layer.style.height = ((layerWidthPx / cropAspect) / widget.stageHeight) * 100;
    });
  }

  void _handleScaleStart(ScaleStartDetails details) {
    widget.onEditStart();
    _initialScale = widget.layer.style.scale;
    _initialRotation = widget.layer.style.rotation;
    _rawX = widget.layer.style.x; // 🔑 Grab initial positions
    _rawY = widget.layer.style.y;
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    setState(() {
      widget.layer.style.scale = _initialScale * details.scale;
      
      // 🧲 Magnetic Rotation Snapping (0, 90, 180, etc.)
      double rawRot = _initialRotation + (details.rotation * 180 / math.pi);
      double finalRot = rawRot;
      for (double target in [0.0, 90.0, 180.0, 270.0, 360.0, -90.0, -180.0, -270.0, -360.0]) {
        if ((rawRot - target).abs() < 5.0) {
          finalRot = target;
          break;
        }
      }
      widget.layer.style.rotation = finalRot;

      // Accumulate raw drag changes independently to prevent getting "stuck"
      _rawX += (details.focalPointDelta.dx / widget.stageWidth) * 100;
      _rawY += (details.focalPointDelta.dy / widget.stageHeight) * 100;

      double finalX = _rawX;
      double finalY = _rawY;

      const snapThreshold = 3.5; // Snap if within 3.5% of the target
      final centerX = 50.0 - (widget.layer.style.width / 2);
      final centerY = 50.0 - (widget.layer.style.height / 2);
      final rightX = 100.0 - widget.layer.style.width;
      final bottomY = 100.0 - widget.layer.style.height;

      // 🧲 Magnetic Snap X (Left, Center, Right)
      if ((_rawX - centerX).abs() < snapThreshold) finalX = centerX;
      else if ((_rawX - 0.0).abs() < snapThreshold) finalX = 0.0;
      else if ((_rawX - rightX).abs() < snapThreshold) finalX = rightX;

      // 🧲 Magnetic Snap Y (Top, Center, Bottom)
      if ((_rawY - centerY).abs() < snapThreshold) finalY = centerY;
      else if ((_rawY - 0.0).abs() < snapThreshold) finalY = 0.0;
      else if ((_rawY - bottomY).abs() < snapThreshold) finalY = bottomY;

      widget.layer.style.x = finalX.clamp(-100.0, 200.0);
      widget.layer.style.y = finalY.clamp(-100.0, 200.0);
    });
  }

  void _syncToCurrentFrame() async { // 🔑 FIX 3: Make async
    if (_controller == null || !_isInitialized) return;
    final localFrame = widget.currentFrame - widget.layer.startFrame;

    if (localFrame >= 0) {
      int timeMs = ((localFrame / widget.fps) * 1000).toInt();
      timeMs += widget.layer.style.startTrimMs;
      final durationMs = _controller!.value.duration.inMilliseconds;

      if (durationMs > 0) {
        if (widget.layer.kind == LayerKind.video) {
          timeMs = timeMs % durationMs; // Videos natively loop
        } else if (timeMs >= durationMs) {
          _controller!.pause();
          return;
        }
      }

      final targetPosition = Duration(milliseconds: timeMs);

      if (widget.isPlaying && widget.state.isVisible) {
        // 🔑 FIX 4: Only seek if we are dangerously out of sync during live playback.
        // Constant micro-seeking while playing causes massive stutter.
        if ((_controller!.value.position.inMilliseconds - targetPosition.inMilliseconds).abs() > 250) {
          await _controller!.seekTo(targetPosition);
        }
        _controller!.play();
      } else {
        _controller!.pause();
        if ((_controller!.value.position.inMilliseconds - targetPosition.inMilliseconds).abs() > 50) {
          await _controller!.seekTo(targetPosition);
        }
      }
    } else {
      _controller!.pause();
      // 🔑 FIX 5: Reset it to the TRIMMED start time, not 0:00!
      // This ensures it is pre-loaded and ready to show the correct frame when it enters the screen.
      final startTrimPosition = Duration(milliseconds: widget.layer.style.startTrimMs);
      if ((_controller!.value.position.inMilliseconds - startTrimPosition.inMilliseconds).abs() > 50) {
        _controller!.seekTo(startTrimPosition);
      }
    }
  }

  void _initializeMedia({bool shouldSnapAspect = false}) {
    _controller?.dispose();
    _controller = null;
    _isInitialized = false;
    _imageWidth = null;
    _imageHeight = null;

    if (widget.layer.content.isEmpty) return;
    final isAsset = widget.layer.content.startsWith('assets/');
    if (!isAsset && !File(widget.layer.content).existsSync()) return;

    if (widget.layer.kind == LayerKind.video || widget.layer.kind == LayerKind.audio) {
      _controller = isAsset
          ? VideoPlayerController.asset(widget.layer.content, videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true))
          : VideoPlayerController.file(File(widget.layer.content), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));

      // 🔑 FIX 1: Make the callback async
      _controller!.initialize().then((_) async {
        if (mounted) {
          // 🔑 FIX 2: Await the seek to the trimmed start time BEFORE we show the widget
          final startTrimMs = widget.layer.style.startTrimMs;
          if (startTrimMs > 0) {
            await _controller!.seekTo(Duration(milliseconds: startTrimMs));
          }

          setState(() => _isInitialized = true); // NOW we paint it to the screen

          if (shouldSnapAspect && widget.layer.kind == LayerKind.video) {
            _adjustLayerToMediaAspect(_controller!.value.size.width, _controller!.value.size.height);
          }
          final effectiveVolume = widget.layer.style.isMuted ? 0.0 : widget.layer.style.volume.clamp(0, 1).toDouble();
          _controller!.setVolume(effectiveVolume);
          _controller!.setLooping(widget.layer.kind == LayerKind.video);

          _syncToCurrentFrame();
        }
      });

    } else if (widget.layer.kind == LayerKind.image || widget.layer.kind == LayerKind.sticker) {
      final ImageProvider provider = isAsset ? AssetImage(widget.layer.content) : FileImage(File(widget.layer.content)) as ImageProvider;
      provider.resolve(const ImageConfiguration()).addListener(
        ImageStreamListener(
                (info, _) {
              if (mounted) {
                setState(() {
                  _imageWidth = info.image.width.toDouble();
                  _imageHeight = info.image.height.toDouble();
                  _isInitialized = true;
                });
                if (shouldSnapAspect) _adjustLayerToMediaAspect(_imageWidth!, _imageHeight!);
              }
            },
            onError: (dynamic exception, StackTrace? stackTrace) {
              if (mounted) {
                setState(() { _imageWidth = 100.0; _imageHeight = 100.0; _isInitialized = true; });
              }
            }
        ),
      );
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Widget _buildTextContent() {
    return Text(
      widget.layer.kind == LayerKind.text ? widget.layer.content : widget.layer.name,
      maxLines: widget.layer.kind == LayerKind.audio ? 1 : 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
      style: TextStyle(color: AppColors.contentInk, fontSize: widget.layer.kind == LayerKind.text ? widget.layer.style.fontSize.clamp(10, 44).toDouble() : 13, fontWeight: FontWeight.w800),
    );
  }

  Widget _buildLayerContent() {

    if (widget.layer.kind == LayerKind.shape) return const SizedBox.shrink();
    if (widget.layer.kind == LayerKind.filter) {
      ui.ImageFilter filter;
      switch (widget.layer.content) {
        case 'Sepia':
          filter = const ui.ColorFilter.matrix([0.393, 0.769, 0.189, 0, 0, 0.349, 0.686, 0.168, 0, 0, 0.272, 0.534, 0.131, 0, 0, 0, 0, 0, 1, 0]);
          break;
        case 'Invert':
          filter = const ui.ColorFilter.matrix([-1, 0, 0, 0, 255, 0, -1, 0, 0, 255, 0, 0, -1, 0, 255, 0, 0, 0, 1, 0]);
          break;
        case 'Blur':
          filter = ui.ImageFilter.blur(sigmaX: 5.0, sigmaY: 5.0);
          break;
        case 'Retro':
          filter = const ui.ColorFilter.matrix([1.2, 0.2, 0.0, 0, 20, 0.2, 1.0, 0.0, 0, 10, 0.0, 0.0, 0.8, 0, -10, 0, 0, 0, 1, 0]);
          break;
        case 'Clarendon':
          filter = const ui.ColorFilter.matrix([1.2, 0.1, 0.1, 0, 10, 0.0, 1.2, 0.1, 0, 15, 0.0, 0.1, 1.3, 0, 25, 0, 0, 0, 1, 0]);
          break;
        case 'Gingham':
          filter = const ui.ColorFilter.matrix([0.8, 0.1, 0.1, 0, 30, 0.1, 0.8, 0.1, 0, 30, 0.1, 0.1, 0.8, 0, 30, 0, 0, 0, 1, 0]);
          break;
        case 'Juno':
          filter = const ui.ColorFilter.matrix([1.1, 0.1, 0.0, 0, 15, 0.0, 1.1, 0.1, 0, 10, 0.0, 0.0, 1.0, 0, 0, 0, 0, 0, 1, 0]);
          break;
        case 'Lark':
          filter = const ui.ColorFilter.matrix([1.0, 0.0, 0.0, 0, 0, 0.0, 1.1, 0.0, 0, 10, 0.0, 0.0, 1.1, 0, 15, 0, 0, 0, 1, 0]);
          break;
        case 'Valencia':
          filter = const ui.ColorFilter.matrix([1.1, 0.1, 0.1, 0, 25, 0.1, 1.0, 0.0, 0, 15, 0.0, 0.1, 0.9, 0, 0, 0, 0, 0, 1, 0]);
          break;
        case 'Grayscale':
        default:
          filter = const ui.ColorFilter.matrix([0.2126, 0.7152, 0.0722, 0, 0, 0.2126, 0.7152, 0.0722, 0, 0, 0.2126, 0.7152, 0.0722, 0, 0, 0, 0, 0, 1, 0]);
          break;
      }
      return BackdropFilter(filter: filter, child: const SizedBox.expand());
    }
    if (widget.layer.kind == LayerKind.autocap) {
      // Perf: only re-decode the caption JSON when the layer content actually changes,
      // instead of on every playback frame.
      if (_autocapSource != widget.layer.content) {
        Map<String, dynamic> decoded = {};
        try { decoded = jsonDecode(widget.layer.content); } catch (_) {}
        _autocapSource = widget.layer.content;
        _autocapConfig = decoded;
      }
      final Map<String, dynamic> config = _autocapConfig;
      final captions = (config['captions'] as List<dynamic>?) ?? [];
      final style = config['style'] ?? 'hormozi';

      final elapsedMs = (((widget.currentFrame - widget.layer.startFrame) / widget.fps) * 1000).toInt();

      // 🔑 1. Disambiguate active segment strictly (prevents overlap jitter and wall-of-text)
      final activeIndex = captions.indexWhere((item) {
        final start = (item['startMs'] as num?)?.toInt() ?? 0;
        final end = (item['endMs'] as num?)?.toInt() ?? 0;
        return elapsedMs >= start && elapsedMs < end;
      });

      if (activeIndex == -1) return const SizedBox.shrink();
      final activeSegment = captions[activeIndex];
      final fullPhrase = (activeSegment['text'] ?? '').toString().trim();
      if (fullPhrase.isEmpty) return const SizedBox.shrink();

      TextStyle captionStyle;
      BoxDecoration? boxDeco;

      // 🔑 2. Responsive font clamp so it never overflows
      final double baseSize = widget.layer.style.fontSize > 0 ? widget.layer.style.fontSize : 12.0;
      final double customSize = baseSize.clamp(10.0, 48.0); // Minimum size lowered to 10
      final FontWeight customWeight = widget.layer.style.fontStyle == 'bold' ? FontWeight.w900 : FontWeight.w700;
      final FontStyle customStyle = widget.layer.style.fontStyle == 'italic' ? FontStyle.italic : FontStyle.normal;
      Color customColor = widget.layer.style.fontColor != '#FFFFFF' ? colorFromHex(widget.layer.style.fontColor) : Colors.white;

      if (style == 'hormozi') {
        if (widget.layer.style.fontColor == '#FFFFFF') customColor = const Color(0xFFFACC15);
        captionStyle = TextStyle(color: customColor, fontWeight: customWeight, fontStyle: customStyle, fontSize: customSize, height: 1.15, letterSpacing: 1.1, shadows: const [Shadow(color: Colors.black, blurRadius: 10, offset: Offset(2, 2))]);
      } else if (style == 'karaoke') {
        if (widget.layer.style.fontColor == '#FFFFFF') customColor = const Color(0xFF39FF14);
        captionStyle = TextStyle(color: customColor, fontWeight: customWeight, fontStyle: customStyle, fontSize: customSize, height: 1.15, shadows: const [Shadow(color: Colors.black, blurRadius: 8)]);
      } else if (style == 'minimal') {
        captionStyle = TextStyle(color: customColor, fontWeight: customWeight, fontStyle: customStyle, fontSize: customSize, height: 1.15);
        boxDeco = BoxDecoration(color: Colors.black.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(8));
      } else {
        captionStyle = TextStyle(color: customColor, fontWeight: customWeight, fontStyle: customStyle, fontSize: customSize, height: 1.15, shadows: const [Shadow(color: Colors.black87, blurRadius: 6, offset: Offset(1, 1))]);
      }

      // 🔑 3. Fixed bottom-anchored alignment with maxLines enforcement
      return Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: boxDeco,
          child: Text(
            fullPhrase.toUpperCase(),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: captionStyle,
          ),
        ),
      );
    }
    if (widget.layer.content.isEmpty) return _buildTextContent();
    if (widget.layer.kind == LayerKind.graphic) return IgnorePointer(child: RemotionPreviewView(generatedReactCode: widget.currentCode, currentFrame: widget.currentFrame, layerId: widget.layer.id));



    final isAsset = widget.layer.content.startsWith('assets/');
    final minX = widget.layer.style.minCrop.dx;
    final minY = widget.layer.style.minCrop.dy;
    final cropW = (widget.layer.style.maxCrop.dx - minX).clamp(0.001, 1.0);
    final cropH = (widget.layer.style.maxCrop.dy - minY).clamp(0.001, 1.0);

    if (widget.layer.kind == LayerKind.image || widget.layer.kind == LayerKind.sticker) {
      if (_imageWidth == null || _imageHeight == null) return const Center(child: CircularProgressIndicator(color: Colors.white));

      final ImageProvider provider = isAsset ? AssetImage(widget.layer.content) : FileImage(File(widget.layer.content)) as ImageProvider;

      if (widget.layer.kind == LayerKind.sticker) {
        return GifView(
          // 🔑 FIX: Isolates the animation engines so multiple GIFs never freeze each other
          key: ValueKey('${widget.layer.id}_${widget.layer.content}'),
          image: provider,
          controller: _stickerController,
          autoPlay: false, // 🔑 FIX: Force it to wait for our timeline controller's command!
          fit: BoxFit.fill,
        );
      }

      return Image(image: provider, fit: BoxFit.fill);
    }

    if (widget.layer.kind == LayerKind.video || widget.layer.kind == LayerKind.audio) {
      if (!_isInitialized || _controller == null) return const Center(child: CircularProgressIndicator(color: Colors.white));
      return Stack(
        fit: StackFit.expand, alignment: Alignment.center,
        children: [
          if (widget.layer.kind == LayerKind.video)
            FittedBox(
              fit: BoxFit.contain,
              child: ClipRect(
                child: SizedBox(
                  width: _controller!.value.size.width * cropW, height: _controller!.value.size.height * cropH,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: -(widget.layer.style.minCrop.dx * _controller!.value.size.width), top: -(widget.layer.style.minCrop.dy * _controller!.value.size.height),
                        width: _controller!.value.size.width, height: _controller!.value.size.height,
                        child: VideoPlayer(_controller!),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (widget.layer.kind == LayerKind.audio) ...[
            Opacity(opacity: 0, child: VideoPlayer(_controller!)),
            Container(color: Colors.black38, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.audiotrack, size: 24, color: Colors.white), const SizedBox(height: 4), Text(widget.layer.name, style: const TextStyle(color: Colors.white, fontSize: 10), overflow: TextOverflow.ellipsis)])),
          ],
        ],
      );
    }

    if (widget.layer.kind == LayerKind.text) {
      Color parseColor(String hex) {
        try {
          hex = hex.replaceAll('#', '');
          if (hex.length == 6) hex = 'FF$hex';
          return Color(int.parse(hex, radix: 16));
        } catch (_) { return Colors.white; }
      }

      final styleStr = widget.layer.style.fontStyle;
      final colorStr = widget.layer.style.fontColor;

      return FittedBox(
        fit: BoxFit.contain,
        child: Text(
          widget.layer.content,
          style: TextStyle(
            fontSize: widget.layer.style.fontSize > 0 ? widget.layer.style.fontSize : 40.0,
            color: parseColor(colorStr),
            fontWeight: styleStr == 'bold' ? FontWeight.bold : FontWeight.normal,
            fontStyle: styleStr == 'italic' ? FontStyle.italic : FontStyle.normal,
          ),
        ),
      );
    }

    return _buildTextContent();
  }

  @override
  Widget build(BuildContext context) {
    final layerVisuals = FractionalTranslation(
      translation: Offset(widget.state.translateX / 100, widget.state.translateY / 100),
      child: Transform.rotate(
        angle: widget.layer.style.rotation * math.pi / 180,
        child: Transform.scale(
          scale: widget.layer.style.scale * widget.state.scale,
          child: Opacity(
            opacity: (widget.layer.style.opacity * widget.state.opacity).clamp(0, 1).toDouble(),
            child: RepaintBoundary(
              child: Container(
                alignment: Alignment.center,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: colorFromHex(widget.layer.color),
                  border: widget.layer.style.borderWidth > 0
                      ? Border.all(color: colorFromHex(widget.layer.style.borderColor), width: widget.layer.style.borderWidth)
                      : Border.all(color: _isEditing ? Colors.amber : (widget.selected ? AppColors.primary : Colors.transparent), width: (_isEditing || widget.selected ? 1 : 0)),
                  borderRadius: BorderRadius.circular(widget.layer.style.borderRadius.clamp(0, 999).toDouble()),
                  boxShadow: widget.selected || _isEditing ? [BoxShadow(color: _isEditing ? Colors.amber.withValues(alpha: 0.45) : AppColors.primary.withValues(alpha: 0.45), blurRadius: 18, spreadRadius: 2)] : null,
                ),
                child: _buildLayerContent(),
              ),
            ),
          ),
        ),
      ),
    );

    return Positioned.fill(
      child: Offstage(
        offstage: !widget.state.isVisible,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (_isEditing) Positioned.fill(child: GestureDetector(onTap: () { setState(() => _isEditing = false); widget.onEditingChange(false, widget.layer.id); }, onScaleStart: _handleScaleStart, onScaleUpdate: _handleScaleUpdate)),

            Positioned(
              left: widget.stageWidth * widget.layer.style.x / 100,
              top: widget.stageHeight * widget.layer.style.y / 100,
              width: widget.stageWidth * widget.layer.style.width / 100,
              height: widget.stageHeight * widget.layer.style.height / 100,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.onTap(),
                onLongPress: () { if (!_isEditing) { setState(() => _isEditing = true); widget.onEditingChange(true, widget.layer.id); } },
                onScaleStart: _isEditing ? _handleScaleStart : null,
                onScaleUpdate: _isEditing ? _handleScaleUpdate : null,
                child: layerVisuals,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/*
class CompositionPreview extends StatelessWidget {
  const CompositionPreview({
    required this.currentFrame, required this.template, required this.onSelectLayer, required this.selectedLayerId,
    required this.onEditingChange, required this.onEditStart, required this.isPlaying, required this.parentIsEditing, required this.onAddLayerPress,
    required this.onRenderPress, required this.onTogglePlayback, required this.isTimelineVisible, required this.onToggleTimeline,
    required this.onUndoPress, required this.onRedoPress, required this.canUndo, required this.canRedo, required this.onEditEnd,
    required this.currentCode, required this.mediaRefreshKey, required this.onScrubFrame,
    required this.onDeleteLayer, // 🔑 ADD THIS
    this.onOpenEditor, // 🔑 ADD THIS
    this.isExporting = false, this.renderKey, this.isMiniPreview = false, super.key, // 🔑 ADDED isMiniPreview
  });

  final int currentFrame; final CompositionTemplate template; final ValueChanged<String> onSelectLayer; final String? selectedLayerId;
  final bool isPlaying; final void Function(bool isEditing, String layerId) onEditingChange; final bool parentIsEditing;
  final VoidCallback onAddLayerPress, onRenderPress, onTogglePlayback, onToggleTimeline, onUndoPress, onRedoPress, onEditStart, onEditEnd;
  final bool isTimelineVisible, canUndo, canRedo, isExporting;
  final String currentCode; final int mediaRefreshKey; final Key? renderKey; final ValueChanged<int> onScrubFrame;
  final ValueChanged<String> onDeleteLayer; // 🔑 ADD THIS
  final bool isMiniPreview; // 🔑 ADDED isMiniPreview
  final ValueChanged<String>? onOpenEditor; // 🔑 ADD THIS

  Widget _buildActionBtn(IconData icon, VoidCallback? onPressed, Color iconColor, bool enabled, {double btnSize = 42, double iconSize = 22}) {
    return Container(
      width: btnSize, height: btnSize,
      decoration: BoxDecoration(gradient: AppColors.raisedGradient, shape: BoxShape.circle, border: Border.all(color: AppColors.highlight, width: 1), boxShadow: enabled ? [BoxShadow(color: AppColors.shadow(0.45), blurRadius: 16, offset: const Offset(0, 8))] : null),
      // 🔑 FIX: Added padding: EdgeInsets.zero so the icon fits in smaller circles
      child: IconButton(padding: EdgeInsets.zero, onPressed: onPressed, icon: Icon(icon, color: iconColor, size: iconSize)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allLayers = template.layers.map((layer) => (layer: layer, state: getLayerFrameState(layer, currentFrame))).toList();
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Column(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final aspect = template.width / template.height;
                const maxStageHeight = 550.0;
                final maxStageWidth = constraints.maxWidth.isFinite ? constraints.maxWidth : maxStageHeight * aspect;
                final stageWidth = math.min(maxStageWidth, maxStageHeight * aspect);
                final stageHeight = stageWidth / aspect;

                return Center(
                  child: SizedBox(
                    width: stageWidth, height: stageHeight,
                    child: RepaintBoundary(
                      key: renderKey,
                      child: Container(
                        decoration: BoxDecoration(
                          // 🔑 FIX: Apply the user's selected background color to the visual stage!
                          // Fallbacks to backgroundAlt ONLY during UI preview if it's fully transparent so they can see the video bounds
                          color: template.backgroundColor == '#00000000' && !isExporting ? AppColors.backgroundAlt : colorFromHex(template.backgroundColor),
                          border: isExporting ? null : Border.all(color: AppColors.border),
                          boxShadow: isExporting ? null : [BoxShadow(color: colorFromHex(template.palette.first).withValues(alpha: 0.24), blurRadius: 26, offset: const Offset(0, 14))]
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: LayoutBuilder(
                          builder: (context, stageConstraints) {
                            return Stack(
                              alignment: Alignment.center,
                              children: [
                                //TBD if (!isExporting)
                                Positioned(left: -92, top: -72, child: Glow(color: colorFromHex(template.palette.first), size: 240, opacity: AppColors.isDark ? 0.35 : 0.22)),
                                Positioned(right: -72, bottom: -82, child: Glow(color: colorFromHex(template.palette[1]), size: 220, opacity: AppColors.isDark ? 0.25 : 0.16)),
                                for (var i = 0; i < allLayers.length; i++)
                                  PreviewLayer(
                                    // 🔑 FIX 5: Namespace the keys! Export layers and Live layers will never collide again.
                                    key: ValueKey('${isExporting ? "export_" : "live_"}${allLayers[i].layer.id}_$mediaRefreshKey'),
                                    template: template, currentCode: currentCode, codeGenerator: generateCompositionCode, layer: allLayers[i].layer,
                                    stageHeight: stageConstraints.maxHeight, stageWidth: stageConstraints.maxWidth, state: allLayers[i].state,
                                    selected: isExporting ? false : allLayers[i].layer.id == selectedLayerId, zIndex: i + 1, onTap: () => onSelectLayer(allLayers[i].layer.id),
                                    currentFrame: currentFrame, fps: template.fps, isPlaying: isPlaying, parentIsEditing: parentIsEditing,
                                    onEditingChange: onEditingChange, onEditStart: onEditStart,
                                  ),


// 🔑 FIX: Floating Edit and Delete Buttons (Top Right)
                                if (!isExporting && parentIsEditing && selectedLayerId != null)
                                  Positioned(
                                    top: 12, right: 12,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (onOpenEditor != null)
                                          Padding(
                                            padding: const EdgeInsets.only(right: Gap.sm),
                                            child: _buildActionBtn(
                                                Icons.edit,
                                                    () {
                                                  onEditingChange(false, selectedLayerId!); // Exit edit mode
                                                  onOpenEditor!(selectedLayerId!);          // Open editor
                                                },
                                                Colors.white,
                                                true,
                                                btnSize: 32, // 🔑 Smaller button size
                                                iconSize: 16 // 🔑 Smaller icon size
                                            ),
                                          ),
                                        _buildActionBtn(
                                            Icons.delete,
                                                () {
                                              onEditingChange(false, selectedLayerId!); // Exit edit mode
                                              onDeleteLayer(selectedLayerId!);          // Delete it
                                            },
                                            Colors.redAccent,
                                            true,
                                            btnSize: 32, // 🔑 Smaller button size
                                            iconSize: 16 // 🔑 Smaller icon size
                                        ),
                                      ],
                                    ),
                                  ),


                                if (!isExporting)
                                  Positioned(
                                    bottom: 12, left: 12, right: 12,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SliderTheme(
                                          data: SliderTheme.of(context).copyWith(trackHeight: 2.0, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.0), overlayShape: const RoundSliderOverlayShape(overlayRadius: 14.0), activeTrackColor: AppColors.primary, inactiveTrackColor: Colors.white24, thumbColor: Colors.white),
                                          child: Slider(value: currentFrame.toDouble().clamp(0.0, template.durationInFrames.toDouble()), min: 0.0, max: template.durationInFrames.toDouble() > 0 ? template.durationInFrames.toDouble() : 1.0, onChangeStart: (_) { if (isPlaying) onTogglePlayback(); }, onChanged: (val) => onScrubFrame(val.round())),
                                        ),


                                        const SizedBox(height: Gap.xs),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                          children: [
                                            if (!isMiniPreview) _buildActionBtn(Icons.refresh, onRenderPress, AppColors.primary, true),
                                            if (!isMiniPreview) _buildActionBtn(Icons.undo, canUndo ? onUndoPress : null, canUndo ? AppColors.text : AppColors.textMuted.withValues(alpha: 0.5), canUndo),
                                            Container(width: 48, height: 48, decoration: BoxDecoration(gradient: AppColors.primaryGradient, shape: BoxShape.circle, boxShadow: AppColors.glow()), child: IconButton(onPressed: onTogglePlayback, icon: Icon(isPlaying ? Icons.pause : Icons.play_arrow, color: Colors.white, size: 26))),
                                            if (!isMiniPreview) _buildActionBtn(Icons.redo, canRedo ? onRedoPress : null, canRedo ? AppColors.text : AppColors.textMuted.withValues(alpha: 0.5), canRedo),
                                            if (!isMiniPreview) _buildActionBtn(Icons.add, onAddLayerPress, AppColors.primary, true, iconSize: 24),
                                          ],
                                        ),


                                      ],
                                    ),

                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            if (!isExporting && !isMiniPreview) ...[
              const SizedBox(height: Gap.sm),
              InkWell(
                onTap: onToggleTimeline,
                splashColor: Colors.transparent, highlightColor: Colors.transparent,
                child: Row(
                  children: [
                    Expanded(child: Align(alignment: Alignment.centerLeft, child: Text('Frame $currentFrame (${(currentFrame / template.fps).toStringAsFixed(2)} s)', style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis))),
                    SizedBox(width: 34, height: 34, child: Container(decoration: BoxDecoration(color: isTimelineVisible ? Colors.transparent : AppColors.primary.withValues(alpha: 0.1), shape: BoxShape.circle, border: Border.all(color: isTimelineVisible ? AppColors.text.withValues(alpha: 0.3) : AppColors.primary.withValues(alpha: 0.1), width: 0.5)), child: IconButton(padding: EdgeInsets.zero, constraints: const BoxConstraints(), onPressed: null, icon: Icon(isTimelineVisible ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, color: AppColors.text, size: 28)))),
                    Expanded(child: Align(alignment: Alignment.centerRight, child: Text('${template.fps} fps · ${template.durationSeconds.g}s', style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis))),
                  ],
                ),
              )
            ]
          ],
        ),
      ],
    );
  }
}


 */

class CompositionPreview extends StatefulWidget {
  const CompositionPreview({
    required this.currentFrame, required this.template, required this.onSelectLayer, required this.selectedLayerId,
    required this.onEditingChange, required this.onEditStart, required this.isPlaying, required this.parentIsEditing, required this.onAddLayerPress,
    required this.onRenderPress, required this.onTogglePlayback, required this.isTimelineVisible, required this.onToggleTimeline,
    required this.onUndoPress, required this.onRedoPress, required this.canUndo, required this.canRedo, required this.onEditEnd,
    required this.currentCode, required this.mediaRefreshKey, required this.onScrubFrame,
    required this.onDeleteLayer,
    this.onOpenEditor,
    this.onRemixPress, // 🔑 ADDED THIS
    this.walkthroughKeys,
    this.showWatermark = false,
    this.isExporting = false, this.renderKey, this.isMiniPreview = false, super.key,
  });

  final int currentFrame; final CompositionTemplate template; final ValueChanged<String> onSelectLayer; final String? selectedLayerId;
  final bool isPlaying; final void Function(bool isEditing, String layerId) onEditingChange; final bool parentIsEditing;
  final VoidCallback onAddLayerPress, onRenderPress, onTogglePlayback, onToggleTimeline, onUndoPress, onRedoPress, onEditStart, onEditEnd;
  final bool isTimelineVisible, canUndo, canRedo, isExporting;
  final String currentCode; final int mediaRefreshKey; final Key? renderKey; final ValueChanged<int> onScrubFrame;
  final ValueChanged<String> onDeleteLayer;
  final bool isMiniPreview;
  final ValueChanged<String>? onOpenEditor;
  final VoidCallback? onRemixPress; // 🔑 ADDED THIS
  final CompositionPreviewWalkthroughKeys? walkthroughKeys; // Onboarding walkthrough spotlight targets
  final bool showWatermark; // ClipChop Pro: draw the free-tier watermark into exported frames

  @override
  State<CompositionPreview> createState() => _CompositionPreviewState();
}

class _CompositionPreviewState extends State<CompositionPreview> {
  late bool _showControls; // 🔑 Dynamic initialization based on miniPreview

  @override
  void initState() {
    super.initState();
    _showControls = !widget.isMiniPreview; // Hidden by default for mini previews (eye icon visible)
  }

  Widget _buildActionBtn(IconData icon, VoidCallback? onPressed, Color iconColor, bool enabled, {double btnSize = 42, double iconSize = 22}) {
    return Container(
      width: btnSize, height: btnSize,
      decoration: BoxDecoration(gradient: AppColors.raisedGradient, shape: BoxShape.circle, border: Border.all(color: AppColors.highlight, width: 1), boxShadow: enabled ? [BoxShadow(color: AppColors.shadow(0.45), blurRadius: 16, offset: const Offset(0, 8))] : null),
      child: IconButton(padding: EdgeInsets.zero, onPressed: onPressed, icon: Icon(icon, color: iconColor, size: iconSize)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allLayers = widget.template.layers.map((layer) => (layer: layer, state: getLayerFrameState(layer, widget.currentFrame))).toList();
    
    // 🔑 FIX: Extracted to a variable so we can safely bound it when needed
    Widget stageBuilder = LayoutBuilder(
      builder: (context, constraints) {
                final aspect = widget.template.width / widget.template.height;
                // 🔑 FIX: Allow mini-previews (like the template cards) to fill the full available height!
                final maxStageHeight = (widget.isMiniPreview && constraints.maxHeight.isFinite) ? constraints.maxHeight : 550.0;
                final maxStageWidth = constraints.maxWidth.isFinite ? constraints.maxWidth : maxStageHeight * aspect;
                final stageWidth = math.min(maxStageWidth, maxStageHeight * aspect);
                final stageHeight = stageWidth / aspect;

                return Center(
                  child: walkthroughTarget(widget.walkthroughKeys?.stage, SizedBox(
                    width: stageWidth, height: stageHeight,
                    child: RepaintBoundary(
                      key: widget.renderKey,
                      child: Container(
                        //decoration: BoxDecoration(color: AppColors.backgroundAlt, border: widget.isExporting ? null : Border.all(color: AppColors.border), boxShadow: widget.isExporting ? null : [BoxShadow(color: colorFromHex(widget.template.palette.first).withValues(alpha: 0.24), blurRadius: 26, offset: const Offset(0, 14))]),
                        decoration: BoxDecoration(
                          // 🔑 FIX: Render the user's selected background color!
                          // Falls back to backgroundAlt ONLY during UI preview if it's explicitly transparent
                            color: widget.template.backgroundColor == '#00000000' && !widget.isExporting
                                ? AppColors.backgroundAlt
                                : colorFromHex(widget.template.backgroundColor),
                            border: widget.isExporting ? null : Border.all(color: AppColors.border),
                            boxShadow: widget.isExporting ? null : [BoxShadow(color: colorFromHex(widget.template.palette.first).withValues(alpha: 0.24), blurRadius: 26, offset: const Offset(0, 14))]
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: LayoutBuilder(
                          builder: (context, stageConstraints) {
                            return Stack(
                              alignment: Alignment.center,
                              children: [
                                // 🔑 FIX: Only show decorative glows if background color is transparent
                                if (!widget.isExporting && widget.template.backgroundColor == '#00000000')
                                  Positioned(left: -92, top: -72, child: Glow(color: colorFromHex(widget.template.palette.first), size: 240, opacity: AppColors.isDark ? 0.35 : 0.22)),
                                if (!widget.isExporting && widget.template.backgroundColor == '#00000000')
                                  Positioned(right: -72, bottom: -82, child: Glow(color: colorFromHex(widget.template.palette[1]), size: 220, opacity: AppColors.isDark ? 0.25 : 0.16)),
                                for (var i = 0; i < allLayers.length; i++)
                                  PreviewLayer(
                                    key: ValueKey('${widget.isExporting ? "export_" : "live_"}${allLayers[i].layer.id}_${widget.mediaRefreshKey}'),
                                    template: widget.template, currentCode: widget.currentCode, codeGenerator: generateCompositionCode, layer: allLayers[i].layer,
                                    stageHeight: stageConstraints.maxHeight, stageWidth: stageConstraints.maxWidth, state: allLayers[i].state,
                                    selected: widget.isExporting ? false : allLayers[i].layer.id == widget.selectedLayerId, zIndex: i + 1, onTap: () => widget.onSelectLayer(allLayers[i].layer.id),
                                    currentFrame: widget.currentFrame, fps: widget.template.fps, isPlaying: widget.isPlaying, parentIsEditing: widget.parentIsEditing,
                                    onEditingChange: widget.onEditingChange, onEditStart: widget.onEditStart,
                                  ),

                                if (widget.showWatermark)
                                  ExportWatermark(stageWidth: stageConstraints.maxWidth, stageHeight: stageConstraints.maxHeight),

                                // WITH THIS:
                                if (!widget.isExporting && widget.parentIsEditing && widget.selectedLayerId != null)
                                  Positioned(
                                    top: 12, right: 12,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (kEnableAiFeatures)
                                          Padding(
                                            padding: const EdgeInsets.only(right: Gap.sm),
                                            child: _buildActionBtn(
                                              Icons.auto_awesome,
                                                  () {
                                                final targetLayer = widget.template.layers.firstWhere((l) => l.id == widget.selectedLayerId);
                                                // <-- ADDED: Identify if it's a graphic layer
                                                final isGraphic = targetLayer.kind == LayerKind.graphic;
                                                final graphicType = isGraphic ? jsonDecode(targetLayer.content)['type'] as String : null;

                                                showModalBottomSheet(
                                                  context: context,
                                                  isScrollControlled: true,
                                                  backgroundColor: Colors.transparent,
                                                  builder: (_) => FloatingAiPromptSheet(
                                                    projectId: widget.template.id,
                                                    initialMode: AiTargetMode.layerJson,
                                                    restrictToLayer: true,
                                                    targetLayerName: targetLayer.name,
                                                    graphicType: graphicType,
                                                    getTargetCode: (mode) {
                                                      if (mode == AiTargetMode.graphicSource && graphicType != null) {
                                                        return _globalGraphicCodeRegistry[graphicType] ?? '';
                                                      }
                                                      return jsonEncode(targetLayer.toJson());
                                                    },
                                                    onCodeGenerated: (newCode, mode) {
                                                      final savedFrame = widget.currentFrame;
                                                      if (mode == AiTargetMode.graphicSource && graphicType != null) {
                                                        _globalGraphicCodeRegistry[graphicType] = newCode;
                                                        widget.onRenderPress(); // Forces react compiler to re-inject graphic
                                                        widget.onEditingChange(false, widget.selectedLayerId!);
                                                        Future.delayed(const Duration(milliseconds: 400), () => widget.onScrubFrame(savedFrame));
                                                      } else {
                                                        try {
                                                          final updated = CompositionLayer.fromJson(jsonDecode(newCode));
                                                          targetLayer.style = updated.style;
                                                          targetLayer.name = updated.name;
                                                          targetLayer.color = updated.color;
                                                          targetLayer.introAnimation = updated.introAnimation;
                                                          targetLayer.outroAnimation = updated.outroAnimation;
                                                          applyLayerTransitions(targetLayer, widget.template.fps);
                                                          widget.onRenderPress();
                                                          widget.onEditingChange(false, widget.selectedLayerId!);
                                                          Future.delayed(const Duration(milliseconds: 400), () => widget.onScrubFrame(savedFrame));
                                                        } catch (_) {}
                                                      }
                                                    },
                                                  ),
                                                );
                                              },
                                              AppColors.primary,
                                              true,
                                              btnSize: 32,
                                              iconSize: 16,
                                            ),
                                          ),
                                        if (widget.onOpenEditor != null)
                                          Padding(
                                            padding: const EdgeInsets.only(right: Gap.sm),
                                            child: _buildActionBtn(
                                                Icons.edit,
                                                    () {
                                                  widget.onEditingChange(false, widget.selectedLayerId!);
                                                  widget.onOpenEditor!(widget.selectedLayerId!);
                                                },
                                                AppColors.text, true, btnSize: 32, iconSize: 16
                                            ),
                                          ),
                                        _buildActionBtn(
                                            Icons.delete,
                                                () {
                                              widget.onEditingChange(false, widget.selectedLayerId!);
                                              widget.onDeleteLayer(widget.selectedLayerId!);
                                            },
                                            Colors.redAccent, true, btnSize: 32, iconSize: 16
                                        ),
                                      ],
                                    ),
                                  ),

                                if (!widget.isExporting)
                                  Positioned(
                                    bottom: 12, left: 12, right: 12,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        // 🔑 FIX: Align Remix icon to the far left, Eye icon to the far right!
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            if (widget.onRemixPress != null)
                                              walkthroughTarget(widget.walkthroughKeys?.remix, _buildActionBtn(
                                                  Icons.add_photo_alternate,
                                                  widget.onRemixPress,
                                                  AppColors.text, true, btnSize: 32, iconSize: 16
                                              ))
                                            else
                                              const SizedBox.shrink(),

                                            _buildActionBtn(
                                                _showControls ? Icons.visibility_off : Icons.visibility,
                                                    () => setState(() => _showControls = !_showControls),
                                                AppColors.text, true, btnSize: 32, iconSize: 16
                                            ),
                                          ],
                                        ),

                                        // 🔑 NEW: Wrap the controls in the if statement
                                        if (_showControls) ...[
                                          const SizedBox(height: Gap.xs),
                                          walkthroughTarget(widget.walkthroughKeys?.playback, Column(mainAxisSize: MainAxisSize.min, children: [
                                          SliderTheme(
                                            data: SliderTheme.of(context).copyWith(trackHeight: 2.0, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.0), overlayShape: const RoundSliderOverlayShape(overlayRadius: 14.0), activeTrackColor: AppColors.primary, inactiveTrackColor: Colors.white24, thumbColor: Colors.white),
                                            child: Slider(value: widget.currentFrame.toDouble().clamp(0.0, widget.template.durationInFrames.toDouble()), min: 0.0, max: widget.template.durationInFrames.toDouble() > 0 ? widget.template.durationInFrames.toDouble() : 1.0, onChangeStart: (_) { if (widget.isPlaying) widget.onTogglePlayback(); }, onChanged: (val) => widget.onScrubFrame(val.round())),
                                          ),
                                          const SizedBox(height: Gap.xs),
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                            children: [
                                              if (!widget.isMiniPreview) _buildActionBtn(Icons.refresh, widget.onRenderPress, AppColors.primary, true),
                                              if (!widget.isMiniPreview) _buildActionBtn(Icons.undo, widget.canUndo ? widget.onUndoPress : null, widget.canUndo ? AppColors.text : AppColors.textMuted.withValues(alpha: 0.5), widget.canUndo),
                                              Container(width: 48, height: 48, decoration: BoxDecoration(gradient: AppColors.primaryGradient, shape: BoxShape.circle, boxShadow: AppColors.glow()), child: IconButton(onPressed: widget.onTogglePlayback, icon: Icon(widget.isPlaying ? Icons.pause : Icons.play_arrow, color: Colors.white, size: 26))),
                                              if (!widget.isMiniPreview) _buildActionBtn(Icons.redo, widget.canRedo ? widget.onRedoPress : null, widget.canRedo ? AppColors.text : AppColors.textMuted.withValues(alpha: 0.5), widget.canRedo),
                                              if (!widget.isMiniPreview) walkthroughTarget(widget.walkthroughKeys?.addLayer, _buildActionBtn(Icons.add, widget.onAddLayerPress, AppColors.primary, true, iconSize: 24)),
                                            ],
                                          ),
                                          ])),
                                        ]
                                      ],
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  )),
                );
              },
            );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Column(
          children: [
            // 🔑 FIX: Expanded guarantees the video shrinks to fit the flex space without throwing pixel overflow!
            widget.isMiniPreview ? Expanded(child: stageBuilder) : stageBuilder,
            if (!widget.isExporting && !widget.isMiniPreview) ...[
              const SizedBox(height: Gap.sm),
              walkthroughTarget(widget.walkthroughKeys?.timelineToggle, InkWell(
                onTap: widget.onToggleTimeline,
                splashColor: Colors.transparent, highlightColor: Colors.transparent,
                child: Row(
                  children: [
                    Expanded(child: Align(alignment: Alignment.centerLeft, child: Text('Frame ${widget.currentFrame} (${(widget.currentFrame / widget.template.fps).toStringAsFixed(2)} s)', style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis))),
                    SizedBox(width: 34, height: 34, child: Container(decoration: BoxDecoration(color: widget.isTimelineVisible ? Colors.transparent : AppColors.primary.withValues(alpha: 0.1), shape: BoxShape.circle, border: Border.all(color: widget.isTimelineVisible ? AppColors.text.withValues(alpha: 0.3) : AppColors.primary.withValues(alpha: 0.1), width: 0.5)), child: IconButton(padding: EdgeInsets.zero, constraints: const BoxConstraints(), onPressed: null, icon: Icon(widget.isTimelineVisible ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, color: AppColors.text, size: 28)))),
                    Expanded(child: Align(alignment: Alignment.centerRight, child: Text('${widget.template.fps} fps · ${widget.template.durationSeconds.g}s', style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis))),
                  ],
                ),
              ))
            ]
          ],
        ),
      ],
    );
  }
}




/*
class TimelineEditor extends StatelessWidget {
  const TimelineEditor({
    required this.scrollController, required this.currentFrame, required this.template, required this.onAddLayerPress,
    required this.onSelectLayer, required this.selectedLayerId, required this.onMoveLayer, required this.onScrubFrame,
    required this.onDeleteLayer, required this.onDuplicateLayer, required this.onSplitLayer, required this.onMoveLayerToExtreme,
    required this.onUpdateLayerTiming, required this.movingLayerId, required this.onSetMovingLayer, super.key,
  });

  final int currentFrame; final CompositionTemplate template; final VoidCallback onAddLayerPress; final ValueChanged<String> onSelectLayer;
  final String? selectedLayerId; final void Function(String layerId, int direction) onMoveLayer; final ScrollController scrollController;
  final ValueChanged<int> onScrubFrame; final ValueChanged<String> onDeleteLayer, onDuplicateLayer, onSplitLayer;
  final void Function(String layerId, bool toTop) onMoveLayerToExtreme;
  final String? movingLayerId;
  final ValueChanged<String?> onSetMovingLayer;
  final void Function(String layerId, int startFrame, int durationInFrames) onUpdateLayerTiming;

  @override
  Widget build(BuildContext context) {
    final playheadLeft = currentFrame / template.durationInFrames;
    return Column(
      children: [
        SizedBox(
          height: 280,
          child: LayoutBuilder(
            builder: (context, constraints) {
              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () { if (movingLayerId != null) onSetMovingLayer(null); },
                onHorizontalDragStart: movingLayerId != null ? null : (details) {
                  final percent = (details.localPosition.dx / constraints.maxWidth).clamp(0.0, 1.0);
                  onScrubFrame((percent * template.durationInFrames).round());
                },
                onHorizontalDragUpdate: (details) {
                  final percent = (details.localPosition.dx / constraints.maxWidth).clamp(0.0, 1.0);
                  onScrubFrame((percent * template.durationInFrames).round());
                },
                child: Stack(
                  children: [
                    SingleChildScrollView(
                      controller: scrollController,
                      child: Column(
                        children: [
                          for (var i = 0; i < template.layers.length; i++)
                            GestureDetector(
                              onLongPressStart: (details) async {
                                final position = details.globalPosition;
                                final selectedValue = await showMenu<String>(
                                  context: context, color: AppColors.surface,
                                  position: RelativeRect.fromLTRB(position.dx, position.dy, position.dx + 1.0, position.dy + 1.0),
                                  items: const [
                                    PopupMenuItem<String>(value: 'move', child: Row(children: [Icon(Icons.open_with, color: AppColors.text, size: 20), SizedBox(width: 8), Text('Move / Resize')])),
                                    PopupMenuItem<String>(value: 'duplicate', child: Row(children: [Icon(Icons.copy, color: AppColors.text, size: 20), SizedBox(width: 8), Text('Duplicate')])),
                                    PopupMenuItem<String>(value: 'split', child: Row(children: [Icon(Icons.call_split, color: AppColors.text, size: 20), SizedBox(width: 8), Text('Split')])),
                                    PopupMenuItem<String>(value: 'top', child: Row(children: [Icon(Icons.arrow_upward, color: AppColors.text, size: 20), SizedBox(width: 8), Text('Move To Top')])),
                                    PopupMenuItem<String>(value: 'bottom', child: Row(children: [Icon(Icons.arrow_downward, color: AppColors.text, size: 20), SizedBox(width: 8), Text('Move To Bottom')])),
                                    PopupMenuDivider(),
                                    PopupMenuItem<String>(value: 'delete', child: Row(children: [Icon(Icons.delete, color: Colors.red, size: 20), SizedBox(width: 8), Text('Delete Layer', style: TextStyle(color: Colors.red))])),
                                  ],
                                );
                                if (selectedValue == 'move') onSetMovingLayer(template.layers[i].id);
                                else if (selectedValue == 'split') onSplitLayer(template.layers[i].id);
                                else if (selectedValue == 'duplicate') onDuplicateLayer(template.layers[i].id);
                                else if (selectedValue == 'top') onMoveLayerToExtreme(template.layers[i].id, true);
                                else if (selectedValue == 'bottom') onMoveLayerToExtreme(template.layers[i].id, false);
                                else if (selectedValue == 'delete') onDeleteLayer(template.layers[i].id);
                              },
                              child: TimelineRow(
                                key: ValueKey(template.layers[i].id), layer: template.layers[i], template: template,
                                selected: template.layers[i].id == selectedLayerId, onTap: () => onSelectLayer(template.layers[i].id),
                                onMoveUp: i > 0 ? () => onMoveLayer(template.layers[i].id, -1) : null,
                                onMoveDown: i < template.layers.length - 1 ? () => onMoveLayer(template.layers[i].id, 1) : null,
                                isMoving: movingLayerId == template.layers[i].id, onDoneMoving: () => onSetMovingLayer(null),
                                onUpdateTiming: (start, duration) => onUpdateLayerTiming(template.layers[i].id, start, duration),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Align(
                          alignment: Alignment(-1 + playheadLeft * 2, 0),
                          child: SizedBox(
                            width: 12,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(width: 12, height: 12, decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle)),
                                Expanded(child: Container(width: 2, color: AppColors.primary)),
                                Container(width: 12, height: 12, decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: Gap.sm),
      ],
    );
  }
}


 */
class TimelineEditor extends StatefulWidget {
  const TimelineEditor({
    required this.scrollController, required this.currentFrame, required this.template, required this.onAddLayerPress,
    required this.onSelectLayer, required this.selectedLayerId, required this.onMoveLayer, required this.onScrubFrame,
    required this.onDeleteLayer, required this.onDuplicateLayer, required this.onSplitLayer, required this.onMoveLayerToExtreme,
    required this.onUpdateLayerTiming, required this.movingLayerId, required this.onSetMovingLayer,
    this.onShowReorderArrows, // 🔑 ADDED
    super.key,
  });

  final int currentFrame; final CompositionTemplate template; final VoidCallback onAddLayerPress; final ValueChanged<String> onSelectLayer;
  final String? selectedLayerId; final void Function(String layerId, int direction) onMoveLayer; final ScrollController scrollController;
  final ValueChanged<int> onScrubFrame; final ValueChanged<String> onDeleteLayer, onDuplicateLayer, onSplitLayer;
  final void Function(String layerId, bool toTop) onMoveLayerToExtreme;
  final String? movingLayerId;
  final ValueChanged<String?> onSetMovingLayer;
  final ValueChanged<String>? onShowReorderArrows; // 🔑 ADDED
  final void Function(String layerId, int startFrame, int durationInFrames) onUpdateLayerTiming;

  @override
  State<TimelineEditor> createState() => _TimelineEditorState();
}

class _TimelineEditorState extends State<TimelineEditor> {
  late ScrollController _horizontalController;
  final double _pixelsPerFrame = 4.0; // 🔑 4px per frame = 120px per second (at 30fps). Nice and wide!
  bool _isUserScrolling = false;

  // Auto-scroll the layer list so the layer being played stays visible.
  final GlobalKey _rowsKey = GlobalKey();
  final Map<String, GlobalKey> _rowKeys = {};
  bool _isUserScrollingRows = false;
  String? _lastFollowedLayerId;

  GlobalKey _rowKey(String id) => _rowKeys.putIfAbsent(id, () => GlobalKey());

  /// The layer "being played": the most recently started layer under the playhead,
  /// ignoring layers that run for the whole video (e.g. background music).
  String? _currentLayerId() {
    final f = widget.currentFrame;
    final total = widget.template.durationInFrames;
    CompositionLayer? best;
    for (final l in widget.template.layers) {
      final active = f >= l.startFrame && f < l.startFrame + l.durationInFrames;
      final spansAll = l.startFrame <= 0 && l.startFrame + l.durationInFrames >= total;
      if (!active || spansAll) continue;
      if (best == null || l.startFrame > best.startFrame) best = l;
    }
    return best?.id;
  }

  void _followPlayingLayer() {
    final id = _currentLayerId();
    if (id == null || id == _lastFollowedLayerId) return;
    _lastFollowedLayerId = id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isUserScrollingRows || widget.movingLayerId != null) return;
      final controller = widget.scrollController;
      final rowBox = _rowKeys[id]?.currentContext?.findRenderObject() as RenderBox?;
      final rowsBox = _rowsKey.currentContext?.findRenderObject() as RenderBox?;
      if (!controller.hasClients || rowBox == null || rowsBox == null || !rowBox.attached || !rowsBox.attached) return;
      final top = rowBox.localToGlobal(Offset.zero, ancestor: rowsBox).dy;
      final bottom = top + rowBox.size.height;
      final pos = controller.position;
      // Only scroll when the row is off-screen; then bring it to the top so the next layers show below it.
      if (top < pos.pixels || bottom > pos.pixels + pos.viewportDimension) {
        controller.animateTo(top.clamp(0.0, pos.maxScrollExtent), duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _horizontalController = ScrollController(initialScrollOffset: widget.currentFrame * _pixelsPerFrame);
  }

  @override
  void didUpdateWidget(TimelineEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 🔑 If the video is playing (or being scrubbed via the top preview), sync the timeline scroll!
    if (oldWidget.currentFrame != widget.currentFrame && !_isUserScrolling) {
      if (_horizontalController.hasClients) {
        _horizontalController.jumpTo(widget.currentFrame * _pixelsPerFrame);
      }
    }
    if (oldWidget.currentFrame != widget.currentFrame) _followPlayingLayer();
  }

  @override
  void dispose() {
    _horizontalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totalWidth = widget.template.durationInFrames * _pixelsPerFrame;

    return SizedBox(
      height: 280,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final halfWidth = constraints.maxWidth / 2;

          return Stack(
            children: [
              // 1. The Horizontally Scrollable Timeline Body
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () { if (widget.movingLayerId != null) widget.onSetMovingLayer(null); },
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    // 🔑 FIX: Ignore vertical scroll events bubbling up from the layer list!
                    if (notification.metrics.axis != Axis.horizontal) {
                      // ...but remember when the user scrolls the layer list themselves, so auto-follow doesn't fight them.
                      if (notification is ScrollStartNotification && notification.dragDetails != null) _isUserScrollingRows = true;
                      if (notification is ScrollEndNotification) _isUserScrollingRows = false;
                      return false;
                    }

                    if (notification is ScrollStartNotification && notification.dragDetails != null) {
                      _isUserScrolling = true;
                    } else if (notification is ScrollEndNotification) {
                      _isUserScrolling = false;
                    }

                    // 🔑 Map native horizontal scrolling directly to the video's playhead!
                    if (_isUserScrolling && notification is ScrollUpdateNotification) {
                      final frame = (notification.metrics.pixels / _pixelsPerFrame).round().clamp(0, widget.template.durationInFrames);
                      if (frame != widget.currentFrame) widget.onScrubFrame(frame);
                    }
                    return false;
                  },
                  child: SingleChildScrollView(
                    controller: _horizontalController,
                    scrollDirection: Axis.horizontal,
                    // Lock native scroll when the user is actively dragging a layer handle to prevent collision
                    physics: widget.movingLayerId != null ? const NeverScrollableScrollPhysics() : const ClampingScrollPhysics(),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: halfWidth), // 🔑 Ensures frame 0 starts perfectly in the center
                      child: SizedBox(
                        width: totalWidth > 0 ? totalWidth : 1,
                        child: SingleChildScrollView(
                          controller: widget.scrollController,
                          child: Column(
                            key: _rowsKey,
                            children: [
                              for (var i = 0; i < widget.template.layers.length; i++)
                                KeyedSubtree(key: _rowKey(widget.template.layers[i].id), child: GestureDetector(
                                  onLongPressStart: (details) async {
                                    final position = details.globalPosition;
                                    final selectedValue = await showMenu<String>(
                                      context: context, color: AppColors.surface,
                                      position: RelativeRect.fromLTRB(position.dx, position.dy, position.dx + 1.0, position.dy + 1.0),
                                      items: [
                                        PopupMenuItem<String>(value: 'move', child: Row(children: [Icon(Icons.open_with, color: AppColors.text, size: 20), SizedBox(width: 8), Text('Resize')])),
                                        PopupMenuItem<String>(value: 'duplicate', child: Row(children: [Icon(Icons.copy, color: AppColors.text, size: 20), SizedBox(width: 8), Text('Duplicate')])),
                                        PopupMenuItem<String>(value: 'split', child: Row(children: [Icon(Icons.call_split, color: AppColors.text, size: 20), SizedBox(width: 8), Text('Split')])),
                                        PopupMenuItem<String>(value: 'reorder', child: Row(children: [Icon(Icons.swap_vert, color: AppColors.text, size: 20), SizedBox(width: 8), Text('Move Up / Down')])),
                                        PopupMenuItem<String>(value: 'top', child: Row(children: [Icon(Icons.arrow_upward, color: AppColors.text, size: 20), SizedBox(width: 8), Text('Move To Top')])),
                                        PopupMenuItem<String>(value: 'bottom', child: Row(children: [Icon(Icons.arrow_downward, color: AppColors.text, size: 20), SizedBox(width: 8), Text('Move To Bottom')])),
                                        PopupMenuDivider(),
                                        PopupMenuItem<String>(value: 'delete', child: Row(children: [Icon(Icons.delete, color: Colors.red, size: 20), SizedBox(width: 8), Text('Delete Layer', style: TextStyle(color: Colors.red))])),
                                      ],
                                    );
                                    if (selectedValue == 'move') widget.onSetMovingLayer(widget.template.layers[i].id);
                                    else if (selectedValue == 'reorder') widget.onShowReorderArrows?.call(widget.template.layers[i].id);
                                    else if (selectedValue == 'split') widget.onSplitLayer(widget.template.layers[i].id);
                                    else if (selectedValue == 'duplicate') widget.onDuplicateLayer(widget.template.layers[i].id);
                                    else if (selectedValue == 'top') widget.onMoveLayerToExtreme(widget.template.layers[i].id, true);
                                    else if (selectedValue == 'bottom') widget.onMoveLayerToExtreme(widget.template.layers[i].id, false);
                                    else if (selectedValue == 'delete') widget.onDeleteLayer(widget.template.layers[i].id);
                                  },
                                  child: TimelineRow(
                                    index: i, // 🔑 NEW: Pass the index down for the animation math
                                    key: ValueKey(widget.template.layers[i].id), layer: widget.template.layers[i], template: widget.template,
                                    selected: widget.template.layers[i].id == widget.selectedLayerId, onTap: () => widget.onSelectLayer(widget.template.layers[i].id),
                                    onMoveUp: i > 0 ? () => widget.onMoveLayer(widget.template.layers[i].id, -1) : null,
                                    onMoveDown: i < widget.template.layers.length - 1 ? () => widget.onMoveLayer(widget.template.layers[i].id, 1) : null,
                                    isMoving: widget.movingLayerId == widget.template.layers[i].id, onDoneMoving: () => widget.onSetMovingLayer(null),
                                    onUpdateTiming: (start, duration) => widget.onUpdateLayerTiming(widget.template.layers[i].id, start, duration),
                                  ),
                                )),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // 2. The Fixed Center Playhead
              Positioned.fill(
                child: IgnorePointer(
                  child: Align(
                    alignment: Alignment.center, // 🔑 Dead center of the viewport
                    child: SizedBox(
                      width: 12,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(width: 12, height: 12, decoration: BoxDecoration(color: AppColors.primary, shape: BoxShape.circle)),
                          Expanded(child: Container(width: 2, color: AppColors.primary)),
                          Container(width: 12, height: 12, decoration: BoxDecoration(color: AppColors.primary, shape: BoxShape.circle)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class TimelineRow extends StatefulWidget {
  const TimelineRow({required this.index, required this.layer, required this.template, required this.selected, required this.onTap, this.onMoveUp, this.onMoveDown, required this.onUpdateTiming, required this.isMoving, required this.onDoneMoving, super.key});
  final int index;
  final CompositionLayer layer; final CompositionTemplate template; final bool selected; final VoidCallback onTap; final VoidCallback? onMoveUp; final VoidCallback? onMoveDown;
  final bool isMoving; final void Function(int startFrame, int duration) onUpdateTiming; final VoidCallback onDoneMoving;

  @override
  State<TimelineRow> createState() => _TimelineRowState();
}

class _TimelineRowState extends State<TimelineRow> {
  bool _isDraggingLeft = false;
  bool _isDraggingRight = false;
  bool _isDraggingBody = false;

  double _offsetY = 0.0;

  @override
  void didUpdateWidget(TimelineRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      final diff = oldWidget.index - widget.index;
      _offsetY = diff * 66.0;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _offsetY = 0.0);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.layer.startFrame / widget.template.durationInFrames;
    final width = widget.layer.durationInFrames / widget.template.durationInFrames;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      transform: Matrix4.translationValues(0, _offsetY, 0),
      child: InkWell(
        key: GlobalObjectKey(widget.layer.id),
        onTap: () {
          if (widget.isMoving) widget.onDoneMoving();
          else widget.onTap();
        },
        child: Container(
          margin: const EdgeInsets.only(bottom: Gap.sm), padding: const EdgeInsets.all(Gap.xs),
          decoration: BoxDecoration(color: widget.selected ? AppColors.backgroundAlt : AppColors.primary.withValues(alpha: 0.08), border: Border.all(color: widget.selected ? AppColors.primary : Colors.grey.withValues(alpha: 0.1)), borderRadius: BorderRadius.circular(Radii.sm)),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(widget.layer.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AppColors.textMuted, fontSize: 12))),
                        if (widget.isMoving) InkWell(onTap: widget.onDoneMoving, child: Icon(Icons.check_circle, color: AppColors.success, size: 16)),
                      ],
                    ),
                    const SizedBox(height: Gap.xs),
                    SizedBox(
                      height: 34,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          return Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                left: left * constraints.maxWidth, width: width * constraints.maxWidth, top: 4, bottom: 4,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onHorizontalDragStart: widget.isMoving ? (_) => setState(() => _isDraggingBody = true) : null,
                                  onHorizontalDragEnd: widget.isMoving ? (_) => setState(() => _isDraggingBody = false) : null,
                                  onHorizontalDragCancel: widget.isMoving ? () => setState(() => _isDraggingBody = false) : null,
                                  onHorizontalDragUpdate: widget.isMoving ? (details) {
                                    double fpsRatio = widget.template.durationInFrames / constraints.maxWidth;
                                    int frameDelta = (details.delta.dx * fpsRatio).round();
                                    if (frameDelta == 0) return;
                                    int newStart = (widget.layer.startFrame + frameDelta).clamp(0, widget.template.durationInFrames - widget.layer.durationInFrames);
                                    widget.onUpdateTiming(newStart, widget.layer.durationInFrames);
                                  } : null,
                                  child: Container(
                                    alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 6.0),
                                    decoration: BoxDecoration(color: colorFromHex(widget.layer.color), border: Border.all(color: Colors.grey.withValues(alpha: 0.25))),
                                    child: Text(widget.layer.reactComponent, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.grey, fontSize: 11, fontWeight: FontWeight.w700)),
                                  ),
                                ),
                              ),
                              if (widget.isMoving) ...[
                                Positioned(
                                  left: left * constraints.maxWidth, top: 4, bottom: 4, width: 20,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onHorizontalDragStart: (_) => setState(() => _isDraggingLeft = true),
                                    onHorizontalDragEnd: (_) => setState(() => _isDraggingLeft = false),
                                    onHorizontalDragCancel: () => setState(() => _isDraggingLeft = false),
                                    onHorizontalDragUpdate: (details) {
                                      double fpsRatio = widget.template.durationInFrames / constraints.maxWidth;
                                      int frameDelta = (details.delta.dx * fpsRatio).round();
                                      if (frameDelta == 0) return;
                                      int newStart = (widget.layer.startFrame + frameDelta).clamp(0, widget.template.durationInFrames - 5);
                                      int newDuration = (widget.layer.durationInFrames - (newStart - widget.layer.startFrame)).clamp(5, widget.template.durationInFrames);
                                      widget.onUpdateTiming(newStart, newDuration);
                                    },
                                    child: Container(decoration: BoxDecoration(color: AppColors.success), child: const Icon(Icons.chevron_left, color: Colors.white, size: 16)),
                                  ),
                                ),
                                Positioned(
                                  left: (left * constraints.maxWidth) + (width * constraints.maxWidth) - 20, top: 4, bottom: 4, width: 20,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onHorizontalDragStart: (_) => setState(() => _isDraggingRight = true),
                                    onHorizontalDragEnd: (_) => setState(() => _isDraggingRight = false),
                                    onHorizontalDragCancel: () => setState(() => _isDraggingRight = false),
                                    onHorizontalDragUpdate: (details) {
                                      double fpsRatio = widget.template.durationInFrames / constraints.maxWidth;
                                      int frameDelta = (details.delta.dx * fpsRatio).round();
                                      if (frameDelta == 0) return;
                                      int newDuration = (widget.layer.durationInFrames + frameDelta).clamp(5, widget.template.durationInFrames - widget.layer.startFrame);
                                      widget.onUpdateTiming(widget.layer.startFrame, newDuration);
                                    },
                                    child: Container(decoration: BoxDecoration(color: AppColors.success), child: const Icon(Icons.chevron_right, color: Colors.white, size: 16)),
                                  ),
                                ),
                              ]
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


class SampleFeedCard extends StatefulWidget {
  final CompositionTemplate composition;
  final ValueChanged<CompositionTemplate> onSelect;
  final bool isFocused;
  final bool isLibraryMode;
  final VoidCallback? onDelete;
  final ValueChanged<CompositionTemplate>? onInsert; // 🔑 NEW

  const SampleFeedCard({
    required this.composition,
    required this.onSelect,
    required this.isFocused,
    this.isLibraryMode = false,
    this.onDelete,
    this.onInsert, // 🔑 NEW
    super.key,
  });

  @override
  State<SampleFeedCard> createState() => _SampleFeedCardState();
}

class _SampleFeedCardState extends State<SampleFeedCard> {
  int _feedFrame = 0;
  Timer? _feedTimer;
  bool _isHydrated = false;
  late CompositionTemplate _localComp;
  bool _isPlaying = true;
  bool _userPaused = false; // 🔑 Respects manual pause taps

  @override
  void initState() {
    super.initState();
    _localComp = widget.composition.clone();
    _isPlaying = widget.isFocused;
    _hydrateSampleMedia();
    _startFeedPlayback();
  }

  @override
  void didUpdateWidget(SampleFeedCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isFocused != widget.isFocused) {
      if (!_userPaused) {
        setState(() => _isPlaying = widget.isFocused);
      }
    }
  }

  Future<void> _hydrateSampleMedia() async {
    try {
      final downloadDir = await getAppMediaDirectory();
      if (!await downloadDir.exists()) await downloadDir.create(recursive: true);

      for (var layer in _localComp.layers) {
        final rawContent = layer.content.isNotEmpty ? layer.content : (layer.sourceUrl ?? '');
        if (rawContent.isEmpty || rawContent.startsWith('assets/')) continue;

        final urls = rawContent.split('||');
        for (var url in urls) {
          url = url.trim();
          if (!url.startsWith('http')) continue;

          final urlHash = base64Url.encode(utf8.encode(url)).replaceAll('=', '');
          final isImage = layer.kind == LayerKind.image;
          String ext = isImage ? 'jpg' : 'mp4';
          if (url.toLowerCase().endsWith('.png')) ext = 'png';
          else if (url.toLowerCase().endsWith('.gif')) ext = 'gif';
          else if (url.toLowerCase().endsWith('.webp')) ext = 'webp';

          final fileName = isImage ? 'image_$urlHash.$ext' : 'media_$urlHash.$ext';
          final targetFile = File('${downloadDir.path}/$fileName');

          if (!await targetFile.exists() || await targetFile.length() == 0) {
            try {
              if (isImage || (!url.contains('youtube.com') && !url.contains('youtu.be'))) {
                final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
                if (response.statusCode == 200) await targetFile.writeAsBytes(response.bodyBytes);
              } else {
                final yt = YoutubeExplode();
                try {
                  final manifest = await yt.videos.streamsClient.getManifest(url);
                  final streamInfo = manifest.muxed.withHighestBitrate();
                  final stream = yt.videos.streamsClient.get(streamInfo);
                  final fileStream = targetFile.openWrite();
                  await stream.pipe(fileStream);
                  await fileStream.flush();
                  await fileStream.close();
                } finally { yt.close(); }
              }
            } catch (_) { continue; }
          }

          if (await targetFile.exists() && await targetFile.length() > 0) {
            layer.content = targetFile.path;
            break;
          }
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _isHydrated = true);
  }

  void _startFeedPlayback() {
    _feedTimer?.cancel();
    final fps = math.max(15, _localComp.fps);
    _feedTimer = Timer.periodic(Duration(milliseconds: (1000 / fps).round()), (_) {
      if (!mounted || !_isPlaying) return;
      setState(() {
        _feedFrame = (_feedFrame >= _localComp.durationInFrames) ? 0 : _feedFrame + 1;
      });
    });
  }

  @override
  void dispose() {
    _feedTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final comp = _localComp;
    final aspect = (comp.width > 0 && comp.height > 0) ? (comp.width / comp.height) : 9 / 16;
    final clampedAspect = aspect.clamp(9 / 16, 16 / 9);

    return Container(
      margin: const EdgeInsets.only(bottom: Gap.xl),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: Colors.grey.withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(color: AppColors.shadow(0.35), blurRadius: 18, offset: const Offset(0, 8)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Sample Info & Aspect Ratio
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.md, vertical: Gap.sm),
            child: Row(
              children: [
                // 🔑 FIX 1: Wrap the left side of the header in Expanded
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: comp.palette.length >= 2
                                ? [colorFromHex(comp.palette[0]), colorFromHex(comp.palette[1])]
                                : [AppColors.primary, AppColors.primarySoft],
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.movie_filter, color: Colors.white, size: 16),
                      ),
                      const SizedBox(width: Gap.sm),
                      // 🔑 FIX 2: Wrap the Text column in Expanded so it can accurately calculate overflow boundaries
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                comp.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis, // 🔑 Truncates long filenames safely
                                style: TextStyle(color: AppColors.text, fontWeight: FontWeight.bold, fontSize: 15)
                            ),
                            Text(
                                '${comp.durationSeconds.g}s · ${comp.fps} FPS',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis, // 🔑 Truncates stats safely
                                style: TextStyle(color: AppColors.textMuted, fontSize: 11)
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (!widget.isLibraryMode && kProVideoTemplateIds.contains(comp.id)) ...[const SizedBox(width: Gap.sm), const ProBadge()],
                const SizedBox(width: Gap.sm),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSoft,
                    borderRadius: BorderRadius.circular(Radii.pill),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(comp.aspectRatio, style: TextStyle(color: AppColors.text, fontSize: 11, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),

          // Main Live Canvas Stage
          AspectRatio(
            aspectRatio: clampedAspect,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              color: AppColors.backgroundAlt,
              child: CompositionPreview(
                currentFrame: _feedFrame,
                template: comp,
                isMiniPreview: true,
                isPlaying: _isPlaying,
                parentIsEditing: false,
                isTimelineVisible: false,
                selectedLayerId: null,
                currentCode: generateCompositionCode(comp),
                mediaRefreshKey: 0,
                onSelectLayer: (_) {},
                onEditingChange: (_, __) {},
                onEditStart: () {},
                onAddLayerPress: () {},
                onRenderPress: () {},
                onTogglePlayback: () => setState(() {
                  _isPlaying = !_isPlaying;
                  _userPaused = !_isPlaying;
                }),
                onToggleTimeline: () {},
                onUndoPress: () {},
                onRedoPress: () {},
                canUndo: false,
                canRedo: false,
                onEditEnd: () {},
                onScrubFrame: (f) => setState(() => _feedFrame = f),
                onDeleteLayer: (_) {},
              ),
            ),
          ),

          // Description & Action Bar
          Padding(
            padding: const EdgeInsets.all(Gap.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (comp.description.isNotEmpty)
                  Text(
                    comp.description,
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12, height: 1.35),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis, // Description was already truncated
                  ),
                const SizedBox(height: Gap.md),
                Row(
                  children: [
                    Row(
                      children: [
                        for (final swatch in comp.palette)
                          Container(
                            width: 14,
                            height: 14,
                            margin: const EdgeInsets.only(right: 5),
                            decoration: BoxDecoration(color: colorFromHex(swatch), shape: BoxShape.circle),
                          ),
                      ],
                    ),
                    const Spacer(),
                    if (widget.isLibraryMode) ...[
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                        tooltip: 'Delete Video',
                        onPressed: () async {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              backgroundColor: AppColors.surfaceSoft,
                              title: Text('Delete Video?', style: TextStyle(color: AppColors.text)),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel', style: TextStyle(color: AppColors.textMuted))),
                                ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent), onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: Colors.white))),
                              ],
                            ),
                          );
                          if (confirm == true) widget.onDelete?.call();
                        },
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: Gap.sm),
                        child: TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.pill)),
                          ),
                          onPressed: () => widget.onInsert?.call(_localComp),
                          child: const Text('Insert', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                        ),
                      ),
                    ],
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.pill)),
                        elevation: 0,
                      ),
                      onPressed: () => widget.onSelect(_localComp),
                      child: Text(
                        widget.isLibraryMode ? 'Open Video' : 'Use Template',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                        maxLines: 1, // 🔑 Ensures button text doesn't stack if screen gets weirdly small
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


class TemplateTile extends StatelessWidget {
  const TemplateTile({required this.composition, required this.selected, required this.onTap, required this.onLongPress, super.key});
  final CompositionTemplate composition; final bool selected; final VoidCallback onTap; final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap, onLongPress: onLongPress,
      child: Container(
        margin: const EdgeInsets.only(bottom: Gap.md), padding: const EdgeInsets.all(Gap.md),
        decoration: BoxDecoration(color: AppColors.surfaceSoft, border: Border.all(color: selected ? AppColors.primary : AppColors.border)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(child: Text(composition.title, style: const TextStyle(fontWeight: FontWeight.w800), maxLines: 1, overflow: TextOverflow.ellipsis)),
                  const SizedBox(width: Gap.sm),
                  Chip(label: Text(composition.aspectRatio))
                ]
            ),
            const SizedBox(height: Gap.xs),
            Text(composition.description, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
            const SizedBox(height: Gap.sm),
            Row(children: [for (final swatch in composition.palette) Container(width: 34, height: 14, margin: const EdgeInsets.only(right: Gap.xs), decoration: BoxDecoration(color: colorFromHex(swatch), borderRadius: BorderRadius.circular(Radii.pill)))]),
          ],
        ),
      ),
    );
  }
}

// ==========================================
// SECTION 9: DEFAULT DATA & TEMPLATES
// ==========================================

CompositionLayer makeTemplateLayer(String id, String name, LayerKind kind, String color, String content, String reactComponent, String graphicSourceCode, int startFrame, int durationInFrames, int lane, double x, double y, double width, double height, double opacity, double scale, double rotation, double fontSize, double borderRadius, double borderWidth, double volume, List<Keyframe> keyframes) {
  return CompositionLayer(id: id, name: name, kind: kind, color: color, content: content, reactComponent: reactComponent, startFrame: startFrame, durationInFrames: durationInFrames, lane: lane, style: LayerStyleModel(x: x, y: y, width: width, height: height, opacity: opacity, scale: scale, rotation: rotation, fontSize: fontSize, borderRadius: borderRadius, borderWidth: borderWidth, borderColor: '#00000000', volume: volume), keyframes: keyframes,
    // 🔑 THE MAGIC: Automatically flags web links so the Hydration Engine downloads them!
    sourceUrl: content.startsWith('http') ? content : null,
  );
}



CompositionLayer createLayer(LayerKind kind, int lane, int durationInFrames, {int fps = 30}) {
  // 🔑 Autocap and Filter layers always start at frame 0 and span the whole video by default
  final startFrame = (kind == LayerKind.filter || kind == LayerKind.autocap) ? 0 : (lane * 12).clamp(0, (durationInFrames - 30).clamp(0, durationInFrames)).toInt();
  final layerDuration = (kind == LayerKind.filter || kind == LayerKind.autocap) ? durationInFrames : (durationInFrames - startFrame).clamp(24, durationInFrames).toInt();
  final label = '${kind.name[0].toUpperCase()}${kind.name.substring(1)}';

  final color = switch (kind) { LayerKind.audio => '#00000000', LayerKind.image => '#00000000', LayerKind.shape => '#00000000', LayerKind.text => '#00000000', LayerKind.video => '#00000000', LayerKind.graphic => '#00000000', LayerKind.sticker => '#00000000', LayerKind.filter => '#00000000', LayerKind.autocap => '#00000000' };
  final content = switch (kind) { LayerKind.audio => 'Audio soundtrack', LayerKind.image => 'Image asset', LayerKind.shape => 'Shape overlay', LayerKind.text => 'Editable text', LayerKind.video => 'Video clip', LayerKind.graphic => 'Graphic', LayerKind.sticker => 'Sticker asset', LayerKind.filter => 'Grayscale', LayerKind.autocap => '{"style":"hormozi","captions":[]}' };

  final defaultBorderWidth = kind == LayerKind.shape ? 3.0 : 0.0;
  final defaultBorderColor = kind == LayerKind.shape ? '#FACC15' : '#00000000';

  double initWidth = 72.0;
  double initHeight = 30.0;
  double initX = 10.0;
  double initY = (14 + lane * 12).clamp(0, 86).toDouble();

  if (kind == LayerKind.audio) {
    initWidth = 0.0;
    initHeight = 0.0;
  } else if (kind == LayerKind.autocap) {
    initWidth = 90.0;
    initHeight = 18.0;
    initX = 5.0;
    initY = 70.0;
  } else if (kind == LayerKind.filter) {
    initWidth = 100.0;
    initHeight = 100.0;
    initX = 0.0;
    initY = 0.0;
  } else if (kind == LayerKind.sticker) {
    initWidth = 40.0;
    initHeight = 40.0;
    initX = 55.0;
    initY = 55.0;
  } else if (kind == LayerKind.video || kind == LayerKind.image || kind == LayerKind.graphic) {
    initWidth = 98.0;
    initHeight = 98.0;
    initX = 1.0;
    initY = 1.0;
  }

  final style = LayerStyleModel(
    x: initX, y: initY, width: initWidth, height: initHeight,
    opacity: 1, scale: 1, rotation: 0,
    fontSize: kind == LayerKind.text ? 42 : (kind == LayerKind.autocap ? 12 : 24),
    borderRadius: 0, borderWidth: defaultBorderWidth, borderColor: defaultBorderColor,
    volume: 0.75,
    fontColor: kind == LayerKind.text ? '#39FF14' : '#FFFFFF',
    fontStyle: kind == LayerKind.text ? 'bold' : 'normal',
  );

  final layer = CompositionLayer(
    id: '${kind.name}-${DateTime.now().millisecondsSinceEpoch}-$lane',
    name: '$label layer ${lane + 1}',
    kind: kind,
    content: content,
    color: color,
    reactComponent: '${label}Layer',
    startFrame: startFrame,
    durationInFrames: layerDuration,
    lane: lane,
    style: style,
    keyframes: [],
  );

  // 🔑 FIX: Randomly select between Fade and Slide transitions as the default
  final random = math.Random();
  final intros = ['Fade In', 'Slide In (Left)', 'Slide In (Right)'];
  final outros = ['Fade Out', 'Slide Out (Left)', 'Slide Out (Right)'];

  if (kind == LayerKind.filter || kind == LayerKind.autocap) {
    layer.introAnimation = 'None';
    layer.outroAnimation = 'None';
  } else {
    layer.introAnimation = intros[random.nextInt(intros.length)];
    layer.outroAnimation = outros[random.nextInt(outros.length)];
  }

  // Automatically populate the selected keyframes upon creation!
  applyLayerTransitions(layer, fps);

  return layer;
}



CompositionTemplate createBlankComposition(String title, int width, int height, int fps, double durationSeconds, String aspectRatio) {
  final safeFps = fps.clamp(1, 120).toInt(); final safeDuration = durationSeconds <= 0 ? 1.0 : durationSeconds; final durationInFrames = (safeFps * safeDuration).round();
  return CompositionTemplate(id: 'custom-${DateTime.now().millisecondsSinceEpoch}', title: title.trim().isEmpty ? 'Untitled video' : title.trim(), description: '', aspectRatio: aspectRatio, width: width.clamp(1, 10000).toInt(), height: height.clamp(1, 10000).toInt(), fps: safeFps, durationSeconds: safeDuration, durationInFrames: durationInFrames, palette: const ['#7C3AED', '#06B6D4', '#F97316'], layers: []);
}

/// ClipChop Pro: 4K ("Archive master") and any custom size above 1080p need Pro.
bool renderTemplateNeedsPro(RenderTemplate t) {
  if (t.id == 'archive') return true;
  if (t.id == 'custom') {
    final dims = t.resolution.split('x').map((v) => int.tryParse(v) ?? 0).toList();
    return dims.any((d) => d > 1920);
  }
  return false;
}

final renderTemplates = [
  RenderTemplate(id: 'mobile-fast', label: 'Mobile preview', resolution: '720p', codec: 'h264', bitrate: ''),
  RenderTemplate(id: 'social-hq', label: 'Social HQ', resolution: '1080p', codec: 'h264', bitrate: ''),
  RenderTemplate(id: 'archive', label: 'Archive master', resolution: '4K', codec: 'h265', bitrate: ''),
];




final templates = [
  CompositionTemplate(
    id: 'viral-podcast-short',
    title: 'Viral Podcast Short',
    description: 'The standard TikTok/Reels format. High-contrast captions over a slightly darkened background with a slow cinematic zoom.',
    aspectRatio: '9:16', width: 1080, height: 1920, fps: 30, durationSeconds: 10, durationInFrames: 300,
    palette: const ['#000000', '#39FF14', '#FACC15'],
    layers: [
      // 🔑 Online MP4 Link (Fast Google Sample Video) with 2 fallbacks
      makeTemplateLayer('pod-video', 'Speaker Footage', LayerKind.video, '#000000',
          'https://www.youtube.com/watch?v=BXV-3dkQZYk||https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/TearsOfSteel.mp4||https://www.youtube.com/watch?v=UF8uR6Z6KLc||https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4',
          'VideoLayer', '', 0, 300, 0, 0, 0, 100, 100, 1, 1, 0, 18, 0, 0, 1.0, [
            Keyframe(frame: 0, opacity: 1, scale: 1.0),
            Keyframe(frame: 300, opacity: 1, scale: 1.15)
          ]),
      // Dark gradient overlay at the bottom for text readability
      makeTemplateLayer('pod-overlay', 'Dark Fade', LayerKind.shape, '#000000', 'Overlay', 'ShapeLayer', '', 0, 300, 1, 0, 55, 100, 30, 0.75, 1, 0, 16, 0, 0, 0, [
        Keyframe(frame: 0, opacity: 0),
        Keyframe(frame: 15, opacity: 1),
        Keyframe(frame: 30, opacity: 1),
        Keyframe(frame: 140, opacity: 1),
        Keyframe(frame: 150, opacity: 0)
      ]),
      // Hook Part 1: Clean White Bold Text
      makeTemplateLayer('pod-cap1', 'Caption 1', LayerKind.text, '#00000000', 'ONE HABIT THAT', 'HeadlineLayer', '', 15, 135, 2, 10, 58, 80, 10, 1, 1, 0, 60, 0, 0, 0, [
        Keyframe(frame: 15, opacity: 0, scale: 0.8, translateY: 10),
        Keyframe(frame: 25, opacity: 1, scale: 1.05, translateY: 0),
        Keyframe(frame: 30, opacity: 1, scale: 1.0, translateY: 0),
        Keyframe(frame: 140, opacity: 1, scale: 1.0, translateY: 0),
        Keyframe(frame: 150, opacity: 0, scale: 0.9, translateY: -5)
      ])..style.fontColor = '#FFFFFF'..style.fontStyle = 'bold',

      // Hook Part 2: Pops in slightly later, Bright Neon Green
      makeTemplateLayer('pod-cap2', 'Caption 2', LayerKind.text, '#00000000', 'CHANGES', 'HeadlineLayer', '', 35, 115, 3, 10, 66, 80, 10, 1, 1, 0, 65, 0, 0, 0, [
        Keyframe(frame: 35, opacity: 0, scale: 0.5, translateY: 15),
        Keyframe(frame: 45, opacity: 1, scale: 1.1, translateY: 0),
        Keyframe(frame: 50, opacity: 1, scale: 1.0, translateY: 0),
        Keyframe(frame: 140, opacity: 1, scale: 1.0, translateY: 0),
        Keyframe(frame: 150, opacity: 0, scale: 0.9, translateY: -5)
      ])..style.fontColor = '#39FF14'..style.fontStyle = 'bold',

      // Hook Part 3: Delayed punchline in Yellow
      makeTemplateLayer('pod-cap3', 'Caption 3', LayerKind.text, '#00000000', 'EVERYTHING 🤯', 'HeadlineLayer', '', 55, 95, 4, 10, 74, 80, 10, 1, 1, 0, 65, 0, 0, 0, [
        Keyframe(frame: 55, opacity: 0, scale: 0.5, translateY: 15),
        Keyframe(frame: 65, opacity: 1, scale: 1.1, translateY: 0),
        Keyframe(frame: 70, opacity: 1, scale: 1.0, translateY: 0),
        Keyframe(frame: 140, opacity: 1, scale: 1.0, translateY: 0),
        Keyframe(frame: 150, opacity: 0, scale: 0.9, translateY: -5)
      ])..style.fontColor = '#FACC15'..style.fontStyle = 'bold',
    ],
  ),

  CompositionTemplate(
    id: 'snappy-ecommerce-sale',
    title: 'Snappy Sale Promo',
    description: 'A vibrant, fast-paced 1:1 square promo for Instagram feeds. Bold typography and bouncy product reveals.',
    aspectRatio: '1:1', width: 1080, height: 1080, fps: 30, durationSeconds: 6, durationInFrames: 180,
    palette: const ['#8B5CF6', '#39FF14', '#FFFFFF'],
    layers: [
      // Vibrant solid background
      makeTemplateLayer('ecom-bg', 'Brand Background', LayerKind.shape, '#F5F3FF', 'Background', 'ShapeLayer', '', 0, 180, 0, 0, 0, 100, 100, 1, 1, 0, 16, 0, 0, 0, [
        Keyframe(frame: 0, opacity: 1)
      ]),
      // 🔑 Added 2 Unsplash fallbacks just in case the first shoe gets removed/rate-limited
      makeTemplateLayer('ecom-product', 'Product Cutout', LayerKind.image, '#00000000',
          'https://images.unsplash.com/photo-1542291026-7eec264c27ff?q=80&w=1080&auto=format&fit=crop||https://images.unsplash.com/photo-1608231387042-66d1773070a5?q=80&w=1080&auto=format&fit=crop||https://images.unsplash.com/photo-1525966222134-fcfa99b8ae77?q=80&w=1080&auto=format&fit=crop',
          'ImageLayer', '', 15, 165, 1, 20, 15, 60, 60, 1, 1, 0, 16, 0, 0, 0, [
            Keyframe(frame: 15, opacity: 0, scale: 0.0, rotation: -15),
            Keyframe(frame: 35, opacity: 1, scale: 1.15, rotation: 5),
            Keyframe(frame: 45, opacity: 1, scale: 1.0, rotation: 0)
          ]),
      // Text sliding in from the left
      makeTemplateLayer('ecom-text1', 'Flash Text 1', LayerKind.text, '#00000000', 'POV:', 'HeadlineLayer', '', 40, 140, 2, 10, 70, 80, 10, 1, 1, 0, 60, 0, 0, 0, [
        Keyframe(frame: 40, opacity: 0, translateX: -20),
        Keyframe(frame: 55, opacity: 1, translateX: 0)
      ])..style.fontColor = '#475569'..style.fontStyle = 'bold',

      // Text 2: Neon Green highlight sliding in from the right
      makeTemplateLayer('ecom-text2', 'Flash Text 2', LayerKind.text, '#00000000', 'RUN FOR IT ✨', 'HeadlineLayer', '', 50, 130, 3, 10, 78, 80, 10, 1, 1, 0, 60, 0, 0, 0, [
        Keyframe(frame: 50, opacity: 0, translateX: 20),
        Keyframe(frame: 65, opacity: 1, translateX: 0)
      ])..style.fontColor = '#39FF14'..style.fontStyle = 'bold',

      // Badge dropping in as a solid pill block (Dark background, white text)
      makeTemplateLayer('ecom-text3', 'Discount Badge', LayerKind.text, '#111827', ' RESTOCK JUST DROPPED ', 'TitleLayer', '', 65, 115, 4, 10, 88, 80, 8, 1, 1, 0, 32, 10, 0, 0, [
        Keyframe(frame: 65, opacity: 0, translateY: 10),
        Keyframe(frame: 75, opacity: 1, translateY: 0)
      ])..style.fontColor = '#FFFFFF'..style.fontStyle = 'bold',
    ],
  ),

  CompositionTemplate(
    id: 'cinematic-vlog-intro',
    title: 'Cinematic Vlog Intro',
    description: 'Wide 16:9 format with elegant, slow-fading tracking text. Perfect for travel videos and YouTube intros.',
    aspectRatio: '16:9', width: 1920, height: 1080, fps: 24, durationSeconds: 8, durationInFrames: 192,
    palette: const ['#020617', '#06B6D4', '#FFFFFF'],
    layers: [
      // 🔑 Added direct MP4 fallback + another YouTube nature fallback
      makeTemplateLayer('vlog-video', 'Landscape Aerial', LayerKind.video, '#00000000',
          'https://www.youtube.com/watch?v=LXb3EKWsInQ||https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerJoyrides.mp4||https://www.youtube.com/watch?v=W0LHTWG-UmQ',
          'VideoLayer', '', 0, 192, 0, 0, 0, 100, 100, 1, 1, 0, 18, 0, 0, 0.8, [
            Keyframe(frame: 0, opacity: 0, scale: 1.15),
            Keyframe(frame: 24, opacity: 1, scale: 1.12),
            Keyframe(frame: 192, opacity: 1, scale: 1.0)
          ]),
      // Global cinematic dimming
      makeTemplateLayer('vlog-dim', 'Cinematic Dim', LayerKind.shape, '#020617', 'Overlay', 'ShapeLayer', '', 0, 192, 1, 0, 0, 100, 100, 0.35, 1, 0, 16, 0, 0, 0, [
        Keyframe(frame: 0, opacity: 0),
        Keyframe(frame: 24, opacity: 0.35)
      ]),
      // Elegant Title with wide tracking
      makeTemplateLayer('vlog-title', 'Main Location', LayerKind.text, '#00000000', 'U N D I S C O V E R E D', 'HeadlineLayer', '', 36, 156, 2, 0, 42, 100, 20, 1, 1, 0, 84, 0, 0, 0, [
        Keyframe(frame: 36, opacity: 0, scale: 0.95),
        Keyframe(frame: 84, opacity: 1, scale: 1.0),
        Keyframe(frame: 170, opacity: 1, scale: 1.02),
        Keyframe(frame: 192, opacity: 0, scale: 1.05)
      ])..style.fontColor = '#FFFFFF',

      // Subtitle Part 1 (Italic, Subtle Grey)
      makeTemplateLayer('vlog-subtitle1', 'Chapter Subtitle 1', LayerKind.text, '#00000000', 'LOST', 'TextLayer', '', 60, 132, 3, 0, 58, 100, 15, 1, 1, 0, 32, 0, 0, 0, [
        Keyframe(frame: 60, opacity: 0, translateY: 5),
        Keyframe(frame: 96, opacity: 1, translateY: 0),
        Keyframe(frame: 170, opacity: 1, translateY: 0),
        Keyframe(frame: 192, opacity: 0, translateY: -5)
      ])..style.fontColor = '#475569'..style.fontStyle = 'italic',

      // Subtitle Part 2 (Bold, Neon Cyan pop!)
      makeTemplateLayer('vlog-subtitle2', 'Chapter Subtitle 2', LayerKind.text, '#00000000', 'IN THE RIGHT DIRECTION', 'TextLayer', '', 76, 120, 5, 0, 72, 100, 10, 1, 1, 0, 32, 0, 0, 0, [
        Keyframe(frame: 76, opacity: 0, translateY: 5),
        Keyframe(frame: 96, opacity: 1, translateY: 0),
        Keyframe(frame: 170, opacity: 1, translateY: 0),
        Keyframe(frame: 192, opacity: 0, translateY: -5)
      ])..style.fontColor = '#049EB8'..style.fontStyle = 'bold',
    ],
  ),

  CompositionTemplate(
    id: 'elegant-portfolio-showcase',
    title: 'Elegant Portfolio',
    description: 'A minimalist vertical design splitting the screen between a crisp media frame and clean typography.',
    aspectRatio: '9:16', width: 1080, height: 1920, fps: 30, durationSeconds: 7, durationInFrames: 210,
    palette: const ['#FFFFFF', '#1F2937', '#D4AF37'],
    layers: [
      // Clean off-white background
      makeTemplateLayer('port-bg', 'Canvas Background', LayerKind.shape, '#F3F4F6', 'Background', 'ShapeLayer', '', 0, 210, 0, 0, 0, 100, 100, 1, 1, 0, 16, 0, 0, 0, [
        Keyframe(frame: 0, opacity: 1)
      ]),
      // Chained 3 reliable fallback links (Google Sample -> YouTube Nature -> Google Sample)
      makeTemplateLayer('port-media', 'Showcase Media', LayerKind.video, '#00000000',
          'https://www.youtube.com/shorts/KOA1_SpWduk||https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4||https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/Sintel.mp4',
          'VideoLayer', '', 15, 195, 1, 10, 10, 80, 45, 1, 1, 0, 16, 24, 0, 0.5, [
            Keyframe(frame: 15, opacity: 0, translateY: 10),
            Keyframe(frame: 35, opacity: 1, translateY: 0)
          ]),
      // High-end bold dark typography
      makeTemplateLayer('port-title', 'Project Name', LayerKind.text, '#00000000', 'V I S I O N A R Y', 'HeadlineLayer', '', 30, 180, 2, 10, 60, 80, 10, 1, 1, 0, 56, 0, 0, 0, [
        Keyframe(frame: 30, opacity: 0, translateY: 5),
        Keyframe(frame: 50, opacity: 1, translateY: 0)
      ])..style.fontColor = '#111827'..style.fontStyle = 'bold',

      // Normal text
      makeTemplateLayer('port-desc1', 'Description', LayerKind.text, '#00000000', 'Where brutalism meets', 'TextLayer', '', 40, 170, 3, 10, 68, 80, 10, 1, 1, 0, 32, 0, 0, 0, [
        Keyframe(frame: 40, opacity: 0, translateY: 5),
        Keyframe(frame: 60, opacity: 1, translateY: 0)
      ])..style.fontColor = '#4B5563',

      // Aesthetic "Luxury" Gold italic finish
      makeTemplateLayer('port-desc2', 'Description', LayerKind.text, '#00000000', 'quiet luxury', 'TextLayer', '', 70, 160, 5, 10, 78, 80, 10, 1, 1, 0, 32, 0, 0, 0, [
        Keyframe(frame: 70, opacity: 0, translateY: 5),
        Keyframe(frame: 85, opacity: 0.5, translateY: 0),
        Keyframe(frame: 100, opacity: 1, translateY: 0)
      ])..style.fontColor = '#D4AF37'..style.fontStyle = 'italic',
      
    ],
  ),
];



final Map<String, List<RemotionTemplate>> hardcodedTemplates = {
  'Background': [
    RemotionTemplate(id: 'bokeh-circles', title: 'Bokeh Circles', category: 'Background', previewUrl: '', jsonConfig: '{"type":"bokeh-circles"}'),
    RemotionTemplate(id: 'geometric-patterns', title: 'Geometric Patterns', category: 'Background', previewUrl: '', jsonConfig: '{"type":"geometric-patterns"}'),
    RemotionTemplate(id: 'gradient-shift', title: 'Gradient Shift', category: 'Background', previewUrl: '', jsonConfig: '{"type":"gradient-shift"}'),
    RemotionTemplate(id: 'grid-pulse', title: 'Grid Pulse', category: 'Background', previewUrl: '', jsonConfig: '{"type":"grid-pulse"}'),
    RemotionTemplate(id: 'liquid-wave', title: 'Liquid Wave', category: 'Background', previewUrl: '', jsonConfig: '{"type":"liquid-wave"}'),
    //TBD RemotionTemplate(id: 'matrix-rain', title: 'Matrix Rain', category: 'Background', previewUrl: '', jsonConfig: '{"type":"matrix-rain"}'),
    RemotionTemplate(id: 'noise-grain', title: 'Noise Grain', category: 'Background', previewUrl: '', jsonConfig: '{"type":"noise-grain"}'),
    //TBD RemotionTemplate(id: 'pixel-transition', title: 'Pixel Transition', category: 'Background', previewUrl: '', jsonConfig: '{"type":"pixel-transition"}'),
    RemotionTemplate(id: 'starfield', title: 'Starfield', category: 'Background', previewUrl: '', jsonConfig: '{"type":"starfield"}'),
  ],
  'Text': [
    RemotionTemplate(id: 'animated-text', title: 'Animated Text', category: 'Text', previewUrl: '', jsonConfig: '{"type":"animated-text"}'),
    RemotionTemplate(id: 'bounce-text', title: 'Bounce Text', category: 'Text', previewUrl: '', jsonConfig: '{"type":"bounce-text"}'),
    RemotionTemplate(id: 'bubble-pop-text', title: 'Bubble Pop Text', category: 'Text', previewUrl: '', jsonConfig: '{"type":"bubble-pop-text"}'),
    RemotionTemplate(id: 'floating-bubble-text', title: 'Floating Text Chip', category: 'Text', previewUrl: '', jsonConfig: '{"type":"floating-bubble-text"}'),
    RemotionTemplate(id: 'glitch-text', title: 'Glitch Text', category: 'Text', previewUrl: '', jsonConfig: '{"type":"glitch-text"}'),
    RemotionTemplate(id: 'popping-text', title: 'Popping Scale Text', category: 'Text', previewUrl: '', jsonConfig: '{"type":"popping-text"}'),
    RemotionTemplate(id: 'pulsing-text', title: 'Pulsing Text', category: 'Text', previewUrl: '', jsonConfig: '{"type":"pulsing-text"}'),
    RemotionTemplate(id: 'slide-text', title: 'Slide Text', category: 'Text', previewUrl: '', jsonConfig: '{"type":"slide-text"}'),
    RemotionTemplate(id: 'typewriter-subtitle', title: 'Typewriter Subtitle', category: 'Text', previewUrl: '', jsonConfig: '{"type":"typewriter-subtitle"}'),
  ],
  'Intro & Outro': [
    RemotionTemplate(id: 'chapter-title', title: 'Chapter Title', category: 'Intro & Outro', previewUrl: '', jsonConfig: '{"type":"chapter-title"}'),
    RemotionTemplate(id: 'cinematic-title-intro', title: 'Cinematic Title Intro', category: 'Intro & Outro', previewUrl: '', jsonConfig: '{"type":"cinematic-title-intro"}'),
    RemotionTemplate(id: 'countdown-intro', title: 'Countdown Intro', category: 'Intro & Outro', previewUrl: '', jsonConfig: '{"type":"countdown-intro"}'),
    RemotionTemplate(id: 'credits-roll', title: 'Credits Roll', category: 'Intro & Outro', previewUrl: '', jsonConfig: '{"type":"credits-roll"}'),
    RemotionTemplate(id: 'end-card', title: 'End Card', category: 'Intro & Outro', previewUrl: '', jsonConfig: '{"type":"end-card"}'),
    RemotionTemplate(id: 'lower-third', title: 'Lower Third', category: 'Intro & Outro', previewUrl: '', jsonConfig: '{"type":"lower-third"}'),
    RemotionTemplate(id: 'quote-card', title: 'Quote Card', category: 'Intro & Outro', previewUrl: '', jsonConfig: '{"type":"quote-card"}'),
    RemotionTemplate(id: 'subscribe-reminder', title: 'Subscribe Reminder', category: 'Intro & Outro', previewUrl: '', jsonConfig: '{"type":"subscribe-reminder"}'),
    RemotionTemplate(id: 'title-split', title: 'Title Split', category: 'Intro & Outro', previewUrl: '', jsonConfig: '{"type":"title-split"}'),
  ],
  'Image & Media': [
    RemotionTemplate(id: 'gallery-grid', title: 'Gallery Grid', category: 'Image & Media', previewUrl: '', jsonConfig: '{"type":"gallery-grid"}'),
    RemotionTemplate(id: 'image-carousel', title: 'Image Carousel', category: 'Image & Media', previewUrl: '', jsonConfig: '{"type":"image-carousel"}'),
    RemotionTemplate(id: 'image-comparison-slider', title: 'Image Comparison Slider', category: 'Image & Media', previewUrl: '', jsonConfig: '{"type":"image-comparison-slider"}'),
    RemotionTemplate(id: 'image-zoom-reveal', title: 'Image Zoom Reveal', category: 'Image & Media', previewUrl: '', jsonConfig: '{"type":"image-zoom-reveal"}'),
    RemotionTemplate(id: 'masonry-gallery', title: 'Masonry Gallery', category: 'Image & Media', previewUrl: '', jsonConfig: '{"type":"masonry-gallery"}'),
    RemotionTemplate(id: 'photo-stack', title: 'Photo Stack', category: 'Image & Media', previewUrl: '', jsonConfig: '{"type":"photo-stack"}'),
    RemotionTemplate(id: 'picture-in-picture', title: 'Picture in Picture', category: 'Image & Media', previewUrl: '', jsonConfig: '{"type":"picture-in-picture"}'),
    RemotionTemplate(id: 'polaroid-frame', title: 'Polaroid Frame', category: 'Image & Media', previewUrl: '', jsonConfig: '{"type":"polaroid-frame"}'),
    RemotionTemplate(id: 'split-screen', title: 'Split Screen', category: 'Image & Media', previewUrl: '', jsonConfig: '{"type":"split-screen"}'),
  ],
  'Charts & Data': [
    RemotionTemplate(id: 'bar-chart', title: 'Bar Chart', category: 'Charts & Data', previewUrl: '', jsonConfig: '{"type":"chart-animation"}'),
    RemotionTemplate(id: 'line-chart', title: 'Line Chart', category: 'Charts & Data', previewUrl: '', jsonConfig: '{"type":"line-chart"}'),
    RemotionTemplate(id: 'pie-chart', title: 'Pie Chart', category: 'Charts & Data', previewUrl: '', jsonConfig: '{"type":"pie-chart"}'),
    RemotionTemplate(id: 'donut-chart', title: 'Donut Chart', category: 'Charts & Data', previewUrl: '', jsonConfig: '{"type":"donut-chart"}'),
    RemotionTemplate(id: 'area-chart', title: 'Area Chart', category: 'Charts & Data', previewUrl: '', jsonConfig: '{"type":"area-chart"}'),
    RemotionTemplate(id: 'progress-bars', title: 'Progress Bars', category: 'Charts & Data', previewUrl: '', jsonConfig: '{"type":"progress-bars"}'),
    RemotionTemplate(id: 'stat-counter', title: 'Stat Counter', category: 'Charts & Data', previewUrl: '', jsonConfig: '{"type":"stat-counter"}'),
    RemotionTemplate(id: 'comparison-chart', title: 'Comparison Chart', category: 'Charts & Data', previewUrl: '', jsonConfig: '{"type":"comparison-chart"}'),
    RemotionTemplate(id: 'circular-progress', title: 'Circular Progress', category: 'Charts & Data', previewUrl: '', jsonConfig: '{"type":"circular-progress"}'),
  ],
  'Transition': [
    RemotionTemplate(id: 'blinds-transition', title: 'Blinds Transition', category: 'Transition', previewUrl: '', jsonConfig: '{"type":"blinds-transition"}'),
    RemotionTemplate(id: 'clock-wipe', title: 'Clock Wipe', category: 'Transition', previewUrl: '', jsonConfig: '{"type":"clock-wipe"}'),
    RemotionTemplate(id: 'cross-dissolve', title: 'Cross Dissolve', category: 'Transition', previewUrl: '', jsonConfig: '{"type":"cross-dissolve"}'),
    RemotionTemplate(id: 'fade-through-black', title: 'Fade Through Black', category: 'Transition', previewUrl: '', jsonConfig: '{"type":"fade-through-black"}'),
    RemotionTemplate(id: 'iris-transition', title: 'Iris Transition', category: 'Transition', previewUrl: '', jsonConfig: '{"type":"iris-transition"}'),
    RemotionTemplate(id: 'morph-transition', title: 'Morph Transition', category: 'Transition', previewUrl: '', jsonConfig: '{"type":"morph-transition"}'),
    RemotionTemplate(id: 'push-transition', title: 'Push Transition', category: 'Transition', previewUrl: '', jsonConfig: '{"type":"push-transition"}'),
    RemotionTemplate(id: 'slide-wipe', title: 'Slide Wipe', category: 'Transition', previewUrl: '', jsonConfig: '{"type":"slide-wipe"}'),
    RemotionTemplate(id: 'zoom-through', title: 'Zoom Through', category: 'Transition', previewUrl: '', jsonConfig: '{"type":"zoom-through"}'),
  ],
  'Logo & Branding': [
    RemotionTemplate(id: 'logo-blur-reveal', title: 'Logo Blur Reveal', category: 'Logo & Branding', previewUrl: '', jsonConfig: '{"type":"logo-blur-reveal"}'),
    RemotionTemplate(id: 'logo-bounce-drop', title: 'Logo Bounce Drop', category: 'Logo & Branding', previewUrl: '', jsonConfig: '{"type":"logo-bounce-drop"}'),
    RemotionTemplate(id: 'logo-fade-reveal', title: 'Logo Fade Reveal', category: 'Logo & Branding', previewUrl: '', jsonConfig: '{"type":"logo-fade-reveal"}'),
    RemotionTemplate(id: 'logo-glitch-reveal', title: 'Logo Glitch Reveal', category: 'Logo & Branding', previewUrl: '', jsonConfig: '{"type":"logo-glitch-reveal"}'),
    RemotionTemplate(id: 'logo-scale-rotate', title: 'Logo Scale Rotate', category: 'Logo & Branding', previewUrl: '', jsonConfig: '{"type":"logo-scale-rotate"}'),
    RemotionTemplate(id: 'logo-spin-reveal', title: 'Logo Spin Reveal', category: 'Logo & Branding', previewUrl: '', jsonConfig: '{"type":"logo-spin-reveal"}'),
    RemotionTemplate(id: 'logo-split-reveal', title: 'Logo Split Reveal', category: 'Logo & Branding', previewUrl: '', jsonConfig: '{"type":"logo-split-reveal"}'),
    RemotionTemplate(id: 'logo-stroke-draw', title: 'Logo Stroke Draw', category: 'Logo & Branding', previewUrl: '', jsonConfig: '{"type":"logo-stroke-draw"}'),
    RemotionTemplate(id: 'logo-typewriter', title: 'Logo Typewriter', category: 'Logo & Branding', previewUrl: '', jsonConfig: '{"type":"logo-typewriter"}'),
  ],
  'Content Animation': [
    RemotionTemplate(id: 'animated-list', title: 'Animated List', category: 'Content Animation', previewUrl: '', jsonConfig: '{"type":"animated-list"}'),
    RemotionTemplate(id: 'card-flip', title: 'Card Flip', category: 'Content Animation', previewUrl: '', jsonConfig: '{"type":"card-flip"}'),
    RemotionTemplate(id: 'countdown-timer', title: 'Countdown Timer', category: 'Content Animation', previewUrl: '', jsonConfig: '{"type":"countdown-timer"}'),
    RemotionTemplate(id: 'notification-pop', title: 'Notification Pop', category: 'Content Animation', previewUrl: '', jsonConfig: '{"type":"notification-pop"}'),
    //TBD RemotionTemplate(id: 'particle-explosion', title: 'Particle Explosion', category: 'Content Animation', previewUrl: '', jsonConfig: '{"type":"particle-explosion"}'),
    RemotionTemplate(id: 'progress-steps', title: 'Progress Steps', category: 'Content Animation', previewUrl: '', jsonConfig: '{"type":"progress-steps"}'),
    RemotionTemplate(id: 'rotating-carousel', title: 'Rotating Carousel', category: 'Content Animation', previewUrl: '', jsonConfig: '{"type":"rotating-carousel"}'),
    //TBD RemotionTemplate(id: 'sound-wave', title: 'Sound Wave', category: 'Content Animation', previewUrl: '', jsonConfig: '{"type":"sound-wave"}'),
    RemotionTemplate(id: 'text-highlight', title: 'Text Highlight', category: 'Content Animation', previewUrl: '', jsonConfig: '{"type":"text-highlight"}'),
  ],
  'Cinematic': [
    RemotionTemplate(id: 'camera-shake', title: 'Camera Shake', category: 'Cinematic', previewUrl: '', jsonConfig: '{"type":"camera-shake"}'),
    RemotionTemplate(id: 'film-burn', title: 'Film Burn', category: 'Cinematic', previewUrl: '', jsonConfig: '{"type":"film-burn"}'),
    //TBD RemotionTemplate(id: 'ken-burns', title: 'Ken Burns', category: 'Cinematic', previewUrl: '', jsonConfig: '{"type":"ken-burns"}'),
    RemotionTemplate(id: 'letterbox-reveal', title: 'Letterbox Reveal', category: 'Cinematic', previewUrl: '', jsonConfig: '{"type":"letterbox-reveal"}'),
    //TBD RemotionTemplate(id: 'parallax-pan', title: 'Parallax Pan', category: 'Cinematic', previewUrl: '', jsonConfig: '{"type":"parallax-pan"}'),
    RemotionTemplate(id: 'spotlight-reveal', title: 'Spotlight Reveal', category: 'Cinematic', previewUrl: '', jsonConfig: '{"type":"spotlight-reveal"}'),
    RemotionTemplate(id: 'vignette-pulse', title: 'Vignette Pulse', category: 'Cinematic', previewUrl: '', jsonConfig: '{"type":"vignette-pulse"}'),
    RemotionTemplate(id: 'whip-pan', title: 'Whip Pan', category: 'Cinematic', previewUrl: '', jsonConfig: '{"type":"whip-pan"}'),
    //TBD RemotionTemplate(id: 'zoom-pulse', title: 'Zoom Pulse', category: 'Cinematic', previewUrl: '', jsonConfig: '{"type":"zoom-pulse"}'),
  ],
};