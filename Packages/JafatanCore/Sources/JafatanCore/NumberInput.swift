import Foundation

/// Lecture des nombres saisis par l'utilisateur (virgule française acceptée).
public enum NumberInput {

    /// « 72,5 », « 72.5 » ou « 72 » donnent 72,5 / 72,5 / 72. Renvoie `nil` si ce n'est pas un nombre fini.
    public static func decimal(_ text: String) -> Double? {
        let cleaned = clean(text).replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }

    /// Nombre entier (âge). « 30 » donne 30 ; « 30,5 » ou « abc » donnent `nil`.
    public static func integer(_ text: String) -> Int? {
        let cleaned = clean(text)
        guard !cleaned.isEmpty else { return nil }
        return Int(cleaned)
    }

    /// Formate une valeur pour la réafficher dans un champ : « 80 » ou « 72,5 ».
    public static func format(_ value: Double) -> String {
        if value == value.rounded() {
            return String(Int(value))
        }
        let rounded = (value * 10).rounded() / 10
        return String(rounded).replacingOccurrences(of: ".", with: ",")
    }

    private static func clean(_ text: String) -> String {
        let spaces: Set<Character> = [" ", "\u{00A0}", "\u{202F}", "\t", "\n"]
        return String(text.filter { !spaces.contains($0) })
    }
}
