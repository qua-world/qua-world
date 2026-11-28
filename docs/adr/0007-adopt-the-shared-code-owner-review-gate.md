<!--
SPDX-FileCopyrightText: 2026 Alex Brandt

SPDX-License-Identifier: MIT
-->

# 7. Adopt the shared code-owner review gate

## Status

Proposed

## Context

`@alunduil` is admin of the organization and the repository, and the
repository's sole code owner. This record calls them the operator.

The operator's repositories share one merge policy,
[alunduil-infrastructure's record 8](https://github.com/alunduil/alunduil-infrastructure/issues/1431).
A code owner approves the last push before a merge. The admin and Renovate
bypass that review, required checks bind everyone, and GitHub's automatic
merging stays off. qua-world differs in two ways: who holds access, and the
branches Git flow keeps.

Besides the operator, the organization has six members: `@albmin`,
`@matt-kempster`, `@moiseev`, `@neoproxy`, `@TKFOO84`, and `@velveteer`. They
hold read, the organization's base permission. The organization has no teams.

## Decision

qua-world follows record 8, with these differences:

- CODEOWNERS names `@alunduil`, not a team. Nobody else can merge, so a team
  would hold one person.
- The other members keep read access and contribute from forks.
- Code-owner review guards `develop`, `master`, and `release/**`. Changes on a
  release branch ship when the branch merges into `master`, so the branch
  carries `master`'s protections.
- A pull request into `master` must also pass `Check Git flow source branch`,
  which fails anything but `release/*` or `hotfix/*`. Rulesets on GitHub Free
  can't restrict a pull request's source branch, so a job does it.

## Consequences

- Every member's pull request waits for the operator, who alone approves and
  merges it.
- The weekly release pull request from #162 can't merge itself once CI
  passes, and neither can the merge of `master` back into `develop`. The
  release job needs the operator's merge or a bypass of its own. Record 8
  leaves that choice open
  ([edge case #797](https://github.com/alunduil/alunduil-infrastructure/issues/1431#issuecomment-7243980772)),
  and so does this record.
