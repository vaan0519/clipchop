// Drives the main features for Play Store screenshots / ad videos.
// The host (CI) watches logcat for "STORECAP" markers and grabs the screen
// with adb screencap / screenrecord. Run with --dart-define=STORE_DEMO=true.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show timeDilation;
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/main.dart' as app;
import '../lib/store_demo.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart' show PhotoManager, RequestType, ThumbnailSize;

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
  await tapSlow(find.textContaining('Confirm'), 'confirm', ms: 2400);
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

late Directory ackDir;

/// Slow Flutter animations so the (slow) emulator recording still captures them smoothly.
/// Generate gallery thumbnails up front so the picker never shows empty tiles on camera.
Future<void> warmThumbs() async {
  try {
    await PhotoManager.requestPermissionExtend();
    final paths = await PhotoManager.getAssetPathList(type: RequestType.common, onlyAll: true);
    if (paths.isEmpty) return;
    final n = await paths.first.assetCountAsync;
    final list = await paths.first.getAssetListRange(start: 0, end: n);
    for (final a in list) {
      await a.thumbnailDataWithSize(const ThumbnailSize.square(200));
      await a.thumbnailDataWithSize(const ThumbnailSize.square(400));
    }
    log('warmed ${list.length} thumbnails');
  } catch (e) {
    log('warm thumbnails failed: $e');
  }
}

Future<void> dilate(double d) async {
  timeDilation = d;
  mark('dilate', d.toStringAsFixed(1));
  await wait(50);
}

/// Tap with slowed-down transition: logs the tap, waits for the animation to finish.
/// The emulator only renders ~3-5 fps, so transitions run 16x slower and the edit plays them back 24x faster:
/// every transition gets plenty of real frames and looks smooth.
const double kDil = 16.0;
Future<bool> tapSlow(Finder f, String label, {int ms = 2600}) async {
  await dilate(kDil);
  final ok = await tapFinder(f, label);
  await wait((ms * kDil / 4).round());
  await dilate(1.0);
  return ok;
}

Future<bool> tapTextSlow(String t, {int ms = 2600, bool last = true}) => tapSlow(last ? find.text(t).last : find.text(t).first, 'text:$t', ms: ms);

/// Frame-accurate screenshot synced with the host (host touches an ack file via run-as).
Future<void> snap(String name) async {
  final ack = File('${ackDir.path}/$name');
  mark('seqshot', name);
  final end = DateTime.now().add(const Duration(seconds: 15));
  while (!ack.existsSync() && DateTime.now().isBefore(end)) { await Future<void>.delayed(const Duration(milliseconds: 60)); }
}

/// Plays the editor frame by frame: seek, settle, snapshot.
Future<void> seq(String name, int from, int to, {int step = 2, int settleMs = 900}) async {
  StoreDemo.clearSelection?.call();
  StoreDemo.seek?.call(from);
  await wait(2500);
  StoreDemo.clearSelection?.call();
  mark('seq_start', '$name $from $to $step');
  var k = 0;
  for (var f = from; f <= to; f += step) {
    StoreDemo.seek?.call(f);
    await wait(settleMs);
    await snap('${name}_${(k++).toString().padLeft(4, '0')}');
  }
  mark('seq_end', name);
}

/// Types into a field character by character (no soft keyboard is installed on the capture device).
Future<void> typeInto(Finder field, String text, {int cps = 10}) async {
  final et = find.descendant(of: field, matching: find.byType(EditableText));
  if (et.evaluate().isEmpty) return;
  final ctrl = T.c.widget<EditableText>(et.first).controller;
  mark('typing', 'start');
  for (var i = 1; i <= text.length; i++) {
    ctrl.text = text.substring(0, i);
    ctrl.selection = TextSelection.collapsed(offset: i);
    await Future<void>.delayed(Duration(milliseconds: 1000 ~/ cps));
  }
  mark('typing', 'end');
}

Future<void> openCreateItem(String item) async {
  await tapSlow(find.byIcon(Icons.create), 'create', ms: 2200);
  await tapTextSlow(item, ms: 2400);
}

Future<void> newEmptyVideo() async {
  await openCreateItem('New Video');
  await wait(3500);
  if (find.text('Skip for now').evaluate().isNotEmpty) { await tapText('Skip for now'); await wait(2500); }
  await popToStudio();
}

Future<void> addLayerSlow(String button) async {
  await tapSlow(iconOf(Icons.add, 24), 'add-layer', ms: 2400);
  await waitFor(find.text('Add Layer'), timeoutMs: 10000);
  await tapTextSlow(button, ms: 2600);
}

Future<bool> openGraphic(String category, String title) async {
  await addLayerSlow('+ GRAPHIC');
  if (!await waitFor(find.text('Graphics Library'), timeoutMs: 15000)) return false;
  await wait(1000);
  final probes = {'Background': 'Bokeh Circles', 'Text': 'Animated Text', 'Intro & Outro': 'Chapter Title', 'Image & Media': 'Split Screen', 'Charts & Data': 'Bar Chart'};
  for (final c in probes.keys) {
    if (c != category && find.text(probes[c]!).evaluate().isNotEmpty) { await tapText(c); await wait(1000); }
  }
  await reveal(category);
  if (find.text(title).evaluate().isEmpty) await tapTextSlow(category, ms: 2400);
  await reveal(title);
  await wait(20000); // let the live previews load
  if (!await tapTextSlow(title, ms: 3500)) return false;
  await wait(3000);
  return true;
}

Future<bool> aiEdit(String prompt, String tag, {required String targetName}) async {
  if (kGeminiKey.isEmpty) { log('no Gemini key: skipping $tag'); return false; }
  await tapSlow(find.byIcon(Icons.auto_awesome), 'ai-sparkle', ms: 2600);
  await tapTextSlow(targetName, ms: 1800);
  await tapSlow(find.textContaining('Template code'), 'target-template', ms: 1800);
  final fields = find.byType(TextField);
  if (fields.evaluate().isEmpty) return false;
  await typeInto(fields.last, prompt);
  await wait(1200);
  await shot('${tag}_prompt', settle: 200);
  await tapSlow(find.byIcon(Icons.send), 'ai-send', ms: 1500);
  mark('ai', 'thinking');
  final end = DateTime.now().add(const Duration(seconds: 150));
  while (find.text('Stop').evaluate().isNotEmpty && DateTime.now().isBefore(end)) { await wait(500); }
  mark('ai', 'done');
  await wait(3500);
  await shot('${tag}_result', settle: 300);
  return true;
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
    ackDir = Directory('${(await getApplicationSupportDirectory()).path}/acks')..createSync(recursive: true);
    log('ack dir ${ackDir.path}');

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

    app.main();
    await wait(7000);
    await waitFor(find.text('Reelify'), timeoutMs: 30000);
    await shot('a1_welcome');
    await tapText('Skip for now');
    await wait(3000);
    await warmThumbs();

    // ================= Ad projects: import zip -> render in app =================
    if (kOnly == 'adproj') {
      final names = (await (await fetch('adproj.txt', dir)).readAsString()).split('\n').where((l) => l.trim().isNotEmpty).toList();
      for (var i = 0; i < names.length; i++) {
        await step('adproj-$i', () async {
          StoreDemo.importZipPath = (await fetch(names[i].trim(), dir)).path;
          await openCreateItem('Import Project');
          await waitFor(find.textContaining('Project imported'), timeoutMs: 120000);
          await wait(25000);
          StoreDemo.seek?.call(0);
          await wait(4000);
          await shot('p${i}_editor_f0', settle: 500);
          for (final f in [75, 200, 330, 470, 600]) {
            StoreDemo.seek?.call(f);
            await wait(5000);
            await shot('p${i}_editor_f$f', settle: 500);
          }
          StoreDemo.seek?.call(0);
          await wait(2000);
          await tapSlow(find.byTooltip('Save'), 'save', ms: 2800);
          await tapTextSlow('Social HQ', ms: 1500, last: false);
          final before = find.textContaining('Saved to').evaluate().length;
          await tapTextSlow('Add to Render Queue', ms: 2000);
          final end = DateTime.now().add(const Duration(minutes: 45));
          while (find.textContaining('Saved to').evaluate().length <= before && DateTime.now().isBefore(end)) { await wait(3000); }
          log('render done for ${names[i]}');
          await wait(4000);
          await popToStudio();
        });
      }
      mark('done', 'all');
      await wait(3000);
      return;
    }

    // ================= J1: Reverse Engineer -> remake =================
    if (kOnly.isEmpty || kOnly == 'noexport') await step('reverse', () async {
      await recStart('j_reverse');
      mark('beat', 'empty');
      await wait(2500);
      await openCreateItem('Reverse Engineer');
      await waitFor(find.textContaining('scene cuts'), timeoutMs: 30000);
      mark('beat', 'finding');
      await waitFor(find.text('Replace Media'), timeoutMs: 240000);
      await wait(3000);
      await waitGone(spinners(), timeoutMs: 150000);
      mark('beat', 'scenes');
      await wait(3000);
      await shot('r2_scenes_found', settle: 200);
      await tapSlow(find.byIcon(Icons.folder_special), 'remix-pick', ms: 3000);
      var ok = await pickInGallery(8, 'r3');
      if (!ok) {
        StoreDemo.remixFiles = [for (final f in trip) await fetch(f, dir)];
        await tapFinder(find.byIcon(Icons.folder_special), 'remix-pick-demo');
      }
      await waitFor(find.text('Replace Media'), timeoutMs: 60000);
      await wait(3000);
      await waitGone(spinners(), timeoutMs: 120000);
      mark('beat', 'replaced');
      await wait(3000);
      await shot('r4_scenes_replaced', settle: 200);
      await tapSlow(appBarCheck(), 'remix-check', ms: 2600);
      await waitFor(find.text('Create New Video?'), timeoutMs: 30000);
      await tapTextSlow('Create', ms: 3000);
      await wait(7000);
      mark('beat', 'editor');
      await recStop('j_reverse');
      layers('remake');
      await seq('s_remake', 0, 186, step: 2, settleMs: 900);
    });

    // ================= J2: Reelify =================
    mark('exec', 'push_party');
    await wait(30000);
    await warmThumbs();
    await step('reelify', () async {
      await newEmptyVideo();
      await recStart('j_reelify');
      mark('beat', 'empty');
      await wait(2500);
      await openCreateItem('Reelify');
      final picked = await pickInGallery(9, 'l1');
      if (!picked) { log('reelify picker failed'); return; }
      await waitFor(find.text('Reel Preview'), timeoutMs: 120000);
      mark('beat', 'analyzing');
      final end = DateTime.now().add(const Duration(seconds: 120));
      while (find.textContaining('Analyzing').evaluate().isNotEmpty && DateTime.now().isBefore(end)) { await wait(400); }
      mark('beat', 'preview');
      await wait(9000);
      await shot('l2_reel_preview', settle: 200);
      await tapSlow(appBarCheck(), 'reel-check', ms: 2600);
      await waitFor(find.text('Create New Video?'), timeoutMs: 30000);
      await tapTextSlow('Create', ms: 3000);
      await wait(7000);
      mark('beat', 'editor');
      await recStop('j_reelify');
      layers('reelify');
      await seq('s_reel', 0, 186, step: 2, settleMs: 900);
    });

    // ================= J3: Auto captions =================
    await step('captions', () async {
      StoreDemo.seek?.call(0);
      await wait(2000);
      await recStart('j_captions');
      mark('beat', 'empty');
      await wait(2000);
      await addLayerSlow('+ AUTOCAP');
      await wait(5000);
      mark('beat', 'added');
      await recStop('j_captions');
      await seq('s_caps', 0, 210, step: 2, settleMs: 900);
    });

    // ================= J4: AI restyles a title =================
    await step('ai-title', () async {
      StoreDemo.seek?.call(20);
      await wait(2000);
      await recStart('j_ai_title');
      mark('beat', 'empty');
      await wait(2000);
      if (!await openGraphic('Text', 'Floating Text Chip')) return;
      mark('beat', 'editor-before');
      await wait(1500);
      await aiEdit("Change the text to 'IBIZA NIGHTS'. Make it huge (130px), extra bold, gold (#FFD54A) with a soft golden glow, no background bubble, centered on screen.", 'b', targetName: 'Floating Text Chip');
      await tapSlow(find.byIcon(Icons.check), 'editor-save', ms: 3000);
      mark('beat', 'saved');
      await wait(2500);
      await recStop('j_ai_title');
      final g = (StoreDemo.layerSummary?.call() ?? []).lastWhere((l) => l.startsWith('graphic'), orElse: () => 'graphic:x:20:300');
      final gs = int.tryParse(g.split(':')[2]) ?? 20;
      await seq('s_title', gs, gs + 140, step: 2, settleMs: 900);
    });

    // ================= J5: Export =================
    if (kOnly != 'noexport') await step('export', () async {
      await popToStudio();
      StoreDemo.seek?.call(0);
      await wait(2000);
      await recStart('j_export');
      mark('beat', 'empty');
      await wait(2000);
      await tapSlow(find.byTooltip('Save'), 'save', ms: 2800);
      await tapTextSlow('Social HQ', ms: 1500, last: false);
      final before = find.textContaining('Saved to').evaluate().length;
      await tapTextSlow('Add to Render Queue', ms: 2000);
      mark('beat', 'rendering');
      final end = DateTime.now().add(const Duration(minutes: 14));
      while (find.textContaining('Saved to').evaluate().length <= before && DateTime.now().isBefore(end)) { await wait(1500); }
      mark('beat', 'done');
      await wait(4000);
      await recStop('j_export');
      mark('exec', 'front');
      await wait(6000);
      await popToStudio();
    });

    // ================= J6: AI chart from your data =================
    await step('ai-chart', () async {
      await newEmptyVideo();
      StoreDemo.seek?.call(0);
      await recStart('j_ai_chart');
      mark('beat', 'empty');
      await wait(2500);
      if (!await openGraphic('Charts & Data', 'Bar Chart')) return;
      mark('beat', 'editor-before');
      await wait(1500);
      await aiEdit('Use my data: Instagram followers per month — Jan 1.2k, Feb 1.9k, Mar 2.6k, Apr 4.1k, May 6.8k, Jun 9.5k. Title: "My growth in 2026". Purple bars, bold white labels.', 'd', targetName: 'Bar Chart');
      await tapSlow(find.byIcon(Icons.check), 'editor-save', ms: 3000);
      mark('beat', 'saved');
      await wait(2500);
      await recStop('j_ai_chart');
      await seq('s_chart', 0, 165, step: 1, settleMs: 450);
    });

    mark('done', 'all');
    await wait(3000);
  }, (e, st) => log('uncaught: $e @ ${st.toString().split('\n').take(2).join(' | ')}'));
}
