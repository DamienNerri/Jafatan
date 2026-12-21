/// Valeurs à choix de l'inscription : valeur de l'API + libellé affiché.
abstract interface class ApiChoice {
  String get apiValue;
  String get label;
}

enum Sex implements ApiChoice {
  female('female', 'Femme'),
  male('male', 'Homme');

  new(this.apiValue, this.label);

  @override
  final String apiValue;
  @override
  final String label;
}

enum Goal implements ApiChoice {
  loseWeight('lose_weight', 'Perdre du poids'),
  maintain('maintain', 'Garder mon poids'),
  gainMuscle('gain_muscle', 'Prendre du muscle'),
  improveFitness('improve_fitness', 'Être en forme');

  new(this.apiValue, this.label);

  @override
  final String apiValue;
  @override
  final String label;
}

enum GoalPace implements ApiChoice {
  slow('slow', 'Doucement (~0,25 kg/sem.)'),
  moderate('moderate', 'Modéré (~0,5 kg/sem.)'),
  fast('fast', 'Rapide (~0,75 kg/sem.)');

  new(this.apiValue, this.label);

  @override
  final String apiValue;
  @override
  final String label;
}

enum ActivityLevel implements ApiChoice {
  sedentary('sedentary', 'Sédentaire (bureau, peu de marche)'),
  lightlyActive('lightly_active', 'Un peu actif (marche régulière)'),
  moderatelyActive('moderately_active', 'Actif (debout une bonne partie du temps)'),
  veryActive('very_active', 'Très actif (métier physique)');

  new(this.apiValue, this.label);

  @override
  final String apiValue;
  @override
  final String label;
}

enum DietType implements ApiChoice {
  omnivore('omnivore', 'Omnivore'),
  flexitarian('flexitarian', 'Flexitarien'),
  pescatarian('pescatarian', 'Pescétarien'),
  vegetarian('vegetarian', 'Végétarien'),
  vegan('vegan', 'Végan'),
  halal('halal', 'Halal'),
  kosher('kosher', 'Casher');

  new(this.apiValue, this.label);

  @override
  final String apiValue;
  @override
  final String label;
}

enum Level implements ApiChoice {
  beginner('beginner', 'Débutant'),
  intermediate('intermediate', 'Intermédiaire'),
  advanced('advanced', 'Confirmé');

  new(this.apiValue, this.label);

  @override
  final String apiValue;
  @override
  final String label;
}

enum FoodBudget implements ApiChoice {
  low('low', 'Serré'),
  medium('medium', 'Moyen'),
  high('high', 'Confortable');

  new(this.apiValue, this.label);

  @override
  final String apiValue;
  @override
  final String label;
}

enum TrainingLocation implements ApiChoice {
  home('home', 'À la maison'),
  gym('gym', 'En salle'),
  outdoor('outdoor', 'Dehors'),
  mixed('mixed', 'Un peu de tout');

  new(this.apiValue, this.label);

  @override
  final String apiValue;
  @override
  final String label;
}

enum EquipmentCategory implements ApiChoice {
  freeWeights('free_weights', 'Haltères, kettlebell'),
  resistance('resistance', 'Élastiques, TRX'),
  cardio('cardio', 'Cardio (tapis, vélo, rameur)'),
  benchRack('bench_rack', 'Banc, barre de traction'),
  matAccessory('mat_accessory', 'Tapis de sol, swiss ball'),
  other('other', 'Autre');

  new(this.apiValue, this.label);

  @override
  final String apiValue;
  @override
  final String label;
}
