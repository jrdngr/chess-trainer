# Sync

How the save follows the player across devices. Code:
`SyncOps.swift`, `SyncLog.swift` (Model), `Sync.swift` (Game). Tests: rules 1 to 6
in the `docs/rules/sync.md` suite in `Tests/SpecTests/Rules/SyncRules.swift`;
rules 5 (the notice) and 6 to 11 on a device in `Tests/FlowTests/SyncFlowTests.swift`.

1. **Every save is an event.** A save's change from the one before is kept as an
   event on this device and never edited after. Replaying it on the save before
   gives the save after. A replayed save is read as the save is on launch, and
   stamped with this version.
2. **Counts add up.** Pawns, games played, answers, runs and milestone counts on two
   devices are added together. A best keeps the higher one.
3. **Collections merge.** What each device adds to unlocks, tips seen, the
   Playbook's lines, games, reviews and other logs is kept. Logs go in time order
   and keep their newest entries up to their cap. A list of the last few (form
   answers, run lengths, Endgames results) takes each device's new entries on
   its end in time order, even one that left the list looking as it was. A side has one Playbook and a
   move shows once: a side's Playbook started on two devices is the same one,
   and a move both added under the same move becomes one, the one added first,
   holding both devices' replies.
4. **Anything else takes the later change.** A setting changed on two devices
   ends up as the one changed last. A card takes its latest review.
5. **The earlier spend wins.** Events replay in time order. A purchase is undone
   whole when it would take the pawns below zero, buys something already
   bought (an opening counts once its lines are in the Playbook), or pays less for an opening than its side's price by then (another
   opening on that side came first): its unlocks go and its pawns come back. The device that made it shows "Unlocks returned" once, kept across launches until dismissed: "Your {device}
   spent these pawns first. Returning {total} pawns.", then each item and its
   price. `{device}` is the other device's model, or "other iPhone" when both are
   the same model.
6. **One start.** Every device builds on one start: the latest a player chose,
   else the earliest with progress, else the earliest. A device's first start is
   its save when sync first opened it. Only events made on the winning start
   count: what a device did on a start that lost is left out, so a new device
   can't add its own Welcome picks or pawns on top of another device's save.
   The App Store unlock isn't progress and is never left out: it comes with
   the player's Apple ID.
7. **A device that has played asks once.** When this device is on its own start,
   has progress there (even if the start was fresh), and another device's start
   wins with progress of its own, the player picks: keep this device's progress (it
   becomes a chosen start every device follows) or take iCloud's (this device's
   save is kept beside it as `playbook-before-sync-<time>.json`). When the
   winning start has no progress, with its events, this device's save becomes
   the chosen start without asking.
8. **A reset reaches every device.** Starting the save over makes a chosen,
   fresh start.
9. **One save.** A device syncs its one save. Records an older version made
   for its other profiles are passed over. When a device's save moves in from
   one of those profiles (saves rule 3), sync starts over there: the save is a
   new start, and everything in iCloud is read again.
10. **Playbook Pro stays with its device.** Pro comes from the App Store on
    each device. Sync never brings it to a device that doesn't have it, and
    never takes it from one that does. Pawns earned with it still add up.
    Until the App Store's first check of a launch has finished, Pro another
    device's events bring in stays; it goes then if the check doesn't find it.
11. **Store and test builds sync apart.** App Store builds sync in the
    `AppStore` zone; test builds (TestFlight, Xcode) in `Playbook`, the zone
    every build used before. A save that moves to another zone starts sync
    over there: the save is a new start, and nothing it took in from the old
    zone goes up. Records from the other zone are passed over.

iCloud keeps every start and event as its own record in
CloudKit's private database, written once and never changed
(`App/Store/CloudSync.swift`). A record is named by its device's id and
count, and a count never comes again on a device, even after a reset or a
sync that starts over. The id stays out of the device's backups, so a
device restored from one gets an id of its own.
