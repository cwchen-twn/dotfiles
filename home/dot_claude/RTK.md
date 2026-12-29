# rtk (token-saving CLI proxy)

Write the `rtk` prefix yourself for the commands it compacts: `rtk git ...`, `rtk gh ...`, `rtk grep ...`,
`rtk ls ...`, `rtk find ...`, `rtk make ...`, `rtk curl ...`, `rtk docker ...`. No hook adds it: a rewritten call loses
auto mode's review (#476), so a forgotten prefix only costs tokens.

- Read files with the Read tool, not `rtk read`, which drops lines from structured files.
- rtk caps long output (grep at 200 matches, git status at 15 files). When you need all of it: `rtk proxy <cmd>`.
- `rtk gain` shows the savings.
