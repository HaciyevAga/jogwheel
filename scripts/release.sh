#!/bin/bash
# Puts what is on main on GitHub Releases as a new version. CLAUDE.md says when.
#   release.sh                         show the last version and what changed since
#   release.sh small|big <changelog    test, build the DMG, publish; the changelog comes in on standard input
#   release.sh 0.1 <changelog          the first version. Only when the user asks to start releasing
#   release.sh 1.0 <changelog          the end of the alpha. Only when the user says it is over
# Everything is built on this Mac, because GitHub's Mac runners often time out. It happens in a temporary
# worktree, so no other session's folder is touched. After changing this file, run test-release.sh next to it.
set -euo pipefail

stop() { echo "STOPPED, nothing was published: $*" >&2; exit 1; }
root=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
git fetch -q --tags origin
commit=$(git rev-parse origin/main)
last=$(git tag -l 'v[0-9]*' | sort -V | tail -1)
n=${last#v} small="" big="" version=""
[ -z "$n" ] || small=${n%%.*}.$((${n##*.} + 1))
case "$n" in
  "") rule="Releases haven't started. The first version is 0.1, and only when the user asks to start." ;;
  0.*) rule="Still in alpha: small makes $small, even for a big change. Only 1.0 ends the alpha, when the user says it is over." ;;
  *) big=$((${n%%.*} + 1)).0; rule="small makes $small, big makes $big." ;;
esac

case "${1:-}" in
  "") echo "Last version: ${last:-none}. $rule"
      echo "Merged since:"; git log --first-parent --format='  %h %s' "${last:+$last..}origin/main" | head -30
      [ -z "$last" ] || git diff --stat "$last" origin/main
      exit ;;
  small) version=$small ;;
  big) version=$big ;;
  0.1) [ -n "$n" ] || version=0.1 ;;
  1.0) [[ "$n" != 0.* ]] || version=1.0 ;;
esac
[ -n "$version" ] || stop "$rule"
[ "$version" = 1.0 ] || [ -z "$last" ] || [ "$(git rev-parse "$last^{commit}")" != "$commit" ] || stop "main has nothing new since $last."
notes=$(cat)
[ -n "$notes" ] || stop "The changelog is missing."

copy=$root/.claude/worktrees/release-$version
[ ! -e "$copy" ] || stop "Version $version seems to be in progress already. If it isn't, run: git worktree remove --force $copy"
git worktree add -q --detach "$copy" "$commit"
trap 'cd "$root"; git worktree remove --force "$copy"' EXIT
cd "$copy"

# Tests and the DMG build use separate folders, so they can run at the same time.
# The tests themselves can't: they share the saved settings, and would fail at random.
mkdir -p .build
swift test --no-parallel --scratch-path .build/tests >.build/tests.log 2>&1 & tests=$!
VERSION=$version scripts/dmg.sh >.build/dmg.log 2>&1 & dmg=$!
failed=""
wait $tests || failed="the tests"
wait $dmg || failed="${failed:+$failed and }the DMG build"
[ -z "$failed" ] || { tail -n 40 .build/*.log; stop "$failed failed."; }

title="Jogwheel $version" kind=--latest
if [[ "$version" == 0.* ]]; then title="$title alpha" kind=--prerelease; fi
gh release create "v$version" build/Jogwheel.dmg --target "$commit" "$kind" --title "$title" --notes "$notes

[How to install](https://github.com/HaciyevAga/jogwheel#install)" || stop "GitHub refused the release."
echo "Published version $version."
