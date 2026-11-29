# SPDX-FileCopyrightText: 2026 Alex Brandt
#
# SPDX-License-Identifier: MIT

# Import blocks are no-ops once their resource is in state, so they stay.
import {
  to = github_repository_dependabot_security_updates.qua_world
  id = local.github_repository_name
}

# Declared so Terraform reverts a change made in the UI.
resource "github_repository_dependabot_security_updates" "qua_world" {
  repository = github_repository.qua_world.name
  enabled    = true
}

import {
  to = github_workflow_repository_permissions.qua_world
  id = local.github_repository_name
}

# Applies only to jobs without a permissions: block.
resource "github_workflow_repository_permissions" "qua_world" {
  repository                       = github_repository.qua_world.name
  default_workflow_permissions     = "read"
  can_approve_pull_request_reviews = false
}

import {
  to = github_actions_repository_permissions.qua_world
  id = local.github_repository_name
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
