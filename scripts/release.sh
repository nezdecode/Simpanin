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
git fetch -q origin main || refuse "couldn't reach GitHub"
# Kept from here on: the checkout may move on while Xcode builds or the question waits.
commit="$(git rev-parse HEAD)"
[ "$commit" = "$(git rev-parse FETCH_HEAD)" ] || refuse "main isn't the same as GitHub's; pull or push first"

# The app's tests run on a branch's last commit, not on its merge, so the merge has to hold the same code. A
# branch that changed only docs is posted as a success without a run, so then the merge before it counts.
merge="$commit"
while true; do
  short="$(git rev-parse --short "$merge")"
  tested="$(git rev-parse -q --verify "$merge^2")" || refuse "$short isn't a merged pull request, so its code wasn't tested"
  git diff --quiet "$tested" "$merge" || refuse "App tests (Mac) never ran on this code: main changed before the merge $short"
  result="$(gh api "repos/{owner}/{repo}/commits/$tested/status" \
    --jq '.statuses[] | select(.context == "App tests (Mac)") | [.state, .description] | @tsv')" \
    || refuse "couldn't ask GitHub for the test result"
  case "$result" in
    success$'\t'Skipped:*) merge="$(git rev-parse "$merge^1")" ;;
    success$'\t'*) break ;;
    *) refuse "App tests (Mac) didn't pass on ${tested:0:7}: ${result:-no result}" ;;
  esac
done

version="$(git show "$commit:Simpanin.xcodeproj/project.pbxproj" | sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' | sort -u)"
[ "$(grep -c . <<< "$version")" = 1 ] || refuse "the project needs one MARKETING_VERSION, the same in every configuration"
# One more than the last upload's, so nobody has to raise it by hand. A tag that never reached GitHub counts too.
tags="$(git ls-remote origin 'refs/tags/v*')" || refuse "couldn't reach GitHub"
tags+=$'\n'"$(git show-ref --tags || true)"
uploaded="$(grep "^$commit" <<< "$tags" | head -1 | sed 's|.*refs/tags/||' || true)"
[ -z "$uploaded" ] || refuse "this code is already uploaded, as $uploaded"
last="$(sed -n 's|.*refs/tags/v[0-9.]*-\([0-9][0-9]*\)$|\1|p' <<< "$tags" | sort -n | tail -1)"
build=$((${last:-0} + 1))
tag="v$version-$build"

mkdir -p build
folder="$(mktemp -d "build/release-$(date +%Y%m%d-%H%M%S)-XXXX")"
archive="$folder/Simpanin.xcarchive"
# A copy of the commit alone: Xcode builds every file in the app's folders, whether git tracks it or not. No
# hooks, so the private notes aren't linked into it.
source="$folder/source"
trap 'git worktree remove --force "$source" 2> /dev/null || true' EXIT
git -c core.hooksPath=/dev/null worktree add --quiet --detach "$source" "$commit" || refuse "couldn't copy the commit"
echo "release.sh: archiving Simpanin $version ($build) from ${commit:0:7} (log: $folder/archive.log)"
if ! xcodebuild archive -project "$source/Simpanin.xcodeproj" -scheme Simpanin -configuration Release \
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
  refuse "the upload failed; see $folder/upload.log. If App Store Connect shows build $build anyway, tag it: git tag $tag $commit"
fi
git tag "$tag" "$commit"
git push -q origin "refs/tags/$tag" \
  || refuse "Simpanin $version ($build) is uploaded, but its tag isn't on GitHub: git push origin refs/tags/$tag"
echo "release.sh: uploaded Simpanin $version ($build). Apple emails you when TestFlight has processed it."
