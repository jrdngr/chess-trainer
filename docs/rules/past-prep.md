# Misses, blunders and the book after your prep

How a run judges your moves and when it ends. Code: `RunController.swift`,
`Run.swift`, `judgeByEval` (`OpeningRun.swift`), `Punishment.swift` and
`Endgame.swift`.
Tests: the `docs/rules/past-prep.md` suite in
`Tests/SpecTests/Rules/PastPrepRules.swift`.

1. **A prepared move is graded, and gets a ✓ colored by its speed.** The card is reviewed
   by speed (see [scheduling](scheduling.md)).
2. **A miss never ends a run.** A move other than your prep's, if it isn't
   a blunder, fails the card, logs the miss, shows the prepared move as a
   green arrow, and the game goes on.
3. **A run ends at a blunder, or when the game is over.** In Play you can
   keep playing past a blunder, scoring nothing (see
   [play screen](play-screen.md) rule 6). Past or off your
   prep, a move is a blunder when it gives away more than the blunder line
   and the engine's line after it shows why: it leaves you a pawn or more
   behind the engine's best line by your third move after it, and your own
   line hasn't won that back by your fifth (or where either line ends, if
   sooner), whatever the best line would lose later; or the line mates you
   within 4 moves. Material is counted
   after each move with the trade on that move's square finished: each
   side takes back only while that gains. So not taking back counts, and a
   line cut off mid-trade counts the trade done. The line is 70
   centipawns, plus 0.25 for each centipawn you lead by past +1, judged at
   depth 14. A costly move the line shows no reason for stands, with its
   score; so does one the engine gives no line for, even when it is
   searched again to full depth because the first search came back cut
   short. The engine's line, up to the move that leaves you behind and on
   through the trade counted on that move's square, is kept to show on the
   board. Where your move itself leaves material hanging, the line shown
   is that trade on your move's square, even if the engine's line plays a
   quiet move first. Where your own line never falls below the material
   you had, your move lost nothing and only missed a gain: the line shown
   is the engine's best line from before your move, up to the move that
   wins the material and on through its trade. Checkmate and draws end the run too,
   and a position on the board for the third time (the same pieces, side to
   move, castling rights and en passant capture) is a draw like any other,
   held draws paying (see [pawns](pawns.md) rule 10). The X ends it at any
   point.
4. **The book phase.** Once your prep runs out without a miss, the run is in
   the book phase for as long as the position is in the book. A completed
   prep stays complete: a later position your Playbook has a move for,
   reached by transposing back into it, asks nothing, so no card moves and
   nothing there is a miss.
5. **A book move** is played in at least 5% of strong players' games there
   and gives away 40 centipawns or less. It gets a quiet ✓ in the book's color
   and never moves a card.
6. **Any other move ends the book phase,** and costs nothing for it. So
   does a position the book has nothing for.
7. **Moments only count past your prep.** A miss at a prepared position
   is judged against the best move, never the second best.
8. **Endgame rules** start once the game has reached at most 8 points of
   material (knight or bishop 1, rook 2, queen 4) and stay on after. A move
   then fails only when the result it keeps is worse than before and it also
   gives away more than 70 centipawns. Scores are held within ±600
   centipawns for this, and +300 or better counts as a win. Where a
   tablebase knows the exact results, any worse result fails.
9. **A missed mate in a won ending doesn't end the run.** It says "Missed
   mate", and the board shows the move.
10. **An endgame given away is kept** for Endgames to replay (see
    [endgames](endgames.md)).
11. **A blunder says why.** Its title is the first reason that fits, in
    this order:
    - "Mate in N": the line mates you; your king glows red.
    - "Hangs a knight" ("Hangs the queen"): the line is the trade on the
      square its first move takes on, and that trade wins; a red arrow for
      the capture.
    - "Fork": a piece of theirs lands where it attacks two of yours worth
      attacking (the king, a piece worth more than it, or one undefended),
      and later in the line takes one of them; the three squares in red,
      red arrows to its move and from it to each target.
    - "Pin": the line takes a piece of yours that a slider of theirs pins to
      something worth more behind it (or the king), and the pin is why: the
      slider takes it, or it was pinned there already when you last moved;
      a thin red arrow from the slider to the piece behind, the pinned
      square in red.
    - "Skewer": a slider of theirs takes a piece of yours from behind one
      worth more (or the king) that just stepped off its line; the same
      arrow, the front piece's square in red.
    - "Discovered attack": a piece of theirs moves off a line and uncovers a
      slider's attack on a piece of yours, and later the slider takes it,
      or, after a discovered check, the piece that moved takes something;
      a red arrow for the move, a thin red arrow from the slider to its
      target.
    - "Loses a knight", "Loses the queen", "Loses two pawns", "Loses the
      exchange", else "Loses material": what the line takes, your own
      move's capture counted and like pieces traded off; your move's squares
      in red and a red arrow for the first reply.
    - Where your move only missed a gain: "Free knight missed" when one
      capture wins it outright, else "Could win a pawn" (and the same
      names). A green arrow for the first move.
    A tactic is named only when the line's own capture matches it. With no
    line (an endgame blunder judged by its result) the title stays
    "Blunder". Tests: `blunderReasonsNameWhatTheLineShows`,
    `materialIsNamedOnlyWhenItIsOnePieceTwoPawnsOrTheExchange`.
