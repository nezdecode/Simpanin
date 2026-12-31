#!/usr/bin/env python3
# Tests scripts/release.sh, which archives main and uploads it to TestFlight. Each case runs in a temporary clone with a
# bare origin and a fake gh, xcodebuild and codesign on PATH, so nothing is built and nothing reaches Apple or
# GitHub. Run by scripts/ci-checks.sh; by hand with:
#   python3 scripts/test-release.py

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# gh api repos/{owner}/{repo}/commits/<sha>/status --jq ...: the state of "App tests (Mac)" on that commit.
FAKE_GH = r'''#!/bin/bash
echo "$*" >> "$FAKE_DIR/gh.log"
[ -n "${FAKE_GH_FAILS:-}" ] && { echo "HTTP 401" >&2; exit 1; }
case "$*" in
  *"commits/$FAKE_TESTED_SHA/status"*'App tests (Mac)'*) printf '%s\n' "${FAKE_STATE-success}" ;;
esac
'''

# Archives an app whose Info.plist has the version and build number it was given, or FAKE_INFO's values.
FAKE_XCODEBUILD = r'''#!/usr/bin/env python3
import json, os, plistlib, sys
with open(os.path.join(os.environ['FAKE_DIR'], 'xcodebuild.log'), 'a') as log:
    log.write(' '.join(sys.argv[1:]) + '\n')
if '-exportArchive' in sys.argv:
    with open(sys.argv[sys.argv.index('-exportOptionsPlist') + 1], 'rb') as f:
        options = plistlib.load(f)
    with open(os.path.join(os.environ['FAKE_DIR'], 'options.json'), 'w') as f:
        json.dump(options, f)
    if os.environ.get('FAKE_UPLOAD_FAILS'):
        print('error: exportArchive Failed to Use Accounts')
        sys.exit(70)
    sys.exit(0)
if os.environ.get('FAKE_ARCHIVE_FAILS'):
    print('error: No profiles for com.inez.Simpanin were found')
    sys.exit(65)
build = next(a.split('=')[1] for a in sys.argv if a.startswith('CURRENT_PROJECT_VERSION='))
info = {'CFBundleIdentifier': 'com.inez.Simpanin', 'CFBundleDisplayName': 'Simpanin',
        'CFBundleShortVersionString': '1.0', 'CFBundleVersion': build,
        'SimpaninAppGroup': 'group.com.inez.Simpanin', 'SimpaninKeychainAccessGroup': 'NLM7SY7FHH.simpanin.vault'}
info.update(json.loads(os.environ.get('FAKE_INFO', '{}')))
app = os.path.join(sys.argv[sys.argv.index('-archivePath') + 1], 'Products/Applications/Simpanin.app')
os.makedirs(app)
with open(os.path.join(app, 'Info.plist'), 'wb') as f:
    plistlib.dump(info, f)
'''

FAKE_CODESIGN = r'''#!/usr/bin/env python3
import json, os, plistlib, sys
signed = {'application-identifier': 'NLM7SY7FHH.com.inez.Simpanin', 'com.apple.developer.team-identifier': 'NLM7SY7FHH',
          'com.apple.security.application-groups': ['group.com.inez.Simpanin'],
          'keychain-access-groups': ['NLM7SY7FHH.simpanin.vault']}
signed.update(json.loads(os.environ.get('FAKE_SIGNED', '{}')))
sys.stdout.buffer.write(plistlib.dumps(signed))
'''


def write(path, text, mode=0o644):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w') as f:
        f.write(text)
    os.chmod(path, mode)


# Without git's own variables, which a hook hands down and which would point the clone at this repository.
CLEAN = {k: v for k, v in os.environ.items() if not k.startswith('GIT_')}


def git(cwd, *args):
    return subprocess.run(['git', *args], cwd=cwd, env=CLEAN, check=True, capture_output=True, text=True).stdout.strip()


class ReleaseTests(unittest.TestCase):
    """main has a first commit and a merged branch, so the build number is 2."""

    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix='release-')
        self.addCleanup(shutil.rmtree, self.dir)
        self.fakes = os.path.join(self.dir, 'fakes')
        self.work = os.path.join(self.dir, 'work')
        origin = os.path.join(self.dir, 'origin.git')
        git(self.dir, 'init', '-q', '--bare', '-b', 'main', origin)
        git(self.dir, 'clone', '-q', origin, self.work)
        for key, value in [('user.name', 'Test'), ('user.email', 'test@example.com'), ('core.hooksPath', '/dev/null')]:
            git(self.work, 'config', key, value)
        git(self.work, 'switch', '-q', '-c', 'main')
        for script in ['release.sh', 'commit-checks.py']:
            os.makedirs(os.path.join(self.work, 'scripts'), exist_ok=True)
            shutil.copy(os.path.join(ROOT, 'scripts', script), os.path.join(self.work, 'scripts', script))
        write(os.path.join(self.work, '.gitignore'), 'build/\n*.png\n.DS_Store\n')
        write(os.path.join(self.work, 'Simpanin.xcodeproj/project.pbxproj'), 'MARKETING_VERSION = 1.0;\n' * 6)
        self.commit('Simpanin/App.swift', 'first')
        self.tested = self.merge_branch('fix/one', 'Simpanin/One.swift')
        git(self.work, 'push', '-q', 'origin', 'main')
        for name, text in [('gh', FAKE_GH), ('xcodebuild', FAKE_XCODEBUILD), ('codesign', FAKE_CODESIGN)]:
            write(os.path.join(self.fakes, name), text, 0o755)

    def commit(self, path, text):
        write(os.path.join(self.work, path), text + '\n')
        git(self.work, 'add', '-A')
        git(self.work, 'commit', '-q', '-m', text)
        return git(self.work, 'rev-parse', 'HEAD')

    def merge_branch(self, branch, path):
        git(self.work, 'switch', '-q', '-c', branch)
        sha = self.commit(path, branch)
        git(self.work, 'switch', '-q', 'main')
        git(self.work, 'merge', '-q', '--no-ff', '-m', f'Merge {branch}', branch)
        return sha

    def release(self, answer='y\n', **extra):
        env = dict(CLEAN, PATH=self.fakes + os.pathsep + os.environ['PATH'], FAKE_DIR=self.fakes,
                   FAKE_TESTED_SHA=self.tested, **extra)
        return subprocess.run(['bash', 'scripts/release.sh'], cwd=self.work, env=env, input=answer,
                              capture_output=True, text=True, timeout=60)

    def log(self, name):
        path = os.path.join(self.fakes, name)
        return open(path).read() if os.path.exists(path) else ''

    def assert_refused(self, run, reason):
        self.assertNotEqual(run.returncode, 0, run.stdout)
        self.assertIn(reason, run.stderr)

    def assert_nothing_built(self, run, reason):
        self.assert_refused(run, reason)
        self.assertEqual(self.log('xcodebuild.log'), '')

    # The build

    def test_a_tested_main_is_archived_with_the_count_of_its_commits(self):
        run = self.release()
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn('Simpanin 1.0 (2)', run.stdout)
        call = self.log('xcodebuild.log')
        for part in ['archive', '-configuration Release', 'generic/platform=iOS', 'CURRENT_PROJECT_VERSION=2']:
            self.assertIn(part, call)

    # The upload

    def tags(self, where):
        return git(where, 'tag', '--list').split()

    def assert_not_uploaded(self, run):
        self.assertNotEqual(run.returncode, 0, run.stdout)
        self.assertNotIn('-exportArchive', self.log('xcodebuild.log'))
        self.assertEqual(self.tags(self.work), [])

    def test_a_yes_uploads_the_checked_archive_and_tags_the_commit(self):
        run = self.release()
        self.assertEqual(run.returncode, 0, run.stderr)
        archived, uploaded = self.log('xcodebuild.log').splitlines()
        path = archived.split('-archivePath ')[1].split()[0]
        self.assertIn(f'-exportArchive -archivePath {path} ', uploaded)
        # Xcode would otherwise pick a build number of its own, and the tag would name another build.
        self.assertEqual(json.loads(self.log('options.json')), {
            'method': 'app-store-connect', 'destination': 'upload', 'manageAppVersionAndBuildNumber': False})
        for where in [self.work, os.path.join(self.dir, 'origin.git')]:
            self.assertEqual(self.tags(where), ['v1.0-2'])
        self.assertEqual(git(self.work, 'rev-parse', 'v1.0-2^{commit}'), git(self.work, 'rev-parse', 'HEAD'))

    def test_anything_but_a_y_uploads_nothing(self):
        for answer in ['n\n', '\n', 'yes please\n', '']:
            with self.subTest(repr(answer)):
                self.assert_not_uploaded(self.release(answer))

    def test_a_refused_archive_is_never_uploaded(self):
        self.assert_not_uploaded(self.release(FAKE_INFO=json.dumps({'CFBundleIdentifier': 'com.inez.Simpanin.dev'})))

    def test_a_failed_upload_says_why_and_leaves_no_tag(self):
        run = self.release(FAKE_UPLOAD_FAILS='1')
        self.assert_refused(run, 'Failed to Use Accounts')
        self.assertEqual(self.tags(self.work), [])

    def test_a_build_already_uploaded_is_refused_before_building(self):
        git(self.work, 'tag', 'v1.0-2')
        self.assert_nothing_built(self.release(), 'v1.0-2')

    def test_a_tag_that_does_not_reach_github_is_reported_as_uploaded(self):
        write(os.path.join(self.dir, 'origin.git/hooks/pre-receive'), '#!/bin/bash\nexit 1\n', 0o755)
        self.assert_refused(self.release(), 'is uploaded, but its tag')

    # What may be released

    def test_another_branch_is_refused(self):
        git(self.work, 'switch', '-q', 'fix/one')
        self.assert_nothing_built(self.release(), 'switch to main')

    def test_a_changed_file_is_refused(self):
        write(os.path.join(self.work, 'Simpanin/App.swift'), 'changed\n')
        self.assert_nothing_built(self.release(), 'Simpanin/App.swift')

    def test_a_file_git_does_not_track_is_refused_in_the_app(self):
        # Xcode builds every file in the app's folder, tracked or not, ignored or not.
        for path in ['Simpanin/New.swift', 'Simpanin/Resources/scan.png', 'Packages/VaultCore/Sources/New.swift']:
            with self.subTest(path):
                full = os.path.join(self.work, path)
                write(full, 'new\n')
                self.assert_nothing_built(self.release(), path)
                os.remove(full)

    def test_other_untracked_files_are_fine(self):
        write(os.path.join(self.work, 'notes.txt'), 'note\n')
        write(os.path.join(self.work, 'Simpanin/.DS_Store'), 'finder\n')
        self.assertEqual(self.release().returncode, 0)

    def test_a_main_that_is_not_githubs_is_refused(self):
        with self.subTest('ahead'):
            self.commit('Simpanin/Two.swift', 'not pushed')
            self.assert_nothing_built(self.release(), "isn't the same as GitHub's")
        with self.subTest('behind'):
            git(self.work, 'push', '-q', 'origin', 'main')
            git(self.work, 'reset', '-q', '--hard', 'HEAD~1')
            self.assert_nothing_built(self.release(), "isn't the same as GitHub's")

    # The app's tests

    def test_a_branch_whose_tests_did_not_pass_is_refused(self):
        for state in ['failure', 'error', 'pending', '']:
            with self.subTest(state or 'missing'):
                self.assert_nothing_built(self.release(FAKE_STATE=state), 'App tests (Mac)')

    def test_an_answer_github_never_gave_is_refused(self):
        self.assert_nothing_built(self.release(FAKE_GH_FAILS='1'), 'GitHub')

    def test_a_merge_with_code_the_tests_never_saw_is_refused(self):
        git(self.work, 'switch', '-q', '-c', 'fix/two', 'HEAD~1')
        self.tested = self.commit('Simpanin/Two.swift', 'two')
        git(self.work, 'switch', '-q', 'main')
        git(self.work, 'merge', '-q', '--no-ff', '-m', 'Merge two', 'fix/two')
        git(self.work, 'push', '-q', 'origin', 'main')
        self.assert_nothing_built(self.release(), 'never ran on this code')

    def test_a_commit_that_is_not_a_merge_is_refused(self):
        self.commit('Simpanin/Two.swift', 'straight to main')
        git(self.work, 'push', '-q', 'origin', 'main')
        self.assert_nothing_built(self.release(), "isn't a merged pull request")

    # What came out of the build

    def test_two_versions_in_the_project_are_refused(self):
        write(os.path.join(self.work, 'Simpanin.xcodeproj/project.pbxproj'), 'MARKETING_VERSION = 1.0;\nMARKETING_VERSION = 1.1;\n')
        self.tested = self.merge_branch('build/mixed', 'Simpanin/Three.swift')
        git(self.work, 'push', '-q', 'origin', 'main')
        self.assert_nothing_built(self.release(), 'one MARKETING_VERSION')

    def test_a_failed_archive_says_why(self):
        run = self.release(FAKE_ARCHIVE_FAILS='1')
        self.assert_refused(run, 'No profiles for com.inez.Simpanin')
        self.assertTrue(run.stderr.splitlines()[-1].startswith('release.sh: the archive failed'), run.stderr)

    def test_an_archive_of_anything_but_the_app_store_app_is_refused(self):
        for key, value in [('CFBundleIdentifier', 'com.inez.Simpanin.dev'), ('CFBundleDisplayName', 'Simpanin Dev'),
                           ('CFBundleShortVersionString', '0.1'), ('CFBundleVersion', '1'),
                           ('SimpaninAppGroup', 'group.com.inez.Simpanin.dev'),
                           ('SimpaninKeychainAccessGroup', 'NLM7SY7FHH.simpanin.vault.dev')]:
            with self.subTest(key):
                self.assert_refused(self.release(FAKE_INFO=json.dumps({key: value})), key)

    def test_an_archive_signed_for_another_team_or_group_is_refused(self):
        for key, value in [('application-identifier', 'ABCDE12345.com.inez.Simpanin'),
                           ('com.apple.developer.team-identifier', 'ABCDE12345'),
                           ('com.apple.security.application-groups', []),
                           ('keychain-access-groups', ['ABCDE12345.simpanin.vault'])]:
            with self.subTest(key):
                self.assert_refused(self.release(FAKE_SIGNED=json.dumps({key: value})), key)


if __name__ == '__main__':
    unittest.main()
