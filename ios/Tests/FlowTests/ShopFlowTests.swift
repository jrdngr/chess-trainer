import ChessCore
import Game
import Model
import Testing

/// A new player starts on White Drill with Any Opening and every feature locked; pawns buy
/// them in the Pawn Shop, each opening the choice it stands for.
@MainActor @Test func aNewPlayerBuysFeaturesInTheShop() async throws {
  try await headless(everything: false) { app in
    onboard(app)
    #expect(app.state.settings.selection == Selection(color: .w, opening: ANY_OPENING))
    #expect(app.state.settings.start == .drill)
    #expect(app.report().contains("Locked: Side picker"))
    #expect(throws: HeadlessApp.Failure.self) { try app.select(side: .b) }
    #expect(throws: HeadlessApp.Failure.self) { try app.openEndgames() }
    #expect(throws: HeadlessApp.Failure.self) { try app.buy("sidePicker") }

    app.store.update { $0.pawns = 150 }
    #expect(throws: HeadlessApp.Failure.self) { try app.buy("freeform") }
    try app.buy("sidePicker")
    #expect(app.state.pawns == 100)
    #expect(app.state.settings.selection.color == .either, "the side picker starts on Either")
    #expect(app.store.justUnlocked == .sidePicker, "Home shows it off next")
    try app.select(side: .b)
    #expect(app.state.settings.selection.color == .b)
    try app.select(side: .either)
    #expect(app.state.settings.selection.color == .either)

    try app.buy("openingPicker")
    #expect(app.state.pawns == 0)
    #expect(app.shopReport().contains("Freeform: 2000, 2000 short"))
    #expect(throws: HeadlessApp.Failure.self) { try app.buy("boards") }
  }
}

/// The Playbook tree: Home names the Next opening, and openings you don't have are for sale on
/// a rising ladder.
@MainActor @Test func buyingAnOpeningOnTheTree() async throws {
  try await headless { app in
    onboard(app)
    let next = try #require(app.nextUp)
    #expect(app.report().contains("Next: \(next.name)"))
    func all(_ list: [MapNode]) -> [MapNode] { list.flatMap { [$0] + all($0.children) } }
    let london = try #require(all(app.map(.w)).first { $0.family == "london" })
    #expect(london.state == .forSale(price: 500))
    #expect(throws: HeadlessApp.Failure.self) { try app.buyFamily(london) }
    app.store.update { $0.pawns = 5_000 }
    try app.buyFamily(london)
    #expect(app.state.pawns == 4_500)
    #expect(all(app.map(.w)).contains { $0.family == "london" && $0.owned })
    let english = try #require(all(app.map(.w)).first { $0.family == "english" })
    #expect(english.state == .forSale(price: 1_000), "the next one costs 1,000")
    #expect(all(app.map(.b)).contains { $0.family == "najdorf" && $0.forSale })
  }
}

/// An opponent personality: bought in the Shop it becomes the opponent, Home's picker offers
/// Default and the ones you own, and Play's runs go on as before.
@MainActor @Test func buyingAndPickingAnOpponent() async throws {
  try await headless(everything: false) { app in
    onboard(app)
    #expect(!app.report().contains("Opponent:"), "no picker before one is yours")
    app.store.update { $0.pawns = 5_000 }
    try app.buy("personalityPawnPusher")
    #expect(app.state.pawns == 0)
    #expect(app.state.takesYouHome(.personalityPawnPusher) && app.store.justUnlocked == .personalityPawnPusher)
    #expect(app.report().contains("Tip: Pick who you play against."))
    #expect(app.report().contains("Opponent: Pawn Pusher"))
    #expect(throws: HeadlessApp.Failure.self) { try app.select(personality: .aggressive) }
    try app.select(personality: .standard)
    #expect(app.report().contains("Opponent: Default"))
    try app.select(personality: .pawnPusher)
    await app.openPlay()
    let run = try #require(app.run)
    #expect(run.live && run.myTurn)
    let before = run.run.played.count
    try await app.move(try #require(run.prepNow.first))
    #expect(app.run?.run.played.count == before + 2, "the opponent answers")
  }
}

/// Styles: bought in the Shop each goes into use, a tap picks one of yours, and Random draws
/// another for each run.
@MainActor @Test func buyingAndPickingStyles() async throws {
  try await headless(everything: false) { app in
    onboard(app)
    #expect(app.shopReport().contains("Boards (in use: Slate):"))
    #expect(throws: HeadlessApp.Failure.self) { try app.buy("board.marble") }
    #expect(throws: HeadlessApp.Failure.self) { try app.pick(style: RANDOM_STYLE, for: .board) }
    app.store.update { $0.pawns = 3_000 }
    try app.buy("board.marble")
    #expect(app.state.pawns == 1_000 && app.state.style(.board).name == "Marble")
    #expect(app.shopReport().contains("Boards (in use: Marble):"))
    try app.buy("board.ink")
    #expect(app.state.pawns == 0 && app.state.style(.board).name == "Ink")
    #expect(throws: HeadlessApp.Failure.self) { try app.pick(style: "board.oak", for: .board) }
    try app.pick(style: RANDOM_STYLE, for: .board)
    #expect(app.shopReport().contains(", Random):"))
    var drawn: [String] = []
    for _ in 0..<3 {
      await app.openPlay()
      #expect(app.run != nil)
      drawn.append(app.state.style(.board).id)
      await app.home()
    }
    #expect(zip(drawn, drawn.dropFirst()).allSatisfy { $0 != $1 }, "each run draws another of yours")
  }
}
