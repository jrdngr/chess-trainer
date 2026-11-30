# Opponent personalities

Who the opponent plays like, in Play and Middlegame. Code: `Personality.swift`
(Model), `beginRun` and `bookReply` (book replies), `chooseMove` (`Play.swift`)
and `RunModel.opponent` (past the book). Tests: the
`docs/rules/personalities.md` suite in
`Tests/SpecTests/Rules/PersonalitiesRules.swift`.

1. **Three personalities are sold, 5,000 pawns each, in any order:**
   Aggressive, Defensive and Pawn Pusher. None needs anything first. They
   sit in the Pawn Shop's Opponents row, directly under the feature tree.
   Playbook Pro doesn't include them. Buying one makes it
   your opponent.
2. **Home's opponent button shows once one is yours,** beside the opening
   picker, with the chosen personality's icon. Its sheet, "Opponent",
   lists Default first, then the personalities you own. Buying the first
   one takes you to Home, where the button grows in and its tip says "Pick
   who you play against."; later ones keep you in the Shop. Without the one
   chosen, you play Default. The choice holds in Play (Drill and Freeform)
   and Middlegame. Endgames don't use it.
3. **Each personality has its kind of move.** Aggressive: a check, a piece
   (not the king) moving to within two squares of your king and closer
   than it was, a pawn push on or next to your king's file into its own
   fourth rank or past it, or a capture within two squares of your king.
   Defensive: castling, a piece moving back toward its own side without
   capturing or checking, or a one-square pawn step to its own third rank.
   Pawn Pusher: a pawn push without capturing on the a, b, g or h file, or
   into its own fifth rank or past it. Default has none.
4. **In the book, its kind weighs twice as much.** A book reply of its kind
   weighs 2 times as much as before, among the replies the opponent can
   play there. A drawn line weighs 1 plus the share of the opponent's moves
   still ahead on it that are of its kind, so up to 2 times as much. Lines
   that need work still weigh what they did, times that.
5. **Past the book, its kind weighs five times as much.** Among the
   engine's moves inside the level's window (see [opponent](opponent.md)
   rule 8), a move of its kind weighs 5 times as much. It still never plays
   a move outside the window, so its mistakes are the ones its shallow
   search makes, and they lean its way.
