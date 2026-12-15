# The Pawn Shop

What pawns buy, and what stays locked until they do. Code: `Unlocks.swift`,
and `HeadlessApp.buy` in the Game target. Tests: the `docs/rules/shop.md`
suite in `Tests/SpecTests/Rules/ShopRules.swift`.

1. **The features**, each with its price and what it needs first: side
   picker 50; opening picker 100, after the side picker; Freeform 2,000,
   after the opening picker; the Pawns lens 100, then the Pieces lens 200,
   the Kings lens 200 and the Eval lens 300, each after the one before;
   Plan 1,000; Middlegame 5,000, after Freeform; Endgames 5,000,
   with Basic mates and From your games. Each lens has upgrades, bought
   after it: Pawn structure 500 and Endgame pawns 500 for Pawns, Square
   control 500 and Endgame pieces 500 for Pieces, Endgame kings 500 for
   Kings, Eval history 500 for Eval. All of them come to 16,950. King
   and pawn (2,500) and Rook endings (2,500) are Endgames families bought
   on their own, branching off Endgames on the tree. The opponent
   personalities are in their own row (see [personalities](personalities.md)),
   and the styles under them (see [styles](styles.md)).
   Each item's sheet says in a sentence what it does.
2. **Buying** takes the price off your pawns. An item is for sale only
   when every item it needs is yours and you have its price, and it is
   bought once.
3. **Home holds to what you own.** Without the side picker you play
   White. Without the opening picker you play Any Opening. Without
   Freeform you play Drill. The side picker offers White, Black and Either, and starts on Either
   when bought. Home shows a
   feature's control only once it is yours: the side picker, the Freeform
   switch, the opening picker, Middlegame and Endgames. Buying one of those,
   or your first personality, takes you to Home to see it; any other
   purchase keeps you in the Shop.
4. **Each lens shows once it is yours,** in Play, on the end screen and in
   Endgames, drawing only the parts that are yours. A lens's first part:
   Pawns tags weak and passed pawns, marks holes and arrows the best
   breaks; Pieces rings each piece by how active it is and badges each
   side's least active; Kings grades each king and shows its shield, its
   zone's attackers and the open lines to it; Eval shows the bar. Its
   upgrades add: Pawn structure, the structure's name; Square control,
   who holds each square; Eval history, the run's chart and the last move's
   cost. In an endgame a lens keeps its first part until its endgame
   upgrade is yours: Endgame pawns adds each passer's kind and its square,
   Endgame pieces judges rooks, bad bishops and kings, Endgame kings shows
   key squares, the opposition and cut-off lines. The key under the board
   lists only what the lens draws. Analysis has every lens and every part.
5. **Cash buys one thing.** The unlock ($9.99) makes every feature in the
   tree and both endgame families yours, and doubles every pawn earned
   (see [pawns](pawns.md) rule 11); not openings, personalities or styles. It
   comes back from the App Store. Until it is bought (even
   with every item bought with pawns, as 2x pawns comes only with it),
   Playbook Pro is a line at the top of the Shop with its price key.
   Tapping the line opens a short card over the Shop, which does not move:
   what it gives by group (Run customization, Lenses, Freeform, Middlegame,
   and Endgame modes, 2x pawns) and "All Pro features", which opens
   Settings with the full card popped up. Settings starts with Pro's title row and price key,
   with "Details" under the name and "Restore purchases" under the card.
   "Details" pops up the
   full card: every item it gives with its Shop description, by group, with
   its price key. Once bought, Settings keeps the card and the full card, with a
   green check and "Owned" in place of the price key and nothing under the card,
   except in an Xcode build (by its install and by StoreKit's environment),
   where "Request a refund" sits under it and opens Apple's refund sheet; an
   approved refund takes Pro off as any refund does. TestFlight builds don't
   show it, as Apple's refund sheet can't connect there.
   "Restore purchases" is always under the tree. For its owner a small raised "2x" in the accent
   follows every pawn balance: Home, the Shop, the Playbook and the
   counter in games. Each App Store
   transaction is credited once;
   an unlock seen again still grants items added to the tree since. The
   unlock starts the side picker on Either, as buying it does, unless the
   log shows Pro credited before (on any device), when the side stays as it
   is. A refunded unlock takes back the features only it gave; features
   bought with pawns stay, also when another device's Pro gave them too. In an App Store build, Pro the App Store doesn't list as owned is
   taken off the save on each launch, as a refund is; only a finished check
   takes it off. A transaction is finished with the App
   Store only once its credit is saved, so one that wasn't comes back.
   Code: `Purchases.swift`, and `CashStore` in the app.
