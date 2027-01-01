import UIKit

/// Hardware-level multi-touch interceptor layered over WKWebView during active gameplay.
/// Completely bypasses Safari/WebKit gesture recognizers and double-tap delay queues.
final class TouchOverlayView: UIView {
    var gameplayActive: Bool = false {
        didSet {
            if !gameplayActive && oldValue {
                resetActiveTouches()
            }
        }
    }

    /// Rectangles (e.g. pause / back-to-studio HUD buttons) that pass through to WKWebView.
    var passthroughRects: [CGRect] = []

    /// Callback with compact numeric tuples: [phase, id, x, y, ageMs, radiusX, radiusY]
    /// phase: 0 = began, 1 = moved, 2 = ended, 3 = cancelled
    var onBatch: ((_ batch: [[Double]], _ activeCount: Int) -> Void)?

    private var activeTouchMap: [ObjectIdentifier: Int] = [:]
    private var nextTouchId: Int = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isMultipleTouchEnabled = true
        isExclusiveTouch = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard gameplayActive else { return nil }
        for rect in passthroughRects {
            if rect.contains(point) {
                return nil
            }
        }
        return self
    }

    func resetActiveTouches() {
        activeTouchMap.removeAll(keepingCapacity: true)
    }

    private func touchId(for touch: UITouch, allocateIfMissing: Bool) -> Int? {
        let key = ObjectIdentifier(touch)
        if let existing = activeTouchMap[key] {
            return existing
        }
        guard allocateIfMissing else { return nil }
        let assigned = nextTouchId
        nextTouchId += 1
        if nextTouchId > 999_999 { nextTouchId = 1 }
        activeTouchMap[key] = assigned
        return assigned
    }

    private func dispatch(touches: Set<UITouch>, phase: Int) {
        guard gameplayActive, !touches.isEmpty else { return }
        let nowUptime = ProcessInfo.processInfo.systemUptime
        var batch: [[Double]] = []
        batch.reserveCapacity(touches.count)

        for touch in touches {
            let key = ObjectIdentifier(touch)
            let tid: Int
            if phase == 0 {
                tid = touchId(for: touch, allocateIfMissing: true) ?? 0
            } else if phase == 1 {
                tid = touchId(for: touch, allocateIfMissing: true) ?? 0
            } else {
                guard let existing = activeTouchMap.removeValue(forKey: key) else { continue }
                tid = existing
            }
            let pt = touch.location(in: self)
            let ageMs = max(0.0, min(120.0, (nowUptime - touch.timestamp) * 1000.0))
            let rad = Double(max(0, touch.majorRadius))
            batch.append([
                Double(phase),
                Double(tid),
                Double(pt.x),
                Double(pt.y),
                ageMs,
                rad,
                rad
            ])
        }

        if !batch.isEmpty {
            onBatch?(batch, activeTouchMap.count)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        dispatch(touches: touches, phase: 0)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        dispatch(touches: touches, phase: 1)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        dispatch(touches: touches, phase: 2)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        dispatch(touches: touches, phase: 3)
    }
}
