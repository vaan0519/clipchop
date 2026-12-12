#!/usr/bin/env bash
# Runs inside the emulator: installs the capture build, watches logcat markers,
# grabs screenshots/recordings and logs timed events for the ad edit.
set -uo pipefail
APK=$1; OUT=$2; PKG=com.appdev.clipchop
DEMO=${DEMO_DIR:-}
mkdir -p "$OUT/shots" "$OUT/videos" "$OUT/renders" "$OUT/seq"
EV="$OUT/events.txt"; : > "$EV"
adb shell settings put system screen_off_timeout 1800000
adb shell svc power stayon true
adb install -r -g "$APK"
adb shell pm disable-user --user 0 com.google.android.apps.nexuslauncher || true
# No soft keyboard on the capture device (text is typed programmatically)
for ime in $(adb shell ime list -s | tr -d '\r'); do adb shell ime disable "$ime" || true; done
adb shell settings put global sysui_demo_allowed 1
adb shell am broadcast -a com.android.systemui.demo -e command enter
adb shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 0941
adb shell am broadcast -a com.android.systemui.demo -e command battery -e level 100 -e plugged false
adb shell am broadcast -a com.android.systemui.demo -e command network -e wifi show -e level 4 -e mobile hide
adb shell am broadcast -a com.android.systemui.demo -e command notifications -e visible false

push_media() { # files... (pushed so the first argument ends up newest)
  local files=("$@"); local n=${#files[@]}
  for ((k=n-1; k>=0; k--)); do
    adb push "$DEMO/${files[$k]}" /sdcard/DCIM/Camera/ >/dev/null </dev/null
    adb shell touch "/sdcard/DCIM/Camera/${files[$k]}" </dev/null
    sleep 1.1
  done
  adb shell content call --method scan_volume --uri content://media --arg external_primary >/dev/null </dev/null || true
}
if [ -n "$DEMO" ]; then
  adb shell mkdir -p /sdcard/DCIM/Camera
  push_media trip1.mp4 trip2.mp4 trip3.mp4 trip4.mp4 trip5.mp4 trip6.mp4 trip7.mp4 trip8.mp4
  sleep 4
fi
adb logcat -c
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1
sleep 8
adb shell am broadcast -a com.android.systemui.demo -e command enter >/dev/null
adb shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 0941 >/dev/null
adb shell am broadcast -a com.android.systemui.demo -e command notifications -e visible false >/dev/null
(
  adb logcat -v raw -s flutter:I </dev/null | while IFS= read -r line; do
    line=${line//$'\r'/}
    echo "$line" >> "$OUT/log.txt"
    case "$line" in
      *"STORECAP "*) echo "$(date +%s.%N) ${line##*STORECAP }" >> "$EV" ;;
    esac
    case "$line" in
      *"STORECAP seqshot "*) n=${line##*STORECAP seqshot }
           adb exec-out screencap -p > "$OUT/seq/$n.png" </dev/null
           adb shell run-as $PKG touch "files/acks/$n" </dev/null ;;
      *"STORECAP shot "*)  n=${line##*STORECAP shot };  adb exec-out screencap -p > "$OUT/shots/$n.png" </dev/null ;;
      *"STORECAP rec_start "*) n=${line##*STORECAP rec_start }
           # screenrecord stops at 180 s, so record back-to-back parts until rec_stop; stitched on the host afterwards
           rm -f "/tmp/rec_stop_$n"
           ( k=0; while [ ! -f "/tmp/rec_stop_$n" ]; do
               echo "$(date +%s.%N) recseg $n $k" >> "$EV"
               adb shell screenrecord --bit-rate 16000000 --time-limit 170 "/sdcard/${n}_p$k.mp4" </dev/null >/dev/null 2>&1
               k=$((k+1)); done ) & ;;
      *"STORECAP rec_stop "*) n=${line##*STORECAP rec_stop }
           touch "/tmp/rec_stop_$n"; adb shell pkill -INT screenrecord </dev/null; sleep 4
           mkdir -p "$OUT/parts"
           for k in 0 1 2 3 4 5 6 7 8 9; do
             adb pull "/sdcard/${n}_p$k.mp4" "$OUT/parts/${n}_p$k.mp4" >/dev/null 2>&1 </dev/null && adb shell rm -f "/sdcard/${n}_p$k.mp4" </dev/null
           done ;;
      *"STORECAP exec push_party"*) push_media party1.mp4 party2.mp4 party3.mp4 partyphoto1.jpg party4.mp4 party5.mp4 partyphoto2.jpg party6.mp4 party7.mp4
           echo "$(date +%s.%N) exec_done push_party" >> "$EV" ;;
      *"STORECAP exec front"*) sleep 1
           adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 </dev/null ;;
      *"STORECAP done "*) touch /tmp/capture_done ;;
    esac
  done
) &
W=$!
for i in $(seq 1 2400); do
  [ -f /tmp/capture_done ] && break
  if ! adb shell pidof $PKG >/dev/null; then echo "app died"; sleep 8; adb shell pidof $PKG >/dev/null || break; fi
  sleep 6
done
sleep 3
adb pull /sdcard/Download/. "$OUT/renders/" >/dev/null 2>&1 || true
find "$OUT/renders" -type f ! -name '*.mp4' -delete 2>/dev/null || true
adb logcat -d > "$OUT/logcat_full.txt" 2>/dev/null
kill $W 2>/dev/null || true
rm -f /tmp/capture_done
python3 "$(dirname "$0")/stitch_parts.py" "$OUT" "$EV" || true
ls -la "$OUT/shots" "$OUT/videos" "$OUT/renders"
