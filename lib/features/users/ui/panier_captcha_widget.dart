import 'dart:async';

import 'package:flutter/material.dart';

import '../logic/panier_captcha.dart';
import '../services/captcha_verifier.dart';
import 'auth_widgets.dart';

/// Champ case à cocher « Je ne suis pas un robot » ouvrant PanierCaptcha.
///
/// NOTE : PanierCaptcha est une démo locale hors ligne (aucun appel réseau ni
/// reCAPTCHA). Ce composant ne fournit pas une vraie protection anti-bot.
class PanierCaptchaField extends StatefulWidget {
  const PanierCaptchaField({
    super.key,
    required this.verifier,
    required this.token,
    required this.onTokenChanged,
    this.enabled = true,
  });

  final CaptchaVerifier verifier;
  final String? token;
  final ValueChanged<String?> onTokenChanged;
  final bool enabled;

  @override
  State<PanierCaptchaField> createState() => _PanierCaptchaFieldState();
}

class _PanierCaptchaFieldState extends State<PanierCaptchaField> {
  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;

  bool get _isVerified => widget.token != null && widget.token!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _syncCooldown();
  }

  @override
  void didUpdateWidget(covariant PanierCaptchaField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.token != widget.token && widget.token == null) {
      _syncCooldown();
    }
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  Future<void> _syncCooldown() async {
    Duration? remaining;
    try {
      remaining = await widget.verifier.remainingCooldown();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    if (remaining == null) {
      _cooldownTimer?.cancel();
      if (_cooldownSeconds != 0) {
        setState(() => _cooldownSeconds = 0);
      }
      return;
    }

    final secs = (remaining.inMilliseconds / 1000).ceil().clamp(1, 999);
    setState(() => _cooldownSeconds = secs);
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      Duration? left;
      try {
        left = await widget.verifier.remainingCooldown();
      } catch (_) {
        _cooldownTimer?.cancel();
        return;
      }
      if (!mounted) return;
      if (left == null) {
        _cooldownTimer?.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(
          () => _cooldownSeconds = (left!.inMilliseconds / 1000).ceil().clamp(1, 999),
        );
      }
    });
  }

  Future<void> _openChallenge() async {
    if (!widget.enabled || _isVerified) return;
    Duration? cooldown;
    CaptchaChallenge? challenge;
    try {
      cooldown = await widget.verifier.remainingCooldown();
      if (cooldown == null) {
        challenge = await widget.verifier.generateChallenge();
      }
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final token = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PanierCaptchaDialog(
        verifier: widget.verifier,
        initialCooldown: cooldown,
        initialChallenge: challenge,
      ),
    );
    if (!mounted) return;
    await _syncCooldown();
    if (token != null && token.isNotEmpty) {
      widget.onTokenChanged(token);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: _isVerified ? scheme.primary : scheme.outlineVariant,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: widget.enabled && !_isVerified ? _openChallenge : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Checkbox(
                value: _isVerified,
                onChanged: widget.enabled && !_isVerified
                    ? (_) => _openChallenge()
                    : null,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Je ne suis pas un robot',
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      _isVerified
                          ? 'Vérifié (usage unique)'
                          : _cooldownSeconds > 0
                              ? 'Pause de sécurité : $_cooldownSeconds s'
                              : 'PanierCaptcha — démo locale',
                      style: textTheme.bodySmall?.copyWith(
                        color: _isVerified
                            ? scheme.primary
                            : _cooldownSeconds > 0
                                ? scheme.error
                                : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                _isVerified ? Icons.verified_user : Icons.shopping_basket_outlined,
                color: _isVerified ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PanierCaptchaDialog extends StatefulWidget {
  const _PanierCaptchaDialog({
    required this.verifier,
    this.initialCooldown,
    this.initialChallenge,
  });

  final CaptchaVerifier verifier;
  final Duration? initialCooldown;
  final CaptchaChallenge? initialChallenge;

  @override
  State<_PanierCaptchaDialog> createState() => _PanierCaptchaDialogState();
}

class _PanierCaptchaDialogState extends State<_PanierCaptchaDialog> {
  CaptchaChallenge? _challenge;
  final List<String> _selectedIds = [];
  Timer? _timer;
  int _secondsLeft = 30;
  int _cooldownSeconds = 0;
  String? _feedback;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialCooldown != null) {
      _startCooldownTimer(widget.initialCooldown!);
    } else if (widget.initialChallenge != null) {
      _activateChallenge(widget.initialChallenge!);
    } else {
      _initStateAsync();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _initStateAsync() async {
    final cooldown = await widget.verifier.remainingCooldown();
    if (!mounted) return;
    if (cooldown != null) {
      _startCooldownTimer(cooldown);
      return;
    }
    await _loadNewChallenge();
  }

  void _startCooldownTimer(Duration remaining) {
    _timer?.cancel();
    _challenge = null;
    _selectedIds.clear();
    _cooldownSeconds = (remaining.inMilliseconds / 1000).ceil().clamp(1, 999);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) async {
      final left = await widget.verifier.remainingCooldown();
      if (!mounted) return;
      if (left == null) {
        _timer?.cancel();
        setState(() {
          _cooldownSeconds = 0;
          _feedback = null;
        });
        await _loadNewChallenge();
      } else {
        setState(
          () => _cooldownSeconds = (left.inMilliseconds / 1000).ceil().clamp(1, 999),
        );
      }
    });
  }

  void _activateChallenge(CaptchaChallenge challenge) {
    _timer?.cancel();
    final left = challenge.expiresAt.difference(challenge.createdAt).inSeconds;
    _challenge = challenge;
    _selectedIds.clear();
    _secondsLeft = left.clamp(1, 30);

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_secondsLeft <= 1) {
        _timer?.cancel();
        _handleTimeout();
      } else {
        setState(() => _secondsLeft -= 1);
      }
    });
  }

  Future<void> _loadNewChallenge() async {
    _timer?.cancel();
    final challenge = await widget.verifier.generateChallenge();
    if (!mounted) return;
    setState(() => _activateChallenge(challenge));
  }

  Future<void> _handleTimeout() async {
    final challenge = _challenge;
    if (challenge == null || _submitting) return;
    await _verifyChallenge(challenge.id, const []);
  }

  void _toggleItem(CaptchaFoodItem item) {
    if (_submitting || _cooldownSeconds > 0) return;
    setState(() {
      if (_selectedIds.contains(item.id)) {
        _selectedIds.remove(item.id);
      } else {
        _selectedIds.add(item.id);
      }
    });
  }

  void _addItemFromDrag(CaptchaFoodItem item) {
    if (_submitting || _cooldownSeconds > 0) return;
    if (_selectedIds.contains(item.id)) return;
    setState(() => _selectedIds.add(item.id));
  }

  Future<void> _submit() async {
    final challenge = _challenge;
    if (challenge == null || _submitting || _cooldownSeconds > 0) return;
    await _verifyChallenge(challenge.id, List<String>.from(_selectedIds));
  }

  Future<void> _verifyChallenge(String challengeId, List<String> selectedIds) async {
    setState(() => _submitting = true);
    try {
      final result = await widget.verifier.verifySelection(
        challengeId: challengeId,
        selectedItemIds: selectedIds,
      );
      if (!mounted) return;

      if (result.isVerified) {
        _timer?.cancel();
        Navigator.of(context).pop(result.token);
        return;
      }

      setState(() => _feedback = result.message);

      if (result.cooldownUntil != null) {
        final cooldown = await widget.verifier.remainingCooldown();
        if (!mounted) return;
        if (cooldown != null) {
          _startCooldownTimer(cooldown);
          return;
        }
      }

      await _loadNewChallenge();
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final challenge = _challenge;
    final inCooldown = _cooldownSeconds > 0;

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
      contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      title: Row(
        children: [
          Icon(Icons.shopping_basket_outlined, color: scheme.primary),
          const SizedBox(width: 8),
          const Expanded(child: Text('PanierCaptcha')),
          if (!inCooldown && challenge != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _secondsLeft <= 5
                    ? scheme.errorContainer
                    : scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                '$_secondsLeft s',
                style: textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: _secondsLeft <= 5
                      ? scheme.onErrorContainer
                      : scheme.onSecondaryContainer,
                ),
              ),
            ),
        ],
      ),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Démo locale (hors ligne — non anti-bot réel).',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (_feedback != null) ...[
                const SizedBox(height: 8),
                AuthErrorBanner(message: _feedback!),
              ],
              const SizedBox(height: 8),
              if (inCooldown)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.timer_outlined, size: 32, color: scheme.error),
                      const SizedBox(height: 6),
                      Text(
                        'Veuillez patienter $_cooldownSeconds s',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: scheme.error,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Un nouveau défi apparaîtra automatiquement après la pause.',
                        textAlign: TextAlign.center,
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                )
              else if (challenge == null)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                )
              else ...[
                Text(
                  challenge.instruction,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Glissez dans le panier ou appuyez pour ajouter/retirer.',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: challenge.gridItems.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 6,
                    mainAxisSpacing: 6,
                    mainAxisExtent: 62,
                  ),
                  itemBuilder: (context, index) {
                    final item = challenge.gridItems[index];
                    final selected = _selectedIds.contains(item.id);
                    final tile = _CaptchaFoodTile(
                      item: item,
                      selected: selected,
                      onTap: () => _toggleItem(item),
                    );
                    return Draggable<CaptchaFoodItem>(
                      data: item,
                      dragAnchorStrategy: pointerDragAnchorStrategy,
                      feedback: Material(
                        elevation: 4,
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(
                          width: 84,
                          height: 64,
                          child: _CaptchaFoodTile(
                            item: item,
                            selected: true,
                            onTap: null,
                          ),
                        ),
                      ),
                      childWhenDragging: Opacity(opacity: 0.4, child: tile),
                      child: tile,
                    );
                  },
                ),
                const SizedBox(height: 8),
                DragTarget<CaptchaFoodItem>(
                  onAcceptWithDetails: (details) => _addItemFromDrag(details.data),
                  builder: (context, candidateData, _) {
                    final hovering = candidateData.isNotEmpty;
                    final selectedItems = challenge.gridItems
                        .where((i) => _selectedIds.contains(i.id))
                        .toList();
                    return Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: hovering
                            ? scheme.primaryContainer.withValues(alpha: 0.6)
                            : scheme.surfaceContainerHighest
                                .withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: hovering
                              ? scheme.primary
                              : scheme.outlineVariant,
                          width: hovering ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.shopping_basket,
                                size: 16,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Panier (${selectedItems.length})',
                                style: textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          if (selectedItems.isEmpty)
                            Text(
                              'Déposez les aliments ici',
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            )
                          else
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                for (final item in selectedItems)
                                  InputChip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text('${item.emoji} ${item.name}'),
                                    onDeleted: () => _toggleItem(item),
                                    onPressed: () => _toggleItem(item),
                                    deleteButtonTooltipMessage:
                                        'Retirer ${item.name}',
                                  ),
                              ],
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (!inCooldown)
          TextButton(
            onPressed: _submitting ? null : _loadNewChallenge,
            child: const Text('Nouveau défi'),
          ),
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        if (!inCooldown)
          FilledButton(
            onPressed: (_submitting || _selectedIds.isEmpty) ? null : _submit,
            child: const Text('Valider'),
          ),
      ],
    );
  }
}

class _CaptchaFoodTile extends StatelessWidget {
  const _CaptchaFoodTile({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final CaptchaFoodItem item;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      selected: selected,
      label: '${item.name} (${item.category.singular})',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: selected
                ? scheme.primaryContainer
                : scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(item.emoji, style: const TextStyle(fontSize: 22)),
              const SizedBox(height: 1),
              Text(
                item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: textTheme.labelSmall?.copyWith(
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  color: selected
                      ? scheme.onPrimaryContainer
                      : scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
