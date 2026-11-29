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

# Delete these once an apply has recorded the new addresses in state.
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
