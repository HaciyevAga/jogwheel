#!/bin/bash
# Checks merge.sh in a throwaway repository, with stand-ins for GitHub, swift and the DMG build. Changes nothing real.
set -euo pipefail
script=$(cd "$(dirname "$0")" && pwd)/merge.sh
repo=$(git rev-parse --show-toplevel)
box=$(cd "$(mktemp -d)" && pwd -P); trap 'rm -rf "$box"' EXIT
export BOX=$box RETRY_WAIT=0 PATH="$box/bin:$PATH" GIT_CONFIG_GLOBAL=$box/gitconfig
git config --file "$box/gitconfig" user.name Test; git config --file "$box/gitconfig" user.email test@example.com
git config --file "$box/gitconfig" init.defaultBranch main
mkdir "$box/bin" "$box/releases"

cat >"$box/bin/gh" <<'GH'
#!/bin/bash
set -euo pipefail
case "$1 $2" in
  "pr view") [ -f "$BOX/pr" ] || exit 1; printf '1\t%s\tOPEN\tfalse\t%s\tmain\tA change\n' "$(cat "$BOX/pr")" "${OUTSIDE:-false}" ;;
  "pr merge")
    b=$(cat "$BOX/pr"); [ "$(git -C "$BOX/origin" rev-parse "$b")" = "$6" ]
    rm -rf "$BOX/m"; git clone -q "$BOX/origin" "$BOX/m"; cd "$BOX/m"
    git merge -q --no-ff -m "Merge #1" "origin/$b"; git push -q origin main ":$b" ;;
  "release view") [ -d "$BOX/releases/$3" ] ;;
  "release create")
    [ -z "${RELEASE_FAILS:-}" ] || exit 1
    mkdir "$BOX/releases/$3"; cp "$4" "$BOX/releases/$3/"; git -C "$BOX/origin" tag "$3" "$6"
    while [ "$1" != --notes ]; do shift; done; echo "$2" >"$BOX/releases/notes" ;;
esac
GH
printf '#!/bin/bash\n[ -z "${TESTS_FAIL:-}" ]\n' >"$box/bin/swift"
chmod +x "$box"/bin/*

git init -q --bare "$box/origin"; git init -q "$box/work"; cd "$box/work"
mkdir -p Resources scripts Sources
cp "$repo/Resources/Info.plist" Resources/; cp "$repo/.gitignore" .
printf '# Changelog\n\nAbout this file.\n\n' >CHANGELOG.md; echo one >Sources/a; touch README.md
printf '#!/bin/bash\nmkdir -p build; grep -A0 ShortVersion Resources/Info.plist >build/Jogwheel.dmg\n' >scripts/dmg.sh; chmod +x scripts/dmg.sh
git add -A; git commit -qm Start; git remote add origin "$box/origin"; git push -qu origin main

change() { git switch -qc "$1" main; echo "$1" >"$2"; git add -A; git commit -qm "$1"; git push -q origin "$1"; git switch -q main; echo "$1" >"$box/pr"; }
merge() { bash "$script" "$@" >"$box/out" 2>&1; }
check() { if ! eval "$2"; then echo "FAILED: $1"; cat "$box/out"; exit 1; fi; echo "ok: $1"; }

change first Sources/b
merge prepare 1; merge ship 1 small <<<"- First line"
check "first release is 1.0, with the DMG of that version" 'grep -q "<string>1.0<" "$box/releases/v1.0/Jogwheel.dmg"'
check "notes hold the changelog lines" 'grep -q "First line" "$box/releases/notes"'
check "tag is on main" 'git fetch -q --tags && [ "$(git rev-parse v1.0)" = "$(git rev-parse origin/main)" ]'
check "main folder is up to date, no branch or copy left" '[ "$(git rev-parse main)" = "$(git rev-parse origin/main)" ] && [ "$(git branch | wc -l)" -eq 1 ] && [ "$(git worktree list | wc -l)" -eq 1 ]'

change docs README.md
merge prepare 1; merge ship 1 none
check "none merges without a release" '[ "$(ls "$box/releases" | grep -c v)" = 1 ] && [ "$(cat README.md)" = docs ]'

change broken Sources/c
merge prepare 1; ! TESTS_FAIL=1 merge ship 1 small <<<"- Broken"
check "failing tests merge nothing" 'grep -q "Nothing was merged" "$box/out" && git fetch -q && ! git show origin/main:Sources/c 2>/dev/null'
! RELEASE_FAILS=1 merge ship 1 small <<<"- Second line"
check "a failed upload says what to do" 'grep -q "merge.sh publish" "$box/out" && [ ! -d "$box/releases/v1.1" ]'
change later Sources/d
! merge prepare 1
check "an unpublished version blocks the next merge" 'grep -q "Version 1.1 is on main but not on Releases" "$box/out"'
merge publish
check "publish finishes it" 'grep -q "<string>1.1<" "$box/releases/v1.1/Jogwheel.dmg" && ! grep -q "First line" "$box/releases/notes"'

merge prepare 1; merge ship 1 big <<<"- Third line"
check "big makes 2.0, newest on top" '[ -d "$box/releases/v2.0" ] && [ "$(grep "^## " CHANGELOG.md | cut -d" " -f2 | xargs)" = "2.0 1.1 1.0" ]'

change unsaved Sources/e
git worktree add -q "$box/session" unsaved; echo x >"$box/session/new"
! merge prepare 1
check "unsaved files stop it" 'grep -q "aren.t committed" "$box/out"'
rm "$box/session/new"; git worktree lock "$box/session"
merge prepare 1; merge ship 1 small <<<"- Fourth line"
check "another session's folder stays" '[ -d "$box/session" ] && grep -q "Left over" "$box/out" && [ -d "$box/releases/v2.1" ]'

change here Sources/f; git switch -q here
merge prepare 1; merge ship 1 none
check "the main folder goes back to main" '[ "$(git branch --show-current)" = main ] && [ -f Sources/f ] && ! git show-ref -q refs/heads/here'

change clash Sources/a
echo other >Sources/a; git commit -qam other; git push -q origin main
code=0; merge prepare 1 || code=$?
check "a conflict is exit code 2 and can't be shipped" '[ $code = 2 ] && ! merge ship 1 small <<<"- x" && grep -q "unfinished" "$box/out"'
! OUTSIDE=true merge prepare 1
check "pull requests from outside are refused" 'grep -q "someone else" "$box/out"'
echo "All passed."
