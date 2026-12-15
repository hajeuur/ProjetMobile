/// Bilan énergétique d'un membre pour une journée
/// (une ligne de la table `daily_reports`, UNIQUE sur member_id + date).
class DailyReport {
  const DailyReport({
    this.id,
    required this.memberId,
    required this.date,
    this.pas = 0,
    this.etages = 0,
    this.caloriesDepensees = 0,
    this.caloriesConsommees = 0,
    this.objectifDuJour = 0,
    this.ecart = 0,
    this.recommandation,
  });

  final int? id;
  final int memberId;

  /// Le jour du bilan (l'heure est ignorée).
  final DateTime date;
  final int pas;
  final int etages;
  final double caloriesDepensees; // BMR + activités
  final double caloriesConsommees;
  final double objectifDuJour; // calories à consommer visées
  final double ecart; // consommées − dépensées

  /// Une recommandation par ligne (séparées par « \n »).
  final String? recommandation;

  /// Les recommandations sous forme de liste.
  List<String> get recommandations => (recommandation ?? '')
      .split('\n')
      .where((ligne) => ligne.trim().isNotEmpty)
      .toList();

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'member_id': memberId,
      'date': cleDuJour(date),
      'pas': pas,
      'etages': etages,
      'calories_depensees': caloriesDepensees,
      'calories_consommees': caloriesConsommees,
      'objectif_du_jour': objectifDuJour,
      'ecart': ecart,
      'recommandation': recommandation,
    };
  }

  factory DailyReport.fromMap(Map<String, Object?> map) {
    double lireDouble(String colonne) =>
        ((map[colonne] as num?) ?? 0).toDouble();
    return DailyReport(
      id: map['id'] as int?,
      memberId: map['member_id'] as int,
      date: DateTime.parse(map['date'] as String),
      pas: ((map['pas'] as num?) ?? 0).toInt(),
      etages: ((map['etages'] as num?) ?? 0).toInt(),
      caloriesDepensees: lireDouble('calories_depensees'),
      caloriesConsommees: lireDouble('calories_consommees'),
      objectifDuJour: lireDouble('objectif_du_jour'),
      ecart: lireDouble('ecart'),
      recommandation: map['recommandation'] as String?,
    );
  }
}

/// Date au format « aaaa-mm-jj », utilisé dans la colonne `date`.
/// Ce format se trie correctement comme du texte.
String cleDuJour(DateTime date) {
  String deuxChiffres(int n) => n.toString().padLeft(2, '0');
  return '${date.year}-${deuxChiffres(date.month)}-${deuxChiffres(date.day)}';
}

/// Le même jour à minuit (on enlève l'heure).
DateTime jourSeul(DateTime date) => DateTime(date.year, date.month, date.day);

/// Formate une date en « jj/mm/aaaa ».
String formaterDate(DateTime date) {
  String deuxChiffres(int n) => n.toString().padLeft(2, '0');
  return '${deuxChiffres(date.day)}/${deuxChiffres(date.month)}/${date.year}';
}
