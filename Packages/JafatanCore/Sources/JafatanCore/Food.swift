/// Rayon de magasin d'un aliment (sert aussi à trier la liste de courses).
/// Les rawValue sont celles de la colonne `foods.aisle` côté Supabase.
public enum StoreAisle: String, Codable, CaseIterable, Sendable {
    case fruitsVegetables
    case meatFish
    case dairyEggs
    case bakery
    case grocery
    case frozen
    case drinks
    case condiments

    /// Libellé affiché dans l'app.
    public var label: String {
        switch self {
        case .fruitsVegetables: return "Fruits et légumes"
        case .meatFish: return "Viandes et poissons"
        case .dairyEggs: return "Produits laitiers et œufs"
        case .bakery: return "Boulangerie"
        case .grocery: return "Épicerie"
        case .frozen: return "Surgelés"
        case .drinks: return "Boissons"
        case .condiments: return "Condiments et sauces"
        }
    }
}

/// Un aliment de la base nutritionnelle (table `foods`, données Ciqual).
/// Toutes les valeurs nutritionnelles sont exprimées pour 100 g d'aliment.
public struct Food: Codable, Equatable, Identifiable, Sendable {
    /// Code Ciqual de l'aliment (`alim_code`).
    public let id: Int
    public let name: String
    public let aisle: StoreAisle
    public let kcalPer100g: Double
    public let proteinGPer100g: Double
    public let carbsGPer100g: Double
    public let fatGPer100g: Double
    /// Poids moyen d'une pièce (œuf, banane…), en grammes. `nil` si l'aliment ne se compte pas à la pièce.
    public let unitWeightG: Double?
    /// Masse volumique en g/ml, pour convertir les volumes (ml, c. à soupe…). `nil` si inconnue.
    public let densityGPerMl: Double?

    public init(
        id: Int,
        name: String,
        aisle: StoreAisle,
        kcalPer100g: Double,
        proteinGPer100g: Double,
        carbsGPer100g: Double,
        fatGPer100g: Double,
        unitWeightG: Double? = nil,
        densityGPerMl: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.aisle = aisle
        self.kcalPer100g = kcalPer100g
        self.proteinGPer100g = proteinGPer100g
        self.carbsGPer100g = carbsGPer100g
        self.fatGPer100g = fatGPer100g
        self.unitWeightG = unitWeightG
        self.densityGPerMl = densityGPerMl
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case aisle
        case kcalPer100g = "kcal_per_100g"
        case proteinGPer100g = "protein_g_per_100g"
        case carbsGPer100g = "carbs_g_per_100g"
        case fatGPer100g = "fat_g_per_100g"
        case unitWeightG = "unit_weight_g"
        case densityGPerMl = "density_g_per_ml"
    }
}
