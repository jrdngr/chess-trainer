# Milestones

Goals reached once and kept, shown on Home's Milestones card and in its
sheet. Each one is also a Game Center achievement (rule 11). Code:
`Milestones.swift`, the counts in `RunController.swift`, and `RunModel.swift`
in the Game target, which counts each finished game. Tests: the
`docs/rules/milestones.md` suite in `Tests/SpecTests/Rules/MilestonesRules.swift`.

1. **The list**, in order: Punishment, First Mate, Consistency, Extended
   Punishment, Momentous, Escape Artist, Comeback, Smothered, Bot Basher,
   Brilliant Bot Basher, Deep Run, Deeper Run, Marathon, Streak (7, 30, 60,
   90, 100, 180 and 365 days), Games (100, 1,000 and 10,000), All Green,
   Collector (5 and 10 openings, then all of them), Green Light, Perfect
   Form, Level Up, Growing (50, 100 and 250 moves) and Deep Book.
   Milestones pay no pawns.
2. **Earned stays earned.** A milestone is kept once its count reaches its
   target, checked as each game ends; a count that drops later, like an
   opening's form, doesn't take it back.
3. **Each Play and Middlegame game counts once,** when it ends. A game
   ended again after a takeback isn't counted again. Endgames rounds don't
   count.
4. **Punishment and Extended Punishment** count blunders punished (see
   [pawns](pawns.md) rule 3); **Momentous** counts moments found.
5. **Mates.** First Mate is a mate you give. **Comeback** is a mate you
   give after your score was −3 or worse at any point in the game.
   **Smothered** is a mate where every square next to the mated king holds
   one of its own pieces. **Bot Basher** and **Brilliant Bot Basher** are a
   mate against an opponent rated 1600 or more, and 2000 or more.
   **Escape Artist** is a held draw (see [pawns](pawns.md) rule 10).
6. **Consistency** is 10 games in a row with your prep completed. A game
   whose prep you missed starts the count again; one that ended before
   the prep ran out, or asked none, leaves it as it is.
7. **Deep Run, Deeper Run and Marathon** count your moves past your prep in
   one game: 30, 50 and 100. Unlike distance markers they have no cap and
   go on under endgame rules. A piece sent straight back where it came from
   doesn't count.
8. **Streak** reads the longest run of days in a row with a round, and
   **Games** the rounds played in every mode.
9. **Playbook milestones.** All Green: every opening you have that is on
   is green at once (see [growth](growth.md)). Collector: openings you own,
   both sides. Green Light: any opening green. Perfect Form: an opening's
   last 10 answers all scoring 1 (see [form](form.md) rule 1). Level Up: a
   growth level has opened. Growing: your own moves in your Playbooks, both
   sides. Deep Book: a line 15 moves deep.
10. **Older saves** start the counts at zero, except mates: each checkmate
    you gave in the game history counts toward First Mate and, where it
    was one, Smothered.
11. **Game Center.** Each milestone is the achievement under its id with
    underscores for hyphens (`deep_run`), as App Store Connect allows. While
    a player is signed in, every milestone further along than Game Center
    last heard is reported as each game ends, in whole percents: 100 once
    earned, never more than 99 before. One at 0 isn't reported. Signing in
    reports them all again, earned ones included, so milestones from before
    Game Center reach it too. Code: `Achievements.swift`, and
    `reportAchievements` in `AppStore.swift`.
12. **Groups.** Each milestone belongs to one of ten groups, which picks
    its badge icon and its Game Center image: Tactics (Punishment, Extended
    Punishment, Momentous), Checkmates (First Mate, Smothered), Fightbacks
    (Comeback, Escape Artist), Bot Basher (both), Runs (Deep Run, Deeper
    Run, Marathon), Streak, Games, Collector, Form (Consistency, Green
    Light, Perfect Form, All Green) and Playbook (Level Up, Growing, Deep
    Book). An earned badge shows its icon in color; one not yet earned
    shows it as a gray outline.
