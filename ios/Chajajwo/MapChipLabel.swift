import SwiftUI

/// Filter chip floating on the map: a 36pt capsule on system material, moss when selected,
/// inside a 44pt hit area.
struct MapChipLabel: View {
    let title: String
    let symbol: String?
    let on: Bool

    var body: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(on ? Color.white : Theme.brand)
            }
            Text(title).font(.uiSubSemibold)
        }
        .foregroundStyle(on ? Color.white : Theme.fgPrimary)
        .padding(.horizontal, 14)
        .frame(height: 36)
        .background {
            if on { Capsule().fill(Theme.brand) } else { Capsule().fill(.regularMaterial) }
        }
        .uiShadowFloat()
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
