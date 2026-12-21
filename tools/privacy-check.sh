#!/bin/bash
# Fails if anything personal turns up in the repo's own files (not the vendored
# librespot code). The private words themselves never live here: on the PC,
# tools/privacy-check.ps1 also checks for them before a push.
cd "$(dirname "$0")/.."
bad=0
check() { # name regex
  hits=$(git grep -I -n -i -E "$2" -- . ':!core/vendor' ':!tools/privacy-check.sh' ':!tools/privacy-check.ps1' | wc -l)
  if [ "$hits" -gt 0 ]; then echo "privacy: $1 found in $hits place(s)"; git grep -I -l -i -E "$2" -- . ':!core/vendor' ':!tools/privacy-check.sh' ':!tools/privacy-check.ps1'; bad=1; fi
}
# Emails other than the commit bot addresses.
check "an email address" '[a-z0-9._%+-]+@(gmail|yahoo|outlook|hotmail|icloud|me|proton(mail)?)\.[a-z]+'
# A real Windows or Mac user folder (placeholders like %USERPROFILE% are fine).
check "a user folder path" '[A-Z]:[\\/]+Users[\\/]+[A-Za-z0-9]|/Users/[a-z][a-z0-9._-]+/'
# Switches that would put a private app name into a public build.
check "an app-name setting" 'vars\.APP_NAME|APP_NAME:|CFBundleDisplayName: \$'
# Apple signing details.
check "an Apple team ID" 'DEVELOPMENT_TEAM *[:=] *"?[A-Z0-9]{10}'
check "a key or secret" '(client_secret|refresh_token|api_key)["'"'"' ]*[:=] *["'"'"'][A-Za-z0-9_\-]{16,}'
[ $bad = 0 ] && echo "privacy: clean"
exit $bad
