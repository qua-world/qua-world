# SPDX-FileCopyrightText: 2026 Alex Brandt
#
# SPDX-License-Identifier: MIT

locals {
  develop_branch = "develop"
  master_branch  = "master"

  # A squashed release shares no ancestry with develop, so the next release
  # re-presents its changes as conflicts.
  merge_methods = ["merge"]
}

# Import blocks are no-ops once their resource is in state, so they stay.
import {
  to = github_repository.qua_world
  id = local.github_repository_name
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

import {
  to = github_branch_default.qua_world
  id = local.github_repository_name
}

resource "github_branch_default" "qua_world" {
  repository = github_repository.qua_world.name
  branch     = local.develop_branch
}

# The third field sets source_branch, which otherwise imports as "main" and
# forces a replacement.
import {
  to = github_branch.master
  id = "${local.github_repository_name}:${local.master_branch}:${local.develop_branch}"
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
    # Only plan-time values here: the data source is unknown for a new
    # repository, and interpolating it fails the plan.
    error_message = "Repository ${local.github_repository_name}: the live default branch differs from '${local.develop_branch}'. Use GitHub's Rename branch feature (Settings → Branches → Rename) before applying — Terraform won't rename the branch on its own, and only the UI rename preserves PR refs and forks."
  }
}
