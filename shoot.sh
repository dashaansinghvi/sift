#!/bin/zsh
# Test only. shoot.sh <home> <out folder> "<script>": runs Sift behind other windows and saves a picture at every snap: step.
H=$1; OUT=$2; : > $OUT/log.txt
open -g -n --env SIFT_HOME=$H --env SIFT_SCRIPT="id:;wait:1;$3;quit:" -o $OUT/log.txt ${0:A:h}/build/SiftTest.app
n=0; for i in {1..1200}; do
  W=$(awk '/^window/{print $2}' $OUT/log.txt); c=$(grep -c '^snap' $OUT/log.txt)
  if [ "$c" -gt $n ]; then n=$((n+1)); f=$(grep '^snap' $OUT/log.txt | sed -n "${n}p" | cut -d' ' -f2); sleep 0.5; screencapture -x -o -l $W $OUT/$f.png; sips -Z 1500 $OUT/$f.png >/dev/null; fi
  sleep 0.1; [ $i -gt 20 ] && ! pgrep -f "SiftTest.app/Contents/MacOS/Sift" >/dev/null && break
done; grep -v '^snap' $OUT/log.txt
