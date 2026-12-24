import 'package:flutter_test/flutter_test.dart';
import 'package:shoptrack/web/web_simple_sale_form.dart';

void main() {
  final produits = [
    {'id': 'a', 'barcode': '123'},
    {'id': 'b', 'barcode': ' 456 '},
    {'id': 'c', 'barcode': '789'},
    {'id': 'd', 'barcode': '789'},
    {'id': 'e', 'barcode': null},
  ];

  test('un scan trouve le produit au code exact', () {
    expect(produitPourCode(produits, '123')?['id'], 'a');
    expect(produitPourCode(produits, '456')?['id'], 'b');
  });

  test('un code partiel n’ajoute rien', () {
    expect(produitPourCode(produits, '12'), isNull);
  });

  test('deux produits au même code : on laisse choisir', () {
    expect(produitPourCode(produits, '789'), isNull);
  });

  test('un code vide ne trouve rien', () {
    expect(produitPourCode(produits, '  '), isNull);
  });
}
