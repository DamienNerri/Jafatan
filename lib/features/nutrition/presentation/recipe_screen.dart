import 'package:flutter_app/core/format/french_format.dart';
import 'package:flutter_app/features/nutrition/data/nutrition_repository.dart';
import 'package:flutter_app/features/nutrition/domain/meal.dart';
import 'package:flutter_app/features/nutrition/domain/recipe.dart';
import 'package:flutter_app/features/nutrition/presentation/meal_text.dart';
import 'package:flutter_app/shared/widgets/app_error_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Recette détaillée : ingrédients (quantités adaptées aux parts du repas) et étapes.
///
/// Venant du planning, [meal] contient déjà la recette : rien n'est rechargé. Sans [meal]
/// (lien direct), la recette est chargée par [recipeId] et affichée pour toutes ses parts.
class RecipeScreen extends ConsumerWidget {
  const new({required this.recipeId, this.meal, super.key});

  final String recipeId;
  final Meal? meal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meal = this.meal;
    return Scaffold(
      appBar: AppBar(title: Text(meal?.type.label ?? 'Recette')),
      body: meal != null
          ? _RecipeBody(recipe: meal.recipe, meal: meal)
          : switch (ref.watch(recipeProvider(recipeId))) {
              AsyncData(:final value) => _RecipeBody(recipe: value),
              AsyncError(:final error) => Center(child: AppErrorView(message: '$error')),
              _ => const Center(child: CircularProgressIndicator()),
            },
    );
  }
}

class _RecipeBody extends StatelessWidget {
  const new({required this.recipe, this.meal});

  final Recipe recipe;
  final Meal? meal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final meal = this.meal;
    final servings = meal?.servings ?? recipe.servings.toDouble();
    final wholeRecipe = servings == recipe.servings;
    final calories = meal?.calories ?? recipe.caloriesPerServing * recipe.servings;
    final macros = meal != null
        ? MealText.mealMacros(meal)
        : MealText.macros(
            proteinG: recipe.proteinGPerServing,
            carbsG: recipe.carbsGPerServing,
            fatG: recipe.fatGPerServing,
          );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Text(recipe.title, style: theme.textTheme.headlineSmall),
        if (recipe.description case final description?) ...[
          const SizedBox(height: 6),
          Text(description, style: muted),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _InfoChip(icon: Icons.restaurant_outlined, label: MealText.servings(servings)),
            _InfoChip(icon: Icons.local_fire_department_outlined, label: '$calories kcal'),
            if (macros != null) _InfoChip(icon: Icons.pie_chart_outline, label: macros),
            if (recipe.prepTime > Duration.zero)
              _InfoChip(
                icon: Icons.content_cut,
                label: 'Préparation ${FrenchFormat.duration(recipe.prepTime)}',
              ),
            if (recipe.cookTime > Duration.zero)
              _InfoChip(
                icon: Icons.outdoor_grill_outlined,
                label: 'Cuisson ${FrenchFormat.duration(recipe.cookTime)}',
              ),
          ],
        ),
        const SizedBox(height: 24),
        Text('Ingrédients', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          wholeRecipe
              ? 'Pour ${MealText.servings(servings)}.'
              : 'Quantités pour ce repas (${MealText.servings(servings)} sur une recette '
                    'de ${recipe.servings}).',
          style: muted,
        ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (index, ingredient) in recipe.ingredients.indexed) ...[
                if (index > 0) const Divider(height: 1, indent: 16, endIndent: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(ingredient.name, style: theme.textTheme.bodyLarge),
                            if (MealText.details(ingredient) case final details?)
                              Text(details, style: muted),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        MealText.quantity(
                          ingredient,
                          meal?.grams(ingredient) ?? ingredient.quantityG,
                          wholeRecipe: wholeRecipe,
                        ),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (recipe.kitchenEquipment.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Matériel : ${recipe.kitchenEquipment.join(', ')}', style: muted),
        ],
        const SizedBox(height: 24),
        Text('Préparation', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final step in recipe.steps) _StepRow(step: step),
        if (recipe.storageTips case final tips?) ...[
          const SizedBox(height: 16),
          _TipCard(icon: Icons.kitchen_outlined, text: 'Conservation : $tips'),
        ],
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const new({required this.step});

  final RecipeStep step;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final infos = [
      if (step.temperatureC case final t?) 'Four $t °C',
      if (step.duration case final d?) FrenchFormat.duration(d),
      ?step.equipment,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 13,
            backgroundColor: colors.primaryContainer,
            foregroundColor: colors.onPrimaryContainer,
            child: Text('${step.order}', style: theme.textTheme.labelMedium),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(step.instruction, style: theme.textTheme.bodyMedium),
                  if (infos.isNotEmpty)
                    Text(
                      infos.join(' · '),
                      style: theme.textTheme.labelMedium?.copyWith(color: colors.primary),
                    ),
                  if (step.tip case final tip?)
                    Text(
                      tip,
                      style: theme.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TipCard extends StatelessWidget {
  const new({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: colors.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: colors.onSecondaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colors.onSecondaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const new({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) =>
      Chip(avatar: Icon(icon, size: 18), label: Text(label), visualDensity: VisualDensity.compact);
}
