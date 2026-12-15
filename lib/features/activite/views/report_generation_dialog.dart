import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/daily_report.dart';
import '../viewmodels/daily_report_viewmodel.dart';

/// Demande les calories consommées puis génère (ou régénère) le bilan.
///
/// - [memberId] null : l'utilisateur choisit le membre dans la liste.
/// - [date] null : aujourd'hui.
/// Renvoie le bilan généré, ou null (annulation ou erreur affichée).
Future<DailyReport?> genererBilanAvecDialogue(
  BuildContext context, {
  int? memberId,
  DateTime? date,
}) async {
  final vm = context.read<DailyReportViewModel>();
  final messenger = ScaffoldMessenger.of(context);
  final jour = jourSeul(date ?? DateTime.now());

  if (vm.membres.isEmpty) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Aucun membre dans le foyer.')),
    );
    return null;
  }

  final choix = await showDialog<(int, double)>(
    context: context,
    builder: (_) =>
        _DialogueGeneration(vm: vm, jour: jour, memberIdFixe: memberId),
  );
  if (choix == null) return null; // annulé

  final bilan = await vm.generer(
    memberId: choix.$1,
    date: jour,
    caloriesConsommees: choix.$2,
  );
  if (bilan == null) {
    messenger.showSnackBar(
      SnackBar(content: Text(vm.errorMessage ?? 'Erreur inconnue')),
    );
  }
  return bilan;
}

class _DialogueGeneration extends StatefulWidget {
  const _DialogueGeneration({
    required this.vm,
    required this.jour,
    this.memberIdFixe,
  });

  final DailyReportViewModel vm;
  final DateTime jour;
  final int? memberIdFixe;

  @override
  State<_DialogueGeneration> createState() => _DialogueGenerationState();
}

class _DialogueGenerationState extends State<_DialogueGeneration> {
  final _formKey = GlobalKey<FormState>();
  final _caloriesCtrl = TextEditingController();
  int? _memberId;

  @override
  void initState() {
    super.initState();
    final membres = widget.vm.membres;
    _memberId =
        widget.memberIdFixe ?? (membres.length == 1 ? membres.first.id : null);
    _preremplir();
  }

  @override
  void dispose() {
    _caloriesCtrl.dispose();
    super.dispose();
  }

  /// Si un bilan existe déjà ce jour-là, on reprend ses calories consommées.
  void _preremplir() {
    final id = _memberId;
    if (id == null) return;
    final existant = widget.vm.bilanDu(id, widget.jour);
    _caloriesCtrl.text = existant == null
        ? ''
        : existant.caloriesConsommees.round().toString();
  }

  void _valider() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop((_memberId!, double.parse(_caloriesCtrl.text)));
  }

  @override
  Widget build(BuildContext context) {
    final existeDeja =
        _memberId != null && widget.vm.bilanDu(_memberId!, widget.jour) != null;

    return AlertDialog(
      title: Text(existeDeja ? 'Régénérer le bilan' : 'Générer le bilan'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Journée du ${formaterDate(widget.jour)}'),
            const SizedBox(height: 16),
            if (widget.memberIdFixe == null)
              DropdownButtonFormField<int>(
                initialValue: _memberId,
                decoration: const InputDecoration(
                  labelText: 'Membre',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final m in widget.vm.membres)
                    DropdownMenuItem(value: m.id, child: Text(m.prenom)),
                ],
                onChanged: (id) => setState(() {
                  _memberId = id;
                  _preremplir();
                }),
                validator: (id) => id == null ? 'Choisissez un membre' : null,
              )
            else
              Text('Membre : ${widget.vm.nomMembre(widget.memberIdFixe!)}'),
            const SizedBox(height: 16),
            TextFormField(
              controller: _caloriesCtrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Calories consommées',
                suffixText: 'kcal',
                helperText: 'Total mangé dans la journée (saisie manuelle).',
                border: OutlineInputBorder(),
              ),
              validator: (texte) {
                if (texte == null || texte.trim().isEmpty) return 'Obligatoire';
                final valeur = double.tryParse(texte);
                if (valeur == null || valeur < 0) return 'Nombre ≥ 0 attendu';
                return null;
              },
              onFieldSubmitted: (_) => _valider(),
            ),
            if (existeDeja)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Le bilan existant de ce jour sera remplacé.'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(onPressed: _valider, child: const Text('Générer')),
      ],
    );
  }
}
