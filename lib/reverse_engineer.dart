// Reverse Engineer: turns an existing video into an editable ClipChop video.
//
// Detects every scene cut with FFmpeg, then builds a composition with one video
// layer per scene (all pointing at the same source file, each with its own
// start/end trim) plus one audio layer carrying the original soundtrack. The
// result works as a template: Remix swaps the scenes for the user's own media
// while keeping the original cut timing and audio.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';

import 'main.dart';

/// How different two consecutive frames must be (0–1) to count as a cut.
const double kSceneCutThreshold = 0.30;

/// Cuts closer together than this are merged (flashes, fades, glitches).
const double kMinSceneSeconds = 0.5;

class _VideoInfo {
  _VideoInfo(this.width, this.height, this.fps, this.durationSeconds);
  final int width, height;
  final int fps;
  final double durationSeconds;
}

Future<_VideoInfo> _probeVideo(String path) async {
  final session = await FFprobeKit.execute(
    "-v error -select_streams v:0 -show_streams -show_format -of json '$path'",
  );
  final out = await session.getOutput() ?? '';
  final data = jsonDecode(out) as Map<String, dynamic>;
  final streams = (data['streams'] as List?) ?? const [];
  if (streams.isEmpty) throw Exception("This file doesn't contain a video track.");
  final stream = streams.first as Map<String, dynamic>;

  int width = (stream['width'] as num?)?.toInt() ?? 1080;
  int height = (stream['height'] as num?)?.toInt() ?? 1920;

  // Phone videos are often stored landscape with a rotation flag.
  int rotation = int.tryParse('${(stream['tags'] as Map?)?['rotate'] ?? ''}') ?? 0;
  for (final side in (stream['side_data_list'] as List?) ?? const []) {
    final r = (side as Map)['rotation'];
    if (r is num) rotation = r.toInt();
  }
  if (rotation.abs() % 180 == 90) {
    final t = width; width = height; height = t;
  }

  double parseRate(String? rate) {
    if (rate == null || !rate.contains('/')) return 0;
    final parts = rate.split('/');
    final num = double.tryParse(parts[0]) ?? 0, den = double.tryParse(parts[1]) ?? 1;
    return den == 0 ? 0 : num / den;
  }
  var fpsValue = parseRate(stream['avg_frame_rate'] as String?);
  if (fpsValue <= 0) fpsValue = parseRate(stream['r_frame_rate'] as String?);
  final fps = fpsValue <= 0 ? 30 : fpsValue.round().clamp(24, 60).toInt();

  final duration = double.tryParse('${(data['format'] as Map?)?['duration'] ?? ''}') ?? 0;
  if (duration <= 0) throw Exception("Couldn't read the video's length.");
  return _VideoInfo(width, height, fps, duration);
}

Future<bool> _hasAudio(String path) async {
  final session = await FFprobeKit.execute("-v error -select_streams a:0 -show_entries stream=codec_type -of csv=p=0 '$path'");
  final out = await session.getOutput();
  return out != null && out.trim().isNotEmpty;
}

/// Returns the timestamps (seconds) where a new scene starts, excluding 0.
Future<List<double>> detectSceneCuts(String path, double durationSeconds) async {
  // Downscale first: scene scores barely change and detection is many times faster.
  final session = await FFmpegKit.execute(
    "-hide_banner -nostats -loglevel info -i '$path' -an -sn -vf \"scale=320:-2,select='gt(scene,$kSceneCutThreshold)',showinfo\" -f null -",
  );
  final logs = await session.getAllLogsAsString() ?? '';
  final times = RegExp(r'pts_time:\s*([0-9]+(?:\.[0-9]+)?)')
      .allMatches(logs)
      .map((m) => double.parse(m.group(1)!))
      .toList()
    ..sort();

  final cuts = <double>[];
  var last = 0.0;
  for (final t in times) {
    if (t - last < kMinSceneSeconds) continue; // too close to the previous cut
    if (durationSeconds - t < kMinSceneSeconds) break; // too close to the end
    cuts.add(t);
    last = t;
  }
  return cuts;
}

String _aspectLabel(int w, int h) {
  final ratio = w / h;
  const known = {'9:16': 9 / 16, '16:9': 16 / 9, '1:1': 1.0, '4:5': 4 / 5, '3:4': 3 / 4, '4:3': 4 / 3};
  for (final e in known.entries) {
    if ((ratio - e.value).abs() / e.value < 0.02) return e.key;
  }
  int gcd(int a, int b) => b == 0 ? a : gcd(b, a % b);
  final g = gcd(w, h);
  return '${w ~/ g}:${h ~/ g}';
}

/// Builds a new composition from [sourcePath]. [onStatus] reports progress text.
Future<CompositionTemplate> reverseEngineerVideo(String sourcePath, {required String title, void Function(String status)? onStatus}) async {
  onStatus?.call('Reading video…');

  // Keep our own copy so the project doesn't break if the picker's cache is cleared.
  var videoPath = sourcePath;
  final mediaDir = await getAppMediaDirectory();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  try {
    final ext = sourcePath.contains('.') ? sourcePath.split('.').last : 'mp4';
    videoPath = (await File(sourcePath).copy('${mediaDir.path}/reverse_${stamp}_source.$ext')).path;
  } catch (_) {}

  final info = await _probeVideo(videoPath);

  onStatus?.call('Finding scene cuts…');
  final cuts = await detectSceneCuts(videoPath, info.durationSeconds);

  // Composition matches the source video's shape (long side capped at 1920).
  final scale = math.min(1.0, 1920 / math.max(info.width, info.height));
  final compW = ((info.width * scale) / 2).round() * 2;
  final compH = ((info.height * scale) / 2).round() * 2;
  final fps = info.fps;
  final composition = createBlankComposition(title, compW, compH, fps, info.durationSeconds, _aspectLabel(compW, compH));
  composition.description = 'Reverse engineered: ${cuts.length + 1} scenes';
  final totalFrames = composition.durationInFrames;

  // Scene boundaries in frames, so scenes sit back to back with no gaps.
  final boundaries = <int>[0, ...cuts.map((t) => (t * fps).round()), totalFrames];
  final starts = <int>[];
  for (final b in boundaries) {
    if (starts.isEmpty || b > starts.last) starts.add(b);
  }

  onStatus?.call('Building ${starts.length - 1} scenes…');
  for (var i = 0; i < starts.length - 1; i++) {
    final startFrame = starts[i];
    final endFrame = starts[i + 1];
    final layer = createLayer(LayerKind.video, composition.layers.length, totalFrames, fps: fps);
    layer.id = 'video-$stamp-scene${i + 1}';
    layer.name = 'Scene ${i + 1}';
    layer.content = videoPath;
    layer.mediaOrigin = 'local';
    layer.startFrame = startFrame;
    layer.durationInFrames = endFrame - startFrame;
    layer.style
      ..x = 0
      ..y = 0
      ..width = 100
      ..height = 100
      ..startTrimMs = (startFrame / fps * 1000).round()
      ..endTrimMs = (endFrame / fps * 1000).round()
      ..isMuted = true // the soundtrack lives on its own audio layer
      ..volume = 0;
    // Hard cuts, exactly like the original.
    layer.introAnimation = 'None';
    layer.outroAnimation = 'None';
    composition.layers.add(layer);
  }

  if (await _hasAudio(videoPath)) {
    onStatus?.call('Extracting audio…');
    final audioPath = '${mediaDir.path}/reverse_${stamp}_audio.m4a';
    final session = await FFmpegKit.execute("-y -hide_banner -i '$videoPath' -vn -c:a aac -b:a 192k '$audioPath'");
    if ((await session.getReturnCode())?.isValueSuccess() ?? false) {
      final audio = createLayer(LayerKind.audio, composition.layers.length, totalFrames, fps: fps);
      audio.id = 'audio-$stamp-original';
      audio.name = 'Original audio';
      audio.content = audioPath;
      audio.mediaOrigin = 'extracted';
      audio.startFrame = 0;
      audio.durationInFrames = totalFrames;
      audio.style
        ..volume = 1.0
        ..startTrimMs = 0
        ..endTrimMs = (info.durationSeconds * 1000).round();
      audio.introAnimation = 'None';
      audio.outroAnimation = 'None';
      composition.layers.add(audio);
    }
  }

  return composition;
}
