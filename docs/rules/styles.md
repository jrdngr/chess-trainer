# Styles

How boards, pieces and the deck look, each bought with pawns and picked in
the Pawn Shop. Code: `Styles.swift`, and `PieceArt.swift` for the piece
sets. Tests: the `docs/rules/styles.md` suite in
`Tests/SpecTests/Rules/StylesRules.swift`.

1. **Four kinds, one free style each.** Boards: Slate is free; Felt, Ink,
   Diagram, Rosewood and Graphite are 1,000 each; the textured Oak, Marble,
   Linen, Wash and Bluestone are 2,000 each. Pieces: Classic is free;
   Tournament, Blok, Pebble, Arc and Facet are 1,000 each; the weird
   Countertop, Tidepool, Snackbar, Haunt and Encore are 2,000 each. Card
   backs: Blue is free; Lattice, Ivory, Baize, Gilt, Claret and Slate are
   1,000 each. Card icons: the knight is free; bishop, rook, king, queen,
   pawn and None are 1,000 each. Pawns only: Playbook Pro includes none of
   them.
2. **The Shop.** A Styles heading under the Opponents row holds a tile per
   kind, each showing the same style whatever is yours: the Oak board, a
   Tournament knight, the Lattice back and the rook icon. A tile opens its
   kind's page: Random first, then the plain styles, then the dearer ones
   under Textured or Weird. A piece set's tile shows Black's king and
   White's knight, and its Buy sheet shows all six pieces of each color.
   A style of yours shows a check and is picked by a tap; one not yours
   shows its price and opens its Buy sheet. Buying
   takes the price off your pawns and puts the style in use. The style in
   use is outlined.
3. **Random** draws one of your styles of that kind for every run: each
   Play, Middlegame or Endgames run, and when the app opens. With two or
   more of yours it never draws the one it drew last. With only the free
   one it can't be picked.
4. **The card back sets the icon's color** and the rim on a card's face in
   the deck. Backs and icons are picked apart, so every icon goes on every
   back; None leaves the back plain.
5. **A style no longer yours** goes back to its kind's free one, and Random
   with fewer than two of yours goes back to the free one too.
