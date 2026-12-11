#!/usr/bin/env bash
# What happens today, on a clean Linux machine, with the package a person can download from the release page.
#
# This is evidence about the published build, not about any freeze candidate and not a release gate. It downloads the
# published asset by its public URL, prints its own byte count and sha256 next to the sum the release publishes, looks
# at what the package actually contains, installs it the way its own contents say to, starts it on a virtual display,
# screenshots it, and records everything. Where the package's own contents do not say how to install it, the log says
# so and nothing is guessed.
set -u
URL="${1:-}"
SHA="${2:-}"
SUMS="${3:-https://github.com/sunjinoo/ryxo-downloads/releases/download/v2.0.0/SHA256SUMS-2.0.0-69.txt}"
OUT="${4:-$RUNNER_TEMP/shots}"
ED="${5:-infinity}"
mkdir -p "$OUT"
HB="$OUT/heartbeat-published-linux.txt"
log() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$HB"; }

log "L0: the published Linux package for $ED, on a clean hosted machine"
log "  url: $URL"
if [ -z "$SUMS" ]; then
  LEAF=$(basename "${URL%%\?*}")
  VER=$(echo "$LEAF" | sed -nE 's/^ryxo-([0-9]+\.[0-9]+\.[0-9]+)\.[0-9]+-.*/\1/p')
  BUILD=$(echo "$LEAF" | sed -nE 's/^ryxo-[0-9]+\.[0-9]+\.[0-9]+\.([0-9]+)-.*/\1/p')
  if [ -n "$VER" ] && [ -n "$BUILD" ]; then
    SUMS="$(dirname "$URL")/SHA256SUMS-$VER-$BUILD.txt"
    log "  no sums url was given, so it is taken from the asset name: $SUMS"
  else
    log "  no sums url was given and the asset name [$LEAF] carries no build number"
  fi
fi
log "  the published sum given to this run: $SHA"
log "  $(uname -a)"
if [ -f /etc/os-release ]; then log "  $(grep PRETTY_NAME /etc/os-release | head -1)"; fi
log "  java on this machine: $(java -version 2>&1 | head -1 || echo 'no java')"

log "L1: download it by its public url and check it against the published sum"
ZIP="$RUNNER_TEMP/published-linux.zip"
t0=$(date +%s)
if ! curl -sSL --retry 3 -o "$ZIP" "$URL"; then log "  the download failed"; log "done"; exit 0; fi
log "  downloaded in $(( $(date +%s) - t0 )) s"
BYTES=$(stat -c %s "$ZIP")
GOT=$(sha256sum "$ZIP" | awk '{print $1}')
log "  bytes: $BYTES"
log "  sha256: $GOT"
if [ "$(echo "$SHA" | tr 'A-Z' 'a-z')" = "$GOT" ]; then log "  matches the published sum given to this run: True"; else log "  matches the published sum given to this run: False"; fi
SUMS_AGREE="not compared"
if [ -n "$SUMS" ]; then
  SUMFILE="$RUNNER_TEMP/published-sums.txt"
  if curl -sSL -o "$SUMFILE" "$SUMS"; then
    log "  the published sums file [$SUMS], whole:"
    sed 's/^/    /' "$SUMFILE" | tee -a "$HB"
    ASSET=$(basename "${URL%%\?*}")
    log "  the asset name looked for in the sums file: $ASSET"
    LINE=$(awk -v a="$ASSET" '{n=$2; sub(/^\*/,"",n); if (n==a) {print; exit}}' "$SUMFILE")
    if [ -n "$LINE" ]; then
      SUMINFILE=$(echo "$LINE" | awk '{print tolower($1)}')
      log "  the sums file line for this asset: [$LINE]"
      if [ "$SUMINFILE" = "$GOT" ]; then SUMS_AGREE="True"; else SUMS_AGREE="False"; fi
      log "  the sums file sum matches what was downloaded: $SUMS_AGREE"
    else
      SUMS_AGREE="no line for this asset"
      log "  the sums file carries no line for $ASSET, so the published sum could not be cross-checked"
    fi
  else log "  the sums file could not be fetched"; fi
fi

log "L2: what the package contains"
ROOT="$RUNNER_TEMP/published-linux"
rm -rf "$ROOT"; mkdir -p "$ROOT"
if ! unzip -q "$ZIP" -d "$ROOT"; then log "  the package is not a readable zip"; log "done"; exit 0; fi
log "  files: $(find "$ROOT" -type f | wc -l), directories: $(find "$ROOT" -type d | wc -l)"
log "  the top of the tree:"
find "$ROOT" -maxdepth 2 | sed "s|$ROOT|.|" | sort | head -40 | sed 's/^/    /' | tee -a "$HB"
for f in README.md README.txt INSTALL.txt install.sh run.sh ryxo.sh Ryxo.sh; do
  P=$(find "$ROOT" -maxdepth 3 -name "$f" -type f | head -1)
  if [ -n "$P" ]; then log "  found $f at ${P#$ROOT/}"; sed -n '1,25p' "$P" | sed 's/^/    /' | tee -a "$HB"; fi
done
DEB=$(find "$ROOT" -maxdepth 3 -name '*.deb' -type f | head -1)
APPIMG=$(find "$ROOT" -maxdepth 3 -name '*.AppImage' -type f | head -1)
JAR=$(find "$ROOT" -maxdepth 3 -name 'ryxo*.jar' -type f | head -1)
SH=$(find "$ROOT" -maxdepth 3 \( -name 'install.sh' -o -name 'ryxo.sh' -o -name 'run.sh' \) -type f | head -1)
log "  a .deb: [${DEB:-none}], an AppImage: [${APPIMG:-none}], a jar: [${JAR:-none}], a script: [${SH:-none}]"
LAUNCHER=$(find "$ROOT" -maxdepth 3 -path '*/bin/ryxo' -type f | head -1)
log "  the package own launcher: [${LAUNCHER:-none}]"
if [ -z "$LAUNCHER" ]; then log "  the package carries no bin/ryxo launcher, so its own instructions cannot be followed by name"; fi

log "L3: a virtual display and the tools to photograph it"
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update -qq >/dev/null 2>&1
sudo apt-get install -y -qq xvfb imagemagick x11-utils libgtk-3-0 >/dev/null 2>&1
log "  xvfb: $(command -v Xvfb || echo missing), import: $(command -v import || echo missing)"
Xvfb :99 -screen 0 1920x1080x24 >/dev/null 2>&1 &
XVFB=$!
export DISPLAY=:99
sleep 3
log "  the display: $(xdpyinfo 2>/dev/null | grep dimensions || echo 'no dimensions reported')"

log "L4: install it the way its own contents say to"
INSTALLED="not attempted"
if [ -n "$DEB" ]; then
  log "  installing the .deb with dpkg"
  if sudo dpkg -i "$DEB" 2>&1 | tail -5 | sed 's/^/    /' | tee -a "$HB"; then INSTALLED="dpkg"; fi
  sudo apt-get install -y -f -qq >/dev/null 2>&1
elif [ -n "$SH" ]; then
  log "  running the package's own script: ${SH#$ROOT/}"
  chmod +x "$SH"
  ( cd "$(dirname "$SH")" && bash "$SH" 2>&1 | tail -15 | sed 's/^/    /' | tee -a "$HB" )
  INSTALLED="script"
elif [ -n "$APPIMG" ]; then
  chmod +x "$APPIMG"; INSTALLED="AppImage"
  log "  the AppImage is executable now: ${APPIMG#$ROOT/}"
elif [ -n "$JAR" ]; then
  INSTALLED="jar"
  log "  no installer in the package; the jar is ${JAR#$ROOT/}"
else
  log "  the package carries no .deb, no AppImage, no jar and no script, so there is nothing to install"
fi
log "  install method: $INSTALLED"

log "L5: start it and photograph it"
STARTED="not attempted"
if [ -n "$LAUNCHER" ]; then
  chmod +x "$LAUNCHER"
  log "  starting the package own launcher from its own folder: ${LAUNCHER#$ROOT/}"
  ( cd "$ROOT/ryxo" 2>/dev/null || cd "$(dirname "$LAUNCHER")/.."; "$LAUNCHER" >"$OUT/published-linux-app.txt" 2>&1 & echo $! > "$OUT/app.pid" )
  STARTED="the package own launcher ${LAUNCHER#$ROOT/}"
elif [ "$INSTALLED" = "AppImage" ]; then
  ( "$APPIMG" >"$OUT/published-linux-app.txt" 2>&1 & echo $! > "$OUT/app.pid" )
  STARTED="AppImage"
elif [ "$INSTALLED" = "jar" ]; then
  ( java -jar "$JAR" >"$OUT/published-linux-app.txt" 2>&1 & echo $! > "$OUT/app.pid" )
  STARTED="jar"
elif [ "$INSTALLED" = "deb" ] || [ "$INSTALLED" = "script" ]; then
  LAUNCH=""
  for c in ryxo ryxo-desktop Ryxo; do if command -v "$c" >/dev/null 2>&1; then LAUNCH="$c"; break; fi; done
  if [ -z "$LAUNCH" ]; then LAUNCH=$(find /opt /usr/local/bin -maxdepth 3 -iname 'ryxo*' -type f 2>/dev/null | head -1); fi
  log "  the launcher found after install: [${LAUNCH:-none}]"
  if [ -n "$LAUNCH" ]; then ( "$LAUNCH" >"$OUT/published-linux-app.txt" 2>&1 & echo $! > "$OUT/app.pid" ); STARTED="$LAUNCH"; fi
fi
log "  started: $STARTED"
sleep 40
ALIVE="no"
if [ -f "$OUT/app.pid" ] && kill -0 "$(cat "$OUT/app.pid")" 2>/dev/null; then ALIVE="yes"; fi
log "  the process is still running after 40 s: $ALIVE"
import -window root "$OUT/published-linux-running.png" 2>/dev/null && log "  captured $OUT/published-linux-running.png" || log "  the screenshot failed"
if [ -f "$OUT/published-linux-app.txt" ]; then
  log "  what the app printed, $(wc -l < "$OUT/published-linux-app.txt") line(s), first 25:"
  head -25 "$OUT/published-linux-app.txt" | sed 's/^/    /' | tee -a "$HB"
fi
if [ "$ALIVE" = "no" ]; then
  log "  the app was not running after 40 s, so what it left behind is read:"
  for lf in $(find "$ROOT" "$HOME" -maxdepth 4 -name '*.log' -mmin -10 2>/dev/null | head -3); do
    log "  a log file it wrote: $lf ($(wc -l < "$lf") lines), last 25:"
    tail -25 "$lf" | sed 's/^/    /' | tee -a "$HB"
  done
fi
if [ -f "$OUT/app.pid" ]; then kill "$(cat "$OUT/app.pid")" 2>/dev/null; fi
kill $XVFB 2>/dev/null

log "L6: the record"
REC="$OUT/published-record-linux.txt"
{
  echo "package linux"
  echo "url $URL"
  echo "bytes $BYTES"
  echo "sha256 $GOT"
  echo "published sum given $SHA"
  echo "sums file cross-check $SUMS_AGREE"
  echo "what this machine cannot test there is no SmartScreen, Defender or UAC on Linux at all, so no Windows warning surface is observable here; the app is photographed on a virtual X display (Xvfb 1920x1080), not on a real desktop session, and the desktop environment a person would run it in is not this one"
  echo "install method $INSTALLED"
  echo "started $STARTED"
  echo "process alive after 40 s $ALIVE"
  echo "screenshot published-linux-running.png"
} > "$REC"
sed 's/^/    /' "$REC" | tee -a "$HB"
log "  this run is evidence about the published build, not about any freeze candidate, and it is not a release gate"
if [ -n "$SUMS" ] && [ "$SUMS_AGREE" != "True" ]; then
  log "  FAIL: the published sums file did not confirm this download ($SUMS_AGREE), so this record does not count"
  log "done"
  exit 1
fi
log "done"
