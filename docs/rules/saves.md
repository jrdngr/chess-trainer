# Saves from older versions

What happens to a save written by an older version, or by a test build. Code: `SaveVersion.swift` (Model), `AppStore.swift` and `SaveSpace.swift` (Game), `BuildSpace.swift` in the app. Tests: the
`docs/rules/saves.md` suite in `Tests/SpecTests/Rules/SavesRules.swift`;
rule 3 in `Tests/FlowTests/SaveFlowTests.swift`; rule 4 in `Tests/FlowTests/SyncFlowTests.swift`.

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
4. **Test builds keep their own save.** TestFlight, Xcode and simulator
   builds buy Pro free from a test store, so they keep every file in
   `TestBuild/` inside the app's folder. The first test build on a device
   starts it as a copy of what the app's folder holds; the original stays
   for the App Store build, and neither touches the other's after that.
