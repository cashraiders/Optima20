import SwiftUI
import UIKit

/// Shared night-watch palette. Ink is a light foreground on chart paper.
enum WakeInk {
    private static func rgb(_ value: Int) -> Color {
        Color(red: Double(value >> 16) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
    static let paper = rgb(0x131A24)
    static let surface = rgb(0x182230)
    static let navy = rgb(0xF5F7FA)
    static let orange = rgb(0xFF6B2B)
    static let signal = rgb(0xF57C00)
    static let onAccent = rgb(0x0B121C)
    static let teal = rgb(0x66DED0)
    static let muted = rgb(0xB4C3D2)
    static let line = rgb(0x354455)
    static let tint = rgb(0x19383F)
    static let peach = rgb(0x382820)
    static let sea = rgb(0x103044)
    static let waterline = rgb(0x347D91)
    static let rule = CGFloat(1)
    static let margin = CGFloat(20)
    static let corner = CGFloat(18)
    static let gap = CGFloat(12)
    static let touch = CGFloat(44)
    static let buttonRadius = CGFloat(14)
    static let instrument = Font.system(.caption, design: .monospaced, weight: .semibold)
    static let headline = Font.system(.title2, design: .rounded, weight: .bold)
    static let deckTitle = Font.system(.title, design: .rounded, weight: .bold)
    static let focusSeconds = 0.34
    static let cardShadow = onAccent.opacity(0.26)
}
