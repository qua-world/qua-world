# SPDX-FileCopyrightText: 2026 Alex Brandt
#
# SPDX-License-Identifier: MIT

# Print the haskell-cabal packages renovate.json names in an automerge rule,
# separated by spaces.

[.packageRules[]?
 | select(.automerge == true
          and ((.matchManagers // []) | index("haskell-cabal")))
 | .matchDepNames[]?]
| unique | join(" ")
