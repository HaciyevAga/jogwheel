# Steps for the agent that merges

The user approved merging and publishing one pull request. Do the whole job without asking for confirmation. `merge.sh`, next to this file, does the mechanical part. You decide the version size and write the changelog.

1. Run `bash FOLDER/merge.sh prepare NUMBER`, where FOLDER is the folder of this file. It prints the folder of a temporary copy; use that below.
   - Exit code 2 means a merge conflict. In the copy, fix the listed files so that both sides keep working, `git add` them and run `git commit --no-edit`. If the two sides contradict each other, stop and report what has to be decided.
2. Read `CLAUDE.md` in the copy: "Versions" and "Changelog" are the rules. Then look at the change with `gh pr view NUMBER` and `git diff` in the copy, against the starting point that prepare printed.
3. Pick none, small or big by those rules. If the user named a size or version, theirs wins.
4. Ship it, with a Bash timeout of 600000. For none, leave out the lines.

   ```
   bash FOLDER/merge.sh ship NUMBER small <<'NOTES'
   - The wheel clicks as you turn it. You can switch the sound off in Settings.
   - Spinning the wheel fast now speeds through long lists.
   NOTES
   ```

5. Report in plain sentences: what was merged, the new version and why that size, the changelog lines, the release link, and anything the script said was left over.

If the script prints `STOPPED`, do what the message says if it names a next command, once. Otherwise stop and report the message, and say whether anything was merged. Leave failing tests for the session that wrote the change. Everything goes through the script: no `gh pr merge`, `gh release`, `git tag` or force push of your own.
