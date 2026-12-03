import SwiftUI

/// 찾아줘 design system (낮 숲). Map/utility screens use the system font and iOS structure;
/// only forest-layer moments (treasure dex, AR result) use the rounded "story" face and clay
/// depth. The app is light-only (`preferredColorScheme(.light)`), so only 낮 숲 is mapped.
enum Theme {
    // Text
    static let fgPrimary = Color(hex: 0x1C2E22)      // ink
    static let fgSecondary = Color(hex: 0x566A5B)    // ink-muted, 4.5:1+ on paper/surface/moss
    static let fgInactive = Color(hex: 0x566A5B)
    // Brand
    static let brand = Color(hex: 0x2F6B45)          // moss
    static let brandSurface = Color(hex: 0xE4EED8)   // surface-moss
    static let brandLine = Color(hex: 0x2F6B45).opacity(0.35)
    static let sprout = Color(hex: 0x9BCB62)
    static let acorn = Color(hex: 0x87562F)
    static let legend = Color(hex: 0xF2B632)
    static let mapMe = Color(hex: 0x1E7BE0)
    // Grounds and lines
    static let bgPrimary = Color.white               // surface
    static let bgSecondary = Color(hex: 0xF3F6EC)    // paper
    static let fill = Color(hex: 0x1C2E22).opacity(0.06)
    static let fillSubtle = Color(hex: 0x1C2E22).opacity(0.04)
    static let fillStrong = Color(hex: 0x1C2E22).opacity(0.12)
    static let line = Color(hex: 0xCFDCC4)
    static let lineStrong = Color(hex: 0x758B7A)     // control borders, 3:1+
    static let inverse = Color(hex: 0x1C2E22)
}

extension Font {
    // Utility layer: Dynamic Type system styles, as in the hi-fi comps.
    static let uiTitle = Font.title2.bold()                       // sheet titles (22)
    static let uiTitle3 = Font.title3.weight(.semibold)           // list titles (20)
    static let uiHeadline = Font.headline                         // 17 semibold
    static let uiBody = Font.body
    static let uiBodySemibold = Font.body.weight(.semibold)
    static let uiSub = Font.subheadline                           // 15
    static let uiSubMedium = Font.subheadline.weight(.medium)
    static let uiSubSemibold = Font.subheadline.weight(.semibold) // chips, buttons
    static let uiFootnote = Font.footnote
    static let uiCaption = Font.caption.weight(.medium)
    static let uiTab = Font.caption2.weight(.medium)
    static let uiTabSelected = Font.caption2.weight(.semibold)
    // Forest layer: Jua (SIL OFL, Fonts/Jua-Regular.ttf), scales with Dynamic Type like title3.
    static let story = Font.custom("Jua-Regular", size: 20, relativeTo: .title3)
}

extension View {
    /// Floating map chrome (search, chips, map buttons).
    func uiShadowFloat() -> some View {
        shadow(color: Color(hex: 0x1C2E22).opacity(0.08), radius: 1, y: 1)
            .shadow(color: Color(hex: 0x1C2E22).opacity(0.08), radius: 6, y: 4)
    }
    /// Bottom sheets.
    func uiShadowSheet() -> some View {
        shadow(color: Color(hex: 0x1C2E22).opacity(0.16), radius: 14, y: -8)
    }
    /// Clay depth for forest-layer objects: a light top rim, a darker base and a soft drop.
    func clay(_ shape: some InsettableShape) -> some View {
        overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.7), .clear, Color(hex: 0x1C2E22).opacity(0.10)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 2))
            .shadow(color: Color(hex: 0x1C2E22).opacity(0.14), radius: 10, y: 8)
    }
}
