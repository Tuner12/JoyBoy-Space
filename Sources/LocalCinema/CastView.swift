import LocalCinemaCore
import SwiftUI

/// 详情页下方横向滚动的演职人员，点开看参与了哪几集和生平。
struct CastRow: View {
    let cast: [Person]
    var series: Series?

    var body: some View {
        if !cast.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                Text("演职人员").font(.system(size: 20, weight: .bold)).padding(.horizontal, 56)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 20) {
                        ForEach(cast, id: \.name) { PersonCard(person: $0, series: series) }
                    }
                    // 给悬停放大留出位置，不然边缘会被裁掉。
                    .padding(.horizontal, 56).padding(.vertical, 12)
                }
                .frame(height: 262).padding(.vertical, -12)
            }
        }
    }
}

private struct PersonCard: View {
    let person: Person
    let series: Series?
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            VStack(alignment: .leading, spacing: 9) {
                Artwork(request: .portrait(person)).frame(width: 122, height: 183).modifier(CardFrame())
                VStack(alignment: .leading, spacing: 3) {
                    Text(person.name).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    Text(person.caption).font(.system(size: 12)).foregroundStyle(.white.opacity(0.62)).lineLimit(1)
                }
            }
            .frame(width: 122, alignment: .leading)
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
