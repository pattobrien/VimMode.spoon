#!/bin/sh
# usage: run.sh [spoon to test] [result file]
directory=$(cd "$(dirname "$0")" && pwd)
spoon=$(cd "${1:-$directory/../..}" && pwd)
output=${2:-/tmp/vimmode-conformance.txt}
hs=/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs

rm -f "$output"
"$hs" -q -t 5 -c "VimModeConformance = { spoon = '$spoon', output = '$output' } dofile('$directory/run.lua')" > "$output.hs" 2>&1 < /dev/null &
client=$!

for _ in $(seq 1 900); do
  grep -q '^done' "$output" 2>/dev/null && break
  sleep 1
done

kill $client 2>/dev/null
cat "$output" || cat "$output.hs"
grep -q '^done.* failed=0 errors=0 .* ok$' "$output"
