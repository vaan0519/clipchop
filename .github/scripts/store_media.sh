#!/usr/bin/env bash
# Builds vertical demo clips from Blender open movies (CC-BY 3.0) for the store capture run.
set -euo pipefail
OUT=${1:-demo}; mkdir -p "$OUT"; cd "$OUT"
B=https://download.blender.org
# Tears of Steel (c) Blender Foundation | mango.blender.org, CC-BY 3.0
curl -fsSL --retry 3 -o tos.src "$B/demo/movies/ToS/tears_of_steel_720p.mov"
ls -la *.src
VF="crop=ih*9/16:ih,scale=720:1280,setsar=1,fps=30"
cut() { # src start dur out
  ffmpeg -nostdin -loglevel error -y -ss "$2" -t "$3" -i "$1.src" -vf "$VF" -af "aresample=44100" -ac 2 \
    -c:v libx264 -preset veryfast -crf 20 -pix_fmt yuv420p -c:a aac -b:a 128k "$4"
}
# Reelify clips (4 s each)
i=0; for spec in "tos 34" "tos 197" "tos 263" "tos 316.5" "tos 227"; do
  set -- $spec; i=$((i+1)); cut "$1" "$2" 4 "clip$i.mp4"
done
# "Viral" fast-cut video: 10 single-shot cuts taken from the demo clips (one clean cut between each)
: > list.txt; n=0
for spec in "clip2 0.2 1.1" "clip4 0.5 0.8" "clip1 0.6 1.0" "clip3 0.3 0.9" "clip5 0.4 1.2" "clip2 1.6 0.7" "clip4 1.8 1.0" "clip3 2.0 0.8" "clip1 2.0 1.1" "clip5 2.2 1.0"; do
  set -- $spec; n=$((n+1))
  ffmpeg -nostdin -loglevel error -y -ss "$2" -t "$3" -i "$1.mp4" -c:v libx264 -preset veryfast -crf 20 -pix_fmt yuv420p -c:a aac -b:a 128k "seg$n.mp4"
  echo "file 'seg$n.mp4'" >> list.txt
done
ffmpeg -nostdin -loglevel error -y -f concat -safe 0 -i list.txt -c:v libx264 -preset veryfast -crf 20 -pix_fmt yuv420p -c:a aac viral_edit.mp4
# Photos and a music bed for gallery/templates
k=0; for t in 179 521 359; do k=$((k+1)); ffmpeg -nostdin -loglevel error -y -ss $t -i tos.src -frames:v 1 -vf "crop=ih*9/16:ih,scale=1080:1920" -q:v 3 "photo$k.jpg"; done
ffmpeg -nostdin -loglevel error -y -ss 600 -t 30 -i tos.src -vn -c:a libmp3lame -b:a 160k music.mp3
cat > manifest.json <<'J'
{"viral":"viral_edit.mp4",
 "reel":[{"file":"clip1.mp4","duration":4.0},{"file":"clip2.mp4","duration":4.0},{"file":"clip3.mp4","duration":4.0},{"file":"clip4.mp4","duration":4.0},{"file":"clip5.mp4","duration":4.0}],
 "captions":[{"startMs":0,"endMs":1100,"text":"THIS EDIT TOOK"},{"startMs":1100,"endMs":2200,"text":"30 SECONDS"},{"startMs":2200,"endMs":3400,"text":"EVERY CUT FOUND"},{"startMs":3400,"endMs":4600,"text":"AUTOMATICALLY"},{"startMs":4600,"endMs":5800,"text":"SWAP YOUR CLIPS"},{"startMs":5800,"endMs":7200,"text":"AND POST IT"},{"startMs":7200,"endMs":9000,"text":"MADE WITH CLIPCHOP"}]}
J
rm -f *.src seg*.mp4 list.txt
ls -la
