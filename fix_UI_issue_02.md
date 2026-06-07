You are working on the R DAP/debugger UX across these local projects:

  - rarr Rust repo: /home/iz/Dropbox/projects/rust/rarr/rarr
  - nvim-dap-r repo: /home/iz/Dropbox/projects/nvim-plugins/nvim-dap-r
  - external interactive workbench: /home/iz/Dropbox/projects/nvim-plugins/testing-nvim-dap-r

  Goal: objectively investigate and fix a DAP variable display issue where expandable R list variables show duplicated child previews on the parent
  row in nvim-dap-ui.

  Observed UI issue:

  When stopped in the package fixture and selecting the outer stack frame
  outer_analysis(21), the Locals pane shows a row like:

  prepared list = List of 3  $ original : num 21  $ prepared_value : num 22  $ label : chr "package-case-21"

  Expanding prepared then shows the same children below:

  original numeric = 21
  prepared_value numeric = 22
  label character = "package-case-21"

  The desired UI is:

  prepared list = List of 3

  with detailed fields shown only after expansion.

  Important context:

  - payload / prepared frame-selection behavior was recently fixed in rarr.
  - scopes(frameId) now returns frame-scoped variable references.
  - child variable expansion should keep the selected frame context.
  - Do not regress that behavior.

  Relevant files:

  - /home/iz/Dropbox/projects/rust/rarr/rarr/crates/rarr-terminal/src/dap.rs
      - inspect variable formatting around snapshot_locals
      - inspect child expansion around snapshot_variable_children
      - inspect variables_to_json
      - inspect tests near existing variable/scope tests
  - /home/iz/Dropbox/projects/nvim-plugins/nvim-dap-r/tests/smoke_nvim_dap_r_package.lua
      - package smoke test proving frame-scoped locals
  - /home/iz/Dropbox/projects/nvim-plugins/testing-nvim-dap-r/README.md
      - manual UI workbench procedure and expected behavior
  - fixture sources:
      - /home/iz/Dropbox/projects/nvim-plugins/testing-nvim-dap-r/03-r-pkg/R/helper.R
      - /home/iz/Dropbox/projects/nvim-plugins/testing-nvim-dap-r/03-r-pkg/R/exported.R

  Approach:

  Inspect the evidence objectively before choosing a solution. Do not assume the user’s preferred fix is automatically correct. Compare whether the
  cleanest fix belongs in:

  - rarr DAP variable value formatting
  - rarr DAP variable type formatting
  - nvim-dap-ui configuration
  - nvim-dap-r adapter behavior

  Prefer the smallest clean fix that matches DAP conventions and keeps structured values expandable.

  Expected implementation result:

  - expandable structured values, especially lists, should have short parent-row values such as List of 3
  - child details should remain available through variablesReference
  - atomic values should still show useful inline values
  - promises should still display safely without forcing unexpectedly
  - selected stack-frame context must remain correct for locals and child expansion

  Verification:

  Run from /home/iz/Dropbox/projects/rust/rarr/rarr:

  cargo test
  rustfmt --edition 2024 --check crates/rarr-terminal/src/dap.rs

  Run from /home/iz/Dropbox/projects/nvim-plugins/nvim-dap-r:

  luac -p tests/smoke_nvim_dap_r_package.lua

  If available, run the existing nvim-dap-r smoke scripts, especially the package smoke test.

  Run from /home/iz/Dropbox/projects/nvim-plugins/testing-nvim-dap-r/03-r-pkg:

  Rscript --vanilla -e 'testthat::test_local(".")'

  Also update or add automated coverage proving that the parent prepared variable in the outer frame does not include duplicated child field previews
  in its value, while expansion still returns original, prepared_value, and label.

  Deliverable:

  Implement the fix, update tests as needed, and summarize:

  - root cause
  - chosen fix and why
  - files changed
  - verification commands and results