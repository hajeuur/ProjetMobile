import 'package:flutter/material.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:provider/provider.dart';

import 'core/db/demo_data.dart';
import 'features/products/providers/products_provider.dart';
import 'features/products/screens/products_list_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  await seedDemoDataIfNeeded();
  runApp(const ProduitsStockApp());
}

class ProduitsStockApp extends StatelessWidget {
  const ProduitsStockApp({super.key, this.productsProvider});

  /// Permet aux tests d'injecter un provider avec une base en mémoire.
  final ProductsProvider? productsProvider;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<ProductsProvider>(
      create: (_) => productsProvider ?? ProductsProvider(),
      child: MaterialApp(
        title: 'Produits & Stock',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
          useMaterial3: true,
        ),
        darkTheme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.teal,
            brightness: Brightness.dark,
          ),
          useMaterial3: true,
        ),
        home: const ProductsListScreen(),
      ),
    );
  }
}
