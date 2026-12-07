# Moments and missions

What a run asks of you past the opening. Code: `Run.swift` (moments)
and `Missions.swift`. Tests: the `docs/rules/scoring.md` suite in
`Tests/SpecTests/Rules/ScoringRules.swift`; rule 2's judging in
`JudgeTests` (`Tests/EngineTests`). What they pay is in
[pawns](pawns.md).

1. **A moment** is a position where your best move leaves you at +1 or
   better and at least 150 centipawns ahead of the second best, or mates
   when the second best doesn't. You find it by giving away 50 centipawns
   or less. A found moment pays 6 pawns. A missed one breaks the streak of
   moments found in a row. While a moment is in front of you, a strip in
   the lenses' place says "Find the best move", with the pawns it pays.
   A moment missed before the engine's look at the position came back,
   so before the strip and rim showed, is neither counted as missed nor
   breaks the streak; its arrow and callout still show.
2. **A missed moment is a missed chance, not a blunder.** Your move is
   judged against the second-best move: the second best itself, or a move
   within the blunder line of it, keeps the game going. The reason a costly
   one needs (past-prep rule 3) is looked for against the second best's
   line too, not the tactic you missed. A pink arrow shows the move you
   missed, and a callout says what it had, both until your next move: a
   mate ("Missed mate in 2"), else what the engine's line from it wins,
   worded as for a missed gain in past-prep rule 11 ("Free knight
   missed", "Could win the exchange"), else "Missed a strong move". A mate
   missed in an ending shows the same way, as "Missed mate".
3. **The first mission** is set where your prep runs out, from the eval:
   - at +2 or better with pieces on both sides, Convert it: trade a piece within 6 moves without dropping under +1;
   - at +1 or better, Keep your edge: stay at +1 or better for 10 moves;
   - at −1 or worse, Dig in: get back to −0.5 within 15 moves;
   - otherwise, Take the lead: reach +1 within 15 moves.
4. **Missions follow each other.** Three judged moves after one is settled,
   done or failed, the next is set from the eval then. A mission done pays
   6 pawns.
