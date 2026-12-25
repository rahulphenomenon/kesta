#!/bin/zsh
# Builds a Release archive of Kesta and uploads it to App Store Connect (TestFlight first).
#
#   ios/Tools/release.sh             archive, test and upload
#   ios/Tools/release.sh --no-upload archive and export an .ipa to ios/build/ only
#
# Reads ios/Tools/release.local (copy release.local.example). The production Firebase config and
# service keys are swapped in for the build and put back afterwards, so the checkout keeps its
# development ones. Crash symbols go to Crashlytics, so its reports are readable.
set -euo pipefail

here=${0:A:h}
ios=${here:h}
project=$ios/Kesta/Kesta.xcodeproj
plist=$ios/Kesta/Kesta/Resources/GoogleService-Info.plist
keys=$ios/Kesta/Kesta/Resources/KestaKeys.plist
build=$ios/build
upload=true
[[ ${1:-} == --no-upload ]] && upload=false

[[ -f $here/release.local ]] || { print -u2 "Missing ios/Tools/release.local: copy release.local.example and fill it in."; exit 1; }
source $here/release.local
for name in KESTA_BUNDLE_ID KESTA_TEAM_ID KESTA_VERSION KESTA_FIREBASE_PLIST KESTA_KEYS_PLIST; do
  [[ -n ${(P)name:-} ]] || { print -u2 "release.local doesn't set $name."; exit 1; }
done
[[ -f $KESTA_FIREBASE_PLIST ]] || { print -u2 "No Firebase config at $KESTA_FIREBASE_PLIST."; exit 1; }
configured=$(/usr/libexec/PlistBuddy -c 'Print :BUNDLE_ID' "$KESTA_FIREBASE_PLIST")
[[ $configured == "$KESTA_BUNDLE_ID" ]] || { print -u2 "The Firebase config is for $configured, not $KESTA_BUNDLE_ID."; exit 1; }
[[ -f $KESTA_KEYS_PLIST ]] || { print -u2 "No service keys at $KESTA_KEYS_PLIST."; exit 1; }
revenuecat=$(/usr/libexec/PlistBuddy -c 'Print :RevenueCatAPIKey' "$KESTA_KEYS_PLIST" 2>/dev/null || true)
[[ $revenuecat == appl_* ]] || { print -u2 "The RevenueCat key must be the App Store one (appl_…). A test key does not work in a release build."; exit 1; }
posthog=$(/usr/libexec/PlistBuddy -c 'Print :PostHogProjectToken' "$KESTA_KEYS_PLIST" 2>/dev/null || true)
[[ $posthog == phc_* ]] || { print -u2 "The PostHog key must be the project's (phc_…)."; exit 1; }

if [[ -n $(git -C $ios status --porcelain -- . ':!build') ]]; then
  print -u2 "Warning: ios/ has uncommitted changes; the build includes them."
fi

# Swap in the production Firebase config and keys for this build only.
backup=$(mktemp)
keys_backup=$(mktemp)
had_plist=false
had_keys=false
if [[ -f $plist ]]; then cp "$plist" "$backup"; had_plist=true; fi
if [[ -f $keys ]]; then cp "$keys" "$keys_backup"; had_keys=true; fi
restore() {
  if $had_plist; then cp "$backup" "$plist"; else rm -f "$plist"; fi
  if $had_keys; then cp "$keys_backup" "$keys"; else rm -f "$keys"; fi
  rm -f "$backup" "$keys_backup"
}
# An always block, not an EXIT trap: it also runs after a zsh fatal error.
{
cp "$KESTA_FIREBASE_PLIST" "$plist"
cp "$KESTA_KEYS_PLIST" "$keys"

print "Testing KestaKit…"
swift test --package-path $ios/KestaKit -q

build_number=$(date -u +%Y%m%d%H%M)
archive=$build/Kesta-$KESTA_VERSION-$build_number.xcarchive
print "Archiving $KESTA_BUNDLE_ID $KESTA_VERSION ($build_number)…"
xcodebuild archive \
  -project $project -scheme Kesta -configuration Release \
  -destination 'generic/platform=iOS' -archivePath $archive \
  -allowProvisioningUpdates \
  KESTA_BUNDLE_ID=$KESTA_BUNDLE_ID DEVELOPMENT_TEAM=$KESTA_TEAM_ID \
  MARKETING_VERSION=$KESTA_VERSION CURRENT_PROJECT_VERSION=$build_number \
  | grep -E "error:|warning: .*/ios/Kesta/|ARCHIVE (SUCCEEDED|FAILED)" || true
[[ -d $archive ]] || { print -u2 "Archive failed."; exit 1; }

# Crash reports are unreadable without the build's symbols. The tool comes with the Firebase
# package Xcode has already fetched. A failure here doesn't stop the release: the archive keeps
# the symbols, and they can be sent again.
if $upload; then
  derived=$(xcodebuild -project $project -scheme Kesta -showBuildSettings 2>/dev/null | awk -F' = ' '/ BUILD_DIR = / { print $2; exit }')
  symbols=(${derived:h:h}/SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/upload-symbols(N))
  if (( $#symbols )); then
    print "Sending crash symbols…"
    $symbols[1] -gsp "$plist" -p ios $archive/dSYMs > /dev/null || print -u2 "Warning: crash symbols weren't sent. Run upload-symbols again on $archive/dSYMs."
  else
    print -u2 "Warning: couldn't find Crashlytics' upload-symbols; crash reports for this build won't be readable until $archive/dSYMs is uploaded."
  fi
fi

export_options=$(mktemp).plist
cat > $export_options <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$($upload && print upload || print export)</string>
  <key>teamID</key><string>$KESTA_TEAM_ID</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST
export_log=$(mktemp)
xcodebuild -exportArchive -archivePath $archive -exportOptionsPlist $export_options \
  -exportPath $build/export -allowProvisioningUpdates > $export_log 2>&1 || true
grep -E "error:|EXPORT (SUCCEEDED|FAILED)|Upload" $export_log || true
rm -f $export_options
grep -q "EXPORT SUCCEEDED" $export_log || { print -u2 "Export failed. Full log: $export_log"; exit 1; }
rm -f $export_log
if $upload; then
  print "Uploaded $KESTA_VERSION ($build_number). It shows in TestFlight once App Store Connect has processed it."
else
  print "Exported to $build/export."
fi
} always {
  restore
}
