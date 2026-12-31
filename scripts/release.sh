#!/bin/bash
# Archives main, checks the archive, and after a y uploads it to TestFlight and tags the commit. It refuses
# code that isn't on GitHub or that the app's tests never passed on, and an archive that isn't the App Store
# app: signed with another Keychain group, an update couldn't read the key of anyone's vault.
#   scripts/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."

refuse() {
  echo "release.sh: $1" >&2
  exit 1
}

[ "$(git branch --show-current)" = main ] || refuse "switch to main first"
changed="$(git status --porcelain --untracked-files=no)"
[ -z "$changed" ] || refuse "main has changes that aren't committed:"$'\n'"$changed"
# Xcode builds every file in these folders, whether git tracks it, ignores it or neither.
untracked="$(git ls-files --others -- Simpanin Config Packages/VaultCore/Sources | grep -v '\.DS_Store$' || true)"
[ -z "$untracked" ] || refuse "these files would be built, but aren't in git:"$'\n'"$untracked"
git fetch -q origin main || refuse "couldn't reach GitHub"
[ "$(git rev-parse HEAD)" = "$(git rev-parse FETCH_HEAD)" ] || refuse "main isn't the same as GitHub's; pull or push first"

# The app's tests run on a branch's last commit, not on its merge, so the merge has to hold the same code.
tested="$(git rev-parse -q --verify 'HEAD^2')" || refuse "main's last commit isn't a merged pull request"
git diff --quiet "$tested" HEAD || refuse "App tests (Mac) never ran on this code: main changed before the merge"
state="$(gh api "repos/{owner}/{repo}/commits/$tested/status" \
  --jq '.statuses[] | select(.context == "App tests (Mac)") | .state')" || refuse "couldn't ask GitHub for the test result"
[ "$state" = success ] || refuse "App tests (Mac) didn't pass on ${tested:0:7}: ${state:-no result}"

version="$(sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' Simpanin.xcodeproj/project.pbxproj | sort -u)"
[ "$(grep -c . <<< "$version")" = 1 ] || refuse "the project needs one MARKETING_VERSION, the same in every configuration"
# Every merge into main raises it, so no build number has to be kept in the project.
build="$(git rev-list --count --first-parent HEAD)"
tag="v$version-$build"
! git rev-parse -q --verify "refs/tags/$tag" > /dev/null || refuse "$tag is already uploaded; App Store Connect takes a build number once"

mkdir -p build
folder="$(mktemp -d "build/release-$(date +%Y%m%d-%H%M%S)-XXXX")"
archive="$folder/Simpanin.xcarchive"
echo "release.sh: archiving Simpanin $version ($build) from $(git rev-parse --short HEAD) (log: $folder/archive.log)"
if ! xcodebuild archive -project Simpanin.xcodeproj -scheme Simpanin -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" -derivedDataPath build/DerivedData-release \
  -allowProvisioningUpdates "CURRENT_PROJECT_VERSION=$build" > "$folder/archive.log" 2>&1; then
  grep -E 'error:' "$folder/archive.log" | head -5 >&2 || true
  refuse "the archive failed; see $folder/archive.log"
fi

app="$archive/Products/Applications/Simpanin.app"
codesign -d --entitlements - --xml "$app" > "$folder/entitlements.plist" 2> "$folder/codesign.log" \
  || refuse "couldn't read the archive's signature; see $folder/codesign.log"
python3 -B - "$app/Info.plist" "$folder/entitlements.plist" "$version" "$build" <<'PY' || refuse "this isn't the App Store app"
import importlib.util, plistlib, sys

# Release's identity is written once, where the commit checks guard it.
spec = importlib.util.spec_from_file_location('commit_checks', 'scripts/commit-checks.py')
checks = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checks)
release = checks.RELEASE_SETTINGS
team, bundle_id, app_group = (release[k] for k in ['DEVELOPMENT_TEAM', 'PRODUCT_BUNDLE_IDENTIFIER', 'SIMPANIN_APP_GROUP'])
keychain_group = f"{team}.{release['SIMPANIN_KEYCHAIN_GROUP']}"

info, signed = (plistlib.load(open(path, 'rb')) for path in sys.argv[1:3])
wrong = [f'{key} is {found.get(key)!r}, not {value!r}' for found, expected in [
    (info, {'CFBundleIdentifier': bundle_id, 'CFBundleDisplayName': release['INFOPLIST_KEY_CFBundleDisplayName'],
            'CFBundleShortVersionString': sys.argv[3], 'CFBundleVersion': sys.argv[4],
            'SimpaninAppGroup': app_group, 'SimpaninKeychainAccessGroup': keychain_group}),
    (signed, {'application-identifier': f'{team}.{bundle_id}', 'com.apple.developer.team-identifier': team,
              'com.apple.security.application-groups': [app_group], 'keychain-access-groups': [keychain_group]}),
] for key, value in expected.items() if found.get(key) != value]
for line in wrong:
    print(f'release.sh: {line}', file=sys.stderr)
sys.exit(1 if wrong else 0)
PY
echo "release.sh: archived and checked Simpanin $version ($build): $archive"

answer=""
read -r -p "Upload it to TestFlight and push the tag $tag to GitHub? [y/N] " answer || true
[ "$answer" = y ] || refuse "nothing uploaded"

# Left to itself, Xcode may change the build number on the way, and the tag would name another build.
cat > "$folder/options.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>destination</key>
	<string>upload</string>
	<key>manageAppVersionAndBuildNumber</key>
	<false/>
</dict>
</plist>
PLIST
echo "release.sh: uploading (log: $folder/upload.log)"
if ! xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$folder/options.plist" \
  -exportPath "$folder/export" -allowProvisioningUpdates > "$folder/upload.log" 2>&1; then
  grep -E 'error:' "$folder/upload.log" | head -5 >&2 || true
  refuse "the upload failed; see $folder/upload.log"
fi
git tag "$tag"
git push -q origin "refs/tags/$tag" \
  || refuse "Simpanin $version ($build) is uploaded, but its tag isn't on GitHub: git push origin refs/tags/$tag"
echo "release.sh: uploaded Simpanin $version ($build). Apple emails you when TestFlight has processed it."
