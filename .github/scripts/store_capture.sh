#!/usr/bin/env bash
# Runs inside the emulator: installs the capture build, watches logcat markers, grabs screenshots/recordings.
set -uo pipefail
APK=$1; OUT=$2; PKG=com.appdev.clipchop
mkdir -p "$OUT/shots" "$OUT/videos"
adb shell settings put global window_animation_scale 1
adb shell settings put system screen_off_timeout 1800000
adb shell svc power stayon true
adb install -r -g "$APK"
adb logcat -c
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1
(
  adb logcat -v raw -s flutter:I | while IFS= read -r line; do
    line=${line//$'\r'/}
    echo "$line" >> "$OUT/log.txt"
    case "$line" in
      *"STORECAP shot "*)  n=${line##*STORECAP shot };  adb exec-out screencap -p > "$OUT/shots/$n.png" ;;
      *"STORECAP rec_start "*) n=${line##*STORECAP rec_start }; echo "$n" > /tmp/recname
           (adb shell screenrecord --bit-rate 12000000 --time-limit 175 "/sdcard/$n.mp4" >/dev/null 2>&1 &) ;;
      *"STORECAP rec_stop "*) n=${line##*STORECAP rec_stop }; adb shell pkill -INT screenrecord; sleep 2
           adb pull "/sdcard/$n.mp4" "$OUT/videos/$n.mp4" >/dev/null 2>&1; adb shell rm -f "/sdcard/$n.mp4" ;;
      *"All tests passed"*|*"Some tests failed"*|*"STORECAP done"*) touch /tmp/capture_done ;;
    esac
  done
) &
W=$!
for i in $(seq 1 300); do
  [ -f /tmp/capture_done ] && break
  if ! adb shell pidof $PKG >/dev/null; then echo "app died"; sleep 5; adb shell pidof $PKG >/dev/null || break; fi
  sleep 6
done
sleep 3
adb logcat -d > "$OUT/logcat_full.txt" 2>/dev/null
kill $W 2>/dev/null || true
rm -f /tmp/capture_done
ls -la "$OUT/shots" "$OUT/videos"
