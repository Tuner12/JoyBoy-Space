import LocalCinemaCore
import SwiftUI

enum DetailMetrics {
    /// 主按钮和圆形按钮同高。
    static let control: CGFloat = 46
    /// 每一排之间的距离，和首页一样。
    static let section: CGFloat = 46
    /// 最底下留给迷你播放条的位置。
    static let bottom: CGFloat = 110
    static let spring = Animation.spring(duration: 0.32, bounce: 0)
    static let ink = Color(white: 0.08)
}

/// 详情页和专辑页共用的外壳：铺满的背景、返回按钮、拖图换海报、上下滚动。
struct DetailShell<Hero: View, Extra: View>: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    /// 首屏下面露出多少下一屏的内容；nil 表示首屏多高由内容决定。
    var peek: CGFloat?
    /// 整张背景先压暗多少。
    var veil = 0.0
    @ViewBuilder var hero: (CGSize) -> Hero
    @ViewBuilder var extra: (CGSize) -> Extra

    @State private var tint = Theme.base
    @State private var dropTargeted = false
    @State private var scroll = DetailScroll()

    var body: some View {
        GeometryReader { g in
            let heroHeight = peek.map { max(540, g.size.height - $0) }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    hero(g.size)
                        .padding(.horizontal, Theme.margin).padding(.top, 104).padding(.bottom, 40)
                        // 内容比首屏高时把下面推下去，不会顶到返回按钮。
                        .frame(minHeight: heroHeight, alignment: .bottomLeading)
                    VStack(alignment: .leading, spacing: DetailMetrics.section) { extra(g.size) }
                }
                .frame(width: g.size.width, alignment: .leading)
                .padding(.bottom, DetailMetrics.bottom)
                .onGeometryChange(for: CGFloat.self) { -$0.frame(in: .scrollView).minY } action: { scroll.y = $0 }
            }
            .scrollIndicators(.never)
            .overlay(alignment: .top) { DetailTopFade(scroll: scroll, tint: tint) }
            .background(alignment: .top) { backdrop(g.size, heroHeight: heroHeight ?? g.size.height) }
        }
        .ignoresSafeArea()
        .overlay(alignment: .topLeading) { DetailBackButton() }
        .overlay { if dropTargeted { RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.accent, lineWidth: 4).ignoresSafeArea() } }
        .onDrop(of: ImageDrop.types, isTargeted: $dropTargeted) { providers in
            // 竖图和方图当海报，横图当背景。
            ImageDrop.load(providers) { data in model.setArtwork(data, ownerID: item.id, kind: NSImage(data: data).map { $0.size.width > $0.size.height } == true ? .backdrop : .poster) }
        }
    }

    private func backdrop(_ size: CGSize, heroHeight: CGFloat) -> some View {
        let height = max(heroHeight, size.width * 9 / 16), fold = heroHeight / height
        return ZStack(alignment: .top) {
            tint
            Artwork(request: .backdrop(item)) { image in withAnimation(.easeInOut(duration: 0.5)) { tint = Theme.tint(from: image) } }
                .frame(width: size.width, height: height)
                .overlay { tint.opacity(veil) }
                // 只压暗左下角放字的地方和底边，画面其余部分保持原样。
                .overlay {
                    EllipticalGradient(stops: [.init(color: tint.opacity(0.94), location: 0), .init(color: tint.opacity(0.78), location: 0.45), .init(color: tint.opacity(0), location: 1)])
                        .frame(width: size.width * 1.72, height: heroHeight * 2).position(x: 0, y: heroHeight)
                }
                .overlay { LinearGradient(stops: [.init(color: .black.opacity(0.38), location: 0), .init(color: .clear, location: 0.2 * fold)], startPoint: .top, endPoint: .bottom) }
                .overlay {
                    LinearGradient(stops: [.init(color: tint.opacity(0), location: 0.45 * fold), .init(color: tint.opacity(0.6), location: 0.82 * fold), .init(color: tint.opacity(0.86), location: 0.98 * fold), .init(color: tint, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .clipped()
            DetailDim(scroll: scroll, tint: tint)
        }
    }
}

/// 滚动距离单独放，滚的时候只有压暗的那一层重画。
@Observable final class DetailScroll { var y: CGFloat = 0 }

/// 往下滚时背景渐渐退到后面，文字不会压在人脸上看不清。
private struct DetailDim: View {
    let scroll: DetailScroll
    let tint: Color
    var body: some View { tint.opacity(min(0.92, max(0, scroll.y / 320))) }
}

/// 滚上去的文字在返回按钮后面淡掉，不和它叠在一起。
private struct DetailTopFade: View {
    let scroll: DetailScroll
    let tint: Color
    var body: some View {
        LinearGradient(stops: [.init(color: tint, location: 0), .init(color: tint.opacity(0.92), location: 0.42), .init(color: tint.opacity(0.4), location: 0.74), .init(color: tint.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(height: 172).opacity(min(1, max(0, scroll.y / 90))).allowsHitTesting(false)
    }
}

private struct DetailBackButton: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        Button { model.back() } label: { Label("返回", systemImage: "chevron.left") }
            .buttonStyle(DetailPillStyle(height: 34)).keyboardShortcut(.cancelAction)
            .padding(.leading, Theme.margin).padding(.top, 48)
            .ignoresSafeArea()
    }
}
