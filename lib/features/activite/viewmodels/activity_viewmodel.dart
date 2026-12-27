import 'package:flutter/foundation.dart';

import '../models/activity.dart';
import '../models/activity_type.dart';
import '../models/member.dart';
import '../repositories/activity_repository.dart';
import '../repositories/member_reader.dart';

/// Critères de tri possibles pour la liste des activités.
enum CritereTri { date, duree, calories }

/// ViewModel de l'écran des activités (architecture MVVM).
///
/// Il garde les données en mémoire, applique la recherche, le filtre et le
/// tri, puis prévient l'interface avec notifyListeners() à chaque changement.
class ActivityViewModel extends ChangeNotifier {
  ActivityViewModel({
    ActivityRepository? repository,
    MemberReader? memberReader,
  }) : _repository = repository ?? ActivityRepository(),
       _memberReader = memberReader ?? MemberReader();

  final ActivityRepository _repository;
  final MemberReader _memberReader;

  // ---------- État ----------

  List<Activity> _toutesLesActivites = [];
  List<Member> _membres = [];

  bool _isLoading = false;
  String? _errorMessage;

  String _recherche = '';
  int? _membreFiltre; // null = tous les membres
  CategorieActivite? _categorieFiltre; // null = toutes les catégories
  CritereTri _critereTri = CritereTri.date;
  bool _croissant = false; // par défaut : la plus récente en premier

  // ---------- Getters lus par l'interface ----------

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  List<Member> get membres => List.unmodifiable(_membres);
  String get recherche => _recherche;
  int? get membreFiltre => _membreFiltre;
  CategorieActivite? get categorieFiltre => _categorieFiltre;
  CritereTri get critereTri => _critereTri;
  bool get croissant => _croissant;

  /// Nombre total d'activités (avant recherche et filtre).
  int get nombreTotal => _toutesLesActivites.length;

  /// Liste affichée : recherche + filtre membre + tri.
  List<Activity> get activities {
    // sansAccents : « velo » trouve « Vélo », « etire » trouve « Étirements ».
    final texte = sansAccents(_recherche.trim());

    final resultat = _toutesLesActivites.where((activite) {
      // Filtre par membre
      if (_membreFiltre != null && activite.memberId != _membreFiltre) {
        return false;
      }
      final type = ActivityType.depuisCle(activite.type);
      // Filtre par catégorie
      if (_categorieFiltre != null && type.categorie != _categorieFiltre) {
        return false;
      }
      // Recherche par type (sur le libellé, sans accents)
      if (texte.isNotEmpty) {
        return sansAccents(type.libelle).contains(texte);
      }
      return true;
    }).toList();

    // Tri selon le critère choisi
    resultat.sort((a, b) {
      final int comparaison;
      switch (_critereTri) {
        case CritereTri.date:
          comparaison = a.debut.compareTo(b.debut);
        case CritereTri.duree:
          comparaison = a.dureeEffective.compareTo(b.dureeEffective);
        case CritereTri.calories:
          comparaison = a.calories.compareTo(b.calories);
      }
      // On inverse le résultat pour l'ordre décroissant.
      return _croissant ? comparaison : -comparaison;
    });

    return resultat;
  }

  /// Les 4 dernières activités différentes utilisées (pour l'écran Exercice).
  List<ActivityType> get activitesRecentes {
    // On parcourt les activités de la plus récente à la plus ancienne.
    final triees = List.of(_toutesLesActivites)
      ..sort((a, b) => b.debut.compareTo(a.debut));
    final recentes = <ActivityType>[];
    for (final activite in triees) {
      final type = ActivityType.depuisCle(activite.type);
      if (!recentes.contains(type)) recentes.add(type);
      if (recentes.length == 4) break;
    }
    return recentes;
  }

  /// Renvoie le membre qui a cet identifiant, ou null s'il est introuvable.
  Member? membre(int? memberId) {
    for (final membre in _membres) {
      if (membre.id == memberId) return membre;
    }
    return null;
  }

  /// Renvoie le prénom d'un membre, ou « Membre n°X » s'il est introuvable.
  String nomMembre(int memberId) {
    for (final membre in _membres) {
      if (membre.id == memberId) return membre.prenom;
    }
    return 'Membre n°$memberId';
  }

  // ---------- Recherche, filtre, tri ----------

  void changerRecherche(String texte) {
    _recherche = texte;
    notifyListeners();
  }

  void changerMembreFiltre(int? memberId) {
    _membreFiltre = memberId;
    notifyListeners();
  }

  void changerCategorieFiltre(CategorieActivite? categorie) {
    _categorieFiltre = categorie;
    notifyListeners();
  }

  void changerTri(CritereTri critere, {required bool croissant}) {
    _critereTri = critere;
    _croissant = croissant;
    notifyListeners();
  }

  void effacerErreur() {
    _errorMessage = null;
    notifyListeners();
  }

  // ---------- CRUD ----------

  /// Charge les membres (lecture seule) et les activités depuis SQLite.
  Future<void> charger() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _membres = await _memberReader.getMembers();
      _toutesLesActivites = await _repository.getAll(
        memberIds: _membres.map((m) => m.id),
      );
    } catch (error) {
      _errorMessage = 'Impossible de charger les activités : $error';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Ajoute une activité. Renvoie true si tout s'est bien passé.
  Future<bool> ajouter(Activity activite) async {
    try {
      await _repository.create(activite);
      await _rechargerActivites();
      return true;
    } catch (error) {
      _errorMessage = 'Impossible d’ajouter l’activité : $error';
      notifyListeners();
      return false;
    }
  }

  /// Modifie une activité existante. Renvoie true si tout s'est bien passé.
  Future<bool> modifier(Activity activite) async {
    try {
      await _repository.update(activite);
      await _rechargerActivites();
      return true;
    } catch (error) {
      _errorMessage = 'Impossible de modifier l’activité : $error';
      notifyListeners();
      return false;
    }
  }

  /// Supprime une activité.
  ///
  /// On la retire d'abord de la liste en mémoire (le widget Dismissible
  /// l'exige, sinon Flutter signale une erreur), puis on la supprime en base.
  /// En cas d'échec, on la remet dans la liste.
  Future<bool> supprimer(Activity activite) async {
    final id = activite.id;
    if (id == null) return false;

    _toutesLesActivites.removeWhere((a) => a.id == id);
    notifyListeners();

    try {
      await _repository.delete(id);
      return true;
    } catch (error) {
      _toutesLesActivites.add(activite);
      _errorMessage = 'Impossible de supprimer l’activité : $error';
      notifyListeners();
      return false;
    }
  }

  /// Annule une suppression (bouton « Annuler » de la SnackBar) :
  /// l'activité est simplement ré-enregistrée en base.
  Future<bool> annulerSuppression(Activity activite) => ajouter(activite);

  Future<void> _rechargerActivites() async {
    _toutesLesActivites = await _repository.getAll(
        memberIds: _membres.map((m) => m.id),
      );
    notifyListeners();
  }
}
