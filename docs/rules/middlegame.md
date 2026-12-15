# Middlegame

One of your lines played on for you to a middlegame, then yours to play.
Code: `Middlegame.swift`, and `MiddlegameSession` and `RunModel` in the
Game target.
Tests: the `docs/rules/middlegame.md` suite in
`Tests/SpecTests/Rules/MiddlegameRules.swift`; rules 11 to 13 by flow tests in
`Tests/FlowTests/ModeFlowTests.swift`.

1. **Nothing to set up.** Home's Middlegame button starts a run at once.
   Every run plays the same way: the opponent steers toward one of your
   lines in Home's selection and plays at your strength, with no clock.
   Moments and missions are always on.
2. **The line** is the one the draw picked (see [opponent](opponent.md)),
   to its end. A draw that finds no line of yours plays nothing out, even
   when your Playbook has all but the opening's last move.
3. **The handoff** plays your line as it stands, then book moves for both
   sides, then the engine at your level once the book runs out.
4. **Every move played for you stays near your line's eval:** within 100
   centipawns of the engine's score where your line ended.
   - A book move in that band is picked by how often it is played.
   - With no book move in the band, an engine move in it is played instead.
   - With nothing in the band, the move closest to it is played.
   - The engine's moves are scored as deep as that eval, so the two compare like with like.
5. **The handoff stops on your turn** once the middlegame has started and
   the book has nothing more, or at an endgame. Ply 60 is the hard limit.
6. **The middlegame has started** when both sides are developed, or once each
   side has played 15 moves. Developed means at most one knight or bishop still on its
   starting square, and the king castled, moved or without castling rights.
7. **A gap line hands over at the gap,** right after the reply you have no
   answer to, whether your Playbook keeps that reply or not.
8. **After the handoff, nothing is prep.** Your prep is never asked, even if
   the game transposes back into your Playbook. The book phase is over
   before it starts. The opponent plays the book, then the engine, never
   your lines. The first mission is set from the eval at the handoff.
9. **Middlegame's moves survived are kept apart** from Play's run record.
10. **The plan comes from the handoff's pawn structure.** Nothing shows
    it at the handoff: your clock starts as the replay ends, and the Plan
    button shows it, as at any other position. Test:
    `middlegameHandsOverAfterYourLine` in `Tests/FlowTests/ModeFlowTests.swift`.
11. **The run is dealt as in Play** ([play screen](play-screen.md) rule 2).
    Its card shows the position the handoff's replay starts from, the
    starting position, and grows into the board. The replay follows. While the first handoff is built, the screen waits with
    Cancel.
12. **A finished run stays on its board with the deck under it,** as in
    Play ([play screen](play-screen.md) rule 6). There is no end screen.
    Flicking a card up draws the next line. Its handoff is
    built while the card is dealt, and the screen waits if the handoff
    isn't ready when the card lands. With no line to draw, or a handoff
    that can't be built, the mode goes back Home with a toast saying why,
    as when the first run can't start.
13. **A blunder doesn't end the game.** Swipe the deck down to keep
    playing, as in Play. Middlegame's record was counted at the blunder,
    and nothing after it scores. The app bar says "Blunder on move N" in
    place of the opening's name.
