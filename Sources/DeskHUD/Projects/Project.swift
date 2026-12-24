import Foundation
import SwiftUI

struct GitState: Equatable {
    var branch: String          // "main", or "detached"
    var changes: Int            // modified / untracked files
    var ahead: Int
}

struct Project: Identifiable, Equatable {
    var id: String { url.path }
    let url: URL
    let folderName: String
    let stack: String
    let lastActivity: Date
    let activeDays: [Bool]      // 14 slots, the last one = today
    let git: GitState?
    var colorIndex = 0          // set by the scanner so colors don't repeat

    /// "my-cool-app" → "My Cool App"
    var displayName: String {
        // Drop trailing dates like "-2026-12-24"
        folderName
            .replacingOccurrences(of: #"[-_ ]?\d{4}[-_]\d{2}[-_]\d{2}$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    /// Two letters for the tile: initials of the first 2 words, or the first 2 letters.
    var monogram: String {
        let words = displayName.split(separator: " ").filter { $0.first?.isLetter == true || $0.first?.isNumber == true }
        if words.count >= 2 { return String(words[0].prefix(1) + words[1].prefix(1)).uppercased() }
        return String(displayName.prefix(2)).uppercased()
    }

    /// Stable color per project.
    var color: Color { Neon.palette[colorIndex % Neon.palette.count] }
}

enum Neon {
    // Categorical palette validated for dark backgrounds.
    static let blue   = Color(red: 0.200, green: 0.549, blue: 0.929)
    static let cyan   = Color(red: 0.000, green: 0.659, blue: 0.533)
    static let purple = Color(red: 0.596, green: 0.529, blue: 0.937)
    static let pink   = Color(red: 0.886, green: 0.302, blue: 0.545)
    static let orange = Color(red: 0.906, green: 0.400, blue: 0.141)
    static let yellow = Color(red: 0.824, green: 0.557, blue: 0.020)
    static let green  = Color(red: 0.039, green: 0.675, blue: 0.137)

    static let palette = [blue, purple, green, orange, cyan, pink, yellow]
    static let spectrum = [blue, purple, pink, orange, yellow, green]

}
