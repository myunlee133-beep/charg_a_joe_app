import SwiftUI

enum BuildingDesign {
    static let green = Theme.brand
    static let mint = Theme.brandSurface
    static let line = Theme.line
    static let canvas = Theme.bgSecondary
}

struct BuildingSurface<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: () -> Content
    var body: some View {
        content().padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.bgPrimary, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
            .shadow(color: .black.opacity(0.10), radius: 1, y: 1)
    }
}

struct BuildingHeroPhoto: View {
    let building: CampusBuilding
    var height: CGFloat = 168
    @Environment(\.dynamicTypeSize) private var typeSize
    private var photo: CampusBuildingPhoto? { CampusBuildingPhoto.photo(for: building) }
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let asset = photo?.assetName { Image(asset).resizable().scaledToFill() }
                else if let url = photo?.remoteURL {
                    AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { placeholder }
                } else { placeholder }
            }
            .frame(maxWidth: .infinity).frame(height: height).clipped()
            if photo != nil && !typeSize.isAccessibilitySize {
                Text("공식 건물 사진").font(.caption2.weight(.medium)).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 6).background(.black.opacity(0.5), in: Capsule()).padding(10)
            }
        }
        .frame(height: height).clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .ignore).accessibilityLabel(building.name + (photo == nil ? " 사진 미등록" : " 공식 건물 사진"))
        .accessibilityAddTraits(.isImage)
    }
    private var placeholder: some View {
        ZStack {
            Theme.fill
            VStack(spacing: 8) {
                Image(systemName: "building.2").font(.system(size: 38, weight: .light)).foregroundStyle(BuildingDesign.green.opacity(0.7))
                Text("건물 사진 준비 중").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct BuildingDirectionsBanner: View {
    let building: CampusBuilding
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        if let url = building.directionsURL {
            DirectionsButton(destination: url, name: building.name) {
                HStack(spacing: 12) {
                    Image(systemName: "location").font(.title2)
                    Text("여기로 길찾기").font(.uiBodySemibold).fixedSize(horizontal: true, vertical: false)
                    Image(systemName: "chevron.right").font(.subheadline.weight(.semibold))
                    Spacer()
                    if !typeSize.isAccessibilitySize {
                        Image(systemName: "point.topleft.down.to.point.bottomright.curvepath").font(.system(size: 30, weight: .light)).opacity(0.35).accessibilityHidden(true)
                    }
                }
                .foregroundStyle(.white).padding(.horizontal, 20).frame(minHeight: 52)
                .background(Theme.brand, in: RoundedRectangle(cornerRadius: 14))
            }
            .accessibilityIdentifier("building.directions")
        }
    }
}

struct BuildingEmptyCard: View {
    let symbol: String
    let title: String
    let text: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.title2).foregroundStyle(BuildingDesign.green)
            Text(title).font(.headline)
            Text(text).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.padding(24).frame(maxWidth: .infinity)
    }
}
