import UIKit

// Bridge to HLE XInputGetState backing state in src/hle/dll_stubs.cpp
@_silgen_name("MafiaInput_SetVirtualState")
func MafiaInput_SetVirtualState(
    _ buttons: UInt16,
    _ leftTrigger: UInt8,
    _ rightTrigger: UInt8,
    _ thumbLX: Int16,
    _ thumbLY: Int16
)

final class VirtualXInputOverlay: UIView {
    // Standard XInput button bitmasks
    private static let kStart: UInt16 = 0x0010
    private static let kA: UInt16     = 0x1000
    private static let kB: UInt16     = 0x2000
    private static let kX: UInt16     = 0x4000
    private static let kY: UInt16     = 0x8000

    private var buttons: UInt16 = 0
    private var leftTrigger: UInt8 = 0
    private var rightTrigger: UInt8 = 0
    private var thumbLX: Int16 = 0
    private var thumbLY: Int16 = 0

    private let stickBase = UIView()
    private let stickKnob = UIView()
    private let stickRadius: CGFloat = 52.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        setupControls()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupControls()
    }

    private func setupControls() {
        // Virtual Left Thumbstick
        stickBase.backgroundColor = UIColor(white: 1.0, alpha: 0.14)
        stickBase.layer.cornerRadius = stickRadius
        stickBase.layer.borderWidth = 1.5
        stickBase.layer.borderColor = UIColor(white: 1.0, alpha: 0.35).cgColor
        stickBase.frame = CGRect(x: 36, y: 180, width: stickRadius * 2, height: stickRadius * 2)
        addSubview(stickBase)

        stickKnob.backgroundColor = UIColor(white: 1.0, alpha: 0.45)
        stickKnob.layer.cornerRadius = 22
        stickKnob.frame = CGRect(x: stickRadius - 22, y: stickRadius - 22, width: 44, height: 44)
        stickBase.addSubview(stickKnob)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleStickPan(_:)))
        stickBase.addGestureRecognizer(pan)

        // Action Buttons (A, B, X, Y, LT, RT, Start)
        addButton(title: "Y", xOffset: -110, yOffset: -170) { [weak self] down in self?.setButton(Self.kY, down) }
        addButton(title: "X", xOffset: -158, yOffset: -122) { [weak self] down in self?.setButton(Self.kX, down) }
        addButton(title: "B", xOffset: -62,  yOffset: -122) { [weak self] down in self?.setButton(Self.kB, down) }
        addButton(title: "A", xOffset: -110, yOffset: -74)  { [weak self] down in self?.setButton(Self.kA, down) }
        addButton(title: "RT", xOffset: -72, yOffset: -230) { [weak self] down in
            self?.rightTrigger = down ? 255 : 0
            self?.pushState()
        }
        addButton(title: "LT", xOffset: -148, yOffset: -230) { [weak self] down in
            self?.leftTrigger = down ? 255 : 0
            self?.pushState()
        }
        addButton(title: "Start", xOffset: -110, yOffset: -280) { [weak self] down in self?.setButton(Self.kStart, down) }
    }

    private func addButton(title: String, xOffset: CGFloat, yOffset: CGFloat, handler: @escaping (Bool) -> Void) {
        let btn = CallbackButton(title: title, handler: handler)
        btn.translatesAutoresizingMaskIntoConstraints = false
        addSubview(btn)
        NSLayoutConstraint.activate([
            btn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: xOffset),
            btn.bottomAnchor.constraint(equalTo: bottomAnchor, constant: yOffset),
            btn.widthAnchor.constraint(equalToConstant: title == "Start" ? 60 : 44),
            btn.heightAnchor.constraint(equalToConstant: 44)
        ])
    }

    private func setButton(_ mask: UInt16, _ down: Bool) {
        if down { buttons |= mask } else { buttons &= ~mask }
        pushState()
    }

    @objc private func handleStickPan(_ gesture: UIPanGestureRecognizer) {
        let loc = gesture.translation(in: stickBase)
        switch gesture.state {
        case .began, .changed:
            let dx = max(-stickRadius, min(stickRadius, loc.x))
            let dy = max(-stickRadius, min(stickRadius, loc.y))
            stickKnob.center = CGPoint(x: stickRadius + dx, y: stickRadius + dy)
            thumbLX = Int16((dx / stickRadius) * 32767.0)
            thumbLY = Int16((-dy / stickRadius) * 32767.0)
        default:
            stickKnob.center = CGPoint(x: stickRadius, y: stickRadius)
            thumbLX = 0
            thumbLY = 0
        }
        pushState()
    }

    private func pushState() {
        MafiaInput_SetVirtualState(buttons, leftTrigger, rightTrigger, thumbLX, thumbLY)
    }
}

private final class CallbackButton: UIButton {
    private let handler: (Bool) -> Void

    init(title: String, handler: @escaping (Bool) -> Void) {
        self.handler = handler
        super.init(frame: .zero)
        setTitle(title, for: .normal)
        setTitleColor(.white, for: .normal)
        titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        backgroundColor = UIColor(white: 1.0, alpha: 0.18)
        layer.cornerRadius = 22
        addTarget(self, action: #selector(onDown), for: .touchDown)
        addTarget(self, action: #selector(onUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func onDown() { handler(true); alpha = 0.9 }
    @objc private func onUp() { handler(false); alpha = 0.6 }
}
