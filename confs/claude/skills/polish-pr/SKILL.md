---
name: polish-pr
description: Polish a drafted PR, or a local branch before it is pushed, unattended - revise its commit messages and docstrings, run a code review, validate the findings, fold fixes for the real blocking ones into the right commits, force-push, and report back. Use when asked to polish a PR, or to run the post-draft review pass in a separate session.
---

# Polish PR

Take a drafted PR from "opened" to "ready for me to look at" without stopping
for input. Report once, at the end.

## Where this runs

If the user asked for this in a separate session and you are the session that
drafted the PR, do not do the work yourself: start a separate session (or, if
the harness has none, a subagent) whose brief is to run `/polish-pr` on the PR,
naming the repo path, branch, and PR number. Relay its report when it returns.

The separate session works in the same checkout on the PR branch, not a
worktree. While it runs, the session that started it must not write to that
checkout or switch branches.

## Local-branch mode

`/ship-pr` runs this skill on a local branch before it is pushed, so that
nothing unpolished reaches the remote. In that mode there is no PR yet: the
branch's base is `master` (or whatever the caller names), step 1 skips
`gh pr view`, and step 8 neither pushes nor writes a PR description; the
caller does both once polish reports. Everything else is the same.

## Standing permissions

Invoking this skill authorizes, for the PR's branch only:

- rewriting the PR's commits (amend, reword, fixup + autosquash), and
- pushing them with `git push --force-with-lease`.

It does not authorize merging, marking the PR ready for review, enabling
auto-merge, touching other branches, or replying to reviewers.

## Steps

1. **Set up.** Identify the PR, its branch, and its base (`gh pr view`; in
   local-branch mode, the branch and base the caller names). Check out the
   branch; stop and report if the tree is dirty or the branch is not the
   PR's head. Create a safety branch at the current tip
   (`polish-pr-backup/<branch>`).

2. **Revise commit messages.** Run `/revise-commit-message` on every commit
   in the PR, in unattended mode: apply each rewrite without asking, and keep
   the old and new messages for the report.

3. **Revise docstrings.** Read every docstring and doc comment the PR adds
   or changes. A docstring should only say what reading the code does not
   make clear: why the code exists or is shaped this way, assumptions it
   makes about its inputs or callers, invariants, gotchas, and surprising
   behavior. Cut anything that restates what the code does or describes
   where and how it is called; delete a docstring that is left empty, unless
   the repo's linter requires one, in which case keep a one-line summary. For
   a particularly complex function, a short toy example of input and output
   may be added if it makes the behavior clearer. Leave docstrings that the
   PR did not touch alone. Make each change as a `fixup!` commit against the
   PR commit that introduced the docstring; step 6 folds them in.

4. **Review.** Run `/code-review` on the PR's diff against its base. Do not
   pass `--fix` or `--comment`, and do not use the max or ultra levels.

5. **Validate every finding.** For each one, read the code it points at and
   decide whether it is real: reproduce it with a test or a concrete input
   where that is cheap, otherwise trace the code path. Classify each as:
   - **blocking** - real, and it would make the PR wrong to merge: a
     correctness bug, data loss or corruption, a race, a broken build or
     test, a security hole, a broken documented rule of the repo;
   - **non-blocking** - real, but a nit, style point, or optional cleanup;
   - **dismissed** - not real, with the reason.

6. **Fix the blocking findings only.** Make each fix as a `fixup!` commit
   against the PR commit it belongs to, then fold them in with
   `git rebase --autosquash` onto the base, together with the docstring
   fixups from step 3. A fix that belongs to no existing commit gets its own
   commit, with a message in the `/revise-commit-message` shape. Leave non-blocking findings unfixed.

7. **Verify.** Build and run the tests covering what changed, at the tip, and
   check that each rewritten commit builds on its own. Confirm that
   `git diff polish-pr-backup/<branch> HEAD` contains only the intended
   fixes and docstring edits. If a fix changed what a commit does, update
   that commit's message to match.

8. **Push.** Skip this step in local-branch mode.
   `git push --force-with-lease` to the PR branch. If the lease
   fails, someone else pushed: do not retry, report it. Then rewrite the PR
   description from the final commit messages, following the PR description
   rule in `/revise-commit-message`.

9. **Report.** One message covering:
   - commit messages: old and new subject for each commit that changed;
   - docstrings: each one trimmed, rewritten, or deleted, with which commit
     it was folded into;
   - blocking findings fixed: what was wrong, the fix, which commit it was
     folded into;
   - non-blocking findings: listed, unfixed;
   - dismissed findings: each with the reason;
   - what was built and tested, with the result, and anything not verified;
   - the safety branch name, which is left in place for the user to delete.

## When to stop early

Stop and report rather than pushing if: the rebase conflicts in a way that
is not a mechanical resolution, a blocking finding needs a design decision
or a change well beyond the PR's scope, or the build or tests fail for a
reason the fixes do not address. Leave the branch in a clean state (abort
the rebase, or reset to the safety branch) and say exactly where things
stand.
