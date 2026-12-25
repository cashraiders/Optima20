import Foundation

enum KeelSessionVault {
    static var lastViewportURL: String {
        get { UserDefaults.standard.string(forKey: KeelLexicon.vaultURL) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: KeelLexicon.vaultURL) }
    }

    static var isFirstLaunch: Bool {
        get {
            if UserDefaults.standard.object(forKey: KeelLexicon.vaultLaunch) == nil { return true }
            return UserDefaults.standard.bool(forKey: KeelLexicon.vaultLaunch)
        }
        set { UserDefaults.standard.set(newValue, forKey: KeelLexicon.vaultLaunch) }
    }
}
