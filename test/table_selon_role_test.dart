import 'package:flutter_test/flutter_test.dart';
import 'package:shoptrack/core/sync/pull_registry.dart';
import 'package:shoptrack/core/sync/table_selon_role.dart';

void main() {
  test('le patron lit les tables, le vendeur les vues sans coûts', () {
    for (final table in tablesAvecCouts) {
      expect(tableSelonRole(table, true), table);
      expect(tableSelonRole(table, false), 'vendeur_$table');
    }
  });

  test('une table sans coût ne change pas selon le rôle', () {
    expect(tableSelonRole('cash_movements', false), 'cash_movements');
  });

  test('chaque table à coûts est bien téléchargée', () {
    expect({for (final t in tablesTirees) t.nom}, containsAll(tablesAvecCouts));
  });
}
