import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../logic/advisor_prompts.dart';
import '../models/dates.dart';
import '../models/receipt.dart';
import '../models/shopping_list.dart';
import '../services/advisor_ai.dart';
import '../services/shopping_advisor.dart';
import 'widgets.dart';

/// Couleurs du Conseiller : vert = bon, orange = à vérifier, rouge = problème.
Color _green(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? Colors.green.shade300 : Colors.green.shade800;
Color _orange(BuildContext c) =>
    Theme.of(c).brightness == Brightness.dark ? Colors.orange.shade300 : Colors.orange.shade800;
Color _red(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? Colors.red.shade300 : Colors.red.shade700;

/// Affiche [child] seulement si le volet [feature] est activé.
class AdvisorGate extends StatelessWidget {
  const AdvisorGate({super.key, required this.feature, required this.child});
  final AdvisorFeature feature;
  final Widget child;

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
        future: context.read<ShoppingAdvisor>().enabled(feature),
        builder: (_, snap) => snap.data == true ? child : const SizedBox.shrink(),
      );
}

/// Petite pastille « Proposé par l'IA — à vérifier ».
class AiBadge extends StatelessWidget {
  const AiBadge(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.auto_awesome, size: 14, color: c),
        const SizedBox(width: 4),
        Flexible(child: Text(text, style: TextStyle(fontSize: 12, color: c))),
      ]),
    );
  }
}

class _Thinking extends StatelessWidget {
  const _Thinking({required this.chars, required this.text});
  final int chars;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(text, textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(
            chars == 0 ? 'Le premier appel charge le modèle : jusqu\'à une minute.' : '$chars caractères reçus…',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ]),
      );
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox(this.message, {this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = _red(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.cloud_off, color: c),
          const SizedBox(width: 8),
          Expanded(child: SelectableText(message, style: TextStyle(color: c))),
        ]),
        if (onRetry != null)
          Align(alignment: Alignment.centerRight, child: TextButton(onPressed: onRetry, child: const Text('Réessayer'))),
      ]),
    );
  }
}

// =================================================== 1. Comprendre mes tickets

/// Relecture des libellés compris par l'IA : on coche ce qu'on garde, puis
/// « Appliquer ». Les prix ne changent jamais.
class AdvisorTicketScreen extends StatefulWidget {
  const AdvisorTicketScreen({super.key, required this.receipt});
  final Receipt receipt;

  @override
  State<AdvisorTicketScreen> createState() => _AdvisorTicketScreenState();
}

class _AdvisorTicketScreenState extends State<AdvisorTicketScreen> {
  late final ShoppingAdvisor _advisor = context.read<ShoppingAdvisor>();
  List<LabelSuggestion>? _suggestions;
  final _chosen = <int>{};
  String? _error;
  bool _busy = false;
  int _chars = 0;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  Future<void> _ask() async {
    setState(() {
      _busy = true;
      _error = null;
      _chars = 0;
    });
    final r = await _advisor.understandReceipt(widget.receipt, onProgress: (n) {
      if (mounted) setState(() => _chars = n);
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _suggestions = r.suggestions;
      _error = r.error;
      _chosen
        ..clear()
        ..addAll(r.suggestions.map((s) => s.index));
    });
  }

  Future<void> _apply() async {
    final chosen = [for (final s in _suggestions!) if (_chosen.contains(s.index)) s];
    setState(() => _busy = true);
    try {
      final n = await _advisor.applyLabels(widget.receipt, chosen);
      if (!mounted) return;
      showSnack(context, n == 1 ? '1 ligne mise à jour.' : '$n lignes mises à jour.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(context, errorText(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _suggestions;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Comprendre le ticket')),
      body: list == null
          ? Center(child: _Thinking(chars: _chars, text: 'Le Conseiller lit les libellés du ticket…'))
          : ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
              Text(
                'Les noms, catégories et formats sont proposés par l\'IA. Les prix et quantités ne changent pas. '
                'Décochez ce qui ne vous convient pas.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              if (_error != null) ...[_ErrorBox(_error!, onRetry: _busy ? null : _ask), const SizedBox(height: 8)],
              if (list.isEmpty && _error == null)
                const EmptyState(
                  icon: Icons.check_circle_outline,
                  title: 'Toutes les lignes sont déjà lisibles',
                  message: 'Rien à traduire sur ce ticket.',
                ),
              for (final s in list)
                Card(
                  child: CheckboxListTile(
                    value: _chosen.contains(s.index),
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => v == true ? _chosen.add(s.index) : _chosen.remove(s.index)),
                    title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Ticket : ${s.raw} · ${formatDt(widget.receipt.lines[s.index].price)}',
                          style: theme.textTheme.bodySmall),
                      const SizedBox(height: 4),
                      Wrap(spacing: 6, runSpacing: 4, children: [
                        Chip(label: Text(s.category), visualDensity: VisualDensity.compact),
                        if (s.pack != null)
                          Chip(
                            avatar: Icon(Icons.straighten, size: 16, color: s.packFromAi ? _orange(context) : null),
                            label: Text(s.packFromAi ? '${s.pack!.label} (à vérifier)' : s.pack!.label),
                            visualDensity: VisualDensity.compact,
                          ),
                        if (s.fromMemory)
                          AiBadge('Déjà appris', color: _green(context))
                        else
                          const AiBadge('Proposé par l\'IA'),
                      ]),
                    ]),
                  ),
                ),
            ]),
      bottomNavigationBar: list == null || list.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: _busy || _chosen.isEmpty ? null : _apply,
                  icon: const Icon(Icons.check),
                  label: Text('Appliquer (${_chosen.length})'),
                ),
              ),
            ),
    );
  }
}

// =================================================== 2. Expliquer mon budget

/// Carte « Le Conseiller Malin » de l'écran Budget.
class AdvisorBudgetCard extends StatefulWidget {
  const AdvisorBudgetCard({super.key, required this.month});
  final DateTime month;

  @override
  State<AdvisorBudgetCard> createState() => _AdvisorBudgetCardState();
}

class _AdvisorBudgetCardState extends State<AdvisorBudgetCard> {
  ({BudgetExplanation explanation, String? note})? _result;
  bool _busy = false;
  int _chars = 0;

  @override
  void didUpdateWidget(AdvisorBudgetCard old) {
    super.didUpdateWidget(old);
    if (old.month != widget.month) _result = null; // autre mois : autre explication
  }

  Future<void> _explain() async {
    setState(() {
      _busy = true;
      _chars = 0;
    });
    final r = await context.read<ShoppingAdvisor>().explainBudget(widget.month, onProgress: (n) {
      if (mounted) setState(() => _chars = n);
    });
    if (mounted) {
      setState(() {
        _busy = false;
        _result = r;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = _result;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.auto_awesome, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(child: Text('Le Conseiller Malin', style: theme.textTheme.titleMedium)),
            if (r != null && !_busy)
              IconButton(tooltip: 'Redemander', icon: const Icon(Icons.refresh), onPressed: _explain),
          ]),
          if (_busy)
            _Thinking(chars: _chars, text: 'Le Conseiller analyse ${monthLabel(widget.month)}…')
          else if (r == null) ...[
            const SizedBox(height: 4),
            Text('Pourquoi ce mois coûte ce qu\'il coûte, et 3 conseils pour la suite.', style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: _explain,
              icon: const Icon(Icons.psychology_alt_outlined),
              label: const Text('Expliquer mon mois'),
            ),
          ] else ...[
            const SizedBox(height: 6),
            r.explanation.byAi
                ? AiBadge('Rédigé par l\'IA · chiffres vérifiés', color: _green(context))
                : AiBadge('Résumé automatique (sans IA)', color: _orange(context)),
            if (r.note != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(r.note!, style: theme.textTheme.bodySmall?.copyWith(color: _orange(context))),
              ),
            const SizedBox(height: 8),
            Text(r.explanation.summary),
            const SizedBox(height: 8),
            for (final t in r.explanation.tips)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.lightbulb_outline, size: 18, color: Colors.amber.shade700),
                  const SizedBox(width: 6),
                  Expanded(child: Text(t)),
                ]),
              ),
          ],
        ]),
      ),
    );
  }
}

// =================================================== 3. Moins cher

/// « Moins cher pour le même usage » : remplacements choisis par l'IA parmi
/// vos propres achats, économie calculée sur vos tickets. Renvoie true si
/// l'article a été remplacé.
Future<bool> showCheaperSheet(BuildContext context, ShoppingItem item) async {
  final r = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _CheaperSheet(item: item),
  );
  return r ?? false;
}

class _CheaperSheet extends StatefulWidget {
  const _CheaperSheet({required this.item});
  final ShoppingItem item;

  @override
  State<_CheaperSheet> createState() => _CheaperSheetState();
}

class _CheaperSheetState extends State<_CheaperSheet> {
  late final ShoppingAdvisor _advisor = context.read<ShoppingAdvisor>();
  ({KnownProduct? reference, List<CheaperChoice> choices})? _result;
  String? _error;
  int _chars = 0;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  Future<void> _ask() async {
    setState(() {
      _result = null;
      _error = null;
      _chars = 0;
    });
    try {
      final r = await _advisor.cheaperFor(widget.item, onProgress: (n) {
        if (mounted) setState(() => _chars = n);
      });
      if (mounted) setState(() => _result = r);
    } on AdvisorAiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = '${e.message} Réessayez.');
    }
  }

  Future<void> _replace(CheaperChoice c) async {
    try {
      await _advisor.replaceItem(widget.item, c);
      if (!mounted) return;
      showSnack(context, '« ${widget.item.label} » remplacé par « ${c.product.label} ».');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  String _price(KnownProduct p) => [
        '${formatDt(p.unitPrice)}${p.pack == null ? '' : ' (${p.pack!.label})'}',
        if (p.perBig != null) '${formatDt(p.perBig!)} / ${p.pack!.measure.big}',
        if (p.store != null) p.store!,
      ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = _result;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 16, 16, 16), children: [
          Text('Moins cher que « ${widget.item.label} »', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Choisis par l\'IA parmi vos propres achats ; prix et économies calculés sur vos tickets.',
              style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          if (_error != null)
            _ErrorBox(_error!, onRetry: _ask)
          else if (r == null)
            Center(child: _Thinking(chars: _chars, text: 'Le Conseiller cherche dans vos achats…'))
          else ...[
            Text(
              r.reference == null
                  ? 'Prix actuel inconnu : pas encore acheté, l\'économie ne peut pas être calculée.'
                  : 'Votre prix : ${_price(r.reference!)}',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            if (r.choices.isEmpty)
              const EmptyState(
                icon: Icons.savings_outlined,
                title: 'Rien de moins cher dans vos achats',
                message: 'Le Conseiller ne propose que des produits déjà achetés et vraiment moins chers.',
              ),
            for (final c in r.choices)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(c.product.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(_price(c.product), style: theme.textTheme.bodySmall),
                    const SizedBox(height: 4),
                    Text(c.reason),
                    const SizedBox(height: 6),
                    Row(children: [
                      Expanded(
                        child: c.saving == null
                            ? AiBadge('Formats différents : comparez sur place', color: _orange(context))
                            : AiBadge(
                                '${formatDt(c.saving!)} de moins ${c.perBig ? 'par ${c.product.pack!.measure.big}' : 'par article'}',
                                color: _green(context),
                              ),
                      ),
                      TextButton(onPressed: () => _replace(c), child: const Text('Remplacer')),
                    ]),
                  ]),
                ),
              ),
          ],
        ]),
      ),
    );
  }
}
