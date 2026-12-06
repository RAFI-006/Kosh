extension AssistantTools {
    /// `openScreen`: matches words like "history" or "scan" to a screen.
    /// UI only: the user still taps the button it produces.
    public func screen(named word: String) -> AppScreen? {
        switch word.lowercased() {
        case "transactions", "history", "payments": .transactions
        case "requests": .requests
        case "qr", "scan", "scanner", "code": .qr
        case "insights", "spending": .insights
        case "settings", "security": .settings
        default: nil
        }
    }
}
