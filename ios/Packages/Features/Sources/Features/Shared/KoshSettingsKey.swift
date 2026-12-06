/// `UserDefaults` keys for non-sensitive display settings, read with `@AppStorage`.
/// Settings (step 7) writes them; any screen can read them.
public enum KoshSettingsKey {
    /// Show `₹ ••••••` instead of balances and amounts.
    public static let hideBalances = "hideBalances"
}
