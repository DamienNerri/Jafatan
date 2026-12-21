import 'package:flutter_app/core/api/json.dart';
import 'package:flutter_app/core/date/day_time.dart';
import 'package:flutter_app/features/onboarding/domain/profile_choices.dart';

/// Matériel de sport disponible à la maison.
class EquipmentDraft {
  const new({
    required this.name,
    required this.category,
    this.quantity = 1,
    this.weightMinKg,
    this.weightMaxKg,
  });

  final String name;
  final EquipmentCategory category;
  final int quantity;

  /// Charge fixe : [weightMinKg] seul. Charge réglable : min et max.
  final double? weightMinKg;
  final double? weightMaxKg;

  Map<String, Object?> toJson() => {
    'name': name,
    'category': category.apiValue,
    'quantity': quantity,
    'weight_min_kg': ?weightMinKg,
    'weight_max_kg': ?weightMaxKg,
  };
}

/// Activité fixe d'un jour de la semaine (« piscine le mardi à 18:30 »).
class RecurringActivityDraft {
  const new({
    required this.activity,
    required this.weekday,
    required this.durationMinutes,
    this.startTime,
    this.location,
  });

  final String activity;

  /// 1 = lundi … 7 = dimanche (comme [DateTime.weekday]).
  final int weekday;
  final int durationMinutes;
  final DayTime? startTime;
  final String? location;

  Map<String, Object?> toJson() => {
    'activity': activity,
    // L'API compte 0 = lundi … 6 = dimanche.
    'weekday': weekday - 1,
    'duration_minutes': durationMinutes,
    if (startTime case final t?) 'start_time': '${t.label}:00',
    'location': ?location,
    'is_active': true,
  };
}

/// Réponses de l'inscription, complétées écran par écran puis envoyées à l'API.
class OnboardingDraft {
  // Identité
  String firstName = '';
  DateTime? birthDate;
  Sex? sex;
  double? heightCm;

  // Objectif
  double? currentWeightKg;
  Goal goal = Goal.loseWeight;
  double? targetWeightKg;
  GoalPace goalPace = GoalPace.moderate;

  // Quotidien
  ActivityLevel? activityLevel;
  double? sleepHours;

  // Alimentation
  DietType dietType = DietType.omnivore;
  List<String> allergies = [];
  List<String> intolerances = [];
  List<String> dislikedFoods = [];
  List<String> favoriteFoods = [];
  int mealsPerDay = 3;
  bool snacking = false;
  Level cookingSkill = Level.beginner;
  int? cookingTimeMinutes;
  FoodBudget foodBudget = FoodBudget.medium;

  // Sport
  Level fitnessLevel = Level.beginner;
  int trainingDaysPerWeek = 3;
  int sessionDurationMinutes = 30;

  /// Jours disponibles, 1 = lundi … 7 = dimanche.
  Set<int> availableDays = {};
  TrainingLocation trainingLocation = TrainingLocation.home;
  List<String> preferredActivities = [];
  List<String> dislikedActivities = [];
  List<EquipmentDraft> equipment = [];
  List<RecurringActivityDraft> recurringActivities = [];

  // Santé (envoyée à l'IA seulement avec consentement)
  bool healthConsent = false;
  List<String> medicalConditions = [];
  List<String> medications = [];
  List<String> injuries = [];
  bool isPregnant = false;
  bool isBreastfeeding = false;

  /// Corps de `POST /profiles`. [now] date le consentement santé.
  Map<String, Object?> toProfileJson(DateTime now) => {
    'first_name': firstName.trim(),
    'birth_date': ApiDates.format(birthDate!),
    'sex': sex!.apiValue,
    'height_cm': heightCm,
    'goal': goal.apiValue,
    'target_weight_kg': ?targetWeightKg,
    'goal_pace': goalPace.apiValue,
    'activity_level': activityLevel!.apiValue,
    'sleep_hours': ?sleepHours,
    'diet_type': dietType.apiValue,
    'allergies': allergies,
    'intolerances': intolerances,
    'disliked_foods': dislikedFoods,
    'favorite_foods': favoriteFoods,
    'meals_per_day': mealsPerDay,
    'snacking': snacking,
    'cooking_skill': cookingSkill.apiValue,
    'cooking_time_minutes': ?cookingTimeMinutes,
    'food_budget': foodBudget.apiValue,
    'fitness_level': fitnessLevel.apiValue,
    'training_days_per_week': trainingDaysPerWeek,
    'session_duration_minutes': sessionDurationMinutes,
    'available_days': [for (final d in availableDays.toList()..sort()) d - 1],
    'training_location': trainingLocation.apiValue,
    'preferred_activities': preferredActivities,
    'disliked_activities': dislikedActivities,
    // Données de santé : jamais collectées ni envoyées sans consentement explicite.
    if (healthConsent) ...{
      'health_data_consent_at': now.toUtc().toIso8601String(),
      'medical_conditions': medicalConditions,
      'medications': medications,
      'injuries': injuries,
      if (sex == Sex.female) 'is_pregnant': isPregnant,
      if (sex == Sex.female) 'is_breastfeeding': isBreastfeeding,
    },
  };
}
