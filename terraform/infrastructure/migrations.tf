# SPDX-FileCopyrightText: 2026 Alex Brandt
#
# SPDX-License-Identifier: MIT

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
  id = "${local.github_repository_name}:${local.master_branch}:${local.develop_branch}"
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
