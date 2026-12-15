import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../providers/products_provider.dart';
import '../services/nfc_service.dart';
import 'product_form_screen.dart';

/// Scan d'un code-barres (caméra + lampe/torch) pour retrouver un produit
/// en stock ou en créer un via Open Food Facts.
class BarcodeScanScreen extends StatefulWidget {
  const BarcodeScanScreen({super.key});

  @override
  State<BarcodeScanScreen> createState() => _BarcodeScanScreenState();
}

class _BarcodeScanScreenState extends State<BarcodeScanScreen> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
  );

  bool _handling = false;
  bool _torchOn = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handling) return;
    final code = capture.barcodes.firstOrNull?.rawValue;
    if (code == null || code.isEmpty) return;

    setState(() => _handling = true);
    await _handleCode(code);
  }

  Future<void> _handleCode(String code) async {
    final provider = context.read<ProductsProvider>();

    // 1) Déjà en stock local ?
    final existing = await provider.findByBarcode(code);
    if (!mounted) return;
    if (existing != null) {
      Navigator.of(context).pop(code);
      return;
    }

    // 2) Sinon : pré-remplissage Open Food Facts -> formulaire de création.
    final off = await provider.lookupBarcode(code);
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ProductFormScreen(
          prefilled: off?.copyWith(barcode: code),
        ),
      ),
    );
  }

  Future<void> _toggleTorch() async {
    await _controller.toggleTorch();
    if (mounted) setState(() => _torchOn = !_torchOn);
  }

  Future<void> _readNfc() async {
    final provider = context.read<ProductsProvider>();
    final result = await provider.readNfcTag();
    if (!mounted) return;

    final text = result.tag?.firstText;
    if (result.status == NfcStatus.success && text != null && text.isNotEmpty) {
      await _handleCode(text);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(result.message ?? 'Lecture NFC indisponible')),
    );
    if (mounted) setState(() => _handling = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scanner un code-barres'),
        actions: [
          IconButton(
            tooltip: _torchOn ? 'Éteindre la lampe' : 'Allumer la lampe',
            icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off),
            onPressed: _toggleTorch,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                MobileScanner(
                  controller: _controller,
                  onDetect: _onDetect,
                ),
                const _ScannerFrame(),
                if (_handling)
                  Container(
                    color: Colors.black45,
                    child: const Center(child: CircularProgressIndicator()),
                  ),
              ],
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  TextButton.icon(
                    onPressed: _handling ? null : _readNfc,
                    icon: const Icon(Icons.nfc),
                    label: const Text('Lire une balise NFC'),
                  ),
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.keyboard),
                    label: const Text('Saisie manuelle'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScannerFrame extends StatelessWidget {
  const _ScannerFrame();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: 260,
        height: 260,
        decoration: BoxDecoration(
          border: Border.all(color: Colors.white70, width: 2),
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }
}
