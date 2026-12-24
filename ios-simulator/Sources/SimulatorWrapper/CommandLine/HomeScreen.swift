import CoreGraphics
import Foundation
import ImageIO

// Waiting for the home screen. simctl has no command for that: this asks the device whether it has started, and then looks
// at pictures of its screen.

extension SimctlCommandLine {
    func waitForHomeScreen(on id: Simulator.Device.ID) async throws(Simulator.Error) {
        let device = try await checkBooted(id)
        try await withSimulatorErrors {
            try await withTimeLimit(settings.longTimeout) {
                let begin = ContinuousClock.now
                var started: ContinuousClock.Instant?
                var hasWaited = false
                while true {
                    // Asked before each picture: it also tells that the device was shut down, and simctl would wait a minute for
                    // a picture then.
                    if try await hasStarted(id), started == nil { started = .now }
                    // A picture can take 5 seconds while a device starts. An OS that never says that it has started gets some
                    // time, and then the picture alone decides.
                    if started != nil || begin.secondsAgo > settings.timeout, try await showsHomeScreen(device) { break }
                    // The logo goes a second or two after the start. What stays that way is an app, or a device that is locked.
                    if let started, started.secondsAgo > settings.timeout { return }
                    hasWaited = true
                    try await Task.sleep(for: .milliseconds(250))
                }
                // A new home screen fades in, and its wallpaper comes last.
                if hasWaited { try await Task.sleep(for: .seconds(1)) }
            }
        }
    }

    /// Whether the device says that it has started. iOS announces that, and leaves the number of its home screen's process with
    /// the announcement. Until then the number is 0.
    private func hasStarted(_ id: Simulator.Device.ID) async throws(Simulator.Error) -> Bool {
        do {
            let answer = try await run(["spawn", id.uuidString, "notifyutil", "-g", "com.apple.springboard.finishedstartup"]).text
            return answer.split(separator: " ").last.flatMap { Int($0) } ?? 0 != 0
        } catch .failed {
            // Its OS doesn't have this tool.
            return false
        }
    }

    /// Whether something is lit at an edge of one of its screens.
    private func showsHomeScreen(_ device: Simulator.Device) async throws(Simulator.Error) -> Bool {
        for display in Simulator.Screen.allCases.compactMap(device.display) {
            do {
                if try await withPNG(of: device.id, display, isLitAtAnEdge) { return true }
            } catch .timedOut {
                // The next one may be faster.
            }
        }
        return false
    }
}

/// Whether something is lit in the outer tenth of this picture, on any side. While a device starts, all is black but the
/// middle, with the Apple logo and at times a bar or a wheel. A home screen has the time and the dock at its edges, and mostly
/// a wallpaper.
private func isLitAtAnEdge(_ picture: URL) -> Bool {
    guard let source = CGImageSourceCreateWithURL(picture as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return false }
    let all = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    var brightness = [UInt8](repeating: 0, count: image.width * image.height)
    return brightness.withUnsafeMutableBytes { pixels in
        guard let gray = CGContext(
            data: pixels.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return false }
        gray.draw(image, in: all)
        gray.setFillColor(gray: 0, alpha: 1)
        gray.fill(all.insetBy(dx: all.width / 10, dy: all.height / 10))
        return pixels.contains { $0 > 16 }
    }
}

extension ContinuousClock.Instant {
    /// How long ago this was, in seconds.
    fileprivate var secondsAgo: TimeInterval { duration(to: .now) / .seconds(1) }
}
