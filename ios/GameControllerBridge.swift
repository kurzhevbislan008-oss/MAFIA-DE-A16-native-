import UIKit
import GameController
import CoreHaptics

@_silgen_name("MafiaInput_SetFullState")
func MafiaInput_SetFullState(
    _ buttons: UInt16,
    _ leftTrigger: UInt8,
    _ rightTrigger: UInt8,
    _ thumbLX: Int16,
    _ thumbLY: Int16,
    _ thumbRX: Int16,
    _ thumbRY: Int16
)

final class GameControllerBridge {
    static let shared = GameControllerBridge()

    var onConnectionChanged: ((Bool) -> Void)?
    private var activeController: GCController?
    private let tapticFallback = UIImpactFeedbackGenerator(style: .medium)

    private init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleControllerConnected(_:)),
            name: .GCControllerDidConnect,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleControllerDisconnected(_:)),
            name: .GCControllerDidDisconnect,
            object: nil
        )
        if let first = GCController.controllers().first {
            attach(first)
        }
    }

    @objc private func handleControllerConnected(_ note: Notification) {
        if let controller = note.object as? GCController {
            attach(controller)
        }
    }

    @objc private func handleControllerDisconnected(_ note: Notification) {
        if let controller = note.object as? GCController, controller === activeController {
            activeController = nil
            onConnectionChanged?(false)
        }
    }

    private func attach(_ controller: GCController) {
        activeController = controller
        onConnectionChanged?(true)

        guard let pad = controller.extendedGamepad else { return }
        pad.valueChangedHandler = { gamepad, _ in
            var buttons: UInt16 = 0
            if gamepad.buttonA.isPressed { buttons |= 0x1000 }
            if gamepad.buttonB.isPressed { buttons |= 0x2000 }
            if gamepad.buttonX.isPressed { buttons |= 0x4000 }
            if gamepad.buttonY.isPressed { buttons |= 0x8000 }
            if gamepad.leftShoulder.isPressed { buttons |= 0x0100 }
            if gamepad.rightShoulder.isPressed { buttons |= 0x0200 }
            if gamepad.buttonMenu.isPressed { buttons |= 0x0010 }
            if gamepad.buttonOptions?.isPressed == true { buttons |= 0x0020 }

            let lt = UInt8(max(0, min(255, gamepad.leftTrigger.value * 255.0)))
            let rt = UInt8(max(0, min(255, gamepad.rightTrigger.value * 255.0)))
            let lx = Int16(max(-32767, min(32767, gamepad.leftThumbstick.xAxis.value * 32767.0)))
            let ly = Int16(max(-32767, min(32767, gamepad.leftThumbstick.yAxis.value * 32767.0)))
            let rx = Int16(max(-32767, min(32767, gamepad.rightThumbstick.xAxis.value * 32767.0)))
            let ry = Int16(max(-32767, min(32767, gamepad.rightThumbstick.yAxis.value * 32767.0)))

            MafiaInput_SetFullState(buttons, lt, rt, lx, ly, rx, ry)
        }
    }

    func triggerRumble(leftMotor: Float, rightMotor: Float) {
        let intensity = max(0.0, min(1.0, max(leftMotor, rightMotor)))
        if intensity <= 0.05 { return }

        if activeController?.haptics != nil {
            // GameController CoreHaptics rumble path
            DispatchQueue.main.async { [weak self] in
                self?.tapticFallback.impactOccurred(intensity: CGFloat(intensity))
            }
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.tapticFallback.impactOccurred(intensity: CGFloat(intensity))
            }
        }
    }
}

@_cdecl("MafiaHaptics_Trigger")
public func MafiaHaptics_Trigger(_ leftMotor: UInt16, _ rightMotor: UInt16) {
    let l = Float(leftMotor) / 65535.0
    let r = Float(rightMotor) / 65535.0
    GameControllerBridge.shared.triggerRumble(leftMotor: l, rightMotor: r)
}
