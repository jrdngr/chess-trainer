# Openings for sale

What pawns buy on the Playbook tree: a curated list of openings. Code:
`Families.swift` (the list is `OPENING_LIST`), and the openings for sale in
`PlaybookMap.swift`. Tests: the `docs/rules/families.md` suite in
`Tests/SpecTests/Rules/FamiliesRules.swift`.

1. **The list is curated.** Each opening is named the way a player talks
   about the choice they made: the Italian, the London, the Najdorf, the
   Slav. An opening is everything from its named position on; the moves
   leading to it are fixed. A system played against several answers (the
   London, the Open Sicilian) starts at each of them. No opening sits
   inside another on the same side. As White: Italian, Ruy Lopez, Scotch,
   Vienna, King's Gambit, Open Sicilian, Alapin, Smith-Morra, Advance
   French, Advance Caro-Kann, Queen's Gambit, London, Catalan, English,
   King's Indian Attack. As Black against 1.e4: 1...e5, Najdorf, Dragon,
   Accelerated Dragon, French, Caro-Kann, Scandinavian, Pirc. Against 1.d4:
   Queen's Gambit Declined, Slav, Queen's Gambit Accepted, King's Indian,
   Grünfeld, Nimzo-Indian, Queen's Indian, Dutch.
2. **You have an opening** when a line of your Playbook is in it. You drill
   only the openings you have: Drill steers the opponent into them, and
   growth stays inside them (see [growth](growth.md)).
3. **The rest are for sale on the tree,** under the nearest opening of
   yours on their way, or else under their first move, which then shows as
   the way to them.
4. **Prices rise.** The first opening bought on a side costs 500, and
   each one after that costs 500 more, with no top. White and Black climb their
   own ladders.
5. **Buying adds the opening's lines:** from each of its starts, the most
   played reply and your most played answer in turn (as Black the calmest
   of the top three answers), for one fill of your moves, ending with the
   named opening or where no reply is common enough. The tree then opens
   at the opening bought, among the openings under it.
6. **Your openings are yours for good,** bought or picked when choosing.
   Delete can't take an opening's named position or the moves to it, and
   the price ladder never steps down.
7. **Choosing openings.** Welcome offers "Recommend some openings" (the
   Italian, 1...e5 and the Queen's Gambit Declined) or "Choose my
   openings": the tree in a choosing mode, with no prices, and three slots
   filled in order: a White opening, then a Black one against 1.e4, then
   one against 1.d4. The tree shows only the slot being filled (White's
   tree, or Black's branch under 1.e4 or 1.d4) and the slot bar highlights
   it. A pick moves on to the next empty slot; a filled slot can be opened
   again to change its pick.
   The picks go in free with their lines (rule 5) and don't raise a price.
   There are no other ways in: after this, new openings come only from the
   tree. Code: `Choosing.swift`.
8. **Turning an opening off.** An opening you have can be turned off from
   the menu on its page, and back on there or with Enable on the tree. An
   opening that's off sits out every automatic pick: Drill and Freeform on
   a selection it isn't inside (Any Opening, a side, a first move), the
   Next opening and its growth, and its moves coming due. Picked itself,
   it plays as usual without turning on. Its moves, cards and form stay.
   The last opening on in its slot (White, Black against 1.e4, Black
   against 1.d4) offers no way to turn it off. On the tree it carries an
   Off tag.
9. **First moves in the opening picker.** The picker's First move tiles
   (1.e4, 1.d4, 1.c4, 1.Nf3) show only the first moves an opening you have
   and haven't turned off starts with, on the picked side, or either side
   on Either. As Black, that is the first move you face. With none, the
   section is hidden.
