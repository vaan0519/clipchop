// Drives the main features for Play Store screenshots / ad videos.
// The host (CI) watches logcat for "STORECAP" markers and grabs the screen
// with adb screencap / screenrecord. Run with --dart-define=STORE_DEMO=true.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/main.dart' as app;
import '../lib/store_demo.dart';

const String kHost = String.fromEnvironment('DEMO_HOST', defaultValue: 'http://10.0.2.2:8765');
const bool kDark = bool.fromEnvironment('CAPTURE_DARK');
final String kSuffix = kDark ? '_dark' : '';

/// Drives the running app with real pointer events (no test framework, so app
/// errors are only logged and never abort the capture).
class Drv {
  final LiveWidgetController c = LiveWidgetController(WidgetsBinding.instance);
  Future<void> pump([Duration d = Duration.zero]) => Future<void>.delayed(d);
  Future<void> tap(Finder f, {bool warnIfMissed = false}) => c.tap(f, warnIfMissed: false);
  Future<void> tapAt(Offset o) => c.tapAt(o);
  S state<S extends State>(Finder f) => c.state<S>(f);
  Rect getRect(Finder f) => c.getRect(f);
  Future<void> drag(Finder f, Offset o, {bool warnIfMissed = false}) => c.drag(f, o, warnIfMissed: false);
  Future<void> enterText(Finder field, String text) async {
    final et = find.descendant(of: field, matching: find.byType(EditableText));
    final w = c.widget<EditableText>(et.first);
    w.controller.text = text;
    w.controller.selection = TextSelection.collapsed(offset: text.length);
    final tf = c.widget(field);
    if (tf is TextField) tf.onChanged?.call(text);
  }
}

late Drv T;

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
  mark('dismiss', name);
  await wait(400);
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


Finder spinners() => find.byType(CircularProgressIndicator);

Future<void> waitGone(Finder f, {int timeoutMs = 60000}) async {
  final end = DateTime.now().add(Duration(milliseconds: timeoutMs));
  while (f.evaluate().isNotEmpty && DateTime.now().isBefore(end)) {
    await T.pump(const Duration(milliseconds: 250));
  }
}

void log(String s) {
  // ignore: avoid_print
  print('STOREDBG $s');
}

void layers(String tag) => log('[$tag] layers: ${StoreDemo.layerSummary?.call().join(', ')}');

Future<void> studioFrame(int frame, {int settle = 6000}) async {
  StoreDemo.clearSelection?.call();
  StoreDemo.seek?.call(frame);
  await wait(settle);
  StoreDemo.clearSelection?.call();
}

Future<void> timeline(bool show) async {
  StoreDemo.showTimeline?.call(show);
  await wait(1500);
  await StoreDemo.scrollMain?.call(show ? 1.0 : 0.0).timeout(const Duration(seconds: 5), onTimeout: () {});
  await wait(1500);
}

/// Selects [count] items in the wechat_assets_picker grid and confirms.
Future<bool> pickInGallery(int count, String tag) async {
  if (!await waitFor(find.textContaining('Confirm'), timeoutMs: 30000)) { await shot('${tag}_no_picker', settle: 0); return false; }
  await wait(6000);
  final types = <String>{};
  for (final e in find.byWidgetPredicate((w) => w.runtimeType.toString().contains('Asset')).evaluate()) { types.add(e.widget.runtimeType.toString()); }
  log('[$tag] asset widget types: ${types.join(',')}');
  // Grid: 4 square columns starting ~105 logical px from the top; the select circle sits in each cell's top-right.
  final size = T.c.binding.renderViews.first.size;
  final cell = size.width / 4;
  const double gridTop = 105;
  log('[$tag] cell $cell');
  for (var i = 0; i < count; i++) {
    final col = i % 4, row = i ~/ 4;
    await T.tapAt(Offset((col + 1) * cell - cell * 0.21, gridTop + row * cell + cell * 0.19));
    await wait(700);
  }
  await shot('${tag}_picker', settle: 1500);
  await tapFinder(find.textContaining('Confirm'), 'confirm');
  await wait(2000);
  if (find.text('Preview').evaluate().isNotEmpty && find.textContaining('Confirm').evaluate().isNotEmpty) {
    log('[$tag] picker still open (nothing selected) -> closing');
    T.state<NavigatorState>(find.byType(Navigator).first).pop();
    await wait(1500);
    return false;
  }
  return true;
}

Future<void> addLayer(String button) async {
  await tapFinder(iconOf(Icons.add, 24), 'add-layer');
  await waitFor(find.text('Add Layer'), timeoutMs: 10000);
  await wait(600);
  await tapText(button);
}

Future<void> saveEditor() async {
  // Layer editor sheet: the check in its header (last check on screen).
  await tapFinder(find.byIcon(Icons.check), 'editor-save');
  await wait(2500);
}

void main() {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    FlutterError.onError = (d) => log('flutter error: ${d.exceptionAsString().split('\n').first}');
    T = Drv();
    // ---- demo media + prefs ----
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('clipchop_onboarding_walkthrough_done_v2', true);
    await prefs.setString('clipchop_theme_mode_v1', kDark ? 'dark' : 'light');

    final dir = Directory('${(await getTemporaryDirectory()).path}/storedemo')..createSync(recursive: true);
    final manifest = jsonDecode(await (await fetch('manifest.json', dir)).readAsString()) as Map<String, dynamic>;
    StoreDemo.reverseVideoPath = (await fetch(manifest['viral'] as String, dir)).path;
    StoreDemo.captions = (manifest['captions'] as List).cast<Map<String, dynamic>>();
    var vi = 0, ii = 0;
    StoreDemo.remapUrl = (url, kind) {
      if (kind == 'image') return '$kHost/photo${(ii++ % 3) + 1}.jpg';
      if (kind == 'audio') return '$kHost/music.mp3';
      return '$kHost/clip${(vi++ % 5) + 1}.mp4';
    };
    final reel = (manifest['reel'] as List).cast<Map<String, dynamic>>();
    Future<void> useReelFallback() async {
      StoreDemo.reelFiles = [for (final c in reel) await fetch(c['file'] as String, dir)];
      StoreDemo.reelDurations = [for (final c in reel) (c['duration'] as num).toDouble()];
    }

    app.main();
    await wait(6000);

    // ================= Welcome =================
    await step('welcome', () async {
      await waitFor(find.text('Reelify'), timeoutMs: 30000);
      await shot('a1_welcome');
    });

    // ================= Reverse Engineer =================
    await step('reverse', () async {
      await recStart('reverse');
      if (find.text('Reverse Engineer').evaluate().isEmpty) {
        await tapFinder(find.byIcon(Icons.create), 'create');
        await wait(800);
      }
      await tapText('Reverse Engineer');
      await waitFor(find.textContaining('scene cuts'), timeoutMs: 30000);
      await shot('r1_finding_cuts', settle: 1500);
      await waitFor(find.text('Replace Media'), timeoutMs: 240000);
      await wait(4000);
      await waitGone(spinners(), timeoutMs: 150000);
      await shot('r2_scenes_found', settle: 3000);
      // Swap in your own clips
      await tapFinder(find.byIcon(Icons.folder_special), 'remix-pick');
      var ok = await pickInGallery(4, 'r3');
      if (!ok) {
        if (find.text('Replace Media').evaluate().isEmpty) { T.state<NavigatorState>(find.byType(Navigator).first).pop(); await wait(1500); }
        StoreDemo.remixFiles = [for (final c in reel.take(4)) await fetch(c['file'] as String, dir)];
        await tapFinder(find.byIcon(Icons.folder_special), 'remix-pick-demo');
        ok = true;
      }
      if (ok) {
        await waitFor(find.text('Replace Media'), timeoutMs: 60000);
        await wait(4000);
        await waitGone(spinners(), timeoutMs: 120000);
        await shot('r4_scenes_replaced', settle: 3000);
      }
      await tapFinder(appBarCheck(), 'remix-check');
      await waitFor(find.text('Create New Video?'), timeoutMs: 30000);
      await shot('r5_insert_create', settle: 800);
      await tapText('Create');
      await wait(8000);
      layers('reverse');
      await studioFrame(100);
      await shot('r6_result_editor');
      await timeline(true);
      await shot('r7_result_timeline');
      await studioFrame(160, settle: 6000);
      await shot('r8_result_timeline_later');
      await timeline(false);
      await recStop('reverse');
    });
    await popToStudio();

    // ================= Reelify =================
    await step('reelify', () async {
      await recStart('reelify');
      await tapFinder(find.byIcon(Icons.create), 'create');
      await wait(1000);
      await shot('l0_create_menu', settle: 500);
      await tapText('Reelify');
      final picked = await pickInGallery(7, 'l1');
      if (!picked) {
        if (find.text('Reel Preview').evaluate().isEmpty) await popToStudio();
        await useReelFallback();
        await tapFinder(find.byIcon(Icons.create), 'create');
        await wait(1000);
        await tapText('Reelify');
      }
      await waitFor(find.text('Reel Preview'), timeoutMs: 120000);
      await wait(3000);
      final end = DateTime.now().add(const Duration(seconds: 120));
      while (find.textContaining('Analyzing').evaluate().isNotEmpty && DateTime.now().isBefore(end)) { await wait(500); }
      await wait(8000);
      await shot('l2_reel_preview');
      await wait(4000);
      await shot('l3_reel_preview_b', settle: 0);
      await tapFinder(appBarCheck(), 'reel-check');
      await waitFor(find.text('Create New Video?'), timeoutMs: 30000);
      await tapText('Create');
      await wait(8000);
      layers('reelify');
      await studioFrame(150);
      await shot('l4_result_editor');
      await timeline(true);
      await shot('l5_result_timeline');
      await timeline(false);
      await recStop('reelify');
    });
    await popToStudio();

    // ================= Graphics =================
    await step('graphics', () async {
      StoreDemo.seek?.call(0);
      await wait(1500);
      await addLayer('+ GRAPHIC');
      await waitFor(find.text('Graphics Library'), timeoutMs: 15000);
      await tapText('Background');
      await wait(1000);
      await tapText('Intro & Outro');
      await wait(45000);
      await shot('g1_library_intro', settle: 0);
      await tapText('Intro & Outro');
      await wait(800);
      await tapText('Text');
      await wait(45000);
      await shot('g2_library_text', settle: 0);
      await tapText('Text');
      await wait(800);
      await tapText('Intro & Outro');
      await wait(3000);
      await tapText('Cinematic Title Intro');
      await wait(5000);
      await shot('g3_graphic_editor');
      await tapText('Edit Graphic Source Code');
      await wait(4000);
      await shot('s1_graphic_source_code');
      final nav = T.state<NavigatorState>(find.byType(Navigator).first);
      nav.pop();
      await wait(1500);
      await saveEditor();
      layers('graphics');
      final g = (StoreDemo.layerSummary?.call() ?? []).lastWhere((l) => l.startsWith('graphic'), orElse: () => 'graphic:x:0:300');
      final gs = int.tryParse(g.split(':')[2]) ?? 0;
      for (final f in [gs + 12, gs + 30, gs + 55, gs + 90]) {
        await studioFrame(f, settle: 7000);
        await shot('g4_result_f$f', settle: 500);
      }
      // A lower third over the footage
      StoreDemo.seek?.call(150);
      await wait(1500);
      await addLayer('+ GRAPHIC');
      await waitFor(find.text('Graphics Library'), timeoutMs: 15000);
      await wait(2000);
      if (find.text('Bokeh Circles').evaluate().isNotEmpty) { await tapText('Background'); await wait(1500); }
      if (find.text('Animated Text').evaluate().isNotEmpty) { await tapText('Text'); await wait(1500); }
      if (find.text('Lower Third').evaluate().isEmpty) { await tapText('Intro & Outro'); await wait(3000); }
      await tapText('Lower Third');
      await wait(5000);
      await saveEditor();
      for (final f in [175, 205, 240]) {
        await studioFrame(f, settle: 7000);
        await shot('g5_lower_third_f$f', settle: 500);
      }
    });
    await popToStudio();

    // ================= Auto captions =================
    await step('captions', () async {
      StoreDemo.seek?.call(0);
      await wait(1500);
      await addLayer('+ AUTOCAP');
      await wait(5000);
      layers('captions');
      final idx = (StoreDemo.layerSummary?.call() ?? []).indexWhere((l) => l.startsWith('autocap'));
      if (idx >= 0) {
        unawaited(StoreDemo.openLayer!(idx));
        await wait(3500);
        await shot('c1_caption_editor');
        await tapText('Hormozi (Bold Neon Yellow)');
        await wait(1500);
        await shot('c2_caption_styles', settle: 500);
        await tapText('Karaoke (Green Active Highlight)');
        await wait(1500);
        await saveEditor();
      }
      for (final f in [10, 50, 100, 140, 200]) {
        await studioFrame(f, settle: 12000);
        await shot('c3_result_f$f', settle: 500);
      }
    });
    await popToStudio();

    // ================= Voiceover =================
    await step('voiceover', () async {
      await addLayer('+ AUDIO');
      await wait(3000);
      if (find.text('Speech').evaluate().isEmpty) await tapText('Pick');
      await wait(3000);
      await tapText('Speech');
      await wait(2000);
      final fields = find.byType(TextField);
      if (fields.evaluate().isNotEmpty) {
        await T.enterText(fields.last, 'Stop scrolling. I copied this edit in thirty seconds, and you can too.');
        await wait(800);
        FocusManager.instance.primaryFocus?.unfocus();
      }
      await shot('v1_script');
      // generate/preview the voice, then confirm (green check in the speech panel)
      await tapFinder(find.byIcon(Icons.play_arrow), 'tts-play');
      await wait(8000);
      await shot('v1b_voice_generated', settle: 0);
      final checks = find.byIcon(Icons.check);
      if (checks.evaluate().isNotEmpty) await T.tap(checks.last, warnIfMissed: false);
      await wait(8000);
      await shot('v2_after_generate');
      await saveEditor();
      layers('voiceover');
      await timeline(true);
      await shot('v3_result_timeline');
      await timeline(false);
    });
    await popToStudio();

    // ================= In-app video editor =================
    await step('media-editor', () async {
      final idx = (StoreDemo.layerSummary?.call() ?? []).indexWhere((l) => l.startsWith('video'));
      if (idx < 0) return;
      unawaited(StoreDemo.openLayer!(idx));
      await wait(3500);
      await shot('e1_layer_editor');
      await tapText('Edit', last: false);
      await waitFor(find.text('Edit Video'), timeoutMs: 20000);
      await wait(8000);
      await shot('e2_trim');
      await tapFinder(find.byIcon(Icons.crop), 'crop');
      await wait(3000);
      await shot('e3_crop');
    });
    await popToStudio();

    // ================= Source code =================
    await step('source', () async {
      StoreDemo.showCode?.call();
      await wait(3000);
      await StoreDemo.scrollMain?.call(1.0).timeout(const Duration(seconds: 5), onTimeout: () {});
      await wait(2000);
      await shot('s2_project_code');
      await StoreDemo.scrollMain?.call(0.0).timeout(const Duration(seconds: 5), onTimeout: () {});
      StoreDemo.showTimeline?.call(false);
      await wait(1000);
      await tapFinder(find.byIcon(Icons.create), 'create');
      await wait(1000);
      await tapText('Export Project');
      await wait(15000);
      await shot('s3_export_project_share');
    });
    await popToStudio();

    // ================= Templates =================
    await step('templates', () async {
      await tapFinder(find.byIcon(Icons.create), 'create');
      await wait(1000);
      await tapText('Templates');
      await wait(45000);
      await shot('t1_templates_feed', settle: 0);
      for (var k = 0; k < 4 && find.text('Replace Media').evaluate().isEmpty; k++) {
        await tapText('Use Template', last: false);
        await waitFor(find.text('Replace Media'), timeoutMs: 30000);
      }
      await wait(6000);
      await waitGone(spinners(), timeoutMs: 120000);
      await shot('t2_template_remix', settle: 3000);
      await tapFinder(appBarCheck(), 'template-check');
      await waitFor(find.text('Create New Video?'), timeoutMs: 30000);
      await tapText('Create');
      await wait(10000);
      layers('template');
      for (final f in [30, 90, 160]) {
        await studioFrame(f, settle: 8000);
        await shot('t3_template_result_f$f', settle: 500);
      }
    });
    await popToStudio();

    // ================= Export / render =================
    await step('export', () async {
      await studioFrame(0, settle: 2000);
      await tapFinder(find.byTooltip('Save'), 'save');
      await wait(2500);
      await shot('x1_export_options');
      await tapText('Mobile preview');
      await wait(800);
      await tapText('Add to Render Queue');
      await wait(15000);
      await shot('x2_rendering');
      final end = DateTime.now().add(const Duration(minutes: 8));
      while (find.textContaining('Saved to').evaluate().isEmpty && DateTime.now().isBefore(end)) { await wait(2000); }
      await shot('x3_render_done');
    });
    await popToStudio();

    // ================= AI assistant (prompt only; needs the user's own key) =================
    await step('ai', () async {
      await tapFinder(find.byTooltip('AI Video Assistant'), 'ai');
      await wait(2000);
      final fields = find.byType(TextField);
      if (fields.evaluate().isNotEmpty) {
        await T.enterText(fields.last, 'Add bold captions, a punchy title intro and speed up the slow parts');
        await wait(800);
      }
      await shot('i1_ai_prompt');
    });
    await popToStudio();

    mark('done', 'all');
    await wait(3000);
  }, (e, st) => log('uncaught: $e @ ${st.toString().split('\n').take(2).join(' | ')}'));
}
