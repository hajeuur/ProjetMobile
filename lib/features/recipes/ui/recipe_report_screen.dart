import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../services/recipe_report.dart';

/// Aperçu du rapport PDF du mois, avec partage (WhatsApp, e-mail…) et
/// impression, comme le rapport budget de la gestion 5.
class RecipeReportScreen extends StatefulWidget {
  const RecipeReportScreen({super.key, required this.content});
  final RecipeReportContent content;

  @override
  State<RecipeReportScreen> createState() => _RecipeReportScreenState();
}

class _RecipeReportScreenState extends State<RecipeReportScreen> {
  late final Future<Uint8List> _pdf = _build();

  Future<Uint8List> _build() async => RecipeReportBuilder(await RecipeReportFonts.load()).build(widget.content);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Rapport · ${widget.content.monthLabel}')),
        body: FutureBuilder<Uint8List>(
          future: _pdf,
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Rapport indisponible : ${snap.error}')));
            }
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            return PdfPreview(
              build: (_) async => snap.data!,
              pdfFileName: widget.content.fileName,
              canChangeOrientation: false,
              canChangePageFormat: false,
              canDebug: false,
            );
          },
        ),
      );
}
