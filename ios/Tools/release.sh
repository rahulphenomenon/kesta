#!/bin/zsh
# Builds a Release archive of Kesta and uploads it to App Store Connect (TestFlight first).
#
#   ios/Tools/release.sh             archive, test and upload
#   ios/Tools/release.sh --no-upload archive and export an .ipa to ios/build/ only
#
# Reads ios/Tools/release.local (copy release.local.example). The production Firebase config is
# swapped in for the build and put back afterwards, so the checkout keeps its development one.
set -euo pipefail

here=${0:A:h}
ios=${here:h}
project=$ios/Kesta/Kesta.xcodeproj
plist=$ios/Kesta/Kesta/Resources/GoogleService-Info.plist
build=$ios/build
upload=true
[[ ${1:-} == --no-upload ]] && upload=false

[[ -f $here/release.local ]] || { print -u2 "Missing ios/Tools/release.local: copy release.local.example and fill it in."; exit 1; }
source $here/release.local
for name in KESTA_BUNDLE_ID KESTA_TEAM_ID KESTA_VERSION KESTA_FIREBASE_PLIST; do
  [[ -n ${(P)name:-} ]] || { print -u2 "release.local doesn't set $name."; exit 1; }
done
[[ -f $KESTA_FIREBASE_PLIST ]] || { print -u2 "No Firebase config at $KESTA_FIREBASE_PLIST."; exit 1; }
configured=$(/usr/libexec/PlistBuddy -c 'Print :BUNDLE_ID' "$KESTA_FIREBASE_PLIST")
[[ $configured == "$KESTA_BUNDLE_ID" ]] || { print -u2 "The Firebase config is for $configured, not $KESTA_BUNDLE_ID."; exit 1; }

if [[ -n $(git -C $ios status --porcelain -- . ':!build') ]]; then
  print -u2 "Warning: ios/ has uncommitted changes; the build includes them."
fi

# Swap in the production Firebase config for this build only.
backup=$(mktemp)
had_plist=false
if [[ -f $plist ]]; then cp "$plist" "$backup"; had_plist=true; fi
restore() { if $had_plist; then cp "$backup" "$plist"; else rm -f "$plist"; fi; rm -f "$backup"; }
# An always block, not an EXIT trap: it also runs after a zsh fatal error.
{
cp "$KESTA_FIREBASE_PLIST" "$plist"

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
