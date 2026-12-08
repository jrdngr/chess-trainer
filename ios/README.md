# Chess Playbook for iOS

## Layout

`App/` is the SwiftUI app; `project.yml` generates its Xcode project with
XcodeGen. `Resources/book.json` is the opening book it ships. The logic is one
Swift package, `ChessPlaybook`:

| Target | What |
| --- | --- |
| `Shared` | Number formatting, string ordering, a stable sort and an insertion-ordered map, matched to the golden cases' JavaScript origin |
| `ChessCore` | Board, legal moves, SAN, FEN |
| `Book` | The 2200+ book, decoded from `book.json`, and reading it: names, families |
| `Model` | The opening tree and regions, the Playbook tree and its openings, the prepared floor, SRS cards, form and pawns, the selection, the picker catalogue and its browse lists; Play, Run, Middlegame and Endgames as pure controllers; missions, lenses and structures; import; save migrations |
| `Fathom` | Syzygy tablebase probing (vendored C) |
| `Caissa` | The Caissa engine and its net (vendored C++) |
| `Engine` | Caissa behind the app's engine interface, the judge, tablebases, book scores and the Pawns lens's best breaks; the human-like levels are in `Model/Play.swift` and `Model/Strength.swift` |
| `Game` | The app without its screens: the store and its saves, Play's rounds (`PlaySession`, `RunModel`), Middlegame and Endgames, all on injected time, engines and storage (`GameServices`). `HeadlessApp` drives it from code; `ScriptedEngine` is a fast, fixed engine for it |
| `PlaybookCLI` | `playbook`, the app on the command line |

## Tests

```bash
cd ios && swift test
```

- `ChessCoreTests`: perft counts on the standard positions.
- `EngineTests`: Caissa, the judge and plan checks. `ENGINE_BENCH=1` adds the judge and level benchmarks.
- `FlowTests`: user flows played start to finish on `HeadlessApp`: onboarding and the first game's tips, the Pawn Shop, Drill and Freeform rounds, misses and blunders, growing, Endgames, Middlegame, saves and profiles.
- `SpecTests`: the model against the golden cases in `Tests/SpecTests/Golden/`
  (`cases/functions/*.json`, `cases/scenarios/*.json`, `constants.json`).
  They were recorded from the web prototype and are now plain fixtures: when a
  behavior change is intended, edit the affected cases with it.
  `SpecTests/Rules/` holds one suite per file in `docs/rules/`.

`PickerData.swift` and `StructureTemplates.swift` hold
data that the constants tests compare with `Golden/constants.json`.

## Playing without the screens

The views in `App/` only draw and forward taps; everything a tap sets off
runs in `Game`, which builds on Linux. `HeadlessApp` plays it from code:

```swift
try await HeadlessApp.run(book: bookURL, seed: 1) { app in
  try await app.chooseOpenings([["e4"], ["e4", "c5"], ["d4", "Nf6"]])
  try await app.move("Nf3")
  print(app.report())
}
```

Every action settles before it returns: the opponent has replied, and the
popups and callouts that came and went are in `app.signals`. Time is a
`VirtualClock` that only moves while the game waits, and `run` pins `Env`'s
clock and chance, so a seed replays the same game. Engines default to
`ScriptedEngine`; pass `engine: { makeEngine() }` for Caissa.

The same thing on the command line, with Caissa:

```bash
cd ios && swift run playbook            # --engine scripted, --seed N, --save DIR
```

It reads one command per line (`help` lists them) and prints the screen as
text after each, so an agent can play a whole game through stdin.

`swift run playbook measure` has a bot play runs instead and prints each
run's pawn events and moves as one JSON line, for working out earning rates:

```bash
swift run -c release playbook measure --strategy full --rating 1200 --runs 100 --out runs.jsonl
```

Strategies are `full` (Play runs to their end), `prepOnly` (the prep, then
the X), `middlegame` and `endgames`. Counts, not rates, are recorded, so pawn
values and time per move can change afterwards without playing again.

## Notes

- Sorts use `jsSorted`, which is stable; ties are broken by original order throughout the model.
- Name orderings use `JS.localeCompare` (`en_US`).
- Day keys (`dayKey`) are local calendar days.
- `Env.now` and `Env.random` are the injected clock and chance; the seeded
  generator is `mulberry32`.
- Not built yet: the famous games the explorer pins to positions (`topGames`).

## App icon

`App/Assets.xcassets/AppIcon.appiconset/AppIcon.png` is a single 1024px
opaque PNG; iOS masks the corners and scales it down. Its source is
`Design/app-icon.svg` (a fan of three indigo playing cards on a dark indigo
field, the front card upright with a pale pawn). Re-render the PNG from the SVG after editing it.

## Builds and versions

- Xcode Cloud builds every push to `main`. After a plain build, `ci_scripts/ci_post_xcodebuild.sh` runs `swift test`; archives for TestFlight skip it. `ci_scripts/ci_post_clone.sh` installs XcodeGen and generates the project, since `ChessPlaybook.xcodeproj` is not checked in.
- The marketing version is `MARKETING_VERSION` in `project.yml`. To bump it, edit it there and regenerate.
- To test Playbook Pro without the App Store sandbox, run the `ChessPlaybookApp StoreKit` scheme: purchases come from `Support/Playbook.storekit`, and Debug > StoreKit > Manage Transactions buys, refunds or deletes them. "Request a refund" under Settings' owned Pro card works there too. TestFlight can't test refunds.
- Xcode Cloud sets the build number on every archive. Local builds stay at `1`. They are only for installing on a device, never for uploading.
