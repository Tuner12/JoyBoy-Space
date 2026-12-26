import LocalCinemaCore
import SwiftUI

/// 详情页下方的演职人员，点开看参与了哪几集和生平。
struct CastRow: View {
    let cast: [Person]
    var series: Series?

    var body: some View {
        if !cast.isEmpty { CardRow(title: "演职人员", items: cast, id: \.name, cardWidth: 132) { PersonCard(person: $0, series: series) } }
    }
}

/// 一排可以左右滑的卡片。字号、间距和翻页箭头都和首页的海报排一样。
struct CardRow<Item, ID: Hashable, Card: View>: View {
    let title: String
    let items: [Item]
    let id: KeyPath<Item, ID>
    let cardWidth: CGFloat
    @ViewBuilder var card: (Item) -> Card

    @State private var position: ID?
    @State private var width: CGFloat = 0
    private let spacing: CGFloat = 20

    private var perPage: Int { max(1, Int((width - Theme.margin * 2 + spacing) / (cardWidth + spacing))) }
    private var first: Int { position.flatMap { p in items.firstIndex { $0[keyPath: id] == p } } ?? 0 }
    private var lastStart: Int { max(0, items.count - perPage) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Text(title).font(.system(size: 22, weight: .bold))
                Spacer()
                if items.count > perPage {
                    arrow("chevron.left", "向左翻", enabled: first > 0) { turn(-1) }
                    arrow("chevron.right", "向右翻", enabled: first < lastStart) { turn(1) }
                }
            }
            .frame(height: 32).padding(.horizontal, Theme.margin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: spacing) {
                    ForEach(items, id: id) { item in
                        card(item).frame(width: cardWidth)
                            .scrollTransition(.interactive, axis: .horizontal) { card, phase in card.opacity(1 - abs(phase.value) * 0.55).scaleEffect(1 - abs(phase.value) * 0.08) }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, Theme.margin, for: .scrollContent)
            .scrollPosition(id: $position, anchor: .leading)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .scrollIndicators(.never)
            .scrollClipDisabled()
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func turn(_ direction: Int) {
        let target = min(lastStart, max(0, first + direction * perPage))
        withAnimation(.spring(duration: 0.7, bounce: 0)) { position = items[target][keyPath: id] }
    }

    private func arrow(_ symbol: String, _ name: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 13, weight: .bold)).frame(width: 32, height: 32).background(.white.opacity(0.13), in: Circle()).contentShape(Circle()) }
            .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.35).help(name).accessibilityLabel(name)
    }
}

private struct PersonCard: View {
    let person: Person
    let series: Series?
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            VStack(alignment: .leading, spacing: 10) {
                Artwork(request: .portrait(person)).aspectRatio(2 / 3, contentMode: .fit).modifier(CardFrame())
                VStack(alignment: .leading, spacing: 3) {
                    Text(person.name).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    Text(person.caption).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel("\(person.name)，\(person.caption)")
        .popover(isPresented: $showing, arrowEdge: .top) { PersonDetail(person: person, series: series) }
    }
}

private struct PersonDetail: View {
    let person: Person
    let series: Series?

    private var episodes: [Episode] {
        let ids = Set(person.episodes ?? [])
        return series?.watchOrder.filter { ids.contains($0.id) } ?? []
    }

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            Artwork(request: .portrait(person)).frame(width: 150, height: 225).clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(person.name).font(.system(size: 20, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                    Text(person.role?.nilIfEmpty.map { "饰 \($0)" } ?? person.caption).font(.system(size: 14)).foregroundStyle(.secondary)
                }
                if !episodes.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("参与的单集").font(.system(size: 12)).foregroundStyle(.secondary)
                        ForEach(episodes.prefix(6)) { Text([$0.shortLabel, $0.title].compactMap { $0 }.joined(separator: "  ")).font(.system(size: 13)) }
                        if episodes.count > 6 { Text("等 \(episodes.count) 集").font(.system(size: 13)).foregroundStyle(.secondary) }
                    }
                }
                if let bio = person.bio?.nilIfEmpty {
                    ScrollView { Text(bio).font(.system(size: 13)).lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 200)
                }
            }
            .frame(width: 260, alignment: .leading)
        }
        .padding(20)
        .preferredColorScheme(.dark)
    }
}
