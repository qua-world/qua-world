<!--
SPDX-FileCopyrightText: 2026 Alex Brandt

SPDX-License-Identifier: MIT
-->

# 7. Adopt the shared repository access policy

## Status

Proposed

## Context

The operator, `@alunduil`, is admin of the organization and the repository and
its sole code owner. The operator's repositories share one merge policy,
[alunduil-infrastructure's ADR 0008](https://github.com/alunduil/alunduil-infrastructure/blob/main/docs/adr/0008-gate-every-merge-on-code-owner-review.md):

- A code owner approves the last push before a merge.
- The admin and Renovate bypass that review.
- Required checks bind everyone.
- GitHub's automatic merging stays off.

[alunduil-infrastructure's ADR 0009](https://github.com/alunduil/alunduil-infrastructure/blob/main/docs/adr/0009-hold-only-the-updates-checks-cannot-cover.md)
decides which Renovate pull requests merge without that review and which wait
for the operator.

qua-world differs from ADR 0008 in two ways: who has access, and which branches
the review covers.

Six members besides the operator belong to the organization: `@albmin`,
`@matt-kempster`, `@moiseev`, `@neoproxy`, `@TKFOO84`, and `@velveteer`. They
have read access, the organization's base permission. They contribute from
forks. The organization has no teams.

## Decision

qua-world follows ADR 0009 unchanged, and ADR 0008 with these differences:

- CODEOWNERS names `@alunduil`, not a team. Nobody else can merge, so a team
  would hold one person.
- Code-owner review guards `develop`, `master`, and `release/**`. Changes on a
  release branch ship when the branch merges into `master`, so the branch
  carries `master`'s protections.
- A pull request into `master` must also pass the
  `Check Git flow source branch` job, which fails unless the pull request comes
  from `release/*` or `hotfix/*`. Rulesets on GitHub Free can't restrict a
  pull request's source branch, so the check runs in CI.

## Consequences

- A member's pull request waits for a code owner's approval. Anyone with write
  access can then merge it. Today the operator is the only code owner and the
  only one with write access.
- The weekly job from #162 opens a release pull request into `master`, then
  merges `master` back into `develop`. Neither merge happens on its own once CI
  passes. Each merge needs a code owner's approval, or a bypass for the release
  job. ADR 0008 leaves that choice open as
  [edge case #797](https://github.com/alunduil/alunduil-infrastructure/issues/1431#issuecomment-7243980772).
