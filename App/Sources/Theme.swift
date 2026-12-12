import SwiftUI

/// Couleurs de la charte, toutes définies dans le catalogue d'assets (variantes claire et sombre).
extension Color {
    static let jafBackground = Color("Background")
    static let jafCard = Color("Card")
    static let jafTextPrimary = Color("TextPrimary")
    static let jafTextSecondary = Color("TextSecondary")
    static let jafSuccess = Color("Success")
    static let jafAlert = Color("Alert")
    static let jafProtein = Color("Protein")
    static let jafCarbs = Color("Carbs")
    static let jafFat = Color("Fat")
}

extension Font {
    /// SF Pro Rounded en gras pour les chiffres importants, avec Dynamic Type.
    static func jafNumber(_ style: Font.TextStyle) -> Font {
        .system(style, design: .rounded).bold()
    }
}

/// Carte de la charte : coins arrondis de 16 pt, sans bordure.
struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.jafCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

extension View {
    func jafCardStyle() -> some View {
        modifier(CardBackground())
    }
}
