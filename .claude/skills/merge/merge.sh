#!/bin/bash
# Merges a pull request and publishes a new version. The merge skill runs this; SKILL.md says how.
#   merge.sh prepare [PR]             check the pull request, show what is needed to pick the version
#   merge.sh ship PR big|small|none   test, merge, publish; changelog lines come in on standard input
#   merge.sh publish                  finish a version that was merged but not published
# Exit codes: 1 stopped, 2 merge conflict to fix.
# After changing this file, run test.sh next to it. It touches nothing real.
# All work happens in a temporary worktree, so other sessions' folders are never touched.
set -euo pipefail

stop() { echo "STOPPED: $*" >&2; exit 1; }
start=$PWD
root=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")

top_version() { awk '/^## /{print $2; exit}'; }
published() { gh release view "v$1" >/dev/null 2>&1; }
worktree_of() { git worktree list --porcelain | awk -v b="branch refs/heads/$1" '/^worktree /{w=substr($0,10)} $0==b{print w}'; }

next() { # last version, big|small
  if [ -z "$1" ]; then echo 1.0
  elif [ "$2" = big ]; then echo "$((${1%%.*} + 1)).0"
  else echo "${1%%.*}.$((${1##*.} + 1))"; fi
}

find_pr() {
  local info
  info=$(gh pr view "$@" --json number,headRefName,state,isDraft,isCrossRepository,baseRefName,title \
    --jq '[.number,.headRefName,.state,.isDraft,.isCrossRepository,.baseRefName,.title]|@tsv') || stop "No pull request found."
  IFS=$'\t' read -r pr branch state draft outside base title <<<"$info"
  [ "$state" = OPEN ] || stop "Pull request #$pr is $state, not open."
  [ "$draft" = false ] || stop "Pull request #$pr is still a draft."
  [ "$outside" = false ] || stop "Pull request #$pr comes from someone else's copy of the repository. Its code would run on this Mac, so the user has to review it first."
  [ "$base" = main ] || stop "Pull request #$pr goes into $base, not main."
  copy=$root/.claude/worktrees/merging-$pr
}

new_copy() { # commit
  git worktree prune
  [ ! -d "$copy" ] || git worktree remove --force "$copy"
  git worktree add -q --detach "$copy" "$1"
  cd "$copy"
}

prepare() {
  find_pr "$@"
  git fetch -q --tags origin
  if git show-ref -q --verify "refs/heads/$branch"; then
    [ -z "$(git rev-list "origin/$branch..$branch")" ] || stop "Branch $branch has commits that aren't pushed."
    local tree; tree=$(worktree_of "$branch")
    [ -z "$tree" ] || [ -z "$(git -C "$tree" status --porcelain)" ] || stop "$tree has files that aren't committed."
  fi
  local last; last=$(git show origin/main:CHANGELOG.md | top_version)
  [ -z "$last" ] || published "$last" || stop "Version $last is on main but not on Releases. If another merge is running, wait for it. If not, run: merge.sh publish"

  new_copy "origin/$branch"
  local conflict=0; git merge -q --no-edit origin/main || conflict=1
  echo "Pull request #$pr: $title"
  echo "Copy with the latest main merged in: $copy"
  if [ -z "$last" ]; then echo "Nothing is released yet. big and small both make 1.0."
  else echo "Last version: $last. small makes $(next "$last" small), big makes $(next "$last" big)."; fi
  # Since the last version, not only this pull request: earlier merges may have skipped a version.
  local since=origin/main; [ -z "$last" ] || since=v$last
  echo "Changed since $since:"
  git diff --stat "$since"
  [ $conflict = 0 ] || { echo "CONFLICT in:"; git diff --name-only --diff-filter=U; exit 2; }
}

ship() {
  local size=${2:-}
  case "$size" in big|small|none) ;; *) stop "Say big, small or none.";; esac
  find_pr "$1"
  [ -d "$copy" ] || stop "Run prepare first."
  cd "$copy"
  [ -z "$(git status --porcelain)" ] || stop "$copy has unfinished changes. Commit the conflict fix, or run prepare again."
  git fetch -q --tags origin
  git merge-base --is-ancestor origin/main HEAD && git merge-base --is-ancestor "origin/$branch" HEAD ||
    stop "main or $branch changed in the meantime. Run prepare again."

  local version="" notes
  if [ "$size" != none ]; then
    notes=$(cat)
    [ -n "$notes" ] || stop "The changelog lines are missing."
    version=$(next "$(top_version <CHANGELOG.md)" "$size")
    { sed '/^## /,$d' CHANGELOG.md; printf '## %s - %s\n\n%s\n\n' "$version" "$(date +%F)" "$notes"; sed -n '/^## /,$p' CHANGELOG.md; } >.build-changelog
    mv .build-changelog CHANGELOG.md
    sed -i '' -E "s#(<key>CFBundle(ShortVersionString|Version)</key><string>)[^<]*#\1$version#" Resources/Info.plist
    [ "$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)" = "$version" ] || stop "Couldn't set the version in Info.plist."
  fi

  # Tests and the DMG build use separate folders, so they can run at the same time.
  mkdir -p .build
  local dmg="" failed=""
  swift test --scratch-path .build/tests >.build/tests.log 2>&1 & local tests=$!
  if [ -n "$version" ]; then scripts/dmg.sh >.build/dmg.log 2>&1 & dmg=$!; fi
  wait $tests || failed="tests"
  [ -z "$dmg" ] || wait "$dmg" || failed="${failed:+$failed and }dmg"
  if [ -n "$failed" ]; then
    tail -n 40 .build/*.log
    git checkout -q -- .
    stop "Failed: $failed. Nothing was merged. Full logs are in $copy/.build."
  fi
  echo "swift test passed."

  # [skip ci]: the tests just ran here, and GitHub's Mac runners often time out.
  [ -z "$version" ] || git commit -qam "Version $version [skip ci]"
  local head tree try; head=$(git rev-parse HEAD); tree=$(git rev-parse "HEAD^{tree}")
  git push -q origin "HEAD:refs/heads/$branch"
  for try in 1 2 3 4 5 6; do # GitHub needs a moment to notice the push
    gh pr merge "$pr" --merge --match-head-commit "$head" && break
    [ $try != 6 ] || stop "GitHub refused the merge. Nothing was merged or published."
    sleep "${RETRY_WAIT:-5}"
  done
  echo "Merged pull request #$pr."
  git fetch -q --prune --tags origin
  local unpublished=""
  [ -z "$version" ] || publish_main "$tree" || unpublished=1
  remove_branch
  finish
  [ -z "$unpublished" ] || stop "Version $version is merged but not on Releases. Run: merge.sh publish"
}

publish_main() { # tree that build/Jogwheel.dmg was made from, if there is one
  git checkout -q --detach origin/main || return 1
  local version; version=$(top_version <CHANGELOG.md)
  [ -n "$version" ] || { echo "CHANGELOG.md has no version yet." >&2; return 1; }
  ! published "$version" || { echo "Version $version is already on Releases." >&2; return 1; }
  [ "$(git rev-parse "HEAD^{tree}")" = "${1:-}" ] || scripts/dmg.sh || return 1
  gh release create "v$version" build/Jogwheel.dmg --target "$(git rev-parse HEAD)" --latest --title "Jogwheel $version" \
    --notes "$(awk '/^## /{n++; next} n==1' CHANGELOG.md)

[How to install](https://github.com/HaciyevAga/jogwheel#install)" || return 1
  echo "Published version $version."
}

publish() {
  git fetch -q --tags origin
  copy=$root/.claude/worktrees/merging-publish
  new_copy origin/main
  local ok=1; publish_main || ok=""
  finish
  [ -n "$ok" ] || stop "Nothing was published."
}

finish() { # drop the temporary copy, bring the main folder up to date
  cd "$root"
  git worktree remove --force "$copy"
  [ "$(git branch --show-current)" != main ] || git merge -q --ff-only origin/main || echo "Note: $root could not be updated to the new main."
}

remove_branch() {
  git show-ref -q --verify "refs/heads/$branch" && git merge-base --is-ancestor "$branch" origin/main || return 0
  local tree; tree=$(worktree_of "$branch")
  # The main folder stays and goes back to main. git refuses to remove a folder that an open session locked or that has unsaved files.
  if [ "$tree" = "$root" ]; then git -C "$root" switch -q main && git branch -qD "$branch" || echo "Left over: branch $branch, still open in $root."
  elif [ -z "$tree" ] || { [[ "$start/" != "$tree/"* ]] && git worktree remove "$tree" 2>/dev/null; }; then git branch -qD "$branch"
  else echo "Left over: $tree and branch $branch, because a session may still use them. Remove both when it closes."; fi
}

case "${1:-}" in
  prepare|ship|publish) "$@"; exit ;;
  *) stop "Use prepare, ship or publish." ;;
esac
