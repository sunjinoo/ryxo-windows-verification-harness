#!/usr/bin/env bash
# The three lines the download page tells a person to type, typed verbatim, on a clean machine.
#
# Not a release gate and not the freeze pass. One question: does the instruction work when someone
# follows it. Nothing here is fixed, repaired or worked around silently: where the page says "try
# chmod +x if it fails", the second attempt is labelled as the second attempt.
set -u
URL="${1:-}"
SHA="${2:-}"
OUT="${3:-$RUNNER_TEMP/shots}"
ED="${4:-infinity}"
mkdir -p "$OUT"
HB="$OUT/heartbeat-doclines.txt"
log() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$HB"; }

log "D0: the lines a person is told to type, on a clean machine"
log "  $(uname -a)"
if [ -f /etc/os-release ]; then log "  $(grep PRETTY_NAME /etc/os-release | head -1)"; fi
log "  java on the machine itself: $(java -version 2>&1 | head -1 || echo 'no java')"
log "  the published asset: $URL"
log "  the published sum given: $SHA"
ZIPNAME=$(basename "${URL%%\?*}")
log "  the zip name a person would have: $ZIPNAME"

export DEBIAN_FRONTEND=noninteractive
sudo apt-get update -qq >/dev/null 2>&1
sudo apt-get install -y -qq unzip xvfb imagemagick x11-utils >/dev/null 2>&1
log "  unzip: $(command -v unzip || echo missing), Xvfb: $(command -v Xvfb || echo missing), import: $(command -v import || echo missing)"
Xvfb :99 -screen 0 1920x1080x24 >/dev/null 2>&1 &
XVFB=$!
export DISPLAY=:99
sleep 3
log "  the display: $(xdpyinfo 2>/dev/null | grep dimensions || echo 'no dimensions reported')"

DL="$RUNNER_TEMP/docline-download"
rm -rf "$DL"; mkdir -p "$DL"
log "D1: download it by its public url"
cd "$DL"
curl -sSL --retry 3 -o "$ZIPNAME" "$URL"
BYTES=$(stat -c %s "$ZIPNAME")
GOT=$(sha256sum "$ZIPNAME" | awk '{print $1}')
log "  downloaded: $BYTES bytes, sha256 $GOT"
if [ -n "$SHA" ] && [ "$(echo "$SHA" | tr 'A-Z' 'a-z')" = "$GOT" ]; then log "  matches the published sum given: True"; else log "  matches the published sum given: False"; fi

for pass in 1 2; do
  D="$RUNNER_TEMP/docline-pass$pass"
  rm -rf "$D"; mkdir -p "$D"
  cd "$D"
  log "PASS $pass: an empty folder, $D, $(ls -A "$D" | wc -l) entries in it"
  cp "$DL/$ZIPNAME" .
  log "  line 1: unzip $ZIPNAME"
  unzip "$ZIPNAME" < /dev/null > "$OUT/docline-$pass-unzip.txt" 2>&1
  UZ=$?
  log "  unzip exit code: $UZ"
  if grep -qi 'password' "$OUT/docline-$pass-unzip.txt"; then log "  the unzip asked for a password"; else log "  the unzip asked for nothing"; fi
  log "  what unzip printed, first 5 and last 5 lines:"
  head -5 "$OUT/docline-$pass-unzip.txt" | sed 's/^/    /' | tee -a "$HB"
  tail -5 "$OUT/docline-$pass-unzip.txt" | sed 's/^/    /' | tee -a "$HB"
  log "  what is in the folder now: [$(ls -A | tr '\n' ' ')]"
  log "  line 2: cd ryxo"
  if [ -d ryxo ]; then
    log "  cd ryxo worked, the folder is called ryxo"
    cd ryxo
  else
    log "  cd ryxo FAILED: no folder called ryxo here, so the page does not match the archive"
    continue
  fi
  log "  line 3: bin/ryxo"
  if [ -f bin/ryxo ]; then
    log "  bin/ryxo exists, mode $(stat -c %A bin/ryxo), size $(stat -c %s bin/ryxo) bytes"
    if [ -x bin/ryxo ]; then log "  it is executable as shipped: no chmod needed"; else log "  it is NOT executable as shipped: the page's chmod step is needed"; fi
    log "  the first two lines of it:"
    head -2 bin/ryxo | sed 's/^/    /' | tee -a "$HB"
  else
    log "  there is no bin/ryxo in the folder, so the third line cannot work"
    continue
  fi
  ( bin/ryxo > "$OUT/docline-$pass-app.txt" 2>&1 & echo $! > "$OUT/docline-$pass.pid" )
  sleep 40
  PID=$(cat "$OUT/docline-$pass.pid" 2>/dev/null || echo 0)
  ALIVE="no"
  if [ "$PID" != "0" ] && kill -0 "$PID" 2>/dev/null; then ALIVE="yes"; fi
  log "  bin/ryxo run as typed: process alive after 40 s: $ALIVE"
  import -window root "$OUT/docline-$pass-running.png" 2>/dev/null && log "  captured $OUT/docline-$pass-running.png" || log "  the screenshot failed"
  log "  what it printed, $(wc -l < "$OUT/docline-$pass-app.txt" 2>/dev/null || echo 0) line(s):"
  head -20 "$OUT/docline-$pass-app.txt" | sed 's/^/    /' | tee -a "$HB"
  if [ "$ALIVE" = "yes" ]; then
    kill "$PID" 2>/dev/null
    sleep 2
  else
    log "  it is not running, so the same command is run in the foreground to read its exit code and its last words:"
    timeout 60 bin/ryxo > "$OUT/docline-$pass-app2.txt" 2>&1
    log "  exit code of bin/ryxo run in the foreground: $?"
    tail -20 "$OUT/docline-$pass-app2.txt" | sed 's/^/    /' | tee -a "$HB"
    if [ ! -x bin/ryxo ]; then
      log "  the page says to try chmod +x when it fails, so that is the second attempt, labelled:"
      chmod +x bin/ryxo
      log "  after chmod +x the mode is $(stat -c %A bin/ryxo)"
      timeout 60 bin/ryxo > "$OUT/docline-$pass-app3.txt" 2>&1 &
      APID=$!
      sleep 40
      if kill -0 "$APID" 2>/dev/null; then log "  after chmod +x: still running after 40 s: yes"; import -window root "$OUT/docline-$pass-running-chmod.png" 2>/dev/null; kill "$APID" 2>/dev/null; else log "  after chmod +x: still running after 40 s: no, exit code $?"; tail -20 "$OUT/docline-$pass-app3.txt" | sed 's/^/    /' | tee -a "$HB"; fi
    fi
  fi
done

log "D2: the record"
REC="$OUT/documented-commands-$ED.txt"
{
  echo "the three lines the page gives, typed verbatim"
  echo "url $URL"
  echo "bytes $BYTES"
  echo "sha256 $GOT"
  echo "published sum given $SHA"
  echo "unzip output pass 1: docline-1-unzip.txt, pass 2: docline-2-unzip.txt"
  echo "app output pass 1: docline-1-app.txt, pass 2: docline-2-app.txt"
  echo "screenshots: docline-1-running.png, docline-2-running.png"
  echo "what this machine cannot test there is no Windows warning surface here at all (no SmartScreen, Defender or UAC), and the app is photographed on a virtual X display, not a real desktop session"
} > "$REC"
sed 's/^/    /' "$REC" | tee -a "$HB"
log "  this is the documented-commands check: evidence about the instruction, not a release gate"
log "done"
