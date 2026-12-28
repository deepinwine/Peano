import SwiftUI

/// The drawing, direct touches and VoiceOver all use the same physical key positions.
struct PianoLayout {
    static let notes = 21...108
    static let whiteNotes = notes.filter { !blackKey($0) }
    static let blackRatio: CGFloat = 0.615

    struct Key {
        let note: Int
        let frame: CGRect
        var isBlack: Bool { blackKey(note) }
        // The exposed front of a white key is never covered by either neighbouring sharp.
        var tapFrame: CGRect {
            isBlack ? frame : frame.divided(atDistance:frame.height * PianoLayout.blackRatio, from:.minYEdge).remainder
        }
    }

    var white = [Key]()
    var black = [Key]()
    let size: CGSize
    let width: CGFloat

    init(size: CGSize) {
        self.size = size
        width = size.width / CGFloat(Self.whiteNotes.count)
        guard width > 0, size.height > 0 else { return }
        for note in Self.notes {
            let x = CGFloat(white.count) * width
            if blackKey(note) {
                let offset: CGFloat
                switch note % 12 {
                case 1, 6: offset = -0.055
                case 3, 10: offset = 0.055
                default: offset = 0
                }
                let frame = CGRect(x:x + (offset - 0.31) * width, y:0, width:width * 0.62,
                                   height:size.height * Self.blackRatio)
                black.append(Key(note:note, frame:frame))
            } else {
                white.append(Key(note:note, frame:CGRect(x:x,y:0,width:width,height:size.height)))
            }
        }
    }

    func note(at point: CGPoint) -> Int? {
        guard !white.isEmpty, CGRect(origin:.zero, size:size).contains(point) else { return nil }
        if point.y < size.height * Self.blackRatio,
           let sharp = black.first(where: { $0.frame.contains(point) }) {
            return sharp.note
        }
        // Include the thin lines between keys and guard the last column against rounding.
        return white[min(white.count - 1, Int(point.x / width))].note
    }
}

struct PianoKeyboard: UIViewRepresentable {
    var hints: Set<Int>
    var down: Set<Int>
    var error: Int?
    var labels: Bool
    var enabled: Bool
    var action: (Int, Bool, Double) -> Void

    func makeUIView(context: Context) -> Keys {
        let v = Keys()
        v.isMultipleTouchEnabled = true
        v.isOpaque = false
        v.accessibilityIdentifier = "pianoKeyboard"
        v.clipsToBounds = true
        v.contentMode = .redraw
        return v
    }

    func updateUIView(_ v: Keys, context: Context) {
        v.handler = action
        if v.canPlay != enabled {
            v.cancelHeldTouches()
            v.canPlay = enabled
            v.isUserInteractionEnabled = enabled
            v.setNeedsLayout()
        }
        if v.hints != hints || v.held != down || v.bad != error || v.labels != labels {
            v.held = down
            v.bad = error
            v.labels = labels
            v.hints = hints
            v.setNeedsDisplay()
        }
    }

    static func dismantleUIView(_ v: Keys, coordinator: ()) {
        v.cancelHeldTouches()
        v.handler = nil
    }

    final class Keys: UIView {
        var hints = Set<Int>(), held = Set<Int>(), bad: Int?, labels = true, canPlay = true
        var handler: ((Int, Bool, Double) -> Void)?
        private var layout = PianoLayout(size:.zero)
        private var touches = [ObjectIdentifier:Int]()
        private var anchors = [ObjectIdentifier:CGPoint]()

        override func layoutSubviews() {
            super.layoutSubviews()
            layout = PianoLayout(size:bounds.size)
            layer.cornerRadius = min(9, layout.width * 0.34)
            accessibilityElements = (layout.white + layout.black).sorted { $0.note < $1.note }.map { key -> UIAccessibilityElement in
                let button = KeyAccessibility(accessibilityContainer:self)
                button.owner = self
                button.key = key.note
                button.accessibilityLabel = keyName(key.note)
                button.accessibilityFrameInContainerSpace = key.tapFrame
                button.accessibilityIdentifier = "key\(key.note)"
                button.accessibilityTraits = canPlay ? [.button,.playsSound] : [.staticText]
                return button
            }
        }

        private static let ivory = gradient(
            [UIColor(white:0.85,alpha:1), UIColor(white:0.975,alpha:1), .white,
             UIColor(red:0.982,green:0.984,blue:0.97,alpha:1)], [0,0.12,0.68,1])
        private static let ebony = gradient(
            [UIColor(white:0.06,alpha:1), UIColor(red:0.13,green:0.15,blue:0.15,alpha:1),
             UIColor(red:0.2,green:0.22,blue:0.22,alpha:1)], [0,0.50,1])
        private static func gradient(_ colors:[UIColor], _ locations:[CGFloat]) -> CGGradient? {
            CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),
                       colors:colors.map(\.cgColor) as CFArray, locations:locations)
        }

        override func draw(_ rect:CGRect) {
            guard let ctx = UIGraphicsGetCurrentContext(), layout.width > 0 else { return }
            UIColor(red:0.51,green:0.55,blue:0.54,alpha:1).setFill()
            ctx.fill(bounds)
            for key in layout.white { drawKey(key, in:ctx) }
            for key in layout.black { drawKey(key, in:ctx) }
            // A thin felt strip makes the back edge continuous across the entire keyboard.
            UIColor(red:0.08,green:0.23,blue:0.20,alpha:1).setFill()
            ctx.fill(CGRect(x:0,y:0,width:bounds.width,height:min(3,layout.width * 0.13)))
        }

        private func drawKey(_ key:PianoLayout.Key, in ctx:CGContext) {
            let n = key.note, dark = key.isBlack
            let lit = hints.contains(n), played = held.contains(n), wrong = bad == n
            let active = played || wrong || lit
            let r = key.frame.insetBy(dx:dark ? 0 : min(0.5,layout.width * 0.022),dy:0)
            let depth = min(dark ? 5.5 : 4.5, r.width * (dark ? 0.42 : 0.21)) * (played ? 0.27 : 1)
            let radius = min(4, r.width * (dark ? 0.21 : 0.19))
            let foot = UIBezierPath(roundedRect:CGRect(x:r.minX,y:-5,width:r.width,height:r.height+5),
                                    cornerRadius:radius)
            ctx.saveGState()
            if dark {
                ctx.setShadow(offset:CGSize(width:0.6,height:1.6),blur:2,color:UIColor.black.withAlphaComponent(0.36).cgColor)
            }
            let edge = dark ? UIColor(white:0.05,alpha:1) : UIColor(red:0.79,green:0.81,blue:0.79,alpha:1)
            (wrong ? UIColor(red:0.49,green:0.12,blue:0.10,alpha:1) : active ? UIColor(Color.jade) : edge).setFill()
            foot.fill()
            ctx.restoreGState()
            let face = UIBezierPath(roundedRect:CGRect(x:r.minX,y:-5,width:r.width,height:r.height+5-depth),
                                    cornerRadius:radius)
            if !active, let shade = dark ? Self.ebony : Self.ivory {
                ctx.saveGState()
                face.addClip()
                ctx.drawLinearGradient(shade,start:.zero,end:CGPoint(x:0,y:r.height),options:[])
                ctx.restoreGState()
            } else {
                let hint = dark ? UIColor(red:0.24,green:0.85,blue:0.69,alpha:1) : UIColor(red:0.58,green:0.88,blue:0.77,alpha:1)
                (wrong ? UIColor(Color.correction) : played ? UIColor(Color.jade) : hint).setFill()
                face.fill()
            }
            if dark {
                UIColor.white.withAlphaComponent(0.19).setStroke()
                face.lineWidth = 0.7
                face.stroke()
            }
            let fg:UIColor = wrong || played ? .white : lit || n == 60 ? UIColor(Color.jade) : UIColor(Color.quiet)
            let octave = n == PianoLayout.notes.lowerBound || n % 12 == 0
            if !dark && (active || (labels && (octave || r.width >= 18))) {
                let title = active || octave ? keyName(n) : String(keyName(n).prefix(1))
                let size = min(active || octave ? 13 : 10.5, r.width * (active || octave ? 0.68 : 0.52))
                let attrs:[NSAttributedString.Key:Any] = [
                    .font:UIFont.systemFont(ofSize:size, weight:active || octave ? .semibold : .regular),
                    .foregroundColor:active || octave ? fg : fg.withAlphaComponent(0.72)
                ]
                let label = NSAttributedString(string:title,attributes:attrs)
                let dim = label.size()
                if dim.width <= r.width {
                    label.draw(at:CGPoint(x:r.midX-dim.width/2,y:r.height * 0.85 - dim.height/2))
                }
            }
            if active {
                let dot = min(6.5, r.width * (dark ? 0.42 : 0.30))
                let y = dark ? r.height * 0.75 : r.height * 0.707
                fg.setFill()
                ctx.fillEllipse(in:CGRect(x:r.midX-dot/2,y:y-dot/2,width:dot,height:dot))
            } else if labels && n == 60 {
                // Middle C is a locator, visually distinct from the round target indicators.
                fg.setFill()
                ctx.fill(CGRect(x:r.minX + r.width * 0.22,y:r.maxY - depth - 2,
                                width:r.width * 0.56,height:1.5))
            }
        }

        func cancelHeldTouches() {
            let notes = Set(touches.values)
            touches.removeAll()
            anchors.removeAll()
            for note in notes { handler?(note, false, HostClock.now) }
        }

        private func handle(_ changed: Set<UITouch>, ended: Bool = false) {
            for touch in changed {
                let id = ObjectIdentifier(touch)
                let point = touch.location(in:self)
                // A very short wobble at the edge of a narrow key should not sound its neighbour.
                if !ended, let anchor = anchors[id],
                   hypot(point.x - anchor.x, point.y - anchor.y) < min(2.5, layout.width * 0.15) { continue }
                let before = touches[id], after = ended ? nil : layout.note(at:point)
                guard before != after else { continue }
                let when = HostClock.now + touch.timestamp - ProcessInfo.processInfo.systemUptime
                touches[id] = nil
                anchors[id] = nil
                if let k = before, !touches.values.contains(k) { handler?(k, false, when) }
                if let k = after {
                    let new = !touches.values.contains(k)
                    touches[id] = k
                    anchors[id] = point
                    if new { handler?(k, true, when) }
                }
            }
        }

        override func touchesBegan(_ touches:Set<UITouch>, with event:UIEvent?) { handle(touches) }
        override func touchesMoved(_ touches:Set<UITouch>, with event:UIEvent?) { handle(touches) }
        override func touchesEnded(_ touches:Set<UITouch>, with event:UIEvent?) { handle(touches, ended:true) }
        override func touchesCancelled(_ touches:Set<UITouch>, with event:UIEvent?) { handle(touches, ended:true) }
    }

    final class KeyAccessibility: UIAccessibilityElement {
        weak var owner: Keys?
        var key = 0
        override func accessibilityActivate() -> Bool {
            guard let owner, owner.canPlay else { return false }
            owner.handler?(key, true, HostClock.now)
            DispatchQueue.main.asyncAfter(deadline:.now()+0.17) { [weak owner,key] in
                owner?.handler?(key, false, HostClock.now)
            }
            return true
        }
    }
}
