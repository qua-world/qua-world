# SPDX-FileCopyrightText: 2026 Alex Brandt
#
# SPDX-License-Identifier: MIT

locals {
  develop_branch = "develop"
  master_branch  = "master"

  # A literal ref, because ~DEFAULT_BRANCH would move develop's rules to
  # whichever branch became the default.
  develop_refs = ["refs/heads/${local.develop_branch}"]

  # A squashed release shares no ancestry with develop, so the next release
  # re-presents its changes as conflicts.
  merge_methods = ["merge"]

  # Changes on a release branch ship when the branch merges into master, so the
  # branch carries master's protections.
  release_refs   = ["refs/heads/${local.master_branch}", "refs/heads/release/**"]
  protected_refs = concat(local.develop_refs, local.release_refs)
}

# Public because the org is on GitHub Free, where a private repository cannot
# have rulesets. Dependabot alerts come from the org's enforced code security
# configuration, which the provider cannot override per repository.
resource "github_repository" "qua_world" {
  name        = local.github_repository_name
  description = "GUI Client and Client Interfaces for qua.world"
  topics      = ["client", "game", "haskell", "mmo"]

  visibility             = "public"
  has_issues             = true
  has_projects           = false
  has_wiki               = false
  has_discussions        = false
  allow_merge_commit     = contains(local.merge_methods, "merge")
  allow_squash_merge     = contains(local.merge_methods, "squash")
  allow_rebase_merge     = false
  allow_update_branch    = true
  merge_commit_title     = "MERGE_MESSAGE"
  merge_commit_message   = "PR_TITLE"
  delete_branch_on_merge = true
  archive_on_destroy     = true

  # GitHub auto-merge doesn't apply Renovate's ruleset bypass, so Renovate
  # merges its pull requests through its own merge call.
  allow_auto_merge = false
}

resource "github_branch_default" "qua_world" {
  repository = github_repository.qua_world.name
  branch     = local.develop_branch
}

resource "github_branch" "master" {
  repository    = github_repository.qua_world.name
  branch        = local.master_branch
  source_branch = local.develop_branch

  depends_on = [github_branch_default.qua_world]
}

check "default_branch_rename" {
  data "github_repository" "current" {
    name = local.github_repository_name
  }

  assert {
    condition = data.github_repository.current.default_branch == local.develop_branch
    # error_message must reference only plan-time-known values: a newly
    # created repo's data source resolves unknown, and interpolating the live
    # default branch here would fail plan with "Invalid template interpolation
    # value".
    error_message = "Repository ${local.github_repository_name}: the live default branch differs from '${local.develop_branch}'. Use GitHub's Rename branch feature (Settings → Branches → Rename) before applying — Terraform won't rename the branch on its own, and only the UI rename preserves PR refs and forks."
  }
}

# Rulesets, because classic branch protection has no bypass actors. A bypass
# applies to a whole ruleset, so each ruleset holds one policy and a bypass
# skips only that policy.

locals {
  # Mode "always" lets the admin push directly, not only merge.
  admin_actor = {
    actor_id    = 5 # built-in repository "admin" role
    actor_type  = "RepositoryRole"
    bypass_mode = "always"
  }

  renovate_actor = {
    actor_id   = 2740 # GET /apps/renovate
    actor_type = "Integration"
  }

  admin_bypass = [local.admin_actor]

  # Mode "pull_request" lets Renovate merge its pull requests without letting
  # it push to develop, so it merges them without review once the required
  # status checks pass.
  merge_bypass = [
    local.admin_actor,
    merge(local.renovate_actor, { bypass_mode = "pull_request" }),
  ]

  # Renovate pushes to its branches directly, so it needs mode "always" there.
  renovate_branch_bypass = [
    local.admin_actor,
    merge(local.renovate_actor, { bypass_mode = "always" }),
  ]
}

resource "github_repository_ruleset" "default" {
  name        = "default"
  repository  = github_repository.qua_world.name
  target      = "branch"
  enforcement = "active"

  depends_on = [github_branch_default.qua_world]

  conditions {
    ref_name {
      include = local.protected_refs
      exclude = []
    }
  }

  dynamic "bypass_actors" {
    for_each = local.admin_bypass
    content {
      actor_id    = bypass_actors.value.actor_id
      actor_type  = bypass_actors.value.actor_type
      bypass_mode = bypass_actors.value.bypass_mode
    }
  }

  # No required_signatures: GitHub signs the merges it makes, so the rule
  # would only block unsigned direct pushes.
  rules {
    deletion         = true
    non_fast_forward = true
  }
}

# The admin bypasses because a solo maintainer can't satisfy a required review.
resource "github_repository_ruleset" "review" {
  name        = "review"
  repository  = github_repository.qua_world.name
  target      = "branch"
  enforcement = "active"

  depends_on = [github_branch_default.qua_world]

  conditions {
    ref_name {
      include = local.protected_refs
      exclude = []
    }
  }

  dynamic "bypass_actors" {
    for_each = local.merge_bypass
    content {
      actor_id    = bypass_actors.value.actor_id
      actor_type  = bypass_actors.value.actor_type
      bypass_mode = bypass_actors.value.bypass_mode
    }
  }

  rules {
    # Code owner review applies even with a review count of 0. It gates only
    # pull requests that change a path assigned in .github/CODEOWNERS.
    pull_request {
      allowed_merge_methods             = local.merge_methods
      required_approving_review_count   = 0
      require_code_owner_review         = true
      require_last_push_approval        = true
      required_review_thread_resolution = true
    }
  }
}

data "github_app" "actions" {
  slug = "github-actions"
}

locals {
  # The repository must run a job by this name, because rulesets on
  # GitHub Free cannot restrict a pull request's source branch. It fails a
  # pull request into master from anything but release/* or hotfix/*.
  git_flow_source_check = "Check Git flow source branch"

  # GitHub Actions check-run names, each unique on a pull request. A missing
  # check blocks every merge, the admin's included, so leave out path-gated
  # jobs. A check must fail only on what the pull request changes, so leave
  # out dependency scans: they fail on newly disclosed advisories.
  required_checks = [
    # The aggregator stands in for matrix legs, whose names change with the
    # versions they test. It must list every job it stands in for under
    # needs: and run on pushes to develop.
    "Check CI results",
    "Plan the infrastructure layer",
  ]

  # Requiring up-to-date branches makes Renovate rebase whenever the target
  # moves. Each rebase can pull a newer release and restart its
  # minimumReleaseAge wait, so the pull request may never merge. Renovate
  # never targets release refs, so they avoid the loop.
  checks_refs = {
    develop = {
      refs     = local.develop_refs
      contexts = local.required_checks
      # A check that passed stays green when develop moves, so only an
      # up-to-date branch shows the plan its merge would apply.
      strict = true
    }
    release = {
      refs     = local.release_refs
      contexts = concat([local.git_flow_source_check], local.required_checks)
      strict   = true
    }
  }
}

# No bypass actors: a merge that bypasses any ruleset skips every rule its
# merger can bypass, so merges past review would skip these checks too.
resource "github_repository_ruleset" "checks" {
  for_each = local.checks_refs

  name        = "checks-${each.key}"
  repository  = github_repository.qua_world.name
  target      = "branch"
  enforcement = "active"

  # Creating master from develop fails once the release checks exist:
  # develop's commits never carry the Git flow source check.
  depends_on = [github_branch_default.qua_world, github_branch.master]

  conditions {
    ref_name {
      include = each.value.refs
      exclude = []
    }
  }

  rules {
    required_status_checks {
      strict_required_status_checks_policy = each.value.strict

      dynamic "required_check" {
        for_each = each.value.contexts
        content {
          context = required_check.value
          # Stops another app from satisfying the check by reporting under
          # the same name.
          integration_id = data.github_app.actions.id
        }
      }
    }
  }
}

# Without this, anyone who can push to a Renovate branch could add commits to a
# pull request Renovate then merges past review.
resource "github_repository_ruleset" "renovate" {
  name        = "renovate"
  repository  = github_repository.qua_world.name
  target      = "branch"
  enforcement = "active"

  conditions {
    ref_name {
      include = ["refs/heads/renovate/**"]
      exclude = []
    }
  }

  dynamic "bypass_actors" {
    for_each = local.renovate_branch_bypass
    content {
      actor_id    = bypass_actors.value.actor_id
      actor_type  = bypass_actors.value.actor_type
      bypass_mode = bypass_actors.value.bypass_mode
    }
  }

  rules {
    update = true
  }
}

# A tag push can publish to a registry that can't recall an upload, so a moved
# tag leaves the registry and the repository silently disagreeing. The admin
# bypass keeps a botched tag fixable.
resource "github_repository_ruleset" "immutable_tags" {
  name        = "immutable-tags"
  repository  = github_repository.qua_world.name
  target      = "tag"
  enforcement = "active"

  conditions {
    ref_name {
      include = ["~ALL"]
      exclude = []
    }
  }

  dynamic "bypass_actors" {
    for_each = local.admin_bypass
    content {
      actor_id    = bypass_actors.value.actor_id
      actor_type  = bypass_actors.value.actor_type
      bypass_mode = bypass_actors.value.bypass_mode
    }
  }

  # No non_fast_forward: update already blocks force pushes.
  rules {
    deletion = true
    update   = true
  }
}

# Declared so a change in the UI drifts back.
resource "github_repository_dependabot_security_updates" "qua_world" {
  repository = github_repository.qua_world.name
  enabled    = true
}

# Applies only to jobs without a permissions: block.
resource "github_workflow_repository_permissions" "qua_world" {
  repository                       = github_repository.qua_world.name
  default_workflow_permissions     = "read"
  can_approve_pull_request_reviews = false
}

# Declared because destroying it resets the repository to allow every action,
# whatever the org allowlist says. GitHub rejects "all" under an org that
# selects actions, so the repository repeats the org's allowlist.
resource "github_actions_repository_permissions" "qua_world" {
  repository      = github_repository.qua_world.name
  allowed_actions = "selected"

  allowed_actions_config {
    github_owned_allowed = true
    verified_allowed     = true
    patterns_allowed     = github_actions_organization_permissions.org.allowed_actions_config[0].patterns_allowed
  }
}

# Import blocks are no-ops once their resource is in state, so they stay.
import {
  to = github_repository.qua_world
  id = local.github_repository_name
}

import {
  to = github_branch_default.qua_world
  id = local.github_repository_name
}

# The third field sets source_branch, which otherwise imports as "main" and
# forces a replacement.
import {
  to = github_branch.master
  id = "${local.github_repository_name}:master:develop"
}

import {
  to = github_repository_dependabot_security_updates.qua_world
  id = local.github_repository_name
}

import {
  to = github_workflow_repository_permissions.qua_world
  id = local.github_repository_name
}

import {
  to = github_actions_repository_permissions.qua_world
  id = local.github_repository_name
}

moved {
  from = module.qua_world.github_repository.this
  to   = github_repository.qua_world
}

moved {
  from = module.qua_world.github_branch_default.this
  to   = github_branch_default.qua_world
}

moved {
  from = module.qua_world.github_branch.long_lived["master"]
  to   = github_branch.master
}

moved {
  from = module.qua_world.github_repository_ruleset.default
  to   = github_repository_ruleset.default
}

moved {
  from = module.qua_world.github_repository_ruleset.review
  to   = github_repository_ruleset.review
}

moved {
  from = module.qua_world.github_repository_ruleset.checks
  to   = github_repository_ruleset.checks
}

moved {
  from = module.qua_world.github_repository_ruleset.renovate[0]
  to   = github_repository_ruleset.renovate
}

moved {
  from = module.qua_world.github_repository_ruleset.immutable_tags
  to   = github_repository_ruleset.immutable_tags
}

moved {
  from = module.qua_world.github_repository_dependabot_security_updates.this
  to   = github_repository_dependabot_security_updates.qua_world
}

moved {
  from = module.qua_world.github_workflow_repository_permissions.this
  to   = github_workflow_repository_permissions.qua_world
}

moved {
  from = module.qua_world.github_actions_repository_permissions.this
  to   = github_actions_repository_permissions.qua_world
}
