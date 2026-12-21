import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/session/session.dart';
import 'package:flutter_app/features/shopping/domain/shopping_list.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Liste de courses et son envoi par mail (API : `/shopping-list`, `/shopping-list/email`).
///
/// Le mail part toujours au même destinataire (la sœur de l'utilisateur) : son adresse et
/// les identifiants Gmail sont configurés sur le serveur, jamais dans l'application.
class ShoppingRepository {
  const new(this._api, this._base);

  final ApiClient _api;
  final String _base;

  /// Ingrédients des repas prévus sur [period], additionnés et rangés par rayon.
  /// [fromAfternoon] : du goûter du premier jour au déjeuner du jour de fin.
  Future<ShoppingList> fetchList(ShoppingPeriod period, {bool fromAfternoon = false}) async {
    final data = Json.of(
      await _api.get(
        '$_base/shopping-list',
        query: {
          'date_from': ApiDates.format(period.start),
          // La période exclut son dernier jour ; l'API attend un dernier jour inclus.
          'date_to': ApiDates.format(fromAfternoon ? period.end : Dates.addDays(period.end, -1)),
          if (fromAfternoon) 'from_afternoon': 'true',
        },
      ),
    );
    return ShoppingList(
      period: period,
      fromAfternoon: fromAfternoon,
      items: [for (final j in data.objects('items')) ShoppingItem.fromJson(j)],
    );
  }

  /// Ajoute [food] aux aliments non aimés et lance le remplacement des repas prévus de
  /// [period] qui en contiennent (tâche de fond `meal_replacement`). 404 si aucun.
  Future<void> dislikeFood(String food, ShoppingPeriod period) =>
      _api.post('$_base/shopping-list/dislike', {
        'food': food,
        'date_from': ApiDates.format(period.start),
        'date_to': ApiDates.format(Dates.addDays(period.end, -1)),
      });

  /// Lève une [ApiException] (message affichable) si le mail n'a pas pu partir.
  Future<void> sendByEmail({required String subject, required String text}) =>
      _api.post('$_base/shopping-list/email', {'subject': subject, 'text': text});
}

final shoppingRepositoryProvider = Provider<ShoppingRepository>(
  (ref) => ShoppingRepository(ref.watch(apiClientProvider), ref.watch(profilePathProvider)),
);
