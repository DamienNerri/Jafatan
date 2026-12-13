import Foundation

/// Configuration Supabase lue dans l'Info.plist, elle-même remplie par `Config/Secrets.xcconfig`
/// (non versionné). Aucune valeur n'est écrite dans le dépôt.
struct AppConfig: Equatable {
    let supabaseURL: URL
    let supabaseAnonKey: String

    static let urlKey = "SUPABASE_URL"
    static let anonKeyKey = "SUPABASE_ANON_KEY"

    /// Renvoie `nil` si une valeur manque ou si l'URL n'est pas une adresse http(s) valide.
    init?(url: String?, anonKey: String?) {
        let urlText = url?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let key = anonKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !urlText.isEmpty, !key.isEmpty,
              let parsed = URL(string: urlText),
              let scheme = parsed.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parsed.host, !host.isEmpty else {
            return nil
        }
        supabaseURL = parsed
        supabaseAnonKey = key
    }

    /// Lit la configuration du bundle de l'app ; `nil` si `Secrets.xcconfig` n'a pas été rempli.
    static func fromBundle(_ bundle: Bundle = .main) -> AppConfig? {
        AppConfig(
            url: bundle.object(forInfoDictionaryKey: urlKey) as? String,
            anonKey: bundle.object(forInfoDictionaryKey: anonKeyKey) as? String
        )
    }
}
