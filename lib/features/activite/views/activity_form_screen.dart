import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/activity.dart';
import '../models/activity_type.dart';
import '../services/calories_estimator.dart';
import '../services/calories_service.dart';
import '../viewmodels/activity_viewmodel.dart';

/// Écran d'ajout manuel (activite == null) ou de modification d'une activité.
///
/// [brouillon] : activité PAS ENCORE enregistrée qui sert à pré-remplir le
/// formulaire (bouton « Modifier » du résumé d'une séance en direct).
/// Elle sera ajoutée comme nouvelle activité, avec sa source ('capteur').
/// Renvoie `true` à l'écran précédent si l'enregistrement a réussi.
class ActivityFormScreen extends StatefulWidget {
  const ActivityFormScreen({super.key, this.activite, this.brouillon});

  final Activity? activite;
  final Activity? brouillon;

  @override
  State<ActivityFormScreen> createState() => _ActivityFormScreenState();
}

class _ActivityFormScreenState extends State<ActivityFormScreen> {
  // ----- Valeurs du formulaire -----
  int? _memberId;
  late ActivityType _type;
  late DateTime _debut;
  late Duration _duree;
  Intensite _intensite = Intensite.moyenne;

  final _pasCtrl = TextEditingController();
  final _etagesCtrl = TextEditingController();
  final _distanceCtrl = TextEditingController(); // en km, ou en m (natation)
  final _descriptionCtrl = TextEditingController();
  final _caloriesCtrl = TextEditingController();

  /// true dès que l'utilisateur a tapé lui-même une valeur de calories :
  /// on ne la recalcule plus automatiquement.
  bool _caloriesModifiees = false;

  bool _enregistrement = false; // true pendant la sauvegarde

  // ----- Source des calories (cache → API Ninjas → formule MET) -----
  TauxCalorique? _taux; // kcal/h pour l'activité et le poids actuels
  String? _cleTaux; // « activité|poids » du taux en cours
  bool _tauxEnCours = false; // recherche cache/API en cours

  /// En modification, la valeur enregistrée est affichée telle quelle : la
  /// source n'apparaît qu'après un recalcul.
  bool _afficherSource = false;

  bool get _estModification => widget.activite != null;

  /// L'activité qui pré-remplit le formulaire (existante ou brouillon).
  Activity? get _modele => widget.activite ?? widget.brouillon;

  @override
  void initState() {
    super.initState();
    final vm = context.read<ActivityViewModel>();
    final activite = _modele;

    if (activite != null) {
      // ----- Modification (ou brouillon) : on pré-remplit -----
      // Le membre n'est repris que s'il existe encore (sinon la liste
      // déroulante planterait).
      _memberId = vm.membre(activite.memberId)?.id;
      _type = ActivityType.depuisCle(activite.type);
      _debut = activite.debut;
      // Durée active (sans les pauses) si elle est connue.
      _duree = _arrondirALaMinute(activite.dureeEffective);
      _intensite = activite.intensite ?? Intensite.moyenne;
      _pasCtrl.text = activite.pas == 0 ? '' : '${activite.pas}';
      _etagesCtrl.text = activite.etages == 0 ? '' : '${activite.etages}';
      _distanceCtrl.text = _distanceVersTexte(activite.distanceKm, _type);
      _descriptionCtrl.text = activite.description ?? '';
      _caloriesCtrl.text = activite.calories.round().toString();
      _caloriesModifiees = !activite.caloriesEstimees;
    } else {
      // ----- Ajout : valeurs par défaut -----
      _type = ActivityType.depuisCle('marche');
      _duree = const Duration(minutes: 30);
      // Par défaut, l'activité vient de se terminer (aujourd'hui).
      _debut = _sansSecondes(DateTime.now()).subtract(_duree);
      // S'il n'y a qu'un seul membre, on le sélectionne directement.
      _memberId = vm.membres.length == 1 ? vm.membres.first.id : null;
      _recalculerCalories();
    }
  }

  @override
  void dispose() {
    _pasCtrl.dispose();
    _etagesCtrl.dispose();
    _distanceCtrl.dispose();
    _descriptionCtrl.dispose();
    _caloriesCtrl.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Petits outils
  // ---------------------------------------------------------------------------

  static DateTime _sansSecondes(DateTime d) =>
      DateTime(d.year, d.month, d.day, d.hour, d.minute);

  /// Le sélecteur de durée ne gère que des minutes entières, et moins de 24 h.
  static Duration _arrondirALaMinute(Duration d) {
    final minutes = (d.inSeconds / 60).round().clamp(0, 23 * 60 + 59);
    return Duration(minutes: minutes);
  }

  /// Affiche la distance enregistrée (toujours en km) dans l'unité du champ.
  static String _distanceVersTexte(double? km, ActivityType type) {
    if (km == null) return '';
    if (type.aLeChamp(ChampActivite.distanceM)) return '${(km * 1000).round()}';
    return '$km';
  }

  /// Lit un nombre décimal (virgule ou point acceptés). null si invalide.
  static double? _lireDecimal(String texte) =>
      double.tryParse(texte.trim().replaceAll(',', '.'));

  // ---------------------------------------------------------------------------
  // Calories
  // ---------------------------------------------------------------------------

  double? get _poids =>
      context.read<ActivityViewModel>().membre(_memberId)?.poids;

  /// Recalcule les calories, sauf si l'utilisateur les a modifiées
  /// (une valeur tapée à la main n'est JAMAIS remplacée).
  void _recalculerCalories() {
    _afficherSource = true;
    _chercherTaux(); // si l'activité ou le poids a changé
    if (_caloriesModifiees) return;
    // En attendant la réponse du cache ou de l'API : formule MET immédiate.
    final taux = _taux ?? CaloriesService.tauxMet(_type, _poids);
    _caloriesCtrl.text =
        '${taux.calories(type: _type, intensite: _intensite, duree: _duree)}';
  }

  /// Cherche le taux (kcal/h) : cache → API Ninjas → formule MET.
  /// Ne bloque jamais l'écran : le résultat arrive quand il arrive.
  Future<void> _chercherTaux() async {
    final type = _type;
    final poids = _poids;
    final cle = '${type.cle}|${poids ?? '-'}';
    if (cle == _cleTaux) return; // déjà cherché pour cette activité et ce poids
    _cleTaux = cle;
    _taux = null;
    _tauxEnCours = true;

    final taux = await context.read<CaloriesService>().taux(type, poids);

    // L'utilisateur a pu changer d'activité pendant l'attente : on ignore
    // alors cette réponse devenue inutile.
    if (!mounted || _cleTaux != cle) return;
    setState(() {
      _taux = taux;
      _tauxEnCours = false;
      if (!_caloriesModifiees) {
        _caloriesCtrl.text =
            '${taux.calories(type: _type, intensite: _intensite, duree: _duree)}';
      }
    });
  }

  /// Bouton « recalculer » : on revient au calcul automatique.
  void _revenirAuCalculAuto() {
    setState(() {
      _caloriesModifiees = false;
      _recalculerCalories();
    });
  }

  // ---------------------------------------------------------------------------
  // Validation (le bouton ✓ n'est actif que si tout est valide)
  // ---------------------------------------------------------------------------

  String? get _erreurDistance {
    if (!_type.aLeChamp(ChampActivite.distanceKm)) return null;
    if (_distanceCtrl.text.trim().isEmpty) return null; // facultatif
    final km = _lireDecimal(_distanceCtrl.text);
    if (km == null) return 'Nombre attendu';
    if (km < 0) return 'Doit être ≥ 0';
    return null;
  }

  String? get _erreurCalories {
    if (_caloriesCtrl.text.trim().isEmpty) return 'Obligatoire';
    final calories = _lireDecimal(_caloriesCtrl.text);
    if (calories == null) return 'Nombre attendu';
    if (calories < 0) return 'Doit être ≥ 0';
    return null;
  }

  bool get _formulaireValide =>
      _memberId != null &&
      _duree > Duration.zero &&
      _erreurDistance == null &&
      _erreurCalories == null;

  // ---------------------------------------------------------------------------
  // Sélecteurs (activité, durée, date, heure)
  // ---------------------------------------------------------------------------

  Future<void> _choisirActivite() async {
    final choix = await showModalBottomSheet<ActivityType>(
      context: context,
      isScrollControlled: true, // pour que le clavier ne cache rien
      builder: (_) => _SelecteurActivite(typeActuel: _type),
    );
    if (choix == null || choix == _type) return;

    setState(() {
      // Si l'unité de distance change (km ↔ m), on vide le champ.
      final ancienEnMetres = _type.aLeChamp(ChampActivite.distanceM);
      final nouveauEnMetres = choix.aLeChamp(ChampActivite.distanceM);
      if (ancienEnMetres != nouveauEnMetres) _distanceCtrl.clear();

      _type = choix;
      _recalculerCalories();
    });
  }

  Future<void> _choisirDuree() async {
    var dureeChoisie = _duree;
    final valide = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Text('Durée', style: Theme.of(context).textTheme.titleMedium),
            // Roue heures / minutes
            CupertinoTimerPicker(
              mode: CupertinoTimerPickerMode.hm,
              initialTimerDuration: _duree,
              onTimerDurationChanged: (d) => dureeChoisie = d,
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Valider'),
              ),
            ),
          ],
        ),
      ),
    );
    if (valide != true) return;
    setState(() {
      _duree = dureeChoisie;
      _recalculerCalories();
    });
  }

  Future<void> _choisirDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _debut,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null) return; // l'utilisateur a annulé
    setState(() {
      // On garde l'heure, on change seulement le jour.
      _debut = DateTime(
        date.year,
        date.month,
        date.day,
        _debut.hour,
        _debut.minute,
      );
    });
  }

  Future<void> _choisirHeure() async {
    final heure = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_debut),
    );
    if (heure == null) return;
    setState(() {
      // On garde le jour, on change seulement l'heure.
      _debut = DateTime(
        _debut.year,
        _debut.month,
        _debut.day,
        heure.hour,
        heure.minute,
      );
    });
  }

  // ---------------------------------------------------------------------------
  // Enregistrement
  // ---------------------------------------------------------------------------

  Future<void> _enregistrer() async {
    if (!_formulaireValide) return;

    final ancienne = _modele;
    // Si le type n'a pas changé, on garde les valeurs des champs cachés
    // (ex. des pas comptés par le capteur pendant un match de football).
    final memeType = ancienne?.type == _type.cle;

    // Distance : toujours enregistrée en km.
    double? distanceKm;
    if (_type.aLeChamp(ChampActivite.distanceKm)) {
      distanceKm = _lireDecimal(_distanceCtrl.text);
    } else if (_type.aLeChamp(ChampActivite.distanceM)) {
      final metres = int.tryParse(_distanceCtrl.text.trim());
      distanceKm = metres == null ? null : metres / 1000;
    }

    final description = _descriptionCtrl.text.trim();

    // Durée : si l'utilisateur n'a pas touché à la durée, on garde les
    // valeurs exactes d'origine (fin réelle et durée active à la seconde).
    final dureeInchangee =
        ancienne != null &&
        _duree == _arrondirALaMinute(ancienne.dureeEffective);
    final fin = dureeInchangee
        ? _debut.add(ancienne.fin.difference(ancienne.debut))
        : _debut.add(_duree); // fin calculée = début + durée
    final dureeActive = ancienne?.dureeActiveSecondes == null
        ? null // activité manuelle : pas de durée active
        : (dureeInchangee ? ancienne.dureeActiveSecondes : _duree.inSeconds);

    final activite = Activity(
      id: ancienne?.id,
      memberId: _memberId!,
      type: _type.cle,
      debut: _debut,
      fin: fin,
      dureeActiveSecondes: dureeActive,
      pas: _type.aLeChamp(ChampActivite.pas)
          ? int.tryParse(_pasCtrl.text.trim()) ?? 0
          : (memeType ? ancienne!.pas : 0),
      etages: _type.aLeChamp(ChampActivite.etages)
          ? int.tryParse(_etagesCtrl.text.trim()) ?? 0
          : (memeType ? ancienne!.etages : 0),
      distanceKm: distanceKm,
      intensite: _type.aLeChamp(ChampActivite.intensite) ? _intensite : null,
      description:
          _type.aLeChamp(ChampActivite.description) && description.isNotEmpty
          ? description
          : null,
      calories: _lireDecimal(_caloriesCtrl.text) ?? 0,
      caloriesEstimees: !_caloriesModifiees,
      // Nouvelle activité saisie à la main = « manuel ».
      // En modification (ou brouillon de séance), on garde la source
      // d'origine (capteur ou manuel).
      source: ancienne?.source ?? 'manuel',
    );

    setState(() => _enregistrement = true);

    final vm = context.read<ActivityViewModel>();
    final ok = _estModification
        ? await vm.modifier(activite)
        : await vm.ajouter(activite);

    if (!mounted) return;
    setState(() => _enregistrement = false);

    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(vm.errorMessage ?? 'Erreur inconnue')),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Interface
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ActivityViewModel>();
    final membres = vm.membres;
    final couleurs = Theme.of(context).colorScheme;
    final poidsConnu = vm.membre(_memberId)?.poids != null;

    return Scaffold(
      appBar: AppBar(
        // ✕ = annuler
        leading: IconButton(
          tooltip: 'Annuler',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(false),
        ),
        title: Text(
          _estModification ? 'Modifier l’activité' : 'Nouvelle activité',
        ),
        actions: [
          // ✓ = enregistrer (grisé tant que le formulaire n'est pas valide)
          _enregistrement
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : IconButton(
                  tooltip: 'Enregistrer',
                  icon: const Icon(Icons.check),
                  onPressed: _formulaireValide ? _enregistrer : null,
                ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ----- Membre -----
          if (membres.isEmpty)
            Text(
              'Aucun membre dans le foyer : impossible d’enregistrer.',
              style: TextStyle(color: couleurs.error),
            )
          else
            DropdownButtonFormField<int>(
              initialValue: _memberId,
              decoration: const InputDecoration(
                labelText: 'Membre',
                prefixIcon: Icon(Icons.person),
                border: OutlineInputBorder(),
              ),
              hint: const Text('Choisissez un membre'),
              items: [
                for (final membre in membres)
                  DropdownMenuItem(
                    value: membre.id,
                    child: Text(membre.prenom),
                  ),
              ],
              onChanged: (valeur) => setState(() {
                _memberId = valeur;
                _recalculerCalories(); // le poids a peut-être changé
              }),
            ),
          const SizedBox(height: 16),

          // ----- Activité -----
          _Section(
            titre: 'Activité',
            child: OutlinedButton(
              onPressed: _choisirActivite,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.all(12),
                alignment: Alignment.centerLeft,
              ),
              child: Row(
                children: [
                  Icon(_type.icone),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _type.libelle,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          _type.categorie.libelle,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.unfold_more),
                ],
              ),
            ),
          ),

          // ----- Durée -----
          _Section(
            titre: 'Durée',
            child: OutlinedButton.icon(
              onPressed: _choisirDuree,
              icon: const Icon(Icons.timer_outlined),
              label: Text(formaterDuree(_duree)),
            ),
          ),
          if (_duree == Duration.zero)
            Text(
              'La durée doit être supérieure à 0.',
              style: TextStyle(color: couleurs.error),
            ),

          // ----- Début (la fin est calculée) -----
          _Section(
            titre: 'Début',
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _choisirDate,
                    icon: const Icon(Icons.calendar_today, size: 18),
                    label: Text(formaterDateHeure(_debut).split(' ')[0]),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _choisirHeure,
                    icon: const Icon(Icons.access_time, size: 18),
                    label: Text(formaterDateHeure(_debut).split(' ')[1]),
                  ),
                ),
              ],
            ),
          ),
          Text('Fin : ${formaterDateHeure(_debut.add(_duree))}'),
          const SizedBox(height: 8),

          // ----- Champs utiles selon l'activité -----
          ..._champsSpecifiques(),

          // ----- Calories -----
          _Section(
            titre: 'Calories',
            child: TextField(
              controller: _caloriesCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.local_fire_department),
                suffixText: 'kcal',
                border: const OutlineInputBorder(),
                errorText: _erreurCalories,
                helperMaxLines: 3,
                helperText:
                    'Estimation selon l’activité, la durée et votre poids. '
                    'Vous pouvez la modifier.'
                    '${poidsConnu ? '' : '\n(Poids inconnu : '
                              '${CaloriesEstimator.poidsParDefaut.round()} kg utilisés.)'}',
              ),
              // onChanged n'est appelé que quand l'utilisateur tape :
              // à partir de là, on ne recalcule plus.
              onChanged: (_) => setState(() => _caloriesModifiees = true),
            ),
          ),
          // Source des calories, en petit, sous le champ.
          if (_afficherSource && !_caloriesModifiees)
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: _tauxEnCours
                  ? const Row(
                      children: [
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 8),
                        Text('Recherche des calories…'),
                      ],
                    )
                  : Text(
                      (_taux ?? CaloriesService.tauxMet(_type, null))
                          .texteSource,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
            ),
          if (_caloriesModifiees)
            Row(
              children: [
                Chip(
                  avatar: const Icon(Icons.edit, size: 16),
                  label: const Text('modifiée'),
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: _revenirAuCalculAuto,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Recalculer'),
                ),
              ],
            ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  /// Les champs qui dépendent de l'activité choisie (catalogue).
  List<Widget> _champsSpecifiques() {
    final champs = <Widget>[];
    // On redessine à chaque frappe pour mettre à jour le bouton ✓.
    void rafraichir(String _) => setState(() {});

    if (_type.aLeChamp(ChampActivite.etages)) {
      champs.add(_champEntier(_etagesCtrl, 'Étages montés', Icons.stairs));
    }
    if (_type.aLeChamp(ChampActivite.pas)) {
      champs.add(
        _champEntier(_pasCtrl, 'Nombre de pas', Icons.directions_walk),
      );
    }
    if (_type.aLeChamp(ChampActivite.distanceKm)) {
      champs.add(
        _Section(
          titre: 'Distance',
          child: TextField(
            controller: _distanceCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.straighten),
              suffixText: 'km',
              border: const OutlineInputBorder(),
              errorText: _erreurDistance,
            ),
            onChanged: rafraichir,
          ),
        ),
      );
    }
    if (_type.aLeChamp(ChampActivite.distanceM)) {
      champs.add(
        _Section(
          titre: 'Distance',
          child: TextField(
            controller: _distanceCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.straighten),
              suffixText: 'm',
              border: OutlineInputBorder(),
            ),
          ),
        ),
      );
    }
    if (_type.aLeChamp(ChampActivite.intensite)) {
      champs.add(
        _Section(
          titre: 'Intensité',
          child: SegmentedButton<Intensite>(
            // Sans la coche : « Moyenne » tient sur un écran de 360 dp.
            showSelectedIcon: false,
            segments: [
              for (final intensite in Intensite.values)
                ButtonSegment(value: intensite, label: Text(intensite.libelle)),
            ],
            selected: {_intensite},
            onSelectionChanged: (choix) => setState(() {
              _intensite = choix.first;
              _recalculerCalories();
            }),
          ),
        ),
      );
    }
    if (_type.aLeChamp(ChampActivite.description)) {
      champs.add(
        _Section(
          titre: 'Description',
          child: TextField(
            controller: _descriptionCtrl,
            maxLength: 100,
            decoration: const InputDecoration(
              hintText: 'Ex. jardinage, ménage…',
              border: OutlineInputBorder(),
            ),
          ),
        ),
      );
    }
    return champs;
  }

  Widget _champEntier(
    TextEditingController controleur,
    String titre,
    IconData icone,
  ) {
    return _Section(
      titre: titre,
      child: TextField(
        controller: controleur,
        keyboardType: TextInputType.number,
        // Seulement des chiffres : impossible de taper un nombre négatif.
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          prefixIcon: Icon(icone),
          hintText: '0',
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }
}

/// Un titre de section suivi de son contenu.
class _Section extends StatelessWidget {
  const _Section({required this.titre, required this.child});

  final String titre;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(titre, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

// =============================================================================
// Roue de sélection de l'activité (avec recherche)
// =============================================================================

class _SelecteurActivite extends StatefulWidget {
  const _SelecteurActivite({required this.typeActuel});

  final ActivityType typeActuel;

  @override
  State<_SelecteurActivite> createState() => _SelecteurActiviteState();
}

class _SelecteurActiviteState extends State<_SelecteurActivite> {
  String _recherche = '';
  late List<ActivityType> _resultats;
  late FixedExtentScrollController _controleur;
  int _index = 0; // ligne actuellement au centre de la roue

  @override
  void initState() {
    super.initState();
    _resultats = ActivityType.rechercher(''); // tout, par ordre alphabétique
    // La roue s'ouvre sur l'activité déjà choisie.
    _index = _resultats.indexOf(widget.typeActuel).clamp(0, _resultats.length);
    _controleur = FixedExtentScrollController(initialItem: _index);
  }

  @override
  void dispose() {
    _controleur.dispose();
    super.dispose();
  }

  void _changerRecherche(String texte) {
    final ancienControleur = _controleur;
    setState(() {
      _recherche = texte;
      _resultats = ActivityType.rechercher(texte);
      _index = 0;
      // Nouvelle roue => nouveau contrôleur, placé sur la 1re ligne.
      _controleur = FixedExtentScrollController();
    });
    // L'ancien contrôleur est libéré après le prochain affichage.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => ancienControleur.dispose(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    return Padding(
      // Laisse de la place au clavier quand on tape une recherche.
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Rechercher une activité…',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: _changerRecherche,
              ),
            ),
            SizedBox(
              height: 250,
              child: _resultats.isEmpty
                  ? const Center(child: Text('Aucune activité trouvée'))
                  : Stack(
                      alignment: Alignment.center,
                      children: [
                        // Bande colorée qui montre la ligne sélectionnée.
                        Container(
                          height: 48,
                          margin: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            color: couleurs.secondaryContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        ListWheelScrollView.useDelegate(
                          key: ValueKey(_recherche),
                          controller: _controleur,
                          itemExtent: 48,
                          diameterRatio: 1.6,
                          physics: const FixedExtentScrollPhysics(),
                          onSelectedItemChanged: (i) => _index = i,
                          childDelegate: ListWheelChildBuilderDelegate(
                            childCount: _resultats.length,
                            builder: (context, i) {
                              final type = _resultats[i];
                              return Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(type.icone),
                                  const SizedBox(width: 12),
                                  Text(
                                    type.libelle,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _resultats.isEmpty
                      ? null
                      : () => Navigator.of(context).pop(_resultats[_index]),
                  child: const Text('Choisir'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
