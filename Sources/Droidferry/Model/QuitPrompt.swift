/// What the dialog says when the window is closed or the app is quit.
enum QuitPrompt {
    static let title = "Quit Droidferry?"
    static let reminder = "For security, turn off USB debugging on the phone when you have finished. Open Settings on the phone and search for “USB debugging”."

    /// Nil when there is nothing to say, so a plain quit needs no dialog.
    static func detail(transfers: Int, sawDebugging: Bool, closingWindow: Bool) -> String? {
        var lines: [String] = []
        if transfers == 1 { lines.append("1 transfer is still running. Quitting stops it and removes the unfinished file.") }
        if transfers > 1 { lines.append("\(transfers) transfers are still running. Quitting stops them and removes the unfinished files.") }
        if closingWindow {
            lines.append(transfers > 0 ? "Keep Droidferry running to let them finish."
                                       : "You can keep Droidferry running and still drop files on its menu bar icon. Its Dock icon opens the window again.")
        }
        if sawDebugging { lines.append(reminder) }
        return lines.isEmpty ? nil : lines.joined(separator: "\n\n")
    }
}
