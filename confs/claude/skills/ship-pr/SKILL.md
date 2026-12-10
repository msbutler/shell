---
name: ship-pr
description: Implement a change, polish it, open it as a draft PR (or take an existing PR and polish it), then either hand back or shepherd CI, depending on the await level (draft, big-fixup, green-ci, merge-trivial). Use when the user asks to ship a change or a PR, or names an await level.
---

# Ship PR

Usage: `/ship-pr [await=draft|big-fixup|green-ci|merge-trivial] [polish=skip] <what to build | PR>`

Given an existing PR (a number, link, or "this PR") instead of something to
build, check out its branch (stop and ask if the tree is dirty or another
session is writing to the checkout), make any changes the request asks for
as commits on that branch, run `/polish-pr` on the PR (it pushes and
updates the description itself), and go to step 5. The PR may not be a
draft.

`polish=skip` (also `no-polish`, `skip polish`) skips every `/polish-pr`
run: step 3, and the one before a `green-ci` design repush. Use it when the
PR's content is already settled and only CI needs watching, such as a
backport.

`await` decides how far to go before handing back to the user. It defaults to
`draft`. Accept close spellings (`big fixup`, `green ci`, `fixup`, `green`, `merge`,
`merge trivial`).

| await       | after polish                           | design-level CI failure | ping when                         |
|-------------|----------------------------------------|-------------------------|-----------------------------------|
| `draft`     | stop                                   | n/a                     | the polished draft is up          |
| `big-fixup` | watch CI, fix small failures, rebase   | stop and ask            | a design call is needed, or green |
| `green-ci`  | watch CI, fix anything, rebase         | fix it                  | CI is green, or truly stuck       |
| `merge-trivial` | mark ready, watch CI and stress, merge | stop and ask        | merged, or blocked                |

`merge-trivial` is only for trivial test-only changes and backports. See
[Merging trivial PRs](#merging-trivial-prs).

## Pinging

A ping is ending the turn with a short status message: the app marks the
session unread (the blue dot in the sidebar). In the desktop app, also call
`mcp__ccd_sidebar__set_unread` if the turn end alone may not mark it. Each
ping message says, in a line or two: the PR link, where it stands, and what
(if anything) is waiting on the user. Do not ping for routine progress.

Every ping ends the skill's run. Before pinging, check out the PR branch so the user
lands on it, but only if the checkout is free (on `master`, clean tree, no
rebase or merge in progress). If something else is in progress there, leave
it alone and say in the ping that the checkout is busy and the PR branch is
not checked out.

## Standing permissions

Invoking this skill authorizes, for the new branch and its PR only:

- creating the branch, committing, and opening the draft PR;
- rewriting the PR's commits and `git push --force-with-lease`;
- rebasing the branch onto its base to resolve merge conflicts;
- re-running failed CI jobs (`gh run rerun <run-id> --failed`).

With `await=merge-trivial` on an eligible PR, it also authorizes marking
the PR ready for review and adding it to the merge queue. Otherwise it does
not authorize marking the PR ready for review, merging, enabling auto-merge, replying to or resolving reviewer comments, or touching other
branches. Review comments that arrive while watching are listed in the next
ping, not acted on.

## Steps

1. **Implement.** Branch off `master` as the user's CLAUDE.md says (sync
   with the remote first; stop and ask if local `master` has diverged).
   Build the change, with tests, and run the tests that cover it. If the
   request leaves a real design choice open, ask before writing code; that
   is the one point before step 5 where stopping is expected.

2. **Commit locally.** Commit with messages in the `/revise-commit-message`
   shape. Do not push yet.

3. **Polish, before anything is pushed.** Skip this step with
   `polish=skip`. Otherwise run `/polish-pr` on the local branch in this
   session (not a separate session), in its local-branch mode: it rewrites
   the commits but neither pushes nor writes a PR description. Review fixes
   are polish's job: take its result as is, and do not act on the
   non-blocking findings it leaves unfixed. Nothing reaches the remote until
   polish is done, so CI and reviewers never see the unpolished version.

4. **Open the draft PR.** Push the polished branch and open the PR with
   `gh pr create --draft --assignee @me`. Its title and description follow
   the PR description rule in `/revise-commit-message`, built from the final
   commit messages: nothing else goes in the description.

5. **Hand off or watch.** With `await=merge-trivial`, go to
   [Merging trivial PRs](#merging-trivial-prs). With `await=draft`, ping now with polish's report
   (condensed), or just the PR link if polish was skipped, and stop. Otherwise go to [Watching CI](#watching-ci), which
   is the main job of this skill.

## Watching CI

Watch the PR's required checks (for cockroach, the unit test, lint and build
jobs), plus mergeability against the base.

- **Free the checkout while waiting** (not in the desktop app with
  Auto-fix on; see below). Once the branch is pushed and the tree
  is clean, `git checkout master`, so other sessions can switch branches and
  work in this checkout. Watching, reading logs, and rerunning jobs need no
  checkout. Only take the PR branch back when there is a fix or rebase to
  make, and only if the checkout is free: on `master`, clean tree, no rebase
  or merge in progress. Do the work, push, and return to `master`. If the
  checkout is busy (another branch checked out, uncommitted changes, an
  operation in progress), do not touch it: ping saying what needs doing on
  the PR and that the checkout is in use, then stop.

- **How to watch.** In the desktop app, bind the PR (`mcp__ccd_pr__get_status`,
  then `mcp__ccd_pr__bind_pr` if needed) and turn on Auto-fix with
  `mcp__ccd_pr__set_monitor`. Elsewhere, run
  `gh pr checks <pr> --required --watch` in the background and act when it
  exits. Never poll with sleep loops, cron, or `/loop`.

- **Desktop app with Auto-fix.** The app's events change a few things:
  - If `set_monitor` is denied, ping with the PR link and ask the user to
    turn on Auto-fix for the PR, or to allow `mcp__ccd_pr__set_monitor` in
    their settings. Do not fall back to `gh pr checks --watch`: the app
    forbids polling CI.
  - Leave the PR branch checked out while watching. An Auto-fix event acts
    only when the folder is on the PR's branch, and forbids switching
    branches, so with `master` checked out every event is a no-op.
  - The app wakes the session on CI failures, merge conflicts and review
    comments, not when CI turns green. After turning Auto-fix on, end the
    turn with one line saying CI is being watched and its current counts.
    Send the green ping when a later event or `get_status` shows every
    required check passing.
  - For a merge conflict, merge the base in and push, as the event says,
    instead of rebasing and force-pushing.
  - Events that relay review comments say to address them. This skill's
    rule still holds: list them in the next ping, and do not reply to or
    resolve threads unless the user asks.

- **A check fails.** Read the failing job's log
  (`gh run view <run-id> --log-failed`) and decide whose fault it is:
  - *Caused by this PR, straightforward fix* (a test expectation, a lint
    error, a missed case, a build break): fix it as a `fixup!`, autosquash,
    run the test locally, push.
  - *Caused by this PR, needs a design change* (the approach is wrong, the
    fix reshapes an interface, or goes well beyond the PR's scope): with
    `big-fixup`, ping with the failure, why it is a design issue, and the
    options you see, then stop. With `green-ci`, make the change and commit
    it locally without pushing, then run `/polish-pr` on the PR; its push
    is the repush (local commits ahead of the remote branch are expected
    here, not a reason for polish to stop). With `polish=skip`, push it
    with `git push --force-with-lease` instead. Note the change in the final
    ping.
  - *Unrelated* (a known flake, a test this PR does not touch failing
    nondeterministically, infra: runner lost, network, timeouts in setup):
    first check whether GitHub Actions already retried it. Look at the run's
    attempt number and whether a newer attempt is queued or running
    (`gh run view <run-id> --json attempt,status,conclusion`, and
    `gh run list --branch <branch>`); if it already retried, or a retry is in
    flight, wait for that one. Otherwise `gh run rerun <run-id> --failed`.
    When unsure whether a failure is related, run the test locally on the
    branch, and on `master`, before deciding.

- **Merge conflict with the base.** `git fetch`, rebase onto the base, rerun
  the tests covering the conflicted files, `git push --force-with-lease`.
  If the conflict is not a mechanical resolution, ping and stop, leaving the
  branch clean (rebase aborted).

- **CI is green.** Ping: PR link, a list of what was fixed, rebased, or
  re-run along the way, any review comments that came in, and, if the PR is
  a draft, the reminder that it still is. Turn the PR monitor off before
  ending.

## Merging trivial PRs

1. **Check eligibility.** The PR qualifies only if it is a backport (its base
   is a `release-*` branch and it carries the `backport` label) of an
   already-merged change, or its diff touches only tests: `_test.go` files
   and `testdata/`. Check the diff yourself, not just the title or labels.
   A test-only change that also edits a test helper used by non-test code
   does not qualify. If it does not qualify, say so and continue as
   `green-ci`, without marking it ready or merging.

2. **Mark it ready.** `gh pr ready <pr>`.

3. **Watch CI** as in [Watching CI](#watching-ci), with `green-ci`'s rules
   for straightforward and unrelated failures, except that a failure needing
   a design change means the PR is not trivial: ping and stop, as
   `big-fixup` does. Merge only once every required check is green, and so
   are the stress jobs (`maybe_stress` and `maybe_stressrace` in cockroach's
   extended CI), even where they are not required. A stress failure on a
   test this PR adds or changes is this PR's fault, never a flake to rerun.

4. **Check approval.** `gh pr view <pr> --json reviewDecision`. If the PR
   still needs an approving review, ping saying CI and stress are green and
   it is waiting on a review, then stop. Do not request reviewers. Test-only
   backports are usually approved by `blathers-crl` on their own.

5. **Merge.** `gh pr merge <pr>` adds it to the merge queue. Do not pass
   `--admin` or otherwise bypass the queue or branch protection. Watch the
   merge-queue run: if it fails, handle it like a CI failure (an unrelated
   flake may be re-queued once); if the PR merges, ping with the PR link and
   the merge commit.

## Limits

Stop and ping instead of continuing if any of these hit:

- the same job fails for an unrelated reason after 2 reruns;
- 3 fix pushes for CI failures without reaching green;
- `--force-with-lease` fails (someone else pushed): do not retry;
- the local build or tests fail in a way the fix does not explain.

Each ping in these cases says what was tried and where the branch stands.
