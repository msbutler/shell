---
name: revise-commit-message
description: Review a commit's message against its diff and rewrite it to state the high-level intent of the change. Use when asked to review, revise, polish, or rewrite a commit message, or before finalizing a commit message for a PR.
---

# Revise commit message

Rewrite a commit message so a reviewer learns why the commit exists and what
it changes at a high level, without being walked through the diff.

## Steps

1. Pick the commit: the one the user named, otherwise `HEAD`. Read both the
   message and the change: `git show --stat --patch <commit>`.
2. Work out the intent from the diff: what was wrong or missing before, and
   what the commit does about it. If the diff does not reveal the motivation,
   ask rather than invent one.
3. Rewrite the message in the shape below.
4. Show the old and new messages. Apply the new one only once the user
   approves: `git commit --amend` for `HEAD`, a reword rebase for an older
   commit. If the commit is already pushed, say so before rewriting it.

**Unattended mode.** When invoked by `/polish-pr`, or when the user said to
apply without asking, skip the approval in step 4: apply the rewrite, and
include the old and new messages in the final report instead. If the
motivation cannot be worked out from the diff, leave that message unchanged
and say so in the report rather than asking.

## Shape

Write for a reviewer who is familiar with the system: they should be able to
read the message quickly and understand what the PR is trying to do and why.

```
<area>: <what the commit does, imperative, short>

Previously, <how things worked, and why that was deficient>.

This patch <what changes, at the level of behavior and design>.

<trailers>
```

- First paragraph: the prior behavior and its deficiency, in one or two
  sentences, at the level someone running or using the system would notice (a
  leaked record that blocks GC, a failing job, a missing feature). Explain the
  mechanism only if the fix makes no sense without it. Otherwise it belongs in
  a code comment, where it stays next to the code.
- Second paragraph: what the patch does to address it, described as behavior
  or design. One paragraph is usually enough.
- A commit with no prior deficiency (a pure addition, a mechanical rename) can
  skip "Previously" and just state what it does and why.

## PR description

For a multi-commit PR, the PR description is the concatenation of the PR's
commit messages, in commit order, and nothing else: no separate summary, test
plan, or checklist. Each commit contributes its full message (subject, body,
trailers), and the PR title summarizes the PR as a whole.

For a single-commit PR, the title is the commit subject and the description
is the commit body, trailers included.

When a commit message in an open PR is revised, update the PR description to
match (`gh pr edit --body-file`), so the two never drift.

## What to leave out

- Low-level detail the diff already shows: lists of functions renamed, files
  touched, fields added, or a step-by-step account of the code.
- The history of how the change was developed: review rounds, abandoned
  approaches, "also fixed a typo".
- Filler and hedging. Keep the body to what a reader needs to judge the
  change.
- A body over roughly 10 lines, not counting trailers. If it is longer, check
  whether it explains mechanism a code comment already covers.

Keep a low-level detail only when it is surprising or a reader would otherwise
misread the change, such as a subtle invariant or a deliberate non-obvious
tradeoff.

## What to preserve

- The repo's subject-line convention (in CockroachDB, `pkg: summary`,
  lowercase, no trailing period) and line wrapping (72 columns for the body).
- Every trailer and tagged line exactly as written: `Epic:`, `Release note:`,
  `Fixes:`/`Informs:`, `Co-authored-by:`, and similar. Correct a release note
  only if it is now inaccurate, and point that out.
- Facts. Do not add claims about performance, testing, or impact that neither
  the old message nor the diff supports.
