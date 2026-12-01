# Saves from older versions

What happens to a save written by an older version. Code: `SaveVersion.swift` (Model), `AppStore.swift` (Game). Tests: the
`docs/rules/saves.md` suite in `Tests/SpecTests/Rules/SavesRules.swift`;
rule 3 in `Tests/FlowTests/SaveFlowTests.swift`.

1. **Every save has a version.** A new save starts at the current one (7).
   A save written before versions existed counts as 0.
2. **An older save is wiped.** A save from before the current version loads
   as a fresh start: Welcome, no Playbook, no pawns. Nothing in it is
   brought up to date, and the fresh save replaces it on the next save.
3. **One profile becomes the save.** Older versions could keep several
   profiles. The one the player was on becomes the save; if that wasn't the
   main one, the main save is kept beside it as
   `playbook-before-profiles-<time>.json`. Other profiles' files stay where
   they were, unread.
