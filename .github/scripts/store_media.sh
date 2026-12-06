#!/usr/bin/env bash
# Builds demo media for the store capture run from Mixkit stock footage
# (Mixkit Stock Video Free License: free for commercial use, no attribution required).
set -euo pipefail
OUT=${1:-demo}; mkdir -p "$OUT/src"; cd "$OUT"
UA="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124 Safari/537.36"

dl() { # id -> src/id.mp4 (1080p if available)
  local id=$1
  [ -s "src/$id.mp4" ] && return 0
  curl -fsSL -A "$UA" -o "src/$id.mp4" "https://assets.mixkit.co/videos/$id/$id-1080.mp4" \
    || curl -fsSL -A "$UA" -o "src/$id.mp4" "https://assets.mixkit.co/videos/$id/$id-720.mp4"
}
VF="crop='min(iw,ih*9/16)':'min(ih,iw*16/9)',scale=720:1280,setsar=1,fps=30"
clip() { # id start dur out
  dl "$1"
  ffmpeg -nostdin -loglevel error -y -ss "$2" -t "$3" -i "src/$1.mp4" -vf "$VF" -an \
    -c:v libx264 -preset veryfast -crf 19 -pix_fmt yuv420p "$4"
}
photo() { # id time out
  dl "$1"
  ffmpeg -nostdin -loglevel error -y -ss "$2" -i "src/$1.mp4" -frames:v 1 -vf "crop='min(iw,ih*9/16)':'min(ih,iw*16/9)',scale=1080:1920" -q:v 2 "$3"
}

# Someone else's viral travel reel (Reverse Engineer source): 8 fast cuts + music
VIRAL=("1954 2 1.1" "2167 3 0.9" "4078 6 1.2" "31089 1 0.8" "1564 4 1.0" "1116 2 1.2" "41160 3 0.9" "1955 5 1.3")
: > list.txt; n=0
for spec in "${VIRAL[@]}"; do set -- $spec; n=$((n+1)); clip "$1" "$2" "$3" "seg$n.mp4"; echo "file 'seg$n.mp4'" >> list.txt; done
ffmpeg -nostdin -loglevel error -y -f concat -safe 0 -i list.txt -c copy viral_silent.mp4

# Music bed (Mixkit free music); falls back to silence
MUSIC=$(curl -fsSL -A "$UA" "https://mixkit.co/free-stock-music/tag/summer/" | grep -oE 'https://assets\.mixkit\.co/music/[0-9]+/[0-9]+\.mp3' | head -1 || true)
if [ -n "$MUSIC" ] && curl -fsSL -A "$UA" -o music_src.mp3 "$MUSIC"; then
  echo "music: $MUSIC" > music.txt
  ffmpeg -nostdin -loglevel error -y -ss 8 -t 40 -i music_src.mp3 -af "afade=t=in:d=0.3" -c:a libmp3lame -b:a 192k music.mp3
else
  ffmpeg -nostdin -loglevel error -y -f lavfi -i anullsrc=r=44100:cl=stereo -t 40 -c:a libmp3lame music.mp3
fi
ffmpeg -nostdin -loglevel error -y -i viral_silent.mp4 -i music.mp3 -map 0:v -map 1:a -c:v copy -c:a aac -b:a 160k -shortest viral_edit.mp4
cp viral_edit.mp4 original_viral.mp4

# "Your trip" clips for the remake (mountains / hiking)
i=0; for spec in "36985 3 4" "2385 4 4" "41580 2 4" "114 3 4" "26070 5 4" "4040 2 4" "14745 6 4" "16119 4 4"; do
  set -- $spec; i=$((i+1)); clip "$1" "$2" "$3" "trip$i.mp4"; done

# Camera roll for Reelify (night out with friends)
i=0; for spec in "13265 2 4" "4185 0.5 4" "303 3 4" "33906 5 4" "4064 4 4" "37008 3 4" "4026 2 4"; do
  set -- $spec; i=$((i+1)); clip "$1" "$2" "$3" "party$i.mp4"; done
photo 37008 8 partyphoto1.jpg; photo 40367 5 partyphoto2.jpg

# Template media (food) and the legacy names used by the test
i=0; for spec in "10434 2 4" "372 2 4" "10420 2 4" "26085 2 4" "1168 2 4"; do set -- $spec; i=$((i+1)); clip "$1" "$2" "$3" "clip$i.mp4"; done
photo 372 4 photo1.jpg; photo 10420 4 photo2.jpg; photo 10434 4 photo3.jpg

cat > manifest.json <<'J'
{"viral":"viral_edit.mp4",
 "reel":[{"file":"party1.mp4","duration":4.0},{"file":"party2.mp4","duration":4.0},{"file":"party3.mp4","duration":4.0},{"file":"party4.mp4","duration":4.0},{"file":"party5.mp4","duration":4.0}],
 "trip":["trip1.mp4","trip2.mp4","trip3.mp4","trip4.mp4","trip5.mp4","trip6.mp4","trip7.mp4","trip8.mp4"],
 "captions":[{"startMs":0,"endMs":1300,"text":"FRIDAY NIGHT"},{"startMs":1300,"endMs":2600,"text":"WITH THE CREW"},{"startMs":2600,"endMs":3900,"text":"NO SLEEP"},{"startMs":3900,"endMs":5300,"text":"JUST VIBES"},{"startMs":5300,"endMs":6800,"text":"BEST NIGHT"},{"startMs":6800,"endMs":8500,"text":"OF THE YEAR"},{"startMs":8500,"endMs":12000,"text":"MADE WITH CLIPCHOP"}]}
J
rm -rf src seg*.mp4 list.txt viral_silent.mp4 music_src.mp3
ls -la
