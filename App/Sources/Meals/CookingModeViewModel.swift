import Foundation
import JafatanCore

/// État du mode cuisine : une étape à la fois, ingrédients de l'étape rappelés, écran toujours allumé
/// entre `start()` et `stop()`. Aucun réseau : tout vient de la recette déjà chargée (plan ou favoris en cache).
@MainActor
final class CookingModeViewModel: ObservableObject {
    static let finishLabel = "Terminé, bon appétit !"
    static let nextLabel = "Suivant"
    static let previousLabel = "Précédent"
    static let emptyText = "Cette recette n'a pas d'étape. Laisse-toi guider par les ingrédients !"

    let title: String
    let steps: [StepLine]
    let ingredients: [IngredientLine]

    @Published private(set) var session: CookingSession
    /// `true` une fois la recette terminée (la vue se ferme).
    @Published private(set) var isFinished = false

    private let screen: ScreenAwakeControlling
    /// Valeur de la veille avant `start()` ; `nil` hors du mode cuisine.
    private var previousIdleTimerDisabled: Bool?
    /// Indices des ingrédients cités, étape par étape (calculés une fois).
    private let mentions: [[Int]]

    init(title: String, steps: [StepLine], ingredients: [IngredientLine], screen: ScreenAwakeControlling) {
        self.title = title
        self.steps = steps
        self.ingredients = ingredients
        self.screen = screen
        self.session = CookingSession(stepCount: steps.count)
        let names = ingredients.map(\.name)
        self.mentions = steps.map { StepIngredients.ingredientsMentioned(in: $0.text, ingredients: names) }
    }

    // MARK: - Écran toujours allumé

    /// Empêche la mise en veille et mémorise la valeur d'avant. Sans effet si déjà démarré.
    func start() {
        guard previousIdleTimerDisabled == nil else { return }
        previousIdleTimerDisabled = screen.isIdleTimerDisabled
        screen.isIdleTimerDisabled = true
    }

    /// Rétablit la valeur d'avant `start()`. Sans effet si le mode n'est pas démarré (double appel).
    func stop() {
        guard let previous = previousIdleTimerDisabled else { return }
        screen.isIdleTimerDisabled = previous
        previousIdleTimerDisabled = nil
    }

    // MARK: - Navigation

    var currentIndex: Int { session.index }
    var isEmpty: Bool { session.isEmpty }
    var progressText: String { session.progressText }
    var canGoBack: Bool { !session.isFirst }
    var canGoForward: Bool { !session.isLast }

    var currentStepText: String {
        steps.indices.contains(session.index) ? steps[session.index].text : Self.emptyText
    }

    /// Libellé du bouton principal : « Suivant », ou « Terminé, bon appétit ! » sur la dernière étape.
    var primaryLabel: String { session.isLast ? Self.finishLabel : Self.nextLabel }

    /// Ingrédients cités dans l'étape affichée (vide : la vue propose « Voir tous les ingrédients »).
    var stepIngredients: [IngredientLine] { stepIngredients(at: session.index) }

    func stepIngredients(at index: Int) -> [IngredientLine] {
        guard mentions.indices.contains(index) else { return [] }
        return mentions[index].map { self.ingredients[$0] }
    }

    func next() { session.next() }

    func previous() { session.previous() }

    /// Glissement de page : va à l'étape `index` (ramenée dans les bornes).
    func go(to index: Int) { session.go(to: index) }

    /// Bouton principal : étape suivante, ou fin de la recette sur la dernière étape.
    func primaryAction() {
        if session.isLast {
            finish()
        } else {
            session.next()
        }
    }

    /// Termine la recette : rétablit la veille et demande la fermeture.
    func finish() {
        stop()
        isFinished = true
    }
}
