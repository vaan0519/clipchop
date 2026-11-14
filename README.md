# Clipchop

Clipchop is a Flutter app that recreates the core Remotion studio workflow for
Android and iOS from a shared Dart codebase.

## What is included

- Cross-platform Android/iOS app using Flutter.
- Remotion-inspired composition library with typed templates, layers, keyframes,
  aspect ratios, dimensions, FPS, and user-defined durations.
- Video setup controls for creating new videos with custom width, height, FPS,
  and length.
- Frame-accurate preview with animated layer state derived from timeline data.
- Shared timeline scrubber for multiple video, text, image, audio, and shape
  tracks.
- Tap-to-edit layer inspector for React component names, content/source details,
  timing, position, size, opacity, scale, rotation, font size, radius, color, and
  audio volume.
- React code editor view that regenerates and rerenders the preview from an
  editable Remotion-style composition payload.
- Render preset selector with an export queue that saves completed render
  packages to a writable Downloads directory when available.

## Running locally

```sh
flutter pub get
flutter run
```

To create native platform folders if they are missing in a fresh checkout:

```sh
flutter create --platforms android,ios .
```

## Validation

```sh
flutter analyze
flutter test
```
