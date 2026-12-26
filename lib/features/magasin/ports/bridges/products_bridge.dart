import '../../../shopping/integration/demo_gateways.dart';
import '../product_reader.dart';
import '../stubs/stub_product_reader.dart';

/// Products as Gestion 5 numbers them, so prices, lists and receipts share the
/// same product ids until Gestion 2 delivers the real catalogue.
class DemoCatalogProductReader extends StubProductReader {
  DemoCatalogProductReader()
    : super(
        products: [
          for (final p in DemoProductGateway.products)
            ProductSummary(
              id: p.id,
              name: p.name,
              category: p.category ?? '',
              defaultAisle: p.category,
            ),
        ],
      );
}
