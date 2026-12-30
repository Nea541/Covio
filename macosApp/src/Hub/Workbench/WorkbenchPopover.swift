import SwiftUI

/// 仅描述 macOS 玻璃底板的绘制区域。宿主窗口和 ScrollView 始终按展开尺寸布局。
struct WorkbenchPopoverFrame: Equatable {
    let width: CGFloat
    let height: CGFloat
    let radius: CGFloat
    let surfaceOpacity: Double
    let contentOpacity: Double
    let contentOffset: CGFloat

    init(size: CGSize, anchorWidth: CGFloat, progress: CGFloat, reduceMotion: Bool) {
        let p = min(1, max(0, progress))
        let reveal = reduceMotion ? 1 : p
        let start = min(size.width, max(0, anchorWidth))
        let remaining = 1 - reveal
        // 宽度先接近终值，随后主要向下延伸，避免早期显示一条狭长的竖带。
        let lateral = max(0, 1 - reveal / 0.72)
        width = size.width - (size.width - start) * lateral * lateral * lateral
        height = size.height * reveal * (0.5 + 0.5 * reveal)
        radius = min(HubMetrics.contentPlateRadius, min(width, height) / 2)
        surfaceOpacity = reduceMotion ? p : min(1, p * 5)
        // 先让玻璃轮廓成形，再显露固定尺寸的导航和内容。
        let fade = min(1, max(0, (reveal - 0.46) / 0.30))
        contentOpacity = fade * fade * (3 - 2 * fade)
        contentOffset = -HubMetrics.panelPadding * remaining * remaining
    }
}

/// 指向角占用菜单栏和顶栏间原有的间隙。玻璃沿一条闭合路径折射，连接处没有接缝。
struct WorkbenchPopoverShape: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let top = rect.minY + HubMetrics.plateTopInset
        guard rect.width > 0, rect.maxY > top else { return Path() }
        let r = min(radius, rect.width / 2, (rect.maxY - top) / 2)
        let half = min(HubMetrics.plateTopInset * 1.65, max(0, rect.width / 2 - r))
        let tip = top - min(HubMetrics.plateTopInset, half) * 0.82
        let mid = rect.midX
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + r, y: top))
        path.addLine(to: CGPoint(x: mid - half, y: top))
        path.addCurve(to: CGPoint(x: mid, y: tip),
                      control1: CGPoint(x: mid - half * 0.46, y: top),
                      control2: CGPoint(x: mid - half * 0.29, y: tip))
        path.addCurve(to: CGPoint(x: mid + half, y: top),
                      control1: CGPoint(x: mid + half * 0.29, y: tip),
                      control2: CGPoint(x: mid + half * 0.46, y: top))
        let corners = [
            CGPoint(x: rect.maxX, y: top), CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.minX, y: top)
        ]
        for index in corners.indices {
            path.addArc(tangent1End: corners[index], tangent2End: corners[(index + 1) % 4], radius: r)
        }
        path.closeSubpath()
        return path
    }
}

struct WorkbenchPopover: ViewModifier, Animatable {
    let size: CGSize
    let anchorWidth: CGFloat
    let reduceMotion: Bool
    nonisolated var progress: CGFloat

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let frame = WorkbenchPopoverFrame(
            size: size, anchorWidth: anchorWidth, progress: progress, reduceMotion: reduceMotion
        )
        let shape = WorkbenchPopoverShape(radius: frame.radius)
        content
            .frame(width: size.width, height: size.height, alignment: .top)
            .offset(y: frame.contentOffset)
            .opacity(frame.contentOpacity)
            .frame(width: frame.width, height: frame.height, alignment: .top)
            .clipShape(.rect(cornerRadius: frame.radius, style: .circular))
            .contentShape(.rect(cornerRadius: frame.radius, style: .circular))
            .padding(.top, HubMetrics.plateTopInset)
            .background { surface(shape).allowsHitTesting(false) }
            .opacity(frame.surfaceOpacity)
            .frame(width: size.width, height: size.height + HubMetrics.plateTopInset, alignment: .top)
    }

    @ViewBuilder
    private func surface(_ shape: WorkbenchPopoverShape) -> some View {
        if reduceTransparency || contrast == .increased {
            shape.fill(MacTheme.surface)
                .overlay(shape.stroke(MacTheme.divider, lineWidth: 1))
        } else if GlassSurfaceMode.plateMode == .glass {
            // 外壳与内部 GlassEffectContainer 隔离，避免搜索框和选中页签融合到底板。
            let glass = GlassSurfaceMode.plateTint.map { Glass.regular.tint($0) } ?? .regular
            Color.clear.glassEffect(glass, in: shape)
        } else {
            Color.clear
                .glassSurface(cornerRadius: 0, tint: GlassSurfaceMode.plateTint, mode: GlassSurfaceMode.plateMode)
                .clipShape(shape)
        }
    }
}
