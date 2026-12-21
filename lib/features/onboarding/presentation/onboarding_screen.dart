import 'package:flutter_app/core/api/api_client.dart';
import 'package:flutter_app/core/date/dates.dart';
import 'package:flutter_app/core/date/day_time.dart';
import 'package:flutter_app/core/format/french_format.dart';
import 'package:flutter_app/core/session/session.dart';
import 'package:flutter_app/core/theme/app_theme.dart';
import 'package:flutter_app/features/onboarding/data/onboarding_submitter.dart';
import 'package:flutter_app/features/onboarding/domain/onboarding_draft.dart';
import 'package:flutter_app/features/onboarding/domain/profile_choices.dart';
import 'package:flutter_app/features/onboarding/presentation/onboarding_fields.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Inscription : quelques écrans de questions, puis création du profil et lancement
/// des programmes par le coach IA. À la fin, la session s'ouvre sur l'accueil.
class OnboardingScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _draft = OnboardingDraft();
  late final _submitter = OnboardingSubmitter(ref.read(apiClientProvider));
  final _scroll = ScrollController();
  final _firstName = TextEditingController();
  int _page = 0;

  /// Message d'erreur de l'écran courant (champ manquant, erreur de l'API).
  String? _error;
  SubmitStep? _submitting;

  static const _titles = [
    'Faisons connaissance',
    'Ton objectif',
    'Ton quotidien',
    'Ton alimentation',
    'Ton sport',
    'Matériel et créneaux fixes',
    'Ta santé',
    'C’est parti !',
  ];

  bool get _isLast => _page == _titles.length - 1;

  @override
  void dispose() {
    _scroll.dispose();
    _firstName.dispose();
    super.dispose();
  }

  void _update(VoidCallback change) => setState(() {
    change();
    _error = null;
  });

  /// Ce qui manque sur l'écran courant, ou `null` s'il est complet.
  String? _validate() {
    final d = _draft;
    return switch (_page) {
      0 when d.firstName.trim().isEmpty => 'Indique ton prénom.',
      0 when d.birthDate == null => 'Indique ta date de naissance.',
      0 when d.sex == null => 'Indique ton sexe (sert au calcul de tes besoins).',
      0 when !_between(d.heightCm, 50, 260) => 'Indique ta taille, entre 50 et 260 cm.',
      1 when !_between(d.currentWeightKg, 20, 400) => 'Indique ton poids, entre 20 et 400 kg.',
      1 when d.targetWeightKg != null && !_between(d.targetWeightKg, 20, 400) =>
        'Le poids visé doit être entre 20 et 400 kg.',
      2 when d.activityLevel == null => 'Choisis ton niveau d’activité.',
      2 when d.sleepHours != null && !_between(d.sleepHours, 0, 24) =>
        'Le sommeil doit être entre 0 et 24 h.',
      4 when d.trainingDaysPerWeek > 0 && d.availableDays.length < d.trainingDaysPerWeek =>
        'Choisis au moins ${d.trainingDaysPerWeek} jours disponibles.',
      _ => null,
    };
  }

  static bool _between(double? v, double min, double max) => v != null && v >= min && v <= max;

  Future<void> _next() async {
    final error = _validate();
    if (error != null) return setState(() => _error = error);
    if (_isLast) return await _submit();
    setState(() => _page++);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _back() => setState(() {
    _page--;
    _error = null;
  });

  Future<void> _submit() async {
    setState(() => _error = null);
    try {
      final id = await _submitter.submit(
        _draft,
        now: ref.read(clockProvider)(),
        onStep: (step) => setState(() => _submitting = step),
      );
      await ref.read(sessionProvider.notifier).signIn(id); // le routeur ouvre l'accueil
    } on ApiException catch (e) {
      setState(() {
        _submitting = null;
        _error = e.fieldErrors.isEmpty
            ? e.message
            : '${e.message}\n${e.fieldErrors.entries.map((f) => '• ${f.key} : ${f.value}').join('\n')}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final busy = _submitting != null;

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LinearProgressIndicator(
                    value: (_page + 1) / _titles.length,
                    borderRadius: BorderRadius.circular(4),
                    color: c.primary,
                    backgroundColor: c.surface,
                  ),
                  const SizedBox(height: 16),
                  Text('Étape ${_page + 1} sur ${_titles.length}', style: text.labelMedium),
                  Text(_titles[_page], style: text.headlineSmall),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                key: Key('onboarding_page_$_page'),
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                children: [
                  ..._pageContent(context),
                  if (_error case final error?) ...[
                    const SizedBox(height: 16),
                    Text(
                      error,
                      key: const Key('onboarding_error'),
                      style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error),
                    ),
                  ],
                ],
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.border)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
                child: Row(
                  children: [
                    if (_page > 0)
                      TextButton(onPressed: busy ? null : _back, child: const Text('Retour')),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        key: const Key('onboarding_next'),
                        onPressed: busy ? null : _next,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: Text(_isLast ? 'Créer mon programme' : 'Continuer'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _pageContent(BuildContext context) => switch (_page) {
    0 => _identity(context),
    1 => _goal(),
    2 => _daily(),
    3 => _food(),
    4 => _sport(),
    5 => _equipmentAndSlots(context),
    6 => _health(context),
    _ => _summary(context),
  };

  List<Widget> _identity(BuildContext context) {
    final d = _draft;
    return [
      const SizedBox(height: 8),
      Text(
        'Ton coach a besoin de te connaître pour préparer ton programme sportif '
        'et tes repas.',
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      const FieldLabel('Prénom'),
      TextField(
        key: const Key('onb_first_name'),
        textCapitalization: TextCapitalization.words,
        controller: _firstName,
        decoration: fieldDecoration(context, hint: 'Camille'),
        onChanged: (v) => d.firstName = v,
      ),
      const FieldLabel('Date de naissance'),
      OutlinedButton.icon(
        key: const Key('onb_birth_date'),
        icon: const Icon(Icons.cake_outlined),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          alignment: Alignment.centerLeft,
        ),
        onPressed: () async {
          final now = ref.read(clockProvider)();
          final picked = await showDatePicker(
            context: context,
            initialDate: d.birthDate ?? DateTime(now.year - 30),
            firstDate: DateTime(now.year - 100),
            lastDate: DateTime(now.year - 14, now.month, now.day),
            helpText: 'Date de naissance',
          );
          if (picked != null) _update(() => d.birthDate = picked);
        },
        label: Text(
          d.birthDate == null
              ? 'Choisir'
              : '${d.birthDate!.day} ${FrenchDates.month(d.birthDate!)} ${d.birthDate!.year}',
        ),
      ),
      const FieldLabel('Sexe', hint: 'Sert au calcul de tes besoins caloriques.'),
      ChoiceField(
        values: Sex.values,
        selected: d.sex,
        keyPrefix: 'sex',
        onChanged: (v) => _update(() => d.sex = v),
      ),
      const FieldLabel('Taille'),
      NumberField(
        fieldKey: const Key('onb_height'),
        value: d.heightCm,
        suffix: 'cm',
        hint: '175',
        decimal: false,
        onChanged: (v) => d.heightCm = v,
      ),
    ];
  }

  List<Widget> _goal() {
    final d = _draft;
    return [
      const FieldLabel('Poids actuel', hint: 'Ce sera ton point de départ.'),
      NumberField(
        fieldKey: const Key('onb_weight'),
        value: d.currentWeightKg,
        suffix: 'kg',
        hint: '82,5',
        onChanged: (v) => d.currentWeightKg = v,
      ),
      const FieldLabel('Ce que tu veux'),
      ChoiceField(
        values: Goal.values,
        selected: d.goal,
        keyPrefix: 'goal',
        onChanged: (v) => _update(() => d.goal = v),
      ),
      const FieldLabel('Poids visé', hint: 'Facultatif.'),
      NumberField(
        fieldKey: const Key('onb_target_weight'),
        value: d.targetWeightKg,
        suffix: 'kg',
        hint: '75',
        onChanged: (v) => d.targetWeightKg = v,
      ),
      if (d.goal == Goal.loseWeight) ...[
        const FieldLabel('À quel rythme ?'),
        ChoiceField(
          values: GoalPace.values,
          selected: d.goalPace,
          onChanged: (v) => _update(() => d.goalPace = v),
        ),
      ],
    ];
  }

  List<Widget> _daily() {
    final d = _draft;
    return [
      const FieldLabel('En dehors du sport, tu es plutôt…'),
      ChoiceField(
        values: ActivityLevel.values,
        selected: d.activityLevel,
        keyPrefix: 'activity',
        onChanged: (v) => _update(() => d.activityLevel = v),
      ),
      const FieldLabel('Heures de sommeil par nuit', hint: 'Facultatif.'),
      NumberField(value: d.sleepHours, suffix: 'h', hint: '7', onChanged: (v) => d.sleepHours = v),
    ];
  }

  List<Widget> _food() {
    final d = _draft;
    return [
      const FieldLabel('Régime alimentaire'),
      ChoiceField(
        values: DietType.values,
        selected: d.dietType,
        onChanged: (v) => _update(() => d.dietType = v),
      ),
      const FieldLabel('Allergies'),
      TagsField(
        fieldKey: const Key('onb_allergies'),
        values: d.allergies,
        hint: 'arachide, fruits à coque…',
        onChanged: (v) => _update(() => d.allergies = v),
      ),
      const FieldLabel('Intolérances'),
      TagsField(
        values: d.intolerances,
        hint: 'lactose, gluten…',
        onChanged: (v) => _update(() => d.intolerances = v),
      ),
      const FieldLabel('Aliments que tu n’aimes pas'),
      TagsField(
        values: d.dislikedFoods,
        hint: 'brocolis…',
        onChanged: (v) => _update(() => d.dislikedFoods = v),
      ),
      const FieldLabel('Aliments que tu adores'),
      TagsField(
        values: d.favoriteFoods,
        hint: 'saumon…',
        onChanged: (v) => _update(() => d.favoriteFoods = v),
      ),
      const FieldLabel('Repas par jour'),
      StepperField(
        value: d.mealsPerDay,
        min: 1,
        max: 8,
        label: (v) => '$v repas',
        onChanged: (v) => _update(() => d.mealsPerDay = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('J’aime prendre des collations'),
        value: d.snacking,
        onChanged: (v) => _update(() => d.snacking = v),
      ),
      const FieldLabel('Niveau en cuisine'),
      ChoiceField(
        values: Level.values,
        selected: d.cookingSkill,
        onChanged: (v) => _update(() => d.cookingSkill = v),
      ),
      const FieldLabel('Temps pour cuisiner, par repas'),
      StepperField(
        value: d.cookingTimeMinutes ?? 30,
        min: 5,
        max: 120,
        step: 5,
        label: (v) => '$v min',
        onChanged: (v) => _update(() => d.cookingTimeMinutes = v),
      ),
      const FieldLabel('Budget courses'),
      ChoiceField(
        values: FoodBudget.values,
        selected: d.foodBudget,
        onChanged: (v) => _update(() => d.foodBudget = v),
      ),
    ];
  }

  List<Widget> _sport() {
    final d = _draft;
    return [
      const FieldLabel('Ton niveau'),
      ChoiceField(
        values: Level.values,
        selected: d.fitnessLevel,
        onChanged: (v) => _update(() => d.fitnessLevel = v),
      ),
      const FieldLabel('Séances par semaine', hint: 'Créneaux fixes compris (piscine…).'),
      StepperField(
        value: d.trainingDaysPerWeek,
        min: 0,
        max: 7,
        label: (v) => '$v séance${v > 1 ? 's' : ''}',
        onChanged: (v) => _update(() => d.trainingDaysPerWeek = v),
      ),
      const FieldLabel('Durée d’une séance'),
      StepperField(
        value: d.sessionDurationMinutes,
        min: 10,
        max: 180,
        step: 5,
        label: (v) => FrenchFormat.duration(Duration(minutes: v)),
        onChanged: (v) => _update(() => d.sessionDurationMinutes = v),
      ),
      const FieldLabel('Jours où tu peux t’entraîner'),
      WeekdaysField(
        selected: d.availableDays,
        onChanged: (v) => _update(() => d.availableDays = v),
      ),
      const FieldLabel('Où ?'),
      ChoiceField(
        values: TrainingLocation.values,
        selected: d.trainingLocation,
        onChanged: (v) => _update(() => d.trainingLocation = v),
      ),
      const FieldLabel('Activités que tu aimes'),
      TagsField(
        values: d.preferredActivities,
        hint: 'natation, vélo…',
        onChanged: (v) => _update(() => d.preferredActivities = v),
      ),
      const FieldLabel('Activités à éviter'),
      TagsField(
        values: d.dislikedActivities,
        hint: 'course à pied…',
        onChanged: (v) => _update(() => d.dislikedActivities = v),
      ),
    ];
  }

  List<Widget> _equipmentAndSlots(BuildContext context) {
    final d = _draft;
    final text = Theme.of(context).textTheme;
    return [
      const SizedBox(height: 8),
      Text(
        'Facultatif : le coach n’utilise que le matériel déclaré et place tes séances '
        'fixes (piscine, club…) dans ton programme.',
        style: text.bodyMedium,
      ),
      const FieldLabel('Matériel à la maison'),
      for (final (i, e) in d.equipment.indexed)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.fitness_center),
          title: Text(e.quantity > 1 ? '${e.name} × ${e.quantity}' : e.name),
          subtitle: Text(
            [
              e.category.label,
              if (e.weightMinKg case final min? when e.weightMaxKg == null)
                '${FrenchFormat.number(min)} kg'
              else if (e.weightMinKg case final min?)
                '${FrenchFormat.number(min)} à ${FrenchFormat.number(e.weightMaxKg!)} kg',
            ].join(' · '),
          ),
          trailing: IconButton(
            tooltip: 'Retirer',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _update(() => d.equipment = [...d.equipment]..removeAt(i)),
          ),
        ),
      OutlinedButton.icon(
        key: const Key('add_equipment'),
        icon: const Icon(Icons.add),
        label: const Text('Ajouter du matériel'),
        onPressed: () async {
          final item = await showModalBottomSheet<EquipmentDraft>(
            context: context,
            isScrollControlled: true,
            builder: (_) => const _EquipmentForm(),
          );
          if (item != null) _update(() => d.equipment = [...d.equipment, item]);
        },
      ),
      const FieldLabel(
        'Créneaux fixes',
        hint: 'Une ligne par jour : piscine mardi et vendredi = 2.',
      ),
      for (final (i, r) in d.recurringActivities.indexed)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_repeat),
          title: Text(r.activity),
          subtitle: Text(
            [
              FrenchDates.weekdayName(r.weekday),
              ?r.startTime?.label,
              FrenchFormat.duration(Duration(minutes: r.durationMinutes)),
            ].join(' · '),
          ),
          trailing: IconButton(
            tooltip: 'Retirer',
            icon: const Icon(Icons.delete_outline),
            onPressed: () =>
                _update(() => d.recurringActivities = [...d.recurringActivities]..removeAt(i)),
          ),
        ),
      OutlinedButton.icon(
        key: const Key('add_recurring'),
        icon: const Icon(Icons.add),
        label: const Text('Ajouter un créneau'),
        onPressed: () async {
          final slot = await showModalBottomSheet<RecurringActivityDraft>(
            context: context,
            isScrollControlled: true,
            builder: (_) => const _RecurringForm(),
          );
          if (slot != null) {
            _update(() => d.recurringActivities = [...d.recurringActivities, slot]);
          }
        },
      ),
    ];
  }

  List<Widget> _health(BuildContext context) {
    final d = _draft;
    final text = Theme.of(context).textTheme;
    return [
      const SizedBox(height: 8),
      Text(
        'Pathologies, traitements, blessures, grossesse : ces données de santé aident ton '
        'coach à te proposer un programme sans risque. Elles ne sont enregistrées et '
        'transmises au coach IA qu’avec ton accord, que tu peux retirer à tout moment.',
        style: text.bodyMedium,
      ),
      const SizedBox(height: 8),
      CheckboxListTile(
        key: const Key('onb_health_consent'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: d.healthConsent,
        title: const Text(
          'J’accepte que mes données de santé soient utilisées pour adapter mon programme.',
        ),
        onChanged: (v) => _update(() => d.healthConsent = v ?? false),
      ),
      if (!d.healthConsent)
        Text('Tu peux passer cette étape.', style: text.bodySmall)
      else ...[
        const FieldLabel('Problèmes de santé'),
        TagsField(
          values: d.medicalConditions,
          hint: 'hypertension, asthme…',
          onChanged: (v) => _update(() => d.medicalConditions = v),
        ),
        const FieldLabel('Traitements en cours'),
        TagsField(values: d.medications, onChanged: (v) => _update(() => d.medications = v)),
        const FieldLabel('Blessures, douleurs'),
        TagsField(
          values: d.injuries,
          hint: 'genou droit…',
          onChanged: (v) => _update(() => d.injuries = v),
        ),
        if (d.sex == Sex.female) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Je suis enceinte'),
            value: d.isPregnant,
            onChanged: (v) => _update(() => d.isPregnant = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('J’allaite'),
            value: d.isBreastfeeding,
            onChanged: (v) => _update(() => d.isBreastfeeding = v),
          ),
        ],
      ],
    ];
  }

  List<Widget> _summary(BuildContext context) {
    final d = _draft;
    final text = Theme.of(context).textTheme;
    final step = _submitting;
    return [
      const SizedBox(height: 8),
      Text(
        '${d.firstName.trim()}, ton coach va préparer ton programme sportif et tes repas de '
        'la semaine. Ça prend quelques minutes : tu verras l’avancement sur l’accueil.',
        style: text.bodyMedium,
      ),
      const SizedBox(height: 16),
      _SummaryLine(Icons.flag_outlined, d.goal.label),
      if (d.currentWeightKg case final w?)
        _SummaryLine(
          Icons.monitor_weight_outlined,
          d.targetWeightKg == null
              ? '${FrenchFormat.number(w)} kg'
              : '${FrenchFormat.number(w)} kg → ${FrenchFormat.number(d.targetWeightKg!)} kg',
        ),
      _SummaryLine(
        Icons.restaurant_outlined,
        '${d.dietType.label} · ${d.mealsPerDay} repas par jour',
      ),
      _SummaryLine(
        Icons.fitness_center,
        '${d.trainingDaysPerWeek} séances de '
        '${FrenchFormat.duration(Duration(minutes: d.sessionDurationMinutes))} par semaine',
      ),
      if (d.allergies.isNotEmpty)
        _SummaryLine(Icons.warning_amber_outlined, 'Allergies : ${d.allergies.join(', ')}'),
      if (step != null) ...[
        const SizedBox(height: 24),
        Row(
          children: [
            const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 12),
            Expanded(child: Text('${step.label}…', key: const Key('submit_step'))),
          ],
        ),
      ],
    ];
  }
}

class _SummaryLine extends StatelessWidget {
  const new(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Icon(icon, size: 20, color: AppColors.of(context).primary),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
      ],
    ),
  );
}

/// Feuille d'ajout d'un matériel.
class _EquipmentForm extends StatefulWidget {
  const new();

  @override
  State<_EquipmentForm> createState() => _EquipmentFormState();
}

class _EquipmentFormState extends State<_EquipmentForm> {
  String _name = '';
  EquipmentCategory _category = EquipmentCategory.freeWeights;
  int _quantity = 1;
  double? _min;
  double? _max;
  String? _error;

  void _save() {
    if (_name.trim().isEmpty) return setState(() => _error = 'Donne un nom au matériel.');
    if (_min != null && _max != null && _max! < _min!) {
      return setState(() => _error = 'La charge maximale doit dépasser la minimale.');
    }
    Navigator.of(context).pop(
      EquipmentDraft(
        name: _name.trim(),
        category: _category,
        quantity: _quantity,
        weightMinKg: _min,
        weightMaxKg: _min == null ? null : _max,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final weighted = _category == EquipmentCategory.freeWeights;
    return _SheetScaffold(
      title: 'Ajouter du matériel',
      error: _error,
      onSave: _save,
      children: [
        TextField(
          key: const Key('equipment_name'),
          autofocus: true,
          decoration: fieldDecoration(context, hint: 'Haltères réglables'),
          onChanged: (v) => _name = v,
        ),
        const FieldLabel('Type'),
        ChoiceField(
          values: EquipmentCategory.values,
          selected: _category,
          onChanged: (v) => setState(() => _category = v),
        ),
        const FieldLabel('Quantité'),
        StepperField(
          value: _quantity,
          min: 1,
          max: 20,
          label: (v) => '$v',
          onChanged: (v) => setState(() => _quantity = v),
        ),
        if (weighted) ...[
          const FieldLabel('Charge', hint: 'Charge fixe : remplis seulement le minimum.'),
          Row(
            children: [
              Expanded(
                child: NumberField(
                  value: _min,
                  hint: 'min',
                  suffix: 'kg',
                  onChanged: (v) => _min = v,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: NumberField(
                  value: _max,
                  hint: 'max',
                  suffix: 'kg',
                  onChanged: (v) => _max = v,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Feuille d'ajout d'un créneau fixe.
class _RecurringForm extends StatefulWidget {
  const new();

  @override
  State<_RecurringForm> createState() => _RecurringFormState();
}

class _RecurringFormState extends State<_RecurringForm> {
  String _activity = '';
  int? _weekday;
  DayTime? _time;
  int _duration = 60;
  String? _error;

  void _save() {
    if (_activity.trim().isEmpty) return setState(() => _error = 'Indique l’activité.');
    if (_weekday == null) return setState(() => _error = 'Choisis le jour.');
    Navigator.of(context).pop(
      RecurringActivityDraft(
        activity: _activity.trim(),
        weekday: _weekday!,
        startTime: _time,
        durationMinutes: _duration,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _SheetScaffold(
      title: 'Ajouter un créneau fixe',
      error: _error,
      onSave: _save,
      children: [
        TextField(
          key: const Key('recurring_activity'),
          autofocus: true,
          decoration: fieldDecoration(context, hint: 'Natation'),
          onChanged: (v) => _activity = v,
        ),
        const FieldLabel('Jour'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var day = 1; day <= 7; day++)
              ChoiceChip(
                key: Key('recurring_day_$day'),
                label: Text(FrenchDates.weekdayName(day).substring(0, 3)),
                selected: _weekday == day,
                onSelected: (_) => setState(() => _weekday = day),
              ),
          ],
        ),
        const FieldLabel('Heure de début', hint: 'Facultatif.'),
        OutlinedButton.icon(
          icon: const Icon(Icons.schedule),
          label: Text(_time?.label ?? 'Choisir'),
          onPressed: () async {
            final picked = await showTimePicker(
              context: context,
              initialTime: const TimeOfDay(hour: 18, minute: 0),
            );
            if (picked != null) setState(() => _time = DayTime(picked.hour, picked.minute));
          },
        ),
        const FieldLabel('Durée'),
        StepperField(
          value: _duration,
          min: 15,
          max: 240,
          step: 15,
          label: (v) => FrenchFormat.duration(Duration(minutes: v)),
          onChanged: (v) => setState(() => _duration = v),
        ),
      ],
    );
  }
}

class _SheetScaffold extends StatelessWidget {
  const new({required this.title, required this.children, required this.onSave, this.error});

  final String title;
  final List<Widget> children;
  final VoidCallback onSave;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: text.titleLarge),
            const SizedBox(height: 12),
            ...children,
            if (error case final e?) ...[
              const SizedBox(height: 12),
              Text(e, style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('sheet_save'),
              onPressed: onSave,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: const Text('Ajouter'),
            ),
          ],
        ),
      ),
    );
  }
}
