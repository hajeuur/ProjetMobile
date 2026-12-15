import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:produits_stock/core/db/app_database.dart';
import 'package:produits_stock/features/products/models/product.dart';
import 'package:produits_stock/features/products/repositories/hive_product_repository.dart';

import 'helpers/hive_test_db.dart';

void main() {
  late Directory tempDir;
  late AppDatabase appDb;
  late HiveProductRepository repository;
  var boxCounter = 0;

  setUpAll(() async {
    tempDir = await initTestHive();
  });

  tearDownAll(() => disposeTestHive(tempDir));

  setUp(() async {
    appDb = createTestAppDatabase('products_test_${boxCounter++}');
    repository = HiveProductRepository(database: appDb);
  });

  tearDown(() => appDb.close());

  test('save creates a product and assigns an id', () async {
    final saved = await repository.save(
      const Product(name: 'Riz', quantity: 10, unit: 'kg'),
    );

    expect(saved.id, isNotNull);
    expect(saved.createdAt, isNotNull);

    final fetched = await repository.getById(saved.id!);
    expect(fetched, isNotNull);
    expect(fetched!.name, 'Riz');
  });

  test('save updates an existing product', () async {
    final saved = await repository.save(const Product(name: 'Semoule'));
    final updated = await repository.save(
      saved.copyWith(quantity: 99, price: 3.5),
    );

    expect(updated.id, saved.id);
    final fetched = await repository.getById(saved.id!);
    expect(fetched!.quantity, 99);
    expect(fetched.price, closeTo(3.5, 0.001));
  });

  test('getByBarcode finds the matching product only', () async {
    await repository.save(
      const Product(name: 'Eau', barcode: '6111000000017'),
    );
    await repository.save(const Product(name: 'Jus', barcode: '6111000000024'));

    final found = await repository.getByBarcode('6111000000017');
    expect(found?.name, 'Eau');

    final missing = await repository.getByBarcode('0000000000000');
    expect(missing, isNull);
  });

  test('getAll filters by query across name, brand and barcode', () async {
    await repository.save(const Product(name: 'Café moulu', brand: 'Lavazza'));
    await repository.save(
      const Product(name: 'Thé vert', barcode: '1234567890123'),
    );
    await repository.save(const Product(name: 'Chocolat', brand: 'Côte d’Or'));

    expect((await repository.getAll(query: 'caf')).length, 1);
    expect((await repository.getAll(query: 'lavazza')).single.name,
        'Café moulu');
    expect((await repository.getAll(query: '12345')).single.name, 'Thé vert');
    expect((await repository.getAll()).length, 3);
  });

  test('getAll lowStockOnly returns quantity <= min_stock', () async {
    await repository.save(const Product(name: 'A', quantity: 2, minStock: 5));
    await repository.save(const Product(name: 'B', quantity: 10, minStock: 5));
    await repository.save(const Product(name: 'C', quantity: 5, minStock: 5));

    final low = await repository.getAll(lowStockOnly: true);
    expect(low.map((p) => p.name).toSet(), {'A', 'C'});
  });

  test('adjustQuantity clamps at zero and never goes negative', () async {
    final saved =
        await repository.save(const Product(name: 'Sucre', quantity: 2));

    await repository.adjustQuantity(saved.id!, -5);
    expect((await repository.getById(saved.id!))!.quantity, 0);

    await repository.adjustQuantity(saved.id!, 3);
    expect((await repository.getById(saved.id!))!.quantity, 3);
  });

  test('delete removes the product', () async {
    final saved = await repository.save(const Product(name: 'Sel'));
    await repository.delete(saved.id!);

    expect(await repository.getById(saved.id!), isNull);
    expect(await repository.getAll(), isEmpty);
  });

  test('countLowStock matches low-stock rows', () async {
    await repository.save(const Product(name: 'A', quantity: 0, minStock: 3));
    await repository.save(const Product(name: 'B', quantity: 8, minStock: 3));

    expect(await repository.countLowStock(), 1);
  });

  test('data persists in the Hive box across reopen', () async {
    final boxName = 'products_persist_${boxCounter++}';
    final first = createTestAppDatabase(boxName);
    final firstRepo = HiveProductRepository(database: first);
    await firstRepo.save(const Product(name: 'Persistant', quantity: 7));
    await first.close();

    final reopened = createTestAppDatabase(boxName);
    final reopenedRepo = HiveProductRepository(database: reopened);
    final items = await reopenedRepo.getAll();
    expect(items, hasLength(1));
    expect(items.single.name, 'Persistant');
    expect(items.single.quantity, 7);
    await reopened.close();
  });
}
