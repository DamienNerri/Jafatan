import Foundation

/// Une ligne d'une liste de courses enregistrée : un article calculé depuis les repas prévus, ou un
/// article ajouté à la main. Élément du tableau JSON `shopping_lists.items`.
public struct ShoppingLine: Codable, Equatable, Identifiable, Sendable {
    /// Identifiant stable : `food-<id aliment>-<famille d'unités>` pour un article calculé,
    /// `manual-<uuid>` pour un article ajouté à la main.
    public let id: String
    /// Aliment de la base (`nil` pour un article ajouté à la main).
    public let foodId: Int?
    public let name: String
    /// Quantité achetable calculée en code (`nil` pour un article ajouté à la main).
    public let quantity: Double?
    public let unit: IngredientUnit?
    public let aisle: StoreAisle
    public let checked: Bool
    public let manual: Bool

    public init(
        id: String,
        foodId: Int?,
        name: String,
        quantity: Double?,
        unit: IngredientUnit?,
        aisle: StoreAisle,
        checked: Bool = false,
        manual: Bool = false
    ) {
        self.id = id
        self.foodId = foodId
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.aisle = aisle
        self.checked = checked
        self.manual = manual
    }

    /// Ligne d'un article calculé.
    public init(item: ShoppingItem) {
        self.init(
            id: "food-\(item.food.id)-\(ShoppingListCalculator.familyCode(item.unit))",
            foodId: item.food.id,
            name: item.food.name,
            quantity: item.quantity,
            unit: item.unit,
            aisle: item.food.aisle
        )
    }

    /// La même ligne, cochée ou non.
    public func with(checked: Bool) -> ShoppingLine {
        ShoppingLine(id: id, foodId: foodId, name: name, quantity: quantity, unit: unit,
                     aisle: aisle, checked: checked, manual: manual)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case foodId = "food_id"
        case name
        case quantity
        case unit
        case aisle
        case checked
        case manual
    }
}

/// Un rayon de la liste enregistrée et ses lignes, dans l'ordre d'affichage.
public struct ShoppingLineSection: Equatable, Sendable {
    public let aisle: StoreAisle
    public let lines: [ShoppingLine]

    public init(aisle: StoreAisle, lines: [ShoppingLine]) {
        self.aisle = aisle
        self.lines = lines
    }
}

/// Liste de courses enregistrée sur l'iPhone (consultable hors ligne) et sur le serveur
/// (table `shopping_lists`). Les quantités viennent de `ShoppingListCalculator` (règle n°3).
public struct SavedShoppingList: Codable, Equatable, Sendable {
    /// Longueur maximale du nom d'un article ajouté à la main, en caractères.
    public static let maxNameLength = 60
    /// Nombre maximal de lignes d'une liste (même borne que la table `shopping_lists`).
    public static let maxLines = 300
    /// Rayon d'un article ajouté à la main.
    public static let manualAisle = StoreAisle.grocery

    /// Identifiant de la ligne `shopping_lists`, créé sur l'iPhone pour pouvoir enregistrer hors ligne.
    public let id: UUID
    /// Compte propriétaire : un autre compte connecté sur le même iPhone ne la voit pas.
    public let ownerId: UUID
    /// Date des courses : premier jour (inclus) de la période couverte.
    public let shoppingDate: PlanDay
    /// Nombre de jours de repas couverts (1 à 14).
    public let days: Int
    public let lines: [ShoppingLine]
    /// Dernière modification (le dernier écrit gagne).
    public let updatedAt: Date
    /// `true` tant que la dernière modification n'a pas été envoyée au serveur.
    public let needsSync: Bool

    public init(
        id: UUID,
        ownerId: UUID,
        shoppingDate: PlanDay,
        days: Int,
        lines: [ShoppingLine],
        updatedAt: Date,
        needsSync: Bool
    ) {
        self.id = id
        self.ownerId = ownerId
        self.shoppingDate = shoppingDate
        self.days = days
        self.lines = lines
        self.updatedAt = updatedAt
        self.needsSync = needsSync
    }

    /// Nouvelle liste générée depuis les rayons calculés, rien de coché, à envoyer au serveur.
    public init(id: UUID, ownerId: UUID, period: ShoppingPeriod, sections: [ShoppingSection], updatedAt: Date) {
        self.init(
            id: id,
            ownerId: ownerId,
            shoppingDate: period.start,
            days: period.days,
            lines: sections.flatMap { $0.items.map(ShoppingLine.init(item:)) },
            updatedAt: updatedAt,
            needsSync: true
        )
    }

    public var period: ShoppingPeriod { ShoppingPeriod(start: shoppingDate, days: days) }

    public var checkedCount: Int { lines.filter(\.checked).count }

    /// Lignes regroupées par rayon (ordre de `StoreAisle.allCases`, rayons vides omis) ; dans un
    /// rayon, les articles calculés dans leur ordre puis les articles ajoutés à la main.
    public var sections: [ShoppingLineSection] {
        StoreAisle.allCases.compactMap { aisle in
            let inAisle = lines.filter { $0.aisle == aisle }
            guard !inAisle.isEmpty else { return nil }
            return ShoppingLineSection(
                aisle: aisle,
                lines: inAisle.filter { !$0.manual } + inAisle.filter(\.manual)
            )
        }
    }

    /// La liste avec la ligne `lineId` cochée ou décochée, à envoyer au serveur.
    /// Identifiant inconnu : la liste est renvoyée telle quelle.
    public func toggling(_ lineId: String, at date: Date) -> SavedShoppingList {
        guard let index = lines.firstIndex(where: { $0.id == lineId }) else { return self }
        var updated = lines
        updated[index] = lines[index].with(checked: !lines[index].checked)
        return replacing(lines: updated, at: date)
    }

    /// La liste avec un article ajouté à la main (rayon « Épicerie », pas de quantité), à envoyer
    /// au serveur. Le nom est rogné ; vide ou trop long, il est refusé.
    public func addingManual(name: String, id lineId: UUID, at date: Date) throws -> SavedShoppingList {
        let cleaned = try Self.validatedName(name)
        guard lines.count < Self.maxLines else { throw ShoppingListError.tooManyItems }
        let line = ShoppingLine(
            id: "manual-\(lineId.uuidString.lowercased())",
            foodId: nil,
            name: cleaned,
            quantity: nil,
            unit: nil,
            aisle: Self.manualAisle,
            manual: true
        )
        return replacing(lines: lines + [line], at: date)
    }

    /// La même liste, marquée envoyée (ou non) au serveur.
    public func with(needsSync: Bool) -> SavedShoppingList {
        SavedShoppingList(id: id, ownerId: ownerId, shoppingDate: shoppingDate, days: days,
                          lines: lines, updatedAt: updatedAt, needsSync: needsSync)
    }

    /// Nom d'un article ajouté à la main : rogné, non vide, `maxNameLength` caractères au plus.
    public static func validatedName(_ name: String) throws -> String {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw ShoppingListError.emptyItemName }
        guard cleaned.count <= maxNameLength else { throw ShoppingListError.itemNameTooLong }
        return cleaned
    }

    private func replacing(lines newLines: [ShoppingLine], at date: Date) -> SavedShoppingList {
        SavedShoppingList(id: id, ownerId: ownerId, shoppingDate: shoppingDate, days: days,
                          lines: newLines, updatedAt: date, needsSync: true)
    }
}

/// Ligne de la table `shopping_lists`. `user_id` n'est pas envoyé : le serveur prend `auth.uid()`
/// et la RLS empêche d'écrire pour un autre compte.
public struct ShoppingListRow: Codable, Equatable, Sendable {
    public let id: UUID
    public let shoppingDate: PlanDay
    public let days: Int
    public let items: [ShoppingLine]
    public let updatedAt: Date

    public init(id: UUID, shoppingDate: PlanDay, days: Int, items: [ShoppingLine], updatedAt: Date) {
        self.id = id
        self.shoppingDate = shoppingDate
        self.days = days
        self.items = items
        self.updatedAt = updatedAt
    }

    public init(_ list: SavedShoppingList) {
        self.init(id: list.id, shoppingDate: list.shoppingDate, days: list.days,
                  items: list.lines, updatedAt: list.updatedAt)
    }

    /// La liste enregistrée correspondante, à jour avec le serveur.
    public func list(ownerId: UUID) -> SavedShoppingList {
        SavedShoppingList(id: id, ownerId: ownerId, shoppingDate: shoppingDate, days: days,
                          lines: items, updatedAt: updatedAt, needsSync: false)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case shoppingDate = "shopping_date"
        case days
        case items
        case updatedAt = "updated_at"
    }
}

/// Stockage local de la dernière liste de courses (consultable hors ligne).
public protocol ShoppingListStore {
    /// Renvoie la liste enregistrée, ou `nil` s'il n'y en a pas.
    func load() throws -> SavedShoppingList?
    func save(_ list: SavedShoppingList) throws
    func delete() throws
}

extension ShoppingListStore {
    /// La liste de ce compte, ou `nil` (aucune liste, fichier illisible ou autre compte).
    public func list(for ownerId: UUID) -> SavedShoppingList? {
        guard let list = try? load(), list.ownerId == ownerId else { return nil }
        return list
    }
}

/// Stockage local dans un fichier JSON (même modèle que `FileMealPlanStore`).
public struct FileShoppingListStore: ShoppingListStore, Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() throws -> SavedShoppingList? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode(SavedShoppingList.self, from: data)
    }

    public func save(_ list: SavedShoppingList) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(list).write(to: fileURL, options: .atomic)
    }

    public func delete() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }
}
