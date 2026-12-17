import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/advisor_ai.dart';

/// Réglages « Conseiller Malin (IA locale) » : interrupteur, adresse du PC
/// qui fait tourner Ollama, modèle, et test de connexion.
class AdvisorSettingsSection extends StatefulWidget {
  const AdvisorSettingsSection({super.key});

  @override
  State<AdvisorSettingsSection> createState() => _AdvisorSettingsSectionState();
}

enum _Status { idle, testing, ok, modelMissing, error }

class _AdvisorSettingsSectionState extends State<AdvisorSettingsSection> {
  late final AdvisorAi _ai = context.read<AdvisorAi>();
  final _ip = TextEditingController();
  final _model = TextEditingController();
  AdvisorAiSettings? _s;
  AdvisorAddress _address = AdvisorAddress.emulator;
  _Status _status = _Status.idle;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ip.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final s = await _ai.settings();
    if (!mounted) return;
    setState(() {
      _s = s;
      _address = AdvisorAddress.of(s.baseUrl);
      _ip.text = _address == AdvisorAddress.wifi ? s.baseUrl : '';
      _model.text = s.model;
    });
  }

  /// Adresse saisie en Wi-Fi : « 192.168.1.20 » devient http://192.168.1.20:11434.
  String? _wifiUrl() {
    var t = _ip.text.trim();
    if (t.isEmpty) return null;
    if (!t.startsWith('http')) t = 'http://$t';
    final uri = Uri.tryParse(t);
    if (uri == null || uri.host.isEmpty) return null;
    return uri.hasPort ? uri.toString().replaceAll(RegExp(r'/+$'), '') : 'http://${uri.host}:11434';
  }

  Future<void> _toggle(bool on) async {
    final s = _s!.copyWith(enabled: on);
    setState(() => _s = s);
    await _ai.saveSettings(s);
  }

  Future<void> _saveFlags(AdvisorAiSettings s) async {
    setState(() => _s = s);
    await _ai.saveSettings(s);
  }

  Future<void> _saveAndTest() async {
    final url = _address.url ?? _wifiUrl();
    if (url == null) {
      setState(() {
        _status = _Status.error;
        _message = 'Saisissez l\'adresse IP du PC (ex. 192.168.1.20).';
      });
      return;
    }
    final model = _model.text.trim().isEmpty ? AdvisorAiSettings.defaultModel : _model.text.trim();
    final s = _s!.copyWith(baseUrl: url, model: model);
    setState(() {
      _s = s;
      _model.text = model;
      _status = _Status.testing;
      _message = null;
    });
    FocusScope.of(context).unfocus();
    await _ai.saveSettings(s);
    try {
      final c = await _ai.testConnection();
      if (!mounted) return;
      setState(() {
        _status = c.modelInstalled ? _Status.ok : _Status.modelMissing;
        _message = c.modelInstalled
            ? 'Connecté à Ollama. Modèle « $model » prêt.'
            : 'Connecté, mais le modèle « $model » n\'est pas installé. Sur le PC : ollama pull $model'
                '${c.models.isEmpty ? '' : '\nModèles présents : ${c.models.join(', ')}'}';
      });
    } on AdvisorAiException catch (e) {
      if (mounted) {
        setState(() {
          _status = _Status.error;
          _message = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final (Color color, IconData icon) = switch (_status) {
      _Status.ok => (dark ? Colors.green.shade300 : Colors.green.shade800, Icons.check_circle),
      _Status.modelMissing => (dark ? Colors.orange.shade300 : Colors.orange.shade800, Icons.download),
      _Status.error => (dark ? Colors.red.shade300 : Colors.red.shade700, Icons.cloud_off),
      _ => (theme.colorScheme.outline, Icons.info_outline),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const ListTile(title: Text('Conseiller Malin (IA locale)')),
      SwitchListTile(
        secondary: const Icon(Icons.auto_awesome),
        title: const Text('Activer le Conseiller Malin'),
        subtitle: const Text('Une IA qui tourne sur votre PC (Ollama) : rien ne part sur internet. '
            'Sans elle, tout fonctionne comme avant.'),
        value: s.enabled,
        onChanged: _toggle,
      ),
      if (s.enabled) ...[
        CheckboxListTile(
          contentPadding: const EdgeInsets.only(left: 72, right: 16),
          title: const Text('Comprendre mes tickets'),
          subtitle: const Text('Libellés abrégés traduits en noms clairs, avec catégorie et format.'),
          value: s.tickets,
          onChanged: (v) => _saveFlags(s.copyWith(tickets: v ?? true)),
        ),
        CheckboxListTile(
          contentPadding: const EdgeInsets.only(left: 72, right: 16),
          title: const Text('Expliquer mon budget'),
          subtitle: const Text('Les causes du mois et 3 conseils, avec des chiffres vérifiés.'),
          value: s.budget,
          onChanged: (v) => _saveFlags(s.copyWith(budget: v ?? true)),
        ),
        CheckboxListTile(
          contentPadding: const EdgeInsets.only(left: 72, right: 16),
          title: const Text('Moins cher pour le même usage'),
          subtitle: const Text('Parmi vos propres achats, avec l\'économie calculée sur vos tickets.'),
          value: s.cheaper,
          onChanged: (v) => _saveFlags(s.copyWith(cheaper: v ?? true)),
        ),
        const Divider(indent: 72),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SegmentedButton<AdvisorAddress>(
            showSelectedIcon: false,
            segments: [
              for (final a in AdvisorAddress.values)
                ButtonSegment(value: a, label: Text(a.label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
            ],
            selected: {_address},
            onSelectionChanged: (v) => setState(() {
              _address = v.first;
              _status = _Status.idle;
              _message = null;
            }),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            switch (_address) {
              AdvisorAddress.emulator => 'Adresse http://10.0.2.2:11434 : rien à préparer.',
              AdvisorAddress.usb => 'Adresse http://localhost:11434. Sur le PC, après chaque branchement : '
                  'adb reverse tcp:11434 tcp:11434',
              AdvisorAddress.wifi => 'Même Wi-Fi que le PC. Sur le PC : Ollama ouvert au réseau '
                  '(OLLAMA_HOST=0.0.0.0) et port 11434 autorisé dans le pare-feu.',
            },
            style: theme.textTheme.bodySmall,
          ),
        ),
        if (_address == AdvisorAddress.wifi)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: _ip,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Adresse IP du PC',
                hintText: '192.168.1.20',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            controller: _model,
            decoration: const InputDecoration(
              labelText: 'Modèle',
              helperText: 'qwen2.5 (conseillé) ou qwen2.5:3b, plus rapide sur un petit PC',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: _status == _Status.testing ? null : _saveAndTest,
              icon: _status == _Status.testing
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.network_check),
              label: const Text('Enregistrer et tester'),
            ),
          ),
        ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(width: 8),
                Expanded(child: SelectableText(_message!, style: TextStyle(color: color))),
              ]),
            ),
          ),
      ],
    ]);
  }
}
