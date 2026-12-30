// Things that keep moving. macOS moves them by itself, so the processor stays free for the AI models.
import AppKit
import SwiftUI

/// A dot that moves: its size, its colour, where it rests, and how it moves.
struct Dot {
    var size: CGFloat, color: NSColor, at: CGPoint
    let move: () -> CAAnimation?
}
/// Draws moving dots over a view. Positions count from the top left. `key` says when they must be made again.
struct Dots: NSViewRepresentable {
    let key: String, make: (CGSize) -> [Dot]
    func makeNSView(context: Context) -> Stage { let stage = Stage(); stage.wantsLayer = true; stage.clipsToBounds = false; return stage }
    func updateNSView(_ stage: Stage, context: Context) {
        let new = stage.key != key; stage.key = key; stage.make = make; if new { stage.build() }
    }
    final class Stage: NSView {
        var key = "", make: (CGSize) -> [Dot] = { _ in [] }
        private var built = CGSize.zero
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() { super.layout(); if bounds.size != built { build() } }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { build() } }
        func build() {
            guard let layer, bounds.width > 0 else { return }
            built = bounds.size
            CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
            layer.sublayers?.forEach { $0.removeFromSuperlayer() }
            for dot in make(built) {
                let one = CALayer()
                one.bounds = CGRect(x: 0, y: 0, width: dot.size, height: dot.size); one.cornerRadius = dot.size / 2
                one.backgroundColor = dot.color.cgColor
                one.position = dot.at
                layer.addSublayer(one)
                if let move = dot.move() { move.isRemovedOnCompletion = false; one.add(move, forKey: "move") }
            }
        }
    }
}
extension NSColor { static let sanadGold = NSColor(Color.gold) }

/// The iris, looking left and right.
struct LookingIris: View {
    let size: CGFloat, reach: CGFloat
    var body: some View {
        Dots(key: "\(size) \(reach)") { box in
            let middle = CGPoint(x: box.width / 2, y: box.height / 2)
            return [
                Dot(size: size, color: .sanadGold, at: middle) {
                    let look = CAKeyframeAnimation(keyPath: "position.x")
                    look.values = (0...48).map { middle.x + reach * tanh(3 * sin(CGFloat($0) / 48 * 2 * .pi)) }; look.duration = 3.3
                    look.repeatCount = .infinity
                    return look
                }
            ]
        }.frame(width: size, height: size)
    }
}
