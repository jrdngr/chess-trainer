// The milestone badges' icons, one per group, keyed "ms-<group>". Earned badges draw them filled,
// each part in its color role; unearned ones draw every part in the foreground as an outline.

extension Icon {
  static let milestoneSpecs: [String: IconSpec] = [
    "ms-tactics": IconSpec(strokeWidth: 2, parts: [
      IconPart(.path("M3 6.5H12V11H10.5L11 18H12.5V20.5H2.5V18H4L4.5 11H3Z"), fill: .whenFilled, stroke: .current, opacity: (1, 1), role: .ivory),
      IconPart(.path("M5.75 6.5v2M9.25 6.5v2"), fill: .none, stroke: .current, opacity: (1, 0), role: .ivory),
      IconPart(.path("M5.75 5.5v3M9.25 5.5v3"), fill: .none, stroke: .cutWhenFilled, opacity: (0, 1)),
      IconPart(.path("M19.5 2 14 9.5h4L15.5 16 21.5 8h-4z"), fill: .whenFilled, stroke: .current, opacity: (1, 1), role: .gold)]),
    "ms-checkmates": IconSpec(strokeWidth: 2, parts: [
      IconPart(.path("M8.62 13.53C8.99 11.31 10.47 10.2 11.21 8.35L9.73 9.09L7.51 9.09C6.77 9.09 6.4 8.35 6.77 7.61L10.47 2.8L10.47 1.32L11.95 2.06C14.91 3.17 16.02 5.76 15.65 9.09C15.43 10.94 14.91 12.42 14.91 13.53Z"), fill: .whenFilled, stroke: .current, opacity: (1, 1), role: .gold),
      IconPart(.circle(12.02, 4.5, 0.75), fill: .cutWhenFilled, stroke: .none, opacity: (0, 1)),
      IconPart(.path("M13.4 17.08L13.4 20.93L12.03 20.1L8.45 20.65L8.45 21.75L6.8 21.75L6.8 16.25L8.45 16.25L8.45 17.35L12.03 17.9Z"), fill: .whenFilled, stroke: .current, opacity: (1, 1), role: .ivory),
      IconPart(.path("M16.43 19L14.5 19M15.46 18.04L15.46 19.96"), fill: .none, stroke: .current, opacity: (1, 1), role: .ivory)]),
    "ms-fightbacks": IconSpec(strokeWidth: 2, parts: [
      IconPart(.path("M5.5 9.5 10 16.5 16.1 9.5z"), fill: .whenFilled, stroke: .none, opacity: (0, 0.3), role: .red),
      IconPart(.path("M8 9.5h1M12.5 9.5h1M19 9.5h1.5"), fill: .none, stroke: .current, opacity: (0.5, 0.6)),
      IconPart(.path("M2.5 9.5h3l4.5 7"), fill: .none, stroke: .current, opacity: (1, 1), role: .red),
      IconPart(.path("M10 16.5 20.5 4.5M15.5 4.5h5v5"), fill: .none, stroke: .current, opacity: (1, 1), role: .green),
      IconPart(.path("M18.75 12v3M17.25 13.5h3"), fill: .none, stroke: .current, opacity: (1, 1)),
      IconPart(.path("M16.5 21.5h4.5l-1-4.5h-2.5z"), fill: .current, stroke: .current, opacity: (1, 1))]),
    "ms-bot-basher": IconSpec(strokeWidth: 2, parts: [
      IconPart(.path("M8.5 8.5V5.5"), fill: .none, stroke: .current, opacity: (1, 1)),
      IconPart(.circle(8.5, 4, 1.4), fill: .current, stroke: .none, opacity: (1, 1), role: .red),
      IconPart(.rect(2, 8.5, 12.5, 10.5, 3), fill: .whenFilled, stroke: .current, opacity: (1, 1)),
      IconPart(.path("M5 11.75l2 2m0-2-2 2M9.5 11.75l2 2m0-2-2 2M6 16.5h4.5"), fill: .none, stroke: .cutWhenFilled, opacity: (1, 1)),
      IconPart(.path("M19.25 9.5v3.5M17.5 11.25h3.5"), fill: .none, stroke: .current, opacity: (1, 1), role: .gold),
      IconPart(.path("M17.33 14.9L21.18 14.9L20.35 16.27L20.9 19.85L22 19.85L22 21.5L16.5 21.5L16.5 19.85L17.6 19.85L18.15 16.27Z"), fill: .current, stroke: .none, opacity: (1, 1), role: .gold)]),
    "ms-runs": IconSpec(strokeWidth: 2, parts: [
      IconPart(.path("M2.5 20.5 9.5 9l3.5 5.5 2.5-3.5 6 9.5z"), fill: .whenFilled, stroke: .current, opacity: (1, 1)),
      IconPart(.path("M7.6 12.1 9.5 9l1.9 3.1-1.9 1.4z"), fill: .current, stroke: .current, opacity: (0, 1), role: .ivory),
      IconPart(.path("M9.5 9V2.5"), fill: .none, stroke: .current, opacity: (1, 1), role: .gold),
      IconPart(.path("M9.5 2.5h5.5l-1.5 2 1.5 2H9.5z"), fill: .whenFilled, stroke: .current, opacity: (1, 1), role: .gold)]),
    "ms-streak": IconSpec(strokeWidth: 2, parts: [
      IconPart(.path("M9 18H5.5A2.5 2.5 0 0 1 3 15.5V7.5A2.5 2.5 0 0 1 5.5 5H13.5A2.5 2.5 0 0 1 16 7.5V8.5"), fill: .whenFilled, stroke: .current, opacity: (1, 1), role: .ivory),
      IconPart(.path("M7 2.5v2.5M12 2.5v2.5"), fill: .none, stroke: .current, opacity: (1, 1), role: .ivory),
      IconPart(.circle(6.5, 10, 1.1), fill: .cutWhenFilled, stroke: .none, opacity: (0, 1)),
      IconPart(.circle(10, 10, 1.1), fill: .cutWhenFilled, stroke: .none, opacity: (0, 1)),
      IconPart(.circle(6.5, 13.75, 1.1), fill: .cutWhenFilled, stroke: .none, opacity: (0, 1)),
      IconPart(.path("M15.2 21.8C12.08 21.8 10 19.72 10 16.84C10 14.12 11.92 12.52 12.88 10.2C13.2 11.72 13.92 12.6 14.8 13.08C15.04 10.6 16.16 8.68 17.92 7.4C17.6 9.72 18.64 11.24 19.52 12.68C20.32 13.96 20.8 15.16 20.8 16.84C20.8 19.72 18.32 21.8 15.2 21.8Z"), fill: .whenFilled, stroke: .cutWhenFilled, opacity: (1, 1))]),
    "ms-games": IconSpec(strokeWidth: 2, parts: [
      IconPart(.path("M6.5 8V5M4.5 5h4M17.5 8V6.5M15.5 6.5h4"), fill: .none, stroke: .current, opacity: (1, 1), role: .gold),
      IconPart(.rect(2, 8.5, 20, 11, 3), fill: .whenFilled, stroke: .current, opacity: (1, 1)),
      IconPart(.circle(7.25, 14, 2.8), fill: .whenFilled, stroke: .current, opacity: (1, 1), role: .ivory),
      IconPart(.circle(16.75, 14, 2.8), fill: .whenFilled, stroke: .current, opacity: (1, 1), role: .ivory),
      IconPart(.path("M7.25 14v-2.2M16.75 14l1.6-1.4"), fill: .none, stroke: .cutWhenFilled, opacity: (1, 1))]),
    "ms-collector": IconSpec(strokeWidth: 2, parts: [
      IconPart(.path("M2.3 5.2 8.5 3.4 11.1 12.7 4.9 14.5Z"), fill: .current, stroke: .current, opacity: (0, 1)),
      IconPart(.path("M21.7 5.2 15.5 3.4 12.9 12.7 19.1 14.5Z"), fill: .current, stroke: .current, opacity: (0, 1)),
      IconPart(.path("M6 4 2.3 5.2l2.6 9.3M18 4l3.7 1.2-2.6 9.3"), fill: .none, stroke: .current, opacity: (1, 0)),
      IconPart(.path("M7.5 12.5V4A1.5 1.5 0 0 1 9 2.5H15A1.5 1.5 0 0 1 16.5 4V12.5"), fill: .whenFilled, stroke: .cutWhenFilled, opacity: (1, 1), role: .ivory),
      IconPart(.path("M7.5 12.5V4A1.5 1.5 0 0 1 9 2.5H15A1.5 1.5 0 0 1 16.5 4V12.5"), fill: .none, stroke: .current, opacity: (0, 1), role: .ivory),
      IconPart(.path("M10.45 9.56L14.23 9.56C14.44 7.88 14.02 6.2 12.34 4.94L11.92 5.78C10.87 5.99 10.03 6.83 9.61 7.88L10.24 8.51L11.29 8.09C11.29 8.72 10.66 9.14 10.45 9.56Z"), fill: .cutWhenFilled, stroke: .none, opacity: (0, 1)),
      IconPart(.circle(12, 16.5, 4), fill: .whenFilled, stroke: .cutWhenFilled, opacity: (1, 1), role: .gold),
      IconPart(.path("M12 13.98A0.96 0.96 0 1 0 12 15.9A0.96 0.96 0 1 0 12 13.98ZM10.96 16.11L13.04 16.11L13.04 16.55L12.47 16.55C12.55 17.33 12.86 17.75 13.3 18.11L10.7 18.11C11.14 17.75 11.45 17.33 11.53 16.55L10.96 16.55ZM10.57 18.32L13.43 18.32A0.26 0.26 0 0 1 13.69 18.58L13.69 18.76A0.26 0.26 0 0 1 13.43 19.02L10.57 19.02A0.26 0.26 0 0 1 10.31 18.76L10.31 18.58A0.26 0.26 0 0 1 10.57 18.32Z"), fill: .cutWhenFilled, stroke: .none, opacity: (0, 1))]),
    "ms-form": IconSpec(strokeWidth: 2, parts: [
      IconPart(.path("M2.71 17.48A9.5 9.5 0 0 1 4.51 9.65"), fill: .none, stroke: .current, opacity: (1, 1), role: .red),
      IconPart(.path("M7.99 6.89A9.5 9.5 0 0 1 16.01 6.89"), fill: .none, stroke: .current, opacity: (1, 1)),
      IconPart(.path("M19.49 9.65A9.5 9.5 0 0 1 21.29 17.48"), fill: .none, stroke: .current, opacity: (1, 1), role: .green),
      IconPart(.path("M13.2 16.7 18.2 9.3 10.8 14.3Z"), fill: .current, stroke: .current, opacity: (1, 1), role: .ivory),
      IconPart(.circle(12, 15.5, 2.6), fill: .current, stroke: .current, opacity: (1, 1), role: .ivory),
      IconPart(.circle(12, 15.5, 0.9), fill: .cutWhenFilled, stroke: .none, opacity: (0, 1))]),
    "ms-playbook": IconSpec(strokeWidth: 2, parts: [
      IconPart(.path("M12 16v-4M12 12 7 7M12 12V6M12 12l5-5"), fill: .none, stroke: .current, opacity: (1, 1)),
      IconPart(.circle(5.5, 5.5, 2), fill: .whenFilled, stroke: .current, opacity: (1, 1), role: .green),
      IconPart(.circle(12, 4, 2), fill: .whenFilled, stroke: .current, opacity: (1, 1), role: .green),
      IconPart(.circle(18.5, 5.5, 2), fill: .whenFilled, stroke: .current, opacity: (1, 1), role: .green),
      IconPart(.path("M2.5 16.5c3-1 6.5-.8 9.5 1 3-1.8 6.5-2 9.5-1V21c-3-1-6.5-.8-9.5 1-3-1.8-6.5-2-9.5-1z"), fill: .whenFilled, stroke: .current, opacity: (1, 1), role: .ivory),
      IconPart(.path("M12 17.5V21.5"), fill: .none, stroke: .cutWhenFilled, opacity: (1, 1), role: .ivory)]),
  ]
}
