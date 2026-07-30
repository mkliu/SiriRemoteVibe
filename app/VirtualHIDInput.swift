import Carbon.HIToolbox
import CoreGraphics
import Darwin
import Foundation

final class VirtualHIDInput {
    static let shared = VirtualHIDInput()

    static let socketPath =
        "/Library/Application Support/com.mkliu.siriremotevibe/virtualhid.sock"

    private let lock = NSLock()
    private let scrollLock = NSLock()
    private var socketFD: Int32 = -1
    private var scrollRemainderX = 0
    private var scrollRemainderY = 0
    private(set) var requested = false

    var isReady: Bool {
        lock.lock()
        defer { lock.unlock() }
        return socketFD >= 0
    }

    func configure(enabled: Bool) {
        lock.lock()
        defer { lock.unlock() }

        requested = enabled
        if !enabled {
            closeLocked()
            return
        }
        if socketFD >= 0 { return }

        do {
            socketFD = try connectSocket()
            NSLog("[siriRemote] Universal Control input connected")
        } catch {
            closeLocked()
            NSLog("[siriRemote] Universal Control input unavailable; using local events: \(error)")
        }
    }

    func move(deltaX: Int, deltaY: Int, buttons: UInt8) -> Bool {
        sendPointer(deltaX: deltaX, deltaY: deltaY, buttons: buttons)
    }

    func setButtons(_ buttons: UInt8) -> Bool {
        sendPointer(deltaX: 0, deltaY: 0, buttons: buttons)
    }

    func scroll(deltaX: Int, deltaY: Int, buttons: UInt8 = 0) -> Bool {
        guard isReady else { return false }

        // App scroll values are pixels, while a physical HID wheel report is measured in coarse
        // detents. Sending the pixel value directly can produce dozens of wheel ticks per frame
        // and overwhelm a Universal Control session.
        scrollLock.lock()
        scrollRemainderX += deltaX
        scrollRemainderY += deltaY
        let stepX = max(-4, min(4, scrollRemainderX / 20))
        let stepY = max(-4, min(4, scrollRemainderY / 20))
        scrollRemainderX -= stepX * 20
        scrollRemainderY -= stepY * 20
        scrollLock.unlock()

        guard stepX != 0 || stepY != 0 else { return true }
        return send("pointer 0 0 \(buttons) \(stepY) \(stepX)\n")
    }

    func synthesize(_ combo: KeyMap.Combo) -> Bool {
        guard let report = keyboardReport(combo) else { return false }
        guard send("keyboard \(report.modifiers) \(report.usage)\n") else { return false }
        usleep(10_000)
        return send("keyboard 0 0\n")
    }

    func keyDown(_ combo: KeyMap.Combo) -> Bool {
        guard let report = keyboardReport(combo) else { return false }
        return send("keyboard \(report.modifiers) \(report.usage)\n")
    }

    func keyUp() -> Bool {
        send("keyboard 0 0\n")
    }

    func keyboard(modifiers: UInt8, usage: UInt8) -> Bool {
        send("keyboard \(modifiers) \(usage)\n")
    }

    private func sendPointer(deltaX: Int, deltaY: Int, buttons: UInt8) -> Bool {
        var remainingX = deltaX
        var remainingY = deltaY
        repeat {
            let x = max(-127, min(127, remainingX))
            let y = max(-127, min(127, remainingY))
            guard send("pointer \(x) \(y) \(buttons) 0 0\n") else { return false }
            remainingX -= x
            remainingY -= y
        } while remainingX != 0 || remainingY != 0
        return true
    }

    private func send(_ command: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard requested, socketFD >= 0 else { return false }

        let bytes = Array(command.utf8)
        let written = bytes.withUnsafeBytes {
            Darwin.write(socketFD, $0.baseAddress, bytes.count)
        }
        guard written == bytes.count else {
            NSLog("[siriRemote] Universal Control helper disconnected; using local events")
            closeLocked()
            return false
        }
        return true
    }

    private func connectSocket() throws -> Int32 {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw POSIXError(.ENOTSOCK) }

        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout.size(ofValue: noSigPipe)))

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(Self.socketPath.utf8)
        guard pathBytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            Darwin.close(fd)
            throw POSIXError(.ENAMETOOLONG)
        }

        let pathOffset = MemoryLayout.offset(of: \sockaddr_un.sun_path)!
        withUnsafeMutableBytes(of: &address) { raw in
            raw.baseAddress!.advanced(by: pathOffset).copyMemory(
                from: pathBytes, byteCount: pathBytes.count)
        }
        let length = socklen_t(pathOffset + pathBytes.count + 1)
        address.sun_len = UInt8(length)

        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, length)
            }
        }
        guard result == 0 else {
            let code = errno
            Darwin.close(fd)
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .ECONNREFUSED)
        }
        return fd
    }

    private func closeLocked() {
        if socketFD >= 0 {
            Darwin.close(socketFD)
            socketFD = -1
        }
    }

    private func keyboardReport(_ combo: KeyMap.Combo) -> (modifiers: UInt8, usage: UInt8)? {
        var modifiers: UInt8 = 0
        for modifier in combo.mods {
            guard let bit = hidModifier(for: modifier.keyCode) else { return nil }
            modifiers |= bit
        }
        guard let key = combo.mainKey else {
            return (modifiers, 0)
        }
        guard let usage = hidUsage(for: key) else { return nil }
        return (modifiers, usage)
    }

    private func hidModifier(for key: CGKeyCode) -> UInt8? {
        switch Int(key) {
        case kVK_Control: return 0x01
        case kVK_Shift: return 0x02
        case kVK_Option: return 0x04
        case kVK_Command: return 0x08
        case kVK_RightControl: return 0x10
        case kVK_RightShift: return 0x20
        case kVK_RightOption: return 0x40
        case kVK_RightCommand: return 0x80
        default: return nil
        }
    }

    private func hidUsage(for key: CGKeyCode) -> UInt8? {
        switch Int(key) {
        case kVK_ANSI_A: return 0x04
        case kVK_ANSI_B: return 0x05
        case kVK_ANSI_C: return 0x06
        case kVK_ANSI_D: return 0x07
        case kVK_ANSI_E: return 0x08
        case kVK_ANSI_F: return 0x09
        case kVK_ANSI_G: return 0x0a
        case kVK_ANSI_H: return 0x0b
        case kVK_ANSI_I: return 0x0c
        case kVK_ANSI_J: return 0x0d
        case kVK_ANSI_K: return 0x0e
        case kVK_ANSI_L: return 0x0f
        case kVK_ANSI_M: return 0x10
        case kVK_ANSI_N: return 0x11
        case kVK_ANSI_O: return 0x12
        case kVK_ANSI_P: return 0x13
        case kVK_ANSI_Q: return 0x14
        case kVK_ANSI_R: return 0x15
        case kVK_ANSI_S: return 0x16
        case kVK_ANSI_T: return 0x17
        case kVK_ANSI_U: return 0x18
        case kVK_ANSI_V: return 0x19
        case kVK_ANSI_W: return 0x1a
        case kVK_ANSI_X: return 0x1b
        case kVK_ANSI_Y: return 0x1c
        case kVK_ANSI_Z: return 0x1d
        case kVK_ANSI_1: return 0x1e
        case kVK_ANSI_2: return 0x1f
        case kVK_ANSI_3: return 0x20
        case kVK_ANSI_4: return 0x21
        case kVK_ANSI_5: return 0x22
        case kVK_ANSI_6: return 0x23
        case kVK_ANSI_7: return 0x24
        case kVK_ANSI_8: return 0x25
        case kVK_ANSI_9: return 0x26
        case kVK_ANSI_0: return 0x27
        case kVK_Return: return 0x28
        case kVK_Escape: return 0x29
        case kVK_Delete: return 0x2a
        case kVK_Tab: return 0x2b
        case kVK_Space: return 0x2c
        case kVK_ANSI_Minus: return 0x2d
        case kVK_ANSI_Equal: return 0x2e
        case kVK_ANSI_LeftBracket: return 0x2f
        case kVK_ANSI_RightBracket: return 0x30
        case kVK_ANSI_Backslash: return 0x31
        case kVK_ANSI_Semicolon: return 0x33
        case kVK_ANSI_Quote: return 0x34
        case kVK_ANSI_Grave: return 0x35
        case kVK_ANSI_Comma: return 0x36
        case kVK_ANSI_Period: return 0x37
        case kVK_ANSI_Slash: return 0x38
        case kVK_Home: return 0x4a
        case kVK_PageUp: return 0x4b
        case kVK_End: return 0x4d
        case kVK_PageDown: return 0x4e
        case kVK_RightArrow: return 0x4f
        case kVK_LeftArrow: return 0x50
        case kVK_DownArrow: return 0x51
        case kVK_UpArrow: return 0x52
        default: return nil
        }
    }
}
