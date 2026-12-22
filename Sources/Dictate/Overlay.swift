import SwiftUI

final class OverlayModel: ObservableObject {
    enum Phase: Equatable { case hidden, recording, writing, message(String) }
    static let bars = 10
    @Published var phase = Phase.hidden
    @Published var handsFree = false
    /// How tall each bar is, 0 to 1.
    @Published private(set) var heights = [Double](repeating: 0, count: bars)

    private var recent = [Double](repeating: 0, count: bars / 2)  // newest first
    private var peak = 0.0
    private var movedAt = 0.0

    func quiet() {
        recent = recent.map { _ in 0 }
        heights = heights.map { _ in 0 }
        peak = 0
    }

    /// The voice enters in the middle and runs out to both ends, about 25 times a second.
    func hear(_ loud: Double, at now: Double = ProcessInfo.processInfo.systemUptime) {
        peak = max(peak, loud)
        guard now - movedAt >= 0.04 else { return }
        movedAt = now
        recent.insert(peak, at: 0)
        recent.removeLast()
        peak = 0
        let half = Double(OverlayModel.bars - 1) / 2
        heights = (0..<OverlayModel.bars).map { i in
            let out = abs(Double(i) - half)
            // Shorter towards the ends, and each bar a little different so it looks alive.
            return recent[Int(out)] * (1 - 0.5 * out / half) * (0.78 + 0.22 * sin(now * 11 + Double(i) * 2.1))
        }
    }
}

struct OverlayView: View {
    @ObservedObject var model: OverlayModel

    private var message: String? { if case .message(let m) = model.phase { return m } else { return nil } }

    var body: some View {
        Group {
            if let message {
                Text(message).font(.system(size: 13, weight: .medium, design: .rounded)).lineLimit(2).padding(.horizontal, 16)
            } else if model.phase == .writing {
                dots
            } else {
                HStack(spacing: 6) {
                    // Still listening with no key held: press the key to stop.
                    if model.handsFree { RoundedRectangle(cornerRadius: 2).fill(Look.alert).frame(width: 9, height: 9) }
                    HStack(spacing: 3) {
                        ForEach(model.heights.indices, id: \.self) { i in
                            Capsule().frame(width: 2.5, height: 3.5 + 15.5 * model.heights[i])
                        }
                    }
                    .animation(.easeOut(duration: 0.07), value: model.heights)
                }
            }
        }
        .foregroundStyle(.white)
        .frame(minWidth: 86, minHeight: 34)
        .background {
            // The edge is a second capsule behind: an outline drawn at this size leaves slivers at both ends.
            Capsule().fill(Color(white: 0.27))
            Capsule().fill(Color(white: 0.02)).padding(1)
        }
        .opacity(model.phase == .hidden ? 0 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 8)
    }

    private var dots: some View {
        TimelineView(.animation) { t in
            HStack(spacing: 4.5) {
                ForEach(0..<3) { i in
                    Circle().frame(width: 4, height: 4)
                        .opacity(0.3 + 0.7 * max(0, sin(t.date.timeIntervalSinceReferenceDate * 7 - Double(i) * 0.9)))
                }
            }
        }
    }
}

/// The small pill at the bottom of the screen. It never takes focus, so the cursor stays where the text will go.
final class Overlay {
    let model = OverlayModel()
    private let panel: NSPanel
    private var messageCount = 0

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 70),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: OverlayView(model: model))
    }

    func show(_ phase: OverlayModel.Phase) {
        messageCount += 1
        model.phase = phase
        if phase == .hidden { panel.orderOut(nil); return }
        let mouse = NSEvent.mouseLocation
        if let s = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: s.midX - panel.frame.width / 2, y: s.minY + 6))
        }
        panel.orderFrontRegardless()
        if case .message = phase {
            let n = messageCount
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { if n == self.messageCount { self.show(.hidden) } }
        }
    }

    func level(_ rms: Float) {
        // Quiet speech to loud speech, about -50 to -15 dB, fills the bar.
        model.hear(Double(max(0, min(1, (20 * log10(max(rms, 1e-5)) + 50) / 35))))
    }
}
