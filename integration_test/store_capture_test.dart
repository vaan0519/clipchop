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
  void _logTap(Offset o) {
    // ignore: avoid_print
    print('STORECAP tap ${o.dx.toStringAsFixed(1)} ${o.dy.toStringAsFixed(1)}');
  }
  Future<void> tap(Finder f, {bool warnIfMissed = false}) async {
    try { _logTap(c.getCenter(f)); } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 350));
    await c.tap(f, warnIfMissed: false);
  }
  Future<void> tapAt(Offset o) async {
    _logTap(o);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    await c.tapAt(o);
  }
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


const String kGeminiKey = String.fromEnvironment('GEMINI_KEY');
const String kOnly = String.fromEnvironment('CAPTURE_ONLY');

Future<void> reveal(String text, {int tries = 8}) async {
  for (var i = 0; i < tries && find.text(text).hitTestable().evaluate().isEmpty; i++) {
    final sc = find.byType(Scrollable);
    if (sc.evaluate().isEmpty) break;
    await T.drag(sc.last, const Offset(0, -260));
    await wait(700);
  }
}

/// Opens the graphics library, expands [category] and adds [title]; returns once the editor is open.
Future<bool> addGraphic(String category, String title) async {
  await addLayer('+ GRAPHIC');
  if (!await waitFor(find.text('Graphics Library'), timeoutMs: 15000)) return false;
  await wait(1500);
  for (final c in ['Background', 'Text', 'Intro & Outro', 'Image & Media', 'Charts & Data']) {
    // collapse anything open that isn't ours (first item of each category as the probe)
    final probe = {'Background': 'Bokeh Circles', 'Text': 'Animated Text', 'Intro & Outro': 'Chapter Title', 'Image & Media': 'Split Screen', 'Charts & Data': 'Bar Chart'}[c]!;
    if (c != category && find.text(probe).evaluate().isNotEmpty) { await tapText(c); await wait(1200); }
  }
  await reveal(category);
  if (find.text(title).evaluate().isEmpty) { await tapText(category); await wait(2500); }
  await reveal(title);
  if (!await tapText(title)) return false;
  await wait(5000);
  return true;
}

/// Opens the AI sheet from the open layer editor, types [prompt], sends and waits for the result.
Future<bool> askAi(String prompt, String tag, {String? targetName}) async {
  if (kGeminiKey.isEmpty) { log('no Gemini key: skipping $tag'); return false; }
  await tapFinder(find.byIcon(Icons.auto_awesome), 'ai-sparkle');
  await wait(2500);
  if (targetName != null) {
    // switch "Targeting" to the graphic's own template code
    await tapText(targetName);
    await wait(1200);
    await tapFinder(find.textContaining('Template code'), 'target-template');
    await wait(1200);
  }
  final fields = find.byType(TextField);
  if (fields.evaluate().isEmpty) return false;
  await T.enterText(fields.last, prompt);
  await wait(1200);
  await shot('${tag}_prompt', settle: 300);
  await tapFinder(find.byIcon(Icons.send), 'ai-send');
  await wait(700);
  await shot('${tag}_thinking', settle: 0);
  final end = DateTime.now().add(const Duration(seconds: 150));
  while (find.text('Stop').evaluate().isNotEmpty && DateTime.now().isBefore(end)) { await wait(1000); }
  await wait(4000);
  dump('${tag}_after');
  return true;
}

Future<void> exportRender(String tag, {String quality = 'Social HQ'}) async {
  await popToStudio();
  await studioFrame(0, settle: 1500);
  await tapFinder(find.byTooltip('Save'), 'save');
  await wait(2500);
  await shot('${tag}_export_options', settle: 300);
  await tapText(quality, last: false);
  await wait(800);
  final before = find.textContaining('Saved to').evaluate().length;
  await tapText('Add to Render Queue');
  await wait(12000);
  await shot('${tag}_rendering', settle: 0);
  final end = DateTime.now().add(const Duration(minutes: 14));
  while (find.textContaining('Saved to').evaluate().length <= before && DateTime.now().isBefore(end)) { await wait(3000); }
  await shot('${tag}_render_done', settle: 500);
  mark('exec', 'front');
  await wait(6000);
  await popToStudio();
}

void main() {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    FlutterError.onError = (d) => log('flutter error: ${d.exceptionAsString().split('\n').first}');
    T = Drv();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('clipchop_onboarding_walkthrough_done_v2', true);
    await prefs.setString('clipchop_theme_mode_v1', kDark ? 'dark' : 'light');
    if (kGeminiKey.isNotEmpty) await prefs.setString('clipchop_gemini_api_keys', jsonEncode([kGeminiKey]));
    log('gemini key present: ${kGeminiKey.isNotEmpty}');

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
    final trip = (manifest['trip'] as List).cast<String>();
    final reel = (manifest['reel'] as List).cast<Map<String, dynamic>>();

    app.main();
    await wait(6000);

    // ================= Welcome =================
    await step('welcome', () async {
      await waitFor(find.text('Reelify'), timeoutMs: 30000);
      await shot('a1_welcome');
    });

    // ================= Reverse Engineer + Remake =================
    if (kOnly.isEmpty) await step('reverse', () async {
      await recStart('j_reverse');
      if (find.text('Reverse Engineer').evaluate().isEmpty) {
        await tapFinder(find.byIcon(Icons.create), 'create');
        await wait(800);
      }
      await tapText('Reverse Engineer');
      await waitFor(find.textContaining('scene cuts'), timeoutMs: 30000);
      await shot('r1_finding_cuts', settle: 1200);
      await waitFor(find.text('Replace Media'), timeoutMs: 240000);
      await wait(4000);
      await waitGone(spinners(), timeoutMs: 150000);
      await shot('r2_scenes_found', settle: 3000);
      await tapFinder(find.byIcon(Icons.folder_special), 'remix-pick');
      var ok = await pickInGallery(8, 'r3');
      if (!ok) {
        StoreDemo.remixFiles = [for (final f in trip) await fetch(f, dir)];
        await tapFinder(find.byIcon(Icons.folder_special), 'remix-pick-demo');
      }
      await waitFor(find.text('Replace Media'), timeoutMs: 60000);
      await wait(4000);
      await waitGone(spinners(), timeoutMs: 120000);
      await shot('r4_scenes_replaced', settle: 3000);
      await tapFinder(appBarCheck(), 'remix-check');
      await waitFor(find.text('Create New Video?'), timeoutMs: 30000);
      await shot('r5_insert_create', settle: 800);
      await tapText('Create');
      await wait(9000);
      layers('remake');
      for (final f in [15, 60, 110, 170]) {
        await studioFrame(f, settle: 7000);
        await shot('r6_result_f$f', settle: 300);
      }
      await timeline(true);
      await shot('r7_result_timeline');
      await timeline(false);
      await recStop('j_reverse');
    });
    if (kOnly.isEmpty) await step('remake-export', () => exportRender('rx'));

    // ================= Reelify =================
    mark('exec', 'push_party');
    await wait(30000);
    await step('reelify', () async {
      await recStart('j_reelify');
      await tapFinder(find.byIcon(Icons.create), 'create');
      await wait(1200);
      await shot('l0_create_menu', settle: 300);
      await tapText('Reelify');
      final picked = await pickInGallery(9, 'l1');
      if (!picked) {
        if (find.text('Reel Preview').evaluate().isEmpty) await popToStudio();
        StoreDemo.reelFiles = [for (final c in reel) await fetch(c['file'] as String, dir)];
        StoreDemo.reelDurations = [for (final c in reel) (c['duration'] as num).toDouble()];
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
      await tapFinder(appBarCheck(), 'reel-check');
      await waitFor(find.text('Create New Video?'), timeoutMs: 30000);
      await tapText('Create');
      await wait(9000);
      layers('reelify');
      for (final f in [20, 75, 140]) {
        await studioFrame(f, settle: 7000);
        await shot('l4_result_f$f', settle: 300);
      }
      await recStop('j_reelify');
    });
    if (kOnly.isEmpty) await step('reel-export-plain', () => exportRender('lp'));

    // ================= Captions on the reel =================
    if (kOnly.isEmpty) await step('captions', () async {
      await recStart('j_captions');
      StoreDemo.seek?.call(0);
      await wait(1500);
      await addLayer('+ AUTOCAP');
      await wait(5000);
      final idx = (StoreDemo.layerSummary?.call() ?? []).indexWhere((l) => l.startsWith('autocap'));
      if (idx >= 0) {
        unawaited(StoreDemo.openLayer!(idx));
        await wait(3500);
        await shot('c1_caption_editor');
        await tapText('Hormozi (Bold Neon Yellow)');
        await wait(1500);
        await shot('c2_caption_styles', settle: 500);
        await tapText('Hormozi (Bold Neon Yellow)');
        await wait(1500);
        await saveEditor();
      }
      for (final f in [15, 55, 95, 135]) {
        await studioFrame(f, settle: 9000);
        await shot('c3_result_f$f', settle: 300);
      }
      await recStop('j_captions');
    });

    // ================= AI: restyle a title =================
    await step('ai-basic', () async {
      await recStart('j_ai_basic');
      StoreDemo.seek?.call(30);
      await wait(1500);
      if (!await addGraphic('Text', 'Floating Text Chip')) return;
      await shot('b1_graphic_editor_before');
      await askAi("Change the text to 'IBIZA NIGHTS'. Make it huge (130px), extra bold, gold (#FFD54A) with a soft golden glow, no background bubble, centered on screen.", 'b2', targetName: 'Floating Text Chip');
      await shot('b3_graphic_editor_after');
      await saveEditor();
      layers('ai-basic');
      final g = (StoreDemo.layerSummary?.call() ?? []).lastWhere((l) => l.startsWith('graphic'), orElse: () => 'graphic:x:30:300');
      final gs = int.tryParse(g.split(':')[2]) ?? 30;
      for (final f in [gs + 20, gs + 45, gs + 80]) {
        await studioFrame(f, settle: 8000);
        await shot('b4_result_f$f', settle: 300);
      }
      await recStop('j_ai_basic');
    });
    if (kOnly.isEmpty) await step('reel-export', () => exportRender('lx'));

    // ================= AI: your data in a chart =================
    await step('ai-chart', () async {
      await popToStudio();
      await tapFinder(find.byIcon(Icons.create), 'create');
      await wait(1000);
      await tapText('New Video');
      await wait(4000);
      await popToStudio();
      await recStart('j_ai_chart');
      StoreDemo.seek?.call(0);
      if (!await addGraphic('Charts & Data', 'Bar Chart')) return;
      await shot('d1_chart_editor_before');
      await askAi('Use my data: Instagram followers per month — Jan 1.2k, Feb 1.9k, Mar 2.6k, Apr 4.1k, May 6.8k, Jun 9.5k. Title: "My growth in 2026". Purple bars, bold white labels.', 'd2', targetName: 'Bar Chart');
      await shot('d3_chart_editor_after');
      await saveEditor();
      for (final f in [20, 45, 80, 140]) {
        await studioFrame(f, settle: 8000);
        await shot('d4_chart_f$f', settle: 300);
      }
      await recStop('j_ai_chart');
    });
    await popToStudio();

    // ================= Graphics library =================
    await step('library', () async {
      await addLayer('+ GRAPHIC');
      await waitFor(find.text('Graphics Library'), timeoutMs: 15000);
      await wait(1500);
      if (find.text('Bokeh Circles').evaluate().isNotEmpty) { await tapText('Background'); await wait(1200); }
      if (find.text('Animated Text').evaluate().isEmpty) { await tapText('Text'); }
      await wait(45000);
      await shot('g1_library_text', settle: 0);
      await tapText('Text'); await wait(1200);
      await tapText('Intro & Outro');
      await wait(45000);
      await shot('g2_library_intro', settle: 0);
    });
    await popToStudio();

    // ================= Templates =================
    await step('templates', () async {
      await tapFinder(find.byIcon(Icons.create), 'create');
      await wait(1000);
      await tapText('Templates');
      await wait(45000);
      await shot('t1_templates_feed', settle: 0);
    });
    await popToStudio();

    mark('done', 'all');
    await wait(3000);
  }, (e, st) => log('uncaught: $e @ ${st.toString().split('\n').take(2).join(' | ')}'));
}
