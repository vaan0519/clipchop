#!/usr/bin/env bash
# Builds vertical demo clips from Blender open movies (CC-BY 3.0) for the store capture run.
set -euo pipefail
OUT=${1:-demo}; mkdir -p "$OUT"; cd "$OUT"
B=https://download.blender.org
declare -A SRC=([tos]=$B/demo/movies/ToS/tears_of_steel_720p.mov [sin]=$B/durian/movies/Sintel.2010.720p.mkv [bbb]=$B/peach/bigbuckbunny_movies/big_buck_bunny_720p_h264.mov)
for k in "${!SRC[@]}"; do curl -fsSL --retry 3 -o "$k.src" "${SRC[$k]}" & done; wait
ls -la *.src
VF="crop=ih*9/16:ih,scale=720:1280,setsar=1,fps=30"
cut() { # src start dur out
  ffmpeg -nostdin -loglevel error -y -ss "$2" -t "$3" -i "$1.src" -vf "$VF" -af "aresample=44100" -ac 2 \
    -c:v libx264 -preset veryfast -crf 20 -pix_fmt yuv420p -c:a aac -b:a 128k "$4"
}
# Reelify clips (4 s each)
i=0; for spec in "tos 92" "sin 128" "bbb 64" "tos 455" "sin 335"; do
  set -- $spec; i=$((i+1)); cut "$1" "$2" 4 "clip$i.mp4"
done
# "Viral" fast-cut video: 14 cuts of 0.6-1.4 s
: > list.txt; n=0
for spec in "tos 30 1.2" "sin 75 0.8" "bbb 140 1.0" "tos 210 0.7" "sin 210 1.3" "bbb 260 0.6" "tos 330 1.1" \
            "sin 400 0.9" "bbb 330 1.2" "tos 520 0.8" "sin 480 1.0" "bbb 420 0.7" "tos 600 1.4" "sin 560 1.0"; do
  set -- $spec; n=$((n+1)); cut "$1" "$2" "$3" "v$n.mp4"; echo "file 'v$n.mp4'" >> list.txt
done
ffmpeg -nostdin -loglevel error -y -f concat -safe 0 -i list.txt -c:v libx264 -preset veryfast -crf 20 -pix_fmt yuv420p -c:a aac viral_edit.mp4
cat > manifest.json <<'J'
{"viral":"viral_edit.mp4",
 "reel":[{"file":"clip1.mp4","duration":4.0},{"file":"clip2.mp4","duration":4.0},{"file":"clip3.mp4","duration":4.0},{"file":"clip4.mp4","duration":4.0},{"file":"clip5.mp4","duration":4.0}],
 "captions":[{"startMs":0,"endMs":1100,"text":"THIS EDIT TOOK"},{"startMs":1100,"endMs":2200,"text":"30 SECONDS"},{"startMs":2200,"endMs":3400,"text":"EVERY CUT FOUND"},{"startMs":3400,"endMs":4600,"text":"AUTOMATICALLY"},{"startMs":4600,"endMs":5800,"text":"SWAP YOUR CLIPS"},{"startMs":5800,"endMs":7200,"text":"AND POST IT"},{"startMs":7200,"endMs":9000,"text":"MADE WITH CLIPCHOP"}]}
J
rm -f *.src v*.mp4 list.txt
ls -la
