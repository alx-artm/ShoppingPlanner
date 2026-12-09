//
//  ItemCheckbox.swift
//  Project2
//
//  The "bought" checkbox of an item: the list row's (spec 04) and the Home search result's
//  (spec 16 S-3, SR-70). One view, so look, size, haptics and VoiceOver can't drift apart.
//  It shows a value and calls `action`; the caller does the toggle through `PlannerStore`.
//  The filled circle takes the surrounding tint (the list's ink).
//

import SwiftUI

struct ItemCheckbox: View {
    let name: String
    let isComplete: Bool
    let action: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title2) private var size = ListRowGrid.iconColumnWidth

    /// ≥ 44×44 pt hit area (LD-06, BUG-20).
    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .default) {
                action()
            }
        } label: {
            Image(systemName: isComplete ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                // Gray ring, not `.secondary`: inside a tinted Button that is a faded tint
                // (~2.1:1 against the background); the ring needs ≥ 3:1 (BUG-29, LD-07a).
                .foregroundStyle(isComplete ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.secondaryLabel)))
                .frame(width: size, height: size)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        // Keeps the checkbox on the first line when the name wraps.
        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 8 }
        // SR-75: success on check, selection on uncheck; the system respects System Haptics.
        .sensoryFeedback(trigger: isComplete) { _, isComplete in
            isComplete ? .success : .selection
        }
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityValue(Text(verbatim: ItemCheckText.value(isComplete: isComplete, locale: locale)))
        .accessibilityAddTraits(isComplete ? .isSelected : [])
    }
}
