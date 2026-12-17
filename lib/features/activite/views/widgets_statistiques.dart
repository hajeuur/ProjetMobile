import 'package:flutter/material.dart';

import '../models/activity_type.dart';
import '../models/member.dart';

// Petits widgets partagés par « Aujourd'hui » et « Statistiques ».

/// Une carte avec une icône et un titre.
class CarteSection extends StatelessWidget {
  const CarteSection({
    super.key,
    required this.icone,
    required this.titre,
    required this.child,
    this.action,
  });

  final IconData icone;
  final String titre;
  final Widget child;

  /// Widget optionnel sous le titre (ex. choix Temps / Calories).
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icone, color: couleurs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    titre,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            if (action != null) ...[const SizedBox(height: 8), action!],
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// « Libellé ........ valeur » sur une ligne (passe à la ligne si besoin).
class LigneValeur extends StatelessWidget {
  const LigneValeur({super.key, required this.libelle, required this.valeur});

  final String libelle;
  final String valeur;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(libelle)),
          const SizedBox(width: 8),
          Text(valeur, style: const TextStyle(fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}

/// Message centré (liste vide, erreur…).
class MessageCentre extends StatelessWidget {
  const MessageCentre({super.key, required this.icone, required this.texte});

  final IconData icone;
  final String texte;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icone, size: 48, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(texte, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

/// Liste déroulante « Membre ».
class ChoixMembre extends StatelessWidget {
  const ChoixMembre({
    super.key,
    required this.membres,
    required this.membreId,
    required this.onChanged,
  });

  final List<Member> membres;
  final int? membreId;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: DropdownButtonFormField<int>(
        initialValue: membreId,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Membre',
          prefixIcon: Icon(Icons.person_outline),
          border: OutlineInputBorder(),
          isDense: true,
        ),
        items: [
          for (final m in membres)
            DropdownMenuItem(
              value: m.id,
              child: Text(m.prenom, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (id) {
          if (id != null) onChanged(id);
        },
      ),
    );
  }
}

/// Anneau de progression (0 à 1) avec un texte au centre.
class AnneauProgression extends StatelessWidget {
  const AnneauProgression({
    super.key,
    required this.valeur,
    required this.centre,
    this.taille = 112,
  });

  final double valeur;
  final Widget centre;
  final double taille;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: taille,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CircularProgressIndicator(
            value: valeur,
            strokeWidth: 10,
            backgroundColor: couleurs.surfaceContainerHighest,
            strokeCap: StrokeCap.round,
          ),
          // FittedBox : le texte rétrécit au lieu de déborder (police 130 %).
          Padding(
            padding: const EdgeInsets.all(18),
            child: FittedBox(child: centre),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Légendes : la FORME de l'échantillon différencie les séries, pas seulement
// la couleur (lisible par les personnes daltoniennes).
// ---------------------------------------------------------------------------

enum FormeLegende { plein, creux, trait, tirets, pointilles }

class ElementLegende {
  const ElementLegende(this.texte, this.couleur, this.forme);
  final String texte;
  final Color couleur;
  final FormeLegende forme;
}

class Legende extends StatelessWidget {
  const Legende({super.key, required this.elements});
  final List<ElementLegende> elements;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 16,
      runSpacing: 6,
      children: [
        for (final e in elements)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CustomPaint(
                size: const Size(22, 14),
                painter: _Echantillon(e.couleur, e.forme),
              ),
              const SizedBox(width: 6),
              Text(e.texte, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
      ],
    );
  }
}

class _Echantillon extends CustomPainter {
  _Echantillon(this.couleur, this.forme);
  final Color couleur;
  final FormeLegende forme;

  @override
  void paint(Canvas canvas, Size size) {
    final pinceau = Paint()
      ..color = couleur
      ..strokeWidth = 2.5;
    final y = size.height / 2;
    switch (forme) {
      case FormeLegende.plein:
        canvas.drawRect(Rect.fromLTWH(4, 0, 14, size.height), pinceau);
      case FormeLegende.creux:
        canvas.drawRect(
          Rect.fromLTWH(5, 1, 12, size.height - 2),
          pinceau..style = PaintingStyle.stroke,
        );
      case FormeLegende.trait:
        canvas.drawLine(Offset(0, y), Offset(size.width, y), pinceau);
      case FormeLegende.tirets:
        for (var x = 0.0; x < size.width; x += 8) {
          canvas.drawLine(Offset(x, y), Offset(x + 5, y), pinceau);
        }
      case FormeLegende.pointilles:
        for (var x = 1.0; x < size.width; x += 5) {
          canvas.drawCircle(Offset(x, y), 1.4, pinceau);
        }
    }
  }

  @override
  bool shouldRepaint(_Echantillon ancien) =>
      ancien.couleur != couleur || ancien.forme != forme;
}

/// Couleur d'une catégorie (camembert), lisible en thème clair et sombre.
/// Le camembert a toujours une légende écrite : la couleur n'est qu'un repère.
Color couleurCategorie(BuildContext context, CategorieActivite categorie) {
  final sombre = Theme.of(context).brightness == Brightness.dark;
  const clair = [
    Color(0xFF2E7D32), // vert
    Color(0xFF1565C0), // bleu
    Color(0xFFEF6C00), // orange
    Color(0xFF6A1B9A), // violet
    Color(0xFFC62828), // rouge
    Color(0xFF00838F), // turquoise
    Color(0xFFAD1457), // rose
    Color(0xFF5D4037), // brun
  ];
  const fonce = [
    Color(0xFF81C784),
    Color(0xFF64B5F6),
    Color(0xFFFFB74D),
    Color(0xFFBA68C8),
    Color(0xFFE57373),
    Color(0xFF4DD0E1),
    Color(0xFFF06292),
    Color(0xFFBCAAA4),
  ];
  return (sombre ? fonce : clair)[categorie.index % clair.length];
}
