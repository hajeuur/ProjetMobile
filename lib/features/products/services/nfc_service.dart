/// Données lues depuis une balise NFC (protocole NDEF).
///
/// TODO(équipe) : brancher ici `flutter_nfc_kit` (Android/iOS) une fois
/// le plugin ajouté au pubspec. L'interface est prête : seule
/// l'implémentation change, les écrans ne bougent pas.
class NfcTagData {
  const NfcTagData({required this.id, this.ndefMessage = const []});

  final String id;

  /// Contenu texte de la balise (1re entrée NDEF s'il y en a plusieurs).
  final List<String> ndefMessage;

  /// Première donnée texte utile — souvent un code-barres produit.
  String? get firstText =>
      ndefMessage.firstWhere((e) => e.trim().isNotEmpty, orElse: () => '');
}

/// Stub du capteur NFC : renvoie `unsupported` tant que le plugin
/// natif n'est pas branché, sans casser le flux de scan produit.
class NfcService {
  Future<NfcResult> readTag() async {
    return const NfcResult(
      status: NfcStatus.unsupported,
      message: 'Lecture NFC non configurée pour le moment',
    );
  }
}

enum NfcStatus { success, notFound, unsupported, error }

class NfcResult {
  const NfcResult({required this.status, this.message, this.tag});

  final NfcStatus status;
  final String? message;
  final NfcTagData? tag;
}
