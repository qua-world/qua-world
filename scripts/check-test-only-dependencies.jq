# SPDX-FileCopyrightText: 2026 Alex Brandt
#
# SPDX-License-Identifier: MIT

# Print the packages whose haskell-cabal majors renovate.json automerges,
# separated by spaces.

[.packageRules[]?
 | select(.automerge == true
          and ((.matchManagers // []) | index("haskell-cabal"))
          and (.matchUpdateTypes // [] | index("major")))
 | .matchDepNames[]?]
| unique | join(" ")
