import LocalCinemaCore
import SwiftUI

struct PosterBlock: Equatable {
    var title: String?
    var items: [ShelfItem]
}

/// 一整面海报。位置由 `PosterLayout` 算好，换排序和筛选时窗口里的海报滑到新位置；只画滑到过的那几排。
struct PosterWall: View {
    let blocks: [PosterBlock]
    /// 片名下面要换成别的字的那些，按作品 id。
    var subtitles: [String: String] = [:]
    /// 去掉两边留白之后的宽度。
    let width: CGFloat
    let viewport: CGFloat
    /// 一屏里留给海报的高度。
    let room: CGFloat
    @State private var track = Track()
    /// 滑到新的地方才加一，页面跟着重画。
    @State private var revision = 0
    private static let stride: CGFloat = 40
    /// 前后各留几屏，按 `stride` 算。
    private var keep: Int { Int(viewport * 2 / Self.stride) }

    private struct Rest: Equatable { var blocks: [PosterBlock]; var step: Int }

    private struct Cell: Identifiable {
        var id: String
        var item: ShelfItem
        var spot: PosterLayout.Spot
    }

    /// 滑到了哪里、画过哪些。
    private final class Track {
        var step = 0
        /// 画好的那几段。前后几屏的海报留着不拆，来回滑时不用重建；再远的拆掉，几百张的墙也不占地方。
        var seen = 0...0
        var blocks: [PosterBlock] = []
        var spots: [String: PosterLayout.Spot] = [:]
        var epochs: [String: Int] = [:]
        var isComplete = false

        /// 滑到新的地方。返回要不要重画。
        func reach(_ step: Int, keeping keep: Int) -> Bool {
            self.step = step
            guard !seen.contains(step) else { return false }
            // 一下跳出很远（按 End、换分组），中间没经过的不用补画。
            guard step - seen.upperBound < keep, seen.lowerBound - step < keep else { seen = step...step; return true }
            seen = max(min(seen.lowerBound, step), step - keep)...min(max(seen.upperBound, step), step + keep)
            return true
        }

        func cells(_ blocks: [PosterBlock], _ layout: PosterLayout, width: CGFloat, viewport: CGFloat) -> [Cell] {
            func near(_ spot: PosterLayout.Spot, _ steps: ClosedRange<Int>) -> Bool {
                // 同一排靠右的晚一点放进来，滑动时每次只多一张，不会一整排挤在同一帧里。
                let y = spot.y + spot.x / max(1, width) * spot.height
                return y < CGFloat(steps.upperBound) * stride + viewport + 400 && y + spot.height > CGFloat(steps.lowerBound) * stride - 300
            }
            let items = blocks.flatMap(\.items)
            if self.blocks != blocks {
                // 顺序变了：窗口附近的滑过去，远处来的直接淡入，不从几屏以外飞过来。
                let old = spots, here = step...step
                spots = Dictionary(zip(items.map(\.id), layout.spots), uniquingKeysWith: { a, _ in a })
                for (id, spot) in spots where !(near(spot, here) && old[id].map { near($0, here) } ?? true) { epochs[id, default: 0] += 1 }
                self.blocks = blocks
                seen = here
            }
            isComplete = CGFloat(seen.upperBound) * stride + viewport > layout.height
            return zip(items, layout.spots).filter { near($1, seen) }.map { Cell(id: "\($0.id)#\(epochs[$0.id] ?? 0)", item: $0, spot: $1) }
        }
    }

    var body: some View {
        let layout = PosterLayout(blocks: blocks.map { .init(isTitled: $0.title != nil, count: $0.items.count, isSquare: $0.items.first?.category == .music) }, width: width, room: room)
        let _ = revision
        ZStack(alignment: .topLeading) {
            ForEach(Array(zip(blocks, layout.titles)).filter { $0.0.title != nil }, id: \.0.title) { block, y in
                Text(block.title ?? "").font(.system(size: 20, weight: .bold)).offset(y: y).transition(.opacity)
            }
            ForEach(track.cells(blocks, layout, width: width, viewport: viewport)) { cell in
                PosterCard(item: cell.item, subtitle: subtitles[cell.item.id])
                    .frame(width: layout.cardWidth, height: cell.spot.height, alignment: .top)
                    .offset(x: cell.spot.x, y: cell.spot.y)
                    .transition(.opacity)
            }
        }
        .frame(width: width, height: layout.height, alignment: .topLeading)
        .onGeometryChange(for: Int.self) { max(0, Int(-$0.frame(in: .scrollView).minY / Self.stride)) } action: { step in
            if track.reach(step, keeping: keep) { revision += 1 }
        }
        // 停下来时，趁空把下面两屏的海报一张张备好，往下滑就不用现做。
        .task(id: Rest(blocks: blocks, step: track.step)) {
            try? await Task.sleep(for: .milliseconds(500))
            while !Task.isCancelled, !track.isComplete, track.seen.upperBound < track.step + keep / 2 {
                track.seen = track.seen.lowerBound...track.seen.upperBound + 1
                revision += 1
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
    }
}

/// 分类页和搜索页共用的底子：竖着滑，底色取自排在最前面那部的剧照。
struct BrowsePage<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    /// 底色取自哪一部。
    let lead: ShelfItem?
    @Binding var raised: Bool
    /// 底色的浓淡，1 是详情页那样。
    var strength = 1.0
    @ViewBuilder let content: (CGSize, Color) -> Content
    @State private var tint = Theme.base

    private struct Key: Hashable { var id: String?; var revision: Int; var available: Bool }

    var body: some View {
        GeometryReader { g in
            ScrollView {
                content(g.size, tint)
                    .frame(width: g.size.width, alignment: .topLeading)
                    .padding(.bottom, 110)
                    .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < -20 } action: { raised = $0 }
            }
        }
        .background(tint)
        .ignoresSafeArea()
        .task(id: Key(id: lead?.id, revision: model.artRevision, available: model.problem == nil)) {
            guard let lead, let image = await model.artwork.image(for: .backdrop(lead), root: model.availableRoot) else { return }
            let strength = strength
            let color = await Task.detached(priority: .userInitiated) { Color(nsColor: NSColor(Theme.base).blended(withFraction: strength, of: NSColor(Theme.tint(from: image))) ?? NSColor(Theme.base)) }.value
            if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.5)) { tint = color } }
        }
        .onDisappear { raised = false }
    }
}
