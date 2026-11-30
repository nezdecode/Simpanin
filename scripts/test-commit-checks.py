#!/usr/bin/env python3
# Tests the Release identity check in scripts/commit-checks.py, which is the only guard on the App Store app's
# bundle id, groups and team. Each case changes a copy of the project, Info.plist or entitlements in a temporary
# folder, never the real files. Run by scripts/ci-checks.sh; by hand with:
#   python3 scripts/test-commit-checks.py

import importlib.util
import os
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location('commit_checks', os.path.join(ROOT, 'scripts', 'commit-checks.py'))
checks = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checks)

PROJECT, INFO, ENTITLEMENTS = checks.PROJECT, 'Config/Info.plist', 'Config/Simpanin.entitlements'


def in_block(name, old, new):
    """Replaces old with new inside the app's configuration called name only."""
    def change(text):
        for match in checks.BUILD_CONFIGURATION.finditer(text):
            block = match.group(0)
            if match.group(3) == name and 'INFOPLIST_FILE = Config/Info.plist;' in block and old in block:
                return text[:match.start()] + block.replace(old, new, 1) + text[match.end():]
        raise AssertionError(f'{name} has no "{old}"')
    return change


def add_after(name, line, added):
    """Adds a line after one in the app's configuration called name, with the same indent."""
    return in_block(name, line, f'{line}\n\t\t\t\t{added}')


def replace(old, new):
    def change(text):
        assert old in text, f'no "{old}"'
        return text.replace(old, new, 1)
    return change


def remove(path):
    return lambda folder: os.remove(os.path.join(folder, path))


GROUP = '<string>$(SIMPANIN_APP_GROUP)</string>'
KEYCHAIN = '<string>$(AppIdentifierPrefix)$(SIMPANIN_KEYCHAIN_GROUP)</string>'

# (what changes, file, change, whether the check must refuse it)
CASES = [
    ('nothing', None, None, False),
    ('a quoted Release value', PROJECT,
     in_block('Release', 'SIMPANIN_KEYCHAIN_GROUP = simpanin.vault;', 'SIMPANIN_KEYCHAIN_GROUP = "simpanin.vault";'),
     False),
    ("Release's bundle id", PROJECT,
     in_block('Release', 'PRODUCT_BUNDLE_IDENTIFIER = com.inez.Simpanin;', 'PRODUCT_BUNDLE_IDENTIFIER = com.inez.X;'),
     True),
    ("Release's App Group", PROJECT,
     in_block('Release', 'SIMPANIN_APP_GROUP = group.com.inez.Simpanin;', 'SIMPANIN_APP_GROUP = group.com.inez.X;'),
     True),
    ("Release's Keychain group", PROJECT,
     in_block('Release', 'SIMPANIN_KEYCHAIN_GROUP = simpanin.vault;', 'SIMPANIN_KEYCHAIN_GROUP = simpanin.x;'), True),
    ("Release's name", PROJECT,
     in_block('Release', 'INFOPLIST_KEY_CFBundleDisplayName = Simpanin;',
              'INFOPLIST_KEY_CFBundleDisplayName = "Simpanin Dev";'), True),
    ("Release's team", PROJECT,
     in_block('Release', 'DEVELOPMENT_TEAM = NLM7SY7FHH;', 'DEVELOPMENT_TEAM = ABCDE12345;'), True),
    ("Release's entitlements file", PROJECT,
     in_block('Release', 'CODE_SIGN_ENTITLEMENTS = Config/Simpanin.entitlements;',
              'CODE_SIGN_ENTITLEMENTS = Config/Other.entitlements;'), True),
    ('an SDK variant of a group in Release', PROJECT,
     add_after('Release', 'SIMPANIN_APP_GROUP = group.com.inez.Simpanin;',
               '"SIMPANIN_APP_GROUP[sdk=iphoneos*]" = group.com.inez.X;'), True),
    ('an SDK variant of the bundle id in Debug', PROJECT,
     add_after('Debug', 'PRODUCT_BUNDLE_IDENTIFIER = com.inez.Simpanin.dev;',
               '"PRODUCT_BUNDLE_IDENTIFIER[sdk=iphoneos*]" = com.inez.Simpanin;'), True),
    ("Debug's entitlements file", PROJECT,
     in_block('Debug', 'CODE_SIGN_ENTITLEMENTS = Config/Simpanin.entitlements;',
              'CODE_SIGN_ENTITLEMENTS = Config/Other.entitlements;'), True),
    ("Debug with Release's bundle id", PROJECT,
     in_block('Debug', 'PRODUCT_BUNDLE_IDENTIFIER = com.inez.Simpanin.dev;',
              'PRODUCT_BUNDLE_IDENTIFIER = com.inez.Simpanin;'), True),
    ("Debug with Release's App Group", PROJECT,
     in_block('Debug', 'SIMPANIN_APP_GROUP = group.com.inez.Simpanin.dev;',
              'SIMPANIN_APP_GROUP = group.com.inez.Simpanin;'), True),
    ("Debug with Release's Keychain group", PROJECT,
     in_block('Debug', 'SIMPANIN_KEYCHAIN_GROUP = simpanin.vault.dev;', 'SIMPANIN_KEYCHAIN_GROUP = simpanin.vault;'),
     True),
    ('Debug without a Keychain group', PROJECT,
     in_block('Debug', '\n\t\t\t\tSIMPANIN_KEYCHAIN_GROUP = simpanin.vault.dev;', ''), True),
    ('a group named in Info.plist', INFO, replace(GROUP, '<string>group.com.inez.Simpanin</string>'), True),
    ('a group named in the entitlements', ENTITLEMENTS,
     replace(KEYCHAIN, '<string>$(AppIdentifierPrefix)simpanin.vault</string>'), True),
    ('a group named beside the variable', ENTITLEMENTS,
     replace(GROUP, GROUP + '<string>group.com.inez.Simpanin</string>'), True),
    ('Info.plist missing', None, remove(INFO), True),
]


def run(case):
    name, path, change, must_refuse = case
    with tempfile.TemporaryDirectory() as folder:
        for copied in (PROJECT, INFO, ENTITLEMENTS):
            os.makedirs(os.path.join(folder, os.path.dirname(copied)), exist_ok=True)
            shutil.copy(os.path.join(ROOT, copied), os.path.join(folder, copied))
        if path:
            target = os.path.join(folder, path)
            text = open(target, encoding='utf-8').read()
            open(target, 'w', encoding='utf-8').write(change(text))
        elif change:
            change(folder)
        here = os.getcwd()
        os.chdir(folder)
        try:
            problems = checks.release_identity_problems(True)
        finally:
            os.chdir(here)
    if bool(problems) != must_refuse:
        what = 'passed, but must be refused' if must_refuse else f'was refused: {problems}'
        return f'{name}: {what}'
    return None


KEYS = {'button.ok', 'banner.more'}
VIEW = 'Simpanin/Features/X/XView.swift'

# The catalog-key scan: (what, path, file text, added line numbers, how many literals it must refuse)
KEY_CASES = [
    ('a key in Text', VIEW, 'Text("button.ok")', {1}, 1),
    ('a symbol', VIEW, 'Text(.buttonOk)', {1}, 0),
    ('a key with an argument', VIEW, 'Text("banner.more \\(count)")', {1}, 1),
    ('a key in a ternary', VIEW, 'Text(one ? "button.ok" : "banner.more \\(n)")', {1}, 2),
    ('a key returned bare', VIEW, 'var title: LocalizedStringResource { "button.ok" }', {1}, 1),
    ('a key on a line not added', VIEW, 'Text("button.ok")\nText(.buttonOk)', {2}, 0),
    ('an identifier', VIEW, '.accessibilityIdentifier("button.ok")', {1}, 0),
    ('an identifier wrapped onto the next line', VIEW, '.accessibilityIdentifier(\n    "button.ok")', {2}, 0),
    ('a key inside an interpolation', VIEW, 'let a = "\\(n), \\(String(localized: "button.ok"))"', {1}, 1),
    ('a key after a URL', VIEW, 'Link("https://x.y", to: u); Text("button.ok")', {1}, 1),
    ('a key in a comment', VIEW, 'let a = 1  // like "button.ok"', {1}, 0),
    ('a key in a block comment', VIEW, '/* Text("button.ok")\n Text("banner.more") */', {1, 2}, 0),
    ('a key in a multi-line string', VIEW, 'let a = """\nbutton.ok\n"""', {1, 2, 3}, 0),
    ('a key built from an id', VIEW, 'String.LocalizationValue("button." + id)', {1}, 0),
    ('text that only starts like a key', VIEW, 'Text(verbatim: "button.okay")', {1}, 0),
    ('a key in Debug', 'Simpanin/Debug/DebugView.swift', 'Text("button.ok")', {1}, 0),
    ('a key in a test', 'SimpaninTests/XTests.swift', 'Text("button.ok")', {1}, 0),
]


def run_key_case(case):
    name, path, text, numbers, refusals = case
    lines = [(path, number, '') for number in numbers]
    problems = checks.key_problems(lines, lambda _: text, KEYS)
    if len(problems) != refusals:
        return f'{name}: {len(problems)} refused, expected {refusals}: {problems}'
    return None


def run_git_cases():
    """The scan reads what it checks: the index for `staged`, the disk for `--all`, the commit for `commit`.
    A key is staged while the working tree has the symbol again, so the three disagree."""
    script = os.path.join(ROOT, 'scripts', 'commit-checks.py')
    with tempfile.TemporaryDirectory() as repo:
        def git(*args):
            return subprocess.run(['git', '-c', 'user.name=T', '-c', 'user.email=t@example.com', *args], cwd=repo,
                                  check=True, capture_output=True, text=True).stdout

        def write(path, text):
            os.makedirs(os.path.join(repo, os.path.dirname(path)), exist_ok=True)
            open(os.path.join(repo, path), 'w', encoding='utf-8').write(text)

        def refuses(*args):
            result = subprocess.run([sys.executable, script, *args], cwd=repo, capture_output=True, text=True)
            return 'is a catalog key written as a string' in result.stderr

        git('init', '-q', '-b', 'work')
        write(checks.CATALOG, '{"strings": {"button.ok": {}}}')
        write(VIEW, 'Text(.buttonOk)\n')
        git('add', '.')
        git('commit', '-q', '-m', 'one')
        write(VIEW, 'Text("button.ok")\n')
        git('add', VIEW)
        write(VIEW, 'Text(.buttonOk)\n')
        expected = [('staged', ['staged'], True), ('staged --all', ['staged', '--all'], False)]
        found = [(name, refuses(*args), must) for name, args, must in expected]
        git('commit', '-q', '-m', 'two')
        found.append(('commit', refuses('commit', git('rev-parse', 'HEAD').strip()), True))
    return [f'git wiring, {name}: {"refused" if got else "passed"}, expected the opposite'
            for name, got, must in found if got != must]


def main():
    failures = [failure for failure in map(run, CASES) if failure]
    failures += [failure for failure in map(run_key_case, KEY_CASES) if failure]
    failures += run_git_cases()
    for failure in failures:
        print(f'test-commit-checks: {failure}', file=sys.stderr)
    if failures:
        return 1
    print(f'test-commit-checks: {len(CASES) + len(KEY_CASES) + 3} cases passed')
    return 0


if __name__ == '__main__':
    sys.exit(main())
