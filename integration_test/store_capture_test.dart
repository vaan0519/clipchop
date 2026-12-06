// Drives the main features for Play Store screenshots / ad videos.
// The host (CI) watches logcat for "STORECAP" markers and grabs the screen
// with adb screencap / screenrecord. Run with --dart-define=STORE_DEMO=true.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/main.dart' as app;
import '../lib/store_demo.dart';

const String kHost = String.fromEnvironment('DEMO_HOST', defaultValue: 'http://10.0.2.2:8765');
const bool kDark = bool.fromEnvironment('CAPTURE_DARK');
final String kSuffix = kDark ? '_dark' : '';

late WidgetTester T;

Future<void> wait(int ms) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (DateTime.now().isBefore(end)) {
    await T.pump(const Duration(milliseconds: 50));
  }
}

void mark(String kind, String name) {
  // ignore: avoid_print
  print('STORECAP $kind $name$kSuffix');
}

Future<void> shot(String name, {int settle = 1500}) async {
  await wait(settle);
  mark('shot', name);
  dump(name);
  await wait(2500); // give the host time to grab the frame
}

Future<void> recStart(String name) async { mark('rec_start', name); await wait(1500); }
Future<void> recStop(String name) async { await wait(500); mark('rec_stop', name); await wait(2500); }

void dump(String tag) {
  final texts = <String>[];
  for (final e in find.byType(Text).evaluate()) {
    final w = e.widget as Text;
    final s = (w.data ?? w.textSpan?.toPlainText() ?? '').replaceAll('\n', ' ').trim();
    if (s.isNotEmpty && !texts.contains(s)) texts.add(s);
    if (texts.length > 60) break;
  }
  final tips = find.byType(Tooltip).evaluate().map((e) => (e.widget as Tooltip).message).whereType<String>().toSet().join(',');
  // ignore: avoid_print
  print('STOREDBG [$tag] texts: ${texts.join(' | ')}');
  // ignore: avoid_print
  print('STOREDBG [$tag] tooltips: $tips');
}

Future<bool> tapFinder(Finder f, String label, {bool last = true}) async {
  if (f.evaluate().isEmpty) {
    // ignore: avoid_print
    print('STOREDBG missing: $label');
    dump('missing-$label');
    return false;
  }
  await T.tap(last ? f.last : f.first, warnIfMissed: false);
  await wait(400);
  return true;
}

Future<bool> tapText(String text, {bool last = true}) => tapFinder(find.text(text), 'text:$text', last: last);

Future<bool> waitFor(Finder f, {int timeoutMs = 60000}) async {
  final end = DateTime.now().add(Duration(milliseconds: timeoutMs));
  while (DateTime.now().isBefore(end)) {
    if (f.evaluate().isNotEmpty) return true;
    await T.pump(const Duration(milliseconds: 200));
  }
  // ignore: avoid_print
  print('STOREDBG timeout waiting for $f');
  return false;
}

Future<void> popToStudio() async {
  final nav = T.state<NavigatorState>(find.byType(Navigator).first);
  nav.popUntil((r) => r.isFirst);
  await wait(800);
}

Finder appBarCheck() => find.descendant(of: find.byType(AppBar), matching: find.byIcon(Icons.check));

Finder iconOf(IconData icon, double size) =>
    find.byWidgetPredicate((w) => w is Icon && w.icon == icon && w.size == size);

Future<void> play(int ms) async {
  if (await tapFinder(iconOf(Icons.play_arrow, 26), 'play')) {
    await wait(ms);
    await tapFinder(iconOf(Icons.pause, 26), 'pause');
  }
}

Future<void> step(String name, Future<void> Function() body) async {
  // ignore: avoid_print
  print('STOREDBG step $name');
  try {
    await body();
  } catch (e, st) {
    // ignore: avoid_print
    print('STOREDBG step $name failed: $e\n$st');
    try { await popToStudio(); } catch (_) {}
  }
}

Future<File> fetch(String name, Directory dir) async {
  final file = File('${dir.path}/$name');
  final req = await HttpClient().getUrl(Uri.parse('$kHost/$name'));
  final res = await req.close();
  await res.pipe(file.openWrite());
  return file;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('store capture', (tester) async {
    T = tester;
    final prev = FlutterError.onError;
    FlutterError.onError = (d) { debugPrint('STOREDBG flutter error: ${d.exceptionAsString().split('\n').first}'); };

    // ---- demo media + prefs ----
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('clipchop_onboarding_walkthrough_done_v2', true);
    await prefs.setString('clipchop_theme_mode_v1', kDark ? 'dark' : 'light');

    final dir = Directory('${(await getTemporaryDirectory()).path}/storedemo')..createSync(recursive: true);
    final manifest = jsonDecode(await (await fetch('manifest.json', dir)).readAsString()) as Map<String, dynamic>;
    StoreDemo.reverseVideoPath = (await fetch(manifest['viral'] as String, dir)).path;
    final reel = (manifest['reel'] as List).cast<Map<String, dynamic>>();
    StoreDemo.reelFiles = [for (final c in reel) await fetch(c['file'] as String, dir)];
    StoreDemo.reelDurations = [for (final c in reel) (c['duration'] as num).toDouble()];
    StoreDemo.captions = (manifest['captions'] as List).cast<Map<String, dynamic>>();

    app.main();
    await wait(6000);

    // ---- 1. Welcome popup ----
    await step('welcome', () async {
      await waitFor(find.text('Reelify'), timeoutMs: 30000);
      await shot('01_welcome');
    });

    // ---- 2. Reverse Engineer ----
    await step('reverse', () async {
      await recStart('reverse');
      if (find.text('Reverse Engineer').evaluate().isEmpty) {
        await tapFinder(find.byIcon(Icons.create), 'create');
        await wait(800);
      }
      await tapText('Reverse Engineer');
      await wait(2500);
      await shot('02_reverse_processing', settle: 0);
      await waitFor(find.text('Replace Media'), timeoutMs: 180000);
      await shot('03_reverse_scenes', settle: 3000);
      await tapFinder(appBarCheck(), 'remix-check');
      await waitFor(find.text('Create New Video?'), timeoutMs: 20000);
      await shot('04_reverse_insert_create', settle: 800);
      await tapText('Create');
      await wait(5000);
      await shot('05_reverse_editor');
      await tapFinder(find.textContaining('Frame '), 'timeline-toggle', last: false);
      await wait(2000);
      await shot('05b_reverse_timeline');
      await T.drag(find.byType(Scrollable).first, const Offset(0, -900), warnIfMissed: false);
      await wait(1500);
      await shot('05c_reverse_timeline_scrolled');
      await play(6000);
      await shot('05d_reverse_timeline_playing', settle: 300);
      await T.drag(find.byType(Scrollable).first, const Offset(0, 1500), warnIfMissed: false);
      await wait(1000);
      await shot('06_reverse_timeline', settle: 500);
      await recStop('reverse');
    });
    await popToStudio();

    // ---- 3. Reelify ----
    await step('reelify', () async {
      await recStart('reelify');
      await tapFinder(find.byIcon(Icons.create), 'create');
      await wait(1000);
      await shot('07_create_menu', settle: 500);
      await tapText('Reelify');
      await waitFor(find.byIcon(Icons.close), timeoutMs: 60000);
      await wait(2000);
      final end = DateTime.now().add(const Duration(seconds: 90));
      while (find.textContaining('Analyzing').evaluate().isNotEmpty && DateTime.now().isBefore(end)) { await wait(500); }
      await wait(5000);
      await shot('08_reelify_preview');
      await tapFinder(appBarCheck(), 'reel-check');
      await waitFor(find.text('Create New Video?'), timeoutMs: 20000);
      await tapText('Create');
      await wait(5000);
      await shot('09_reelify_editor');
      await play(6000);
      await recStop('reelify');
    });
    await popToStudio();

    // ---- 4. Graphics ----
    await step('graphics', () async {
      await recStart('graphics');
      await tapFinder(iconOf(Icons.add, 24), 'add-layer');
      await waitFor(find.text('Add Layer'), timeoutMs: 10000);
      await shot('10_add_layer', settle: 800);
      await tapText('+ GRAPHIC');
      await waitFor(find.text('Graphics Library'), timeoutMs: 15000);
      await shot('11_graphics_library', settle: 20000);
      await tapText('Text');
      await wait(20000);
      await shot('12_graphics_text', settle: 0);
      await tapText('Popping Scale Text');
      await wait(5000);
      await shot('13_graphic_editor');
      await tapFinder(find.byIcon(Icons.check), 'graphic-save');
      await wait(3000);
      await play(3500);
      await shot('14_graphic_canvas', settle: 500);
      await play(3000);
      await recStop('graphics');
    });
    await popToStudio();

    // ---- 5. Auto captions ----
    await step('captions', () async {
      await recStart('captions');
      await tapFinder(iconOf(Icons.add, 24), 'add-layer');
      await waitFor(find.text('Add Layer'), timeoutMs: 10000);
      await tapText('+ AUTOCAP');
      await wait(4000);
      await play(4000);
      await shot('15_captions', settle: 300);
      await play(3000);
      await recStop('captions');
    });
    await popToStudio();

    // ---- 6. AI voices ----
    await step('voices', () async {
      await recStart('voices');
      await tapFinder(iconOf(Icons.add, 24), 'add-layer');
      await waitFor(find.text('Add Layer'), timeoutMs: 10000);
      await tapText('+ AUDIO');
      await wait(3000);
      dump('audio-editor');
      if (find.text('Speech').evaluate().isEmpty) await tapText('Pick');
      await wait(3000);
      await tapText('Speech');
      await wait(2000);
      final fields = find.byType(TextField);
      if (fields.evaluate().isNotEmpty) {
        await T.enterText(fields.last, 'Stop scrolling. This edit took me thirty seconds.');
        await wait(800);
        FocusManager.instance.primaryFocus?.unfocus();
      }
      await shot('16_voices');
      await recStop('voices');
    });
    await popToStudio();

    // ---- 7. AI Assistant ----
    await step('ai', () async {
      await recStart('ai');
      await tapFinder(find.byTooltip('AI Video Assistant'), 'ai');
      await wait(2000);
      final fields = find.byType(TextField);
      if (fields.evaluate().isNotEmpty) {
        await T.enterText(fields.last, 'Add bold captions, a punchy title intro and speed up the slow parts');
        await wait(800);
      }
      await shot('17_ai_assistant');
      await recStop('ai');
    });
    await popToStudio();

    // ---- 8. Export ----
    await step('export', () async {
      await tapFinder(find.byTooltip('Save'), 'save');
      await wait(2500);
      await shot('18_export');
    });
    await popToStudio();

    // ---- 9. Templates ----
    await step('templates', () async {
      await recStart('templates');
      await tapFinder(find.byIcon(Icons.create), 'create');
      await wait(1000);
      await tapText('Templates');
      await wait(25000);
      await shot('19_templates', settle: 0);
      await recStop('templates');
    });
    await popToStudio();

    // ---- 10. Drawer (dark mode / tour) ----
    await step('drawer', () async {
      final scaffold = T.state<ScaffoldState>(find.byType(Scaffold).first);
      scaffold.openDrawer();
      await shot('20_drawer');
    });

    mark('done', 'all');
    await wait(3000);
    FlutterError.onError = prev;
  }, timeout: const Timeout(Duration(minutes: 40)));
}
