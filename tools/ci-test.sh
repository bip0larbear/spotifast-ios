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
read -r SMALL LARGE IPAD FOLD < <(python3 - <<'PY'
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
      folds[0]["udid"] if folds else "-")
PY
)
echo "small=$SMALL large=$LARGE ipad=$IPAD fold=$FOLD"
[ "$FOLD" = "-" ] && echo "No foldable iPhone simulator on this Mac's Xcode yet."

# group NAME PHONE(small|large|light) MINUTES TEST...
group() {
  local name=$1 phone=$2 minutes=$3; shift 3
  local udid=$SMALL theme=""
  [ "$phone" = large ] && udid=$LARGE
  [ "$phone" = ipad ] && udid=$IPAD
  [ "$phone" = fold ] && udid=$FOLD
  if [ "$udid" = "-" ]; then echo "No $phone simulator here: skipping $name"; return; fi
  if [ "$phone" = light ]; then
    xcrun simctl boot "$udid" 2>/dev/null
    xcrun simctl ui "$udid" appearance light
    theme=studio-day
  fi
  local only=()
  for t in "$@"; do
    case "$t" in Spotifast*) only+=("-only-testing:$t") ;; *) only+=("-only-testing:SpotifastUITests/$t") ;; esac
  done
  echo "::group::$name ($minutes min limit)"
  local start=$SECONDS
  # perl's alarm is a time limit that works on a stock Mac (no `timeout` there).
  # Set only for the light pass: the swipe test skips itself whenever it is set.
  env ${theme:+TEST_RUNNER_SCREENS_THEME=$theme} perl -e 'alarm shift; exec @ARGV' $((minutes * 60)) \
    xcodebuild test-without-building \
      -project Spotifast.xcodeproj -scheme Spotifast \
      -destination "id=$udid" -derivedDataPath dd \
      -test-timeouts-enabled YES \
      -default-test-execution-time-allowance 240 \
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
    group small-touch small 25 TouchTests RotationTests
    group small-swipe-a small 15 SwipeSafetyTests/testHome SwipeSafetyTests/testSettings SwipeSafetyTests/testEqualizer ;;
  swipe-b)
    group small-scroll small 13 ScrollFromButtonTests
    group small-swipe-b small 20 SwipeSafetyTests/testSearch SwipeSafetyTests/testQueue SwipeSafetyTests/testLibrary ;;
  scroll-new-ios)
    xcrun simctl list runtimes | grep -i ios
    group new-ios-scroll small 10 ScrollFromButtonTests
    group new-ios-edge small 15 ThemeEdgeTests
    group new-ios-touch small 25 TouchTests ;;
  swipe-c)
    group small-resources small 25 SpeedTests ResourceTests
    group small-swipe-c small 20 SwipeSafetyTests/testPlaylist SwipeSafetyTests/testSpeedSheet SwipeSafetyTests/testThemes SwipeSafetyTests/testNowPlaying
    group small-swipe-editor small 15 SwipeSafetyTests/testThemeEditor ;;
  ipad)
    # iPad and the foldable come after iPhone: screens, touch, scroll and turning.
    # Two parts each, so a long screens pass can't stop the rest unsaved.
    group ipad ipad 35 ScreensTests TouchTests
    group ipad-scroll ipad 15 ScrollFromButtonTests RotationTests
    group fold fold 35 ScreensTests TouchTests
    group fold-scroll fold 15 ScrollFromButtonTests RotationTests ;;
  large)
    group large large 45 ScreensTests TouchTests ThemeEdgeTests ;;
  only)
    # shellcheck disable=SC2086
    group "only-${PHONE:-small}" "${PHONE:-small}" 25 $ONLY ;;
  *) echo "Unknown share: $SHARD"; exit 2 ;;
esac

echo "failed=$failed" >> "${GITHUB_ENV:-/dev/null}"
