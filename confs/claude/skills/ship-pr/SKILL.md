---
name: ship-pr
description: Implement a change, open it as a draft PR, polish it, then either hand back or shepherd CI, depending on the await level (draft, big-fixup, green-ci). Use only when the user invokes /ship-pr.
disable-model-invocation: true
---

# Ship PR

Usage: `/ship-pr [await=draft|big-fixup|green-ci] <what to build>`

`await` decides how far to go before handing back to the user. It defaults to
`draft`. Accept close spellings (`big fixup`, `green ci`, `fixup`, `green`).

| await       | after polish                           | design-level CI failure | ping when                         |
|-------------|----------------------------------------|-------------------------|-----------------------------------|
| `draft`     | stop                                   | n/a                     | the polished draft is up          |
| `big-fixup` | watch CI, fix small failures, rebase   | stop and ask            | a design call is needed, or green |
| `green-ci`  | watch CI, fix anything, rebase         | fix it                  | CI is green, or truly stuck       |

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

It does not authorize marking the PR ready for review, merging, enabling
auto-merge, replying to or resolving reviewer comments, or touching other
branches. Review comments that arrive while watching are listed in the next
ping, not acted on.

## Steps

1. **Implement.** Branch off `master` as the user's CLAUDE.md says (sync
   with the remote first; stop and ask if local `master` has diverged).
   Build the change, with tests, and run the tests that cover it. If the
   request leaves a real design choice open, ask before writing code; that
   is the one point before step 4 where stopping is expected.

2. **Open the draft PR.** Commit with messages in the
   `/revise-commit-message` shape, push, and open the PR with
   `gh pr create --draft --assignee @me`.

3. **Polish.** Run `/polish-pr` on the PR in this session (not a separate
   session). Review fixes are polish's job: take its result as is, and do
   not act on the non-blocking findings it leaves unfixed.

4. **Hand off or watch.** With `await=draft`, ping now with polish's report
   (condensed) and stop. Otherwise go to [Watching CI](#watching-ci), which
   is the main job of this skill.

## Watching CI

Watch the PR's required checks (for cockroach, the unit test, lint and build
jobs), plus mergeability against the base.

- **Free the checkout while waiting.** Once the branch is pushed and the tree
  is clean, `git checkout master`, so other sessions can switch branches and
  work in this checkout. Watching, reading logs, and rerunning jobs need no
  checkout. Only take the PR branch back when there is a fix or rebase to
  make, and only if the checkout is free: on `master`, clean tree, no rebase
  or merge in progress. Do the work, push, and return to `master`. If the
  checkout is busy (another branch checked out, uncommitted changes, an
  operation in progress), do not touch it: ping saying what needs doing on
  the PR and that the checkout is in use, then stop.

- **How to watch.** In the desktop app, bind the PR (`mcp__ccd_pr__get_status`,
  then `mcp__ccd_pr__bind_pr` if needed) and turn on its monitor so the app
  wakes you on CI failures and merge conflicts. Elsewhere, run
  `gh pr checks <pr> --required --watch` in the background and act when it
  exits. Never poll with sleep loops, cron, or `/loop`.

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
    here, not a reason for polish to stop). Note the change in the final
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
  re-run along the way, any review comments that came in, and the reminder
  that the PR is still a draft. Turn the PR monitor off before ending.

## Limits

Stop and ping instead of continuing if any of these hit:

- the same job fails for an unrelated reason after 2 reruns;
- 3 fix pushes for CI failures without reaching green;
- `--force-with-lease` fails (someone else pushed): do not retry;
- the local build or tests fail in a way the fix does not explain.

Each ping in these cases says what was tried and where the branch stands.
