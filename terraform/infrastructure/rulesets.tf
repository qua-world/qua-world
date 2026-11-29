# SPDX-FileCopyrightText: 2026 Alex Brandt
#
# SPDX-License-Identifier: MIT

# Rulesets, because classic branch protection has no bypass actors. A bypass
# applies to a whole ruleset, so each ruleset holds one policy and a bypass
# skips only that policy.

locals {
  # A literal ref, because ~DEFAULT_BRANCH would move develop's rules to
  # whichever branch became the default.
  develop_refs = ["refs/heads/${local.develop_branch}"]

  # Changes on a release branch ship when the branch merges into master, so the
  # branch carries master's protections.
  release_refs   = ["refs/heads/${local.master_branch}", "refs/heads/release/**"]
  protected_refs = concat(local.develop_refs, local.release_refs)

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
    for_each = [local.admin_actor]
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

  # Mode "pull_request" lets Renovate merge its pull requests past review
  # without letting it push to develop. The checks rulesets still gate them.
  dynamic "bypass_actors" {
    for_each = [
      local.admin_actor,
      merge(local.renovate_actor, { bypass_mode = "pull_request" }),
    ]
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
  # A missing check blocks every merge, the admin's included, so path-gated
  # jobs stay out. Dependency scans stay out too: a new advisory fails them on
  # code the pull request didn't change.
  required_checks = [
    # The aggregator stands in for matrix legs, whose names change with the
    # versions they test. It must list every job it stands in for under
    # needs: and run on pushes to develop.
    "Check CI results",
    "Plan the infrastructure layer",
  ]
}

# No bypass actors: a merge that bypasses any ruleset skips every rule its
# merger can bypass, so merges past review would skip these checks too.
resource "github_repository_ruleset" "checks" {
  for_each = {
    develop = {
      refs     = local.develop_refs
      contexts = local.required_checks
    }
    release = {
      refs = local.release_refs
      contexts = concat(
        # Rulesets on GitHub Free cannot restrict a pull request's source
        # branch, so this job fails a pull request into master from anything
        # but release/* or hotfix/*.
        ["Check Git flow source branch"],
        local.required_checks,
      )
    }
  }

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
      # A check that passed stays green when its target moves, so only an
      # up-to-date branch shows the plan its merge would apply. As a cost,
      # Renovate rebases whenever develop moves, and each rebase can restart
      # its minimumReleaseAge wait.
      strict_required_status_checks_policy = true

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

  # Renovate pushes to its branches directly, so it needs mode "always" there.
  dynamic "bypass_actors" {
    for_each = [
      local.admin_actor,
      merge(local.renovate_actor, { bypass_mode = "always" }),
    ]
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
    for_each = [local.admin_actor]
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
