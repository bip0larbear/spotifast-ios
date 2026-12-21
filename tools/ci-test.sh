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

# A small and a large iPhone from what this Mac has.
xcrun simctl list devices available -j > sims.json
read -r SMALL LARGE < <(python3 - <<'PY'
import json
devices = [d for runtime, list_ in json.load(open("sims.json"))["devices"].items()
           if "iOS" in runtime for d in list_ if d["name"].startswith("iPhone")]
def find(prefs):
    for p in prefs:
        for d in devices:
            if d["name"] == p:
                return d["udid"]
    return devices[0]["udid"]
print(find(["iPhone SE (3rd generation)", "iPhone 16e", "iPhone 13 mini", "iPhone 16", "iPhone 15"]),
      find(["iPhone 16 Pro Max", "iPhone 17 Pro Max", "iPhone 15 Pro Max", "iPhone 16 Plus"]))
PY
)
echo "small=$SMALL large=$LARGE"

# group NAME PHONE(small|large|light) MINUTES TEST...
group() {
  local name=$1 phone=$2 minutes=$3; shift 3
  local udid=$SMALL theme=""
  [ "$phone" = large ] && udid=$LARGE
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
    group small-screens small 12 ScreensTests ThemeEdgeTests
    group small-light light 12 ScreensTests ThemeEdgeTests ;;
  touch-swipe-a)
    group small-touch small 15 TouchTests
    group small-swipe-a small 15 SwipeSafetyTests/testHome SwipeSafetyTests/testSettings SwipeSafetyTests/testEqualizer ;;
  swipe-b)
    group small-scroll small 10 ScrollFromButtonTests
    group small-swipe-b small 20 SwipeSafetyTests/testSearch SwipeSafetyTests/testQueue SwipeSafetyTests/testLibrary ;;
  scroll-new-ios)
    xcrun simctl list runtimes | grep -i ios
    group new-ios-scroll small 10 ScrollFromButtonTests
    group new-ios-touch small 15 TouchTests ;;
  swipe-c)
    group small-resources small 12 ResourceTests
    group small-swipe-c small 20 SwipeSafetyTests/testPlaylist SwipeSafetyTests/testSpeedSheet SwipeSafetyTests/testThemes SwipeSafetyTests/testNowPlaying SwipeSafetyTests/testThemeEditor ;;
  large)
    group large large 25 ScreensTests TouchTests ThemeEdgeTests ;;
  only)
    # shellcheck disable=SC2086
    group "only-${PHONE:-small}" "${PHONE:-small}" 25 $ONLY ;;
  *) echo "Unknown share: $SHARD"; exit 2 ;;
esac

echo "failed=$failed" >> "${GITHUB_ENV:-/dev/null}"
