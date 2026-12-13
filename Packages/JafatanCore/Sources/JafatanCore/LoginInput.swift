import Foundation

/// Erreurs de saisie de l'écran de connexion, détectées avant tout appel réseau.
public enum LoginInputError: Error, Equatable {
    case emptyEmail
    case invalidEmail
    case invalidCode

    /// Message affiché à l'utilisateur (français, tutoiement).
    public var message: String {
        switch self {
        case .emptyEmail:
            return "Entre ton adresse e-mail pour continuer."
        case .invalidEmail:
            return "Cette adresse e-mail ne semble pas valide. Vérifie-la et réessaie."
        case .invalidCode:
            return "Le code contient \(LoginInput.codeLength) chiffres : vérifie ta saisie."
        }
    }
}

/// Validation de l'e-mail et du code à usage unique saisis pour se connecter.
public enum LoginInput {

    /// Longueur du code envoyé par e-mail.
    public static let codeLength = 6

    /// Longueur maximale d'une adresse e-mail (RFC 5321).
    public static let maxEmailLength = 254

    /// Normalise l'e-mail (espaces autour retirés, minuscules) et vérifie un format simple :
    /// `partie@domaine.ext`, sans espace, avec un seul « @ » et un domaine à au moins deux libellés.
    public static func normalizedEmail(_ raw: String) throws -> String {
        let email = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !email.isEmpty else { throw LoginInputError.emptyEmail }
        guard email.count <= maxEmailLength,
              !email.contains(where: { $0.isWhitespace }) else {
            throw LoginInputError.invalidEmail
        }

        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else { throw LoginInputError.invalidEmail }
        let local = parts[0]
        let domain = parts[1]
        guard !local.isEmpty else { throw LoginInputError.invalidEmail }

        let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2,
              labels.allSatisfy({ !$0.isEmpty }),
              let tld = labels.last, tld.count >= 2 else {
            throw LoginInputError.invalidEmail
        }
        return email
    }

    /// Nettoie le code (espaces retirés, ex. « 123 456 ») et vérifie qu'il contient exactement 6 chiffres.
    public static func normalizedCode(_ raw: String) throws -> String {
        let code = String(raw.filter { !$0.isWhitespace })
        let asciiDigits = Set("0123456789")
        guard code.count == codeLength, code.allSatisfy({ asciiDigits.contains($0) }) else {
            throw LoginInputError.invalidCode
        }
        return code
    }
}
