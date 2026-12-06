#!/usr/bin/env bash
# Runs inside the emulator: installs the capture build, watches logcat markers, grabs screenshots/recordings.
set -uo pipefail
APK=$1; OUT=$2; PKG=com.appdev.clipchop
mkdir -p "$OUT/shots" "$OUT/videos"
adb shell settings put global window_animation_scale 1
adb shell settings put system screen_off_timeout 1800000
adb shell svc power stayon true
adb install -r -g "$APK"
# Clean status bar, no launcher ANR dialogs
adb shell settings put global sysui_demo_allowed 1
adb shell am broadcast -a com.android.systemui.demo -e command enter
adb shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 0941
adb shell am broadcast -a com.android.systemui.demo -e command battery -e level 100 -e plugged false
adb shell am broadcast -a com.android.systemui.demo -e command network -e wifi show -e level 4 -e mobile hide
adb shell am broadcast -a com.android.systemui.demo -e command notifications -e visible false
adb shell pm disable-user --user 0 com.google.android.apps.nexuslauncher || true
adb shell settings put secure anr_show_background 0 || true
# Demo media in the gallery (for the real media picker)
DEMO=${DEMO_DIR:-}
if [ -n "$DEMO" ]; then
  adb shell mkdir -p /sdcard/DCIM/Camera
  for f in photo3.jpg photo2.jpg photo1.jpg clip5.mp4 clip4.mp4 clip3.mp4 clip2.mp4 clip1.mp4; do adb push "$DEMO/$f" /sdcard/DCIM/Camera/ >/dev/null; sleep 1; adb shell touch /sdcard/DCIM/Camera/$f; done
  adb shell content call --method scan_volume --uri content://media --arg external_primary || true
  sleep 5
fi
adb logcat -c
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1
(
  adb logcat -v raw -s flutter:I | while IFS= read -r line; do
    line=${line//$'\r'/}
    echo "$line" >> "$OUT/log.txt"
    case "$line" in
      *"STORECAP shot "*)  n=${line##*STORECAP shot };  adb exec-out screencap -p > "$OUT/shots/$n.png" </dev/null ;;
      *"STORECAP dismiss "*) adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS >/dev/null 2>&1 </dev/null ;;
      *"STORECAP rec_start "*) n=${line##*STORECAP rec_start }; echo "$n" > /tmp/recname
           (adb shell screenrecord --bit-rate 12000000 --time-limit 175 "/sdcard/$n.mp4" >/dev/null 2>&1 </dev/null &) ;;
      *"STORECAP rec_stop "*) n=${line##*STORECAP rec_stop }; adb shell pkill -INT screenrecord </dev/null; sleep 2
           adb pull "/sdcard/$n.mp4" "$OUT/videos/$n.mp4" >/dev/null 2>&1 </dev/null; adb shell rm -f "/sdcard/$n.mp4" </dev/null ;;
      *"All tests passed"*|*"Some tests failed"*|*"STORECAP done"*) touch /tmp/capture_done ;;
    esac
  done
) &
W=$!
for i in $(seq 1 700); do
  [ -f /tmp/capture_done ] && break
  if ! adb shell pidof $PKG >/dev/null; then echo "app died"; sleep 5; adb shell pidof $PKG >/dev/null || break; fi
  sleep 6
done
sleep 3
adb logcat -d > "$OUT/logcat_full.txt" 2>/dev/null
kill $W 2>/dev/null || true
rm -f /tmp/capture_done
ls -la "$OUT/shots" "$OUT/videos"
