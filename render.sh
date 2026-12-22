#!/usr/bin/env bash
# Builds the renderer and synthesizer, renders every cut, and muxes the finished film.
#
#   ./render.sh                      full quality (1920x1080, 24 fps, 96 samples/pixel)
#   SCALE=0.33 SPP=4 ./render.sh     quick animatic
#   CUTS="6 7" ./render.sh           re-render only those cuts, then re-assemble
set -euo pipefail
cd "$(dirname "$0")"

SCALE=${SCALE:-1.0}
SPP=${SPP:-96}
OUT=${OUT:-out}
NAME=${NAME:-the_last_signal}

make --no-print-directory
g++ -O3 -ffast-math -std=c++17 audio/synth.cpp -o build/synth
mkdir -p "$OUT/cuts"

ncuts=$(./build/lastsignal cuts | wc -l)
for i in ${CUTS:-$(seq 0 $((ncuts - 1)))}; do
    ./build/lastsignal video "$i" "$OUT/cuts/cut$(printf %02d "$i").mp4" --scale "$SCALE" --spp "$SPP"
done

: > "$OUT/concat.txt"
for i in $(seq 0 $((ncuts - 1))); do
    echo "file 'cuts/cut$(printf %02d "$i").mp4'" >> "$OUT/concat.txt"
done

./build/lastsignal events build/events.txt
./build/synth build/events.txt build/soundtrack.wav

ffmpeg -loglevel error -y -f concat -safe 0 -i "$OUT/concat.txt" -i build/soundtrack.wav \
    -map 0:v:0 -map 1:a:0 -c:v copy -c:a aac -b:a 320k -movflags +faststart \
    -metadata title="The Last Signal" -shortest "$OUT/$NAME.mp4"
echo "finished: $OUT/$NAME.mp4"
