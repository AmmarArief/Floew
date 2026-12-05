import SwiftUI
import FastLaunchCore

/// Pure SwiftUI renderer that draws a `CustomLayout`'s slot proportions as
/// rounded rects. Source of truth is `CustomLayout.toLayout().slots`, which
/// handles both template-based and custom-tree layouts.
struct LayoutThumbnail: View {
    let layout: CustomLayout
    var size: CGSize = CGSize(width: 24, height: 16)
    var tint: Color = Color.accentColor.opacity(0.75)

    var body: some View {
        Canvas { ctx, canvasSize in
            let slots = layout.toLayout().slots
            for slot in slots {
                let rect = CGRect(
                    x: slot.rect.minX * canvasSize.width,
                    y: slot.rect.minY * canvasSize.height,
                    width: slot.rect.width * canvasSize.width,
                    height: slot.rect.height * canvasSize.height
                ).insetBy(dx: 0.6, dy: 0.6)
                let path = Path(roundedRect: rect, cornerRadius: 1.8)
                ctx.fill(path, with: .color(tint))
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }
}
