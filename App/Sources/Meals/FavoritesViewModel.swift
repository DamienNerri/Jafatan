import Foundation
import JafatanCore

/// Une recette favorite prête à afficher, avec ses valeurs par portion calculées en code.
struct FavoriteRowModel: Identifiable, Equatable {
    let recipe: Recipe
    /// Valeurs d'une portion (`nil` si le calcul est impossible).
    let valuesPerServing: NutritionValues?

    var id: Int { recipe.id }
    var title: String { recipe.title }
    var durationText: String { "\(recipe.durationMinutes) min" }
}

/// État des recettes favorites, partagé par la liste des favoris, le cœur du détail d'une recette
/// et la feuille « Mettre une recette favorite ».
///
/// Au chargement, les favoris en cache de ce compte s'affichent tout de suite (mode hors ligne),
/// puis la liste est relue sur le serveur. Ajouter ou retirer un favori demande le réseau : hors
/// ligne, la bascule est refusée avec un message (pas de file d'attente).
@MainActor
final class FavoritesViewModel: ObservableObject {
    static let offlineMessage = "Hors ligne : tu consultes tes favoris enregistrés."
    static let emptyMessage = "Pas encore de favori : tape le cœur sur une recette qui te plaît !"

    @Published private(set) var favorites: FavoriteRecipes?
    @Published private(set) var isLoading = false
    /// `true` quand le serveur n'a pas pu être joint et que la liste affichée vient du cache.
    @Published private(set) var isOffline = false
    @Published private(set) var errorMessage: String?

    private let service: FavoritesService?
    private let store: FavoritesStore
    private let ownerId: UUID
    private let now: () -> Date

    init(
        ownerId: UUID,
        service: FavoritesService?,
        store: FavoritesStore,
        now: @escaping () -> Date = Date.init
    ) {
        self.ownerId = ownerId
        self.service = service
        self.store = store
        self.now = now
        self.favorites = store.cachedFavorites(for: ownerId)
    }

    /// Lignes à afficher (la plus récente d'abord).
    var rows: [FavoriteRowModel] {
        guard let favorites else { return [] }
        return favorites.recipes.map {
            FavoriteRowModel(recipe: $0, valuesPerServing: favorites.valuesPerServing(of: $0))
        }
    }

    /// `true` si la liste est connue et vide.
    var isEmpty: Bool { favorites?.recipes.isEmpty ?? false }

    func isFavorite(_ recipeId: Int) -> Bool {
        favorites?.contains(recipeId: recipeId) ?? false
    }

    /// Affiche le cache de ce compte, puis relit les favoris sur le serveur.
    /// Sans réseau, le cache reste affiché avec un bandeau discret.
    func load() async {
        if favorites == nil { favorites = store.cachedFavorites(for: ownerId) }
        guard let service else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let list = try await service.list()
            show(list)
            isOffline = false
            errorMessage = nil
        } catch {
            let serviceError = error as? MealPlanServiceError ?? .unknown
            isOffline = serviceError == .network
            if favorites == nil { errorMessage = serviceError.message }
        }
    }

    /// Ajoute (`true`) ou retire (`false`) la recette des favoris sur le serveur, puis met à jour la
    /// liste et le cache. Lève une `MealPlanServiceError` en cas d'échec (la liste ne change pas).
    func setFavorite(_ recipe: Recipe, foods: [Food], _ isFavorite: Bool) async throws {
        guard let service else { throw MealPlanServiceError.network }
        do {
            if isFavorite {
                try await service.add(recipeId: recipe.id)
            } else {
                try await service.remove(recipeId: recipe.id)
            }
        } catch {
            throw error as? MealPlanServiceError ?? .unknown
        }
        isOffline = false
        let current = favorites ?? .empty
        show(isFavorite ? current.adding(recipe, foods: foods) : current.removing(recipeId: recipe.id))
    }

    func dismissError() {
        errorMessage = nil
    }

    private func show(_ list: FavoriteRecipes) {
        favorites = list
        try? store.save(CachedFavorites(ownerId: ownerId, favorites: list, savedAt: now()))
    }
}
