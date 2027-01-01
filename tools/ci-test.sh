#!/bin/bash
# Runs one share of the Simulator tests on a GitHub Mac (see screens.yml).
# The tests are split into shares of about 13-15 minutes that run on separate
# Macs at the same time. SHARD picks the share; SHARD=only runs just the tests
# named in ONLY (e.g. "SwipeSafetyTests/testEqualizer TouchTests") on PHONE.
# Each group has its own time limit: a stuck one is stopped, named, and the
# next group still runs. A failed group fails the job at the end.
set -u
mkdir -p results
failed=0

# A small and a large iPhone, an iPad mini (or the nearest iPad) and a
# foldable iPhone if this Mac's Xcode has one, from what this Mac has.
xcrun simctl list devices available -j > sims.json
read -r SMALL LARGE IPAD FOLD USUAL < <(python3 - <<'PY'
import json
devices = [d for runtime, list_ in json.load(open("sims.json"))["devices"].items()
           if "iOS" in runtime for d in list_]
phones = [d for d in devices if d["name"].startswith("iPhone")]
def find(prefs, pool, fallback=True):
    for p in prefs:
        for d in pool:
            if d["name"] == p or (p.endswith("*") and d["name"].startswith(p[:-1])):
                return d["udid"]
    return pool[0]["udid"] if fallback and pool else "-"
ipads = [d for d in devices if d["name"].startswith("iPad")]
folds = [d for d in phones if "fold" in d["name"].lower()]
print(find(["iPhone SE (3rd generation)", "iPhone 16e", "iPhone 13 mini", "iPhone 16", "iPhone 15"], phones),
      find(["iPhone 16 Pro Max", "iPhone 17 Pro Max", "iPhone 15 Pro Max", "iPhone 16 Plus"], phones),
      find(["iPad mini*", "iPad (*", "iPad Air*", "iPad*"], ipads, fallback=False),
      folds[0]["udid"] if folds else "-",
      find(["iPhone 16", "iPhone 17", "iPhone 16 Pro", "iPhone 15"], phones, fallback=False))
PY
)
echo "small=$SMALL usual=$USUAL large=$LARGE ipad=$IPAD fold=$FOLD"
[ "$FOLD" = "-" ] && echo "No foldable iPhone simulator on this Mac's Xcode yet."

# The app busy for 6 seconds on end is stuck: what it's doing then is written
# down, so a freeze in a test can be told from a slow Mac.
freeze_watch() {
  local busy=0 seen=0 pid cpu last
  while [ $seen -lt 4 ]; do
    sleep 2
    pid=$(pgrep -f 'Spotifast.app/Spotifast' | head -1)
    [ -z "$pid" ] && { busy=0; continue; }
    cpu=$(ps -o %cpu= -p "$pid" | cut -d. -f1 | tr -d ' ')
    if [ "${cpu:-0}" -ge 85 ]; then busy=$((busy + 1)); else busy=0; fi
    if [ $busy -ge 3 ]; then
      busy=0; seen=$((seen + 1))
      last="results/freeze-$seen.txt"
      sample "$pid" 2 -mayDie -file "$PWD/$last" 2>&1 | head -3
      [ -s "$last" ] || { echo "FREEZE $seen: gone before it could be read"; continue; }
      echo "FREEZE $seen: busy at $cpu% ($(uptime | sed 's/.*load/load/'))"
      python3 tools/stuck-on.py "$last"
    fi
  done
}
# Waiting on something isn't busy. For the test that hunts it, a look every
# few seconds, whatever the app is doing.
stuck_watch() {
  local pid n=0 last
  while [ $n -lt 60 ]; do
    sleep 3
    pid=$(pgrep -f 'Spotifast.app/Spotifast' | head -1)
    [ -z "$pid" ] && continue
    n=$((n + 1)); last="results/look-$n.txt"
    echo "LOOK $n at $(date +%H:%M:%S), cpu $(ps -o %cpu= -p "$pid" | tr -d ' '), $(uptime | sed 's/.*load averages*: //')"
    sample "$pid" 1 -mayDie -file "$PWD/$last" 2>&1 | tail -1
    if grep -q "Thread_" "$last" 2>/dev/null; then python3 tools/stuck-on.py "$last" || true; echo "LOOK $n read at $(date +%H:%M:%S): $(grep -c 'Thread_' "$last") threads"
    else echo "LOOK $n: nothing could be read"; fi
  done
}
case "${ONLY:-}" in *ThemesOpenTests*) stuck_watch & ;; *) freeze_watch & ;; esac
WATCH=$!
trap 'kill $WATCH 2>/dev/null' EXIT

# A simulated phone just started keeps the whole Mac busy for a minute or two:
# taps took a minute then, and a page seemed frozen. Wait for that to pass, at
# most three minutes, so a freeze in a test is the app's own.
settled=""
settle() {
  case " $settled " in *" $1 "*) return ;; esac
  settled="$settled $1"
  local from=$SECONDS load calm=0
  xcrun simctl boot "$1" 2>/dev/null
  perl -e 'alarm 150; exec @ARGV' xcrun simctl bootstatus "$1" >/dev/null 2>&1
  while [ $((SECONDS - from)) -lt 180 ]; do
    # Work waiting right now, not the average over the last minute.
    load=$(top -l 2 -n 0 -s 2 | awk '/CPU usage/ { idle = $7 } END { print int(idle) }')
    if [ "${load:-0}" -ge 35 ]; then calm=$((calm + 1)); else calm=0; fi
    [ $calm -ge 3 ] && break
    sleep 2
  done
  echo "The phone settled in $((SECONDS - from)) s (idle ${load:-?}%, $(uptime | sed 's/.*load/load/'))"
}

# group NAME PHONE(small|usual|large|light) MINUTES TEST...
group() {
  local name=$1 phone=$2 minutes=$3; shift 3
  local udid=$SMALL theme=""
  [ "$phone" = large ] && udid=$LARGE
  [ "$phone" = usual ] && udid=$USUAL
  [ "$phone" = ipad ] && udid=$IPAD
  [ "$phone" = fold ] && udid=$FOLD
  if [ "$udid" = "-" ]; then echo "No $phone simulator here: skipping $name"; return; fi
  if [ "$phone" = light ]; then
    xcrun simctl boot "$udid" 2>/dev/null
    xcrun simctl ui "$udid" appearance light
    theme=studio-day
  fi
  settle "$udid"
  local only=()
  for t in "$@"; do
    case "$t" in Spotifast*) only+=("-only-testing:$t") ;; *) only+=("-only-testing:SpotifastUITests/$t") ;; esac
  done
  echo "::group::$name ($minutes min limit)"
  local start=$SECONDS
  # perl's alarm is a time limit that works on a stock Mac (no `timeout` there).
  # Set only for the light pass: the swipe test skips itself whenever it is set.
  # Out of time, the tests are asked to stop first, so their pictures are kept.
  env ${theme:+TEST_RUNNER_SCREENS_THEME=$theme} perl -e '
      my $limit = shift; my $pid = fork; if (!$pid) { exec @ARGV; exit 127 }
      my $late = 0;
      $SIG{ALRM} = sub { kill($late++ ? "KILL" : "INT", $pid); alarm 90 };
      alarm $limit; 1 while waitpid($pid, 0) < 0;
      exit($late ? 142 : $? & 127 ? 1 : $? >> 8)' $((minutes * 60)) \
    xcodebuild test-without-building \
      -project Spotifast.xcodeproj -scheme Spotifast -configuration "${CONFIG:-Debug}" \
      -destination "id=$udid" -derivedDataPath dd \
      -test-timeouts-enabled YES \
      -default-test-execution-time-allowance 420 \
      -maximum-test-execution-time-allowance 600 \
      "${only[@]}" \
      -resultBundlePath "results/$name.xcresult"
  local code=$?
  echo "::endgroup::"
  local took=$(( (SECONDS - start + 30) / 60 ))
  if [ $code -eq 142 ]; then
    echo "::error::$name ran past its $minutes-minute limit and was stopped"
    failed=1
  elif [ $code -ne 0 ]; then
    echo "::error::$name failed (took $took min)"
    failed=1
  else
    echo "$name passed in $took min"
  fi
}

# touch_part N OF: every OF-th touch test, starting at the N-th. All of them
# in one go outgrew the time limits.
touch_part() {
  grep -oE 'func test[A-Za-z0-9]+' UITests/TouchTests.swift | awk -v n="$1" -v of="$2" 'NR % of == n - 1 { print "TouchTests/" $2 }'
}

# shellcheck disable=SC2046,SC2086
case "$SHARD" in
  unit-screens)
    group unit small 10 SpotifastTests
    group small-screens small 15 ScreensTests
    group small-privacy small 8 PrivacyTests ;;
  edges)
    group small-edges small 45 ThemeEdgeTests ;;
  light-screens)
    group small-preview small 20 PreviewTests
    group small-light light 15 ScreensTests ;;
  light-edges)
    group small-light-edges light 45 ThemeEdgeTests ;;
  touch-swipe-a)
    group small-touch-1 small 65 $(touch_part 1 3)
    group small-swipe-a small 20 SwipeSafetyTests/testHome SwipeSafetyTests/testSettings SwipeSafetyTests/testEqualizer ;;
  touch-b)
    group small-touch-2 small 50 $(touch_part 2 3)
    group small-touch-3 small 50 $(touch_part 3 3) ;;
  sideways)
    group small-side small 50 RotationTests SidewaysTests ;;
  swipe-b)
    group small-scroll small 50 ScrollFromButtonTests ScrollEndTests
    group small-swipe-b small 20 SwipeSafetyTests/testSearch SwipeSafetyTests/testQueue SwipeSafetyTests/testLibrary ;;
  scroll-new-ios)
    xcrun simctl list runtimes | grep -i ios
    group new-ios-scroll small 60 ScrollFromButtonTests ScrollEndTests
    group new-ios-edge small 50 ThemeEdgeTests ;;
  touch-new-ios)
    xcrun simctl list runtimes | grep -i ios
    group new-ios-touch-1 small 75 $(touch_part 1 3) ;;
  touch-b-new-ios)
    group new-ios-touch-2 small 75 $(touch_part 2 3) ;;
  touch-c-new-ios)
    group new-ios-touch-3 small 75 $(touch_part 3 3) ;;
  swipe-c)
    group small-resources small 28 SpeedTests ResourceTests ThemesOpenTests
    group small-swipe-c small 20 SwipeSafetyTests/testPlaylist SwipeSafetyTests/testSpeedSheet SwipeSafetyTests/testThemes SwipeSafetyTests/testNowPlaying
    group small-swipe-editor small 35 SwipeSafetyTests/testThemeEditor SwipeSafetyTests/testThemeEditorColours SwipeSafetyTests/testThemeEditorMoreColours ;;
  ipad)
    # iPad and the foldable come after iPhone: screens, touch, scroll and turning.
    # Parts, so a long screens pass can't stop the rest unsaved.
    group ipad-1 ipad 80 ScreensTests $(touch_part 1 3) ;;
  ipad-c)
    group ipad-2 ipad 75 $(touch_part 2 3) ;;
  ipad-b)
    group ipad-3 ipad 50 $(touch_part 3 3)
    group ipad-scroll ipad 65 ScrollFromButtonTests ScrollEndTests RotationTests
    group fold-1 fold 30 ScreensTests $(touch_part 1 2)
    group fold-2 fold 25 $(touch_part 2 2)
    group fold-scroll fold 38 ScrollFromButtonTests ScrollEndTests RotationTests ;;
  large)
    group large-1 large 75 ScreensTests $(touch_part 1 3) ;;
  large-b)
    group large-2 large 50 $(touch_part 2 3)
    group large-3 large 50 $(touch_part 3 3) ;;
  large-edges)
    group large-edges large 60 ThemeEdgeTests ;;
  only)
    # Eight at a time, each lot with its own limit.
    set -- $ONLY; lot=1
    while [ $# -gt 0 ]; do
      now=(); while [ $# -gt 0 ] && [ ${#now[@]} -lt 8 ]; do now+=("$1"); shift; done
      group "only-${PHONE:-small}-$lot" "${PHONE:-small}" 25 "${now[@]}"; lot=$((lot + 1))
    done ;;
  *) echo "Unknown share: $SHARD"; exit 2 ;;
esac

echo "failed=$failed" >> "${GITHUB_ENV:-/dev/null}"
