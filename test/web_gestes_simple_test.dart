import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoptrack/web/web_product_detail.dart';
import 'package:shoptrack/web/web_reopen_day.dart';
import 'package:shoptrack/web/web_shop_create_form.dart';
import 'package:shoptrack/web/web_stock_correction_form.dart';

void main() {
  group('noteReouverture', () {
    // 18 h 05 UTC = 19 h 05 au Cameroun.
    final instant = DateTime.utc(2026, 12, 20, 18, 5);

    test('garde la note, le comptage et l’écart', () {
      expect(
        noteReouverture({
          'note': ' Manque un billet ',
          'physical_cash': 9500,
          'cash_gap': -500,
        }, instant),
        'Manque un billet\n'
        'Rouverte le 20/12 à 19:05\n'
        '(comptage précédent : 9500 F — écart : -500 F)',
      );
    });

    test('un tiroir jamais compté ne devient pas zéro', () {
      final note = noteReouverture({'note': null}, instant);
      expect(note, startsWith('Rouverte le'));
      expect(note, contains('non compté'));
      expect(note, isNot(contains('0 F')));
    });
  });

  test('resumeCorrection annonce le sens de la correction', () {
    expect(resumeCorrection(12, 10), 'Le stock passera de 12 à 10 (−2).');
    expect(resumeCorrection(3, 10), 'Le stock passera de 3 à 10 (+7).');
    expect(resumeCorrection(4, 4), 'Aucun changement.');
  });

  Future<void> afficher(WidgetTester tester, Widget contenu) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 640),
            textScaler: TextScaler.linear(1.4),
          ),
          child: Scaffold(body: contenu),
        ),
      ),
    );
  }

  const produit = {'id': 'p1', 'name': 'Savon', 'quantity': 12, 'sell_price': 500};

  testWidgets('correction : refuse un champ vide, annonce l’écart', (
    tester,
  ) async {
    await afficher(
      tester,
      const WebStockCorrectionForm(shopId: 's1', produit: produit),
    );
    await tester.tap(find.text('Enregistrer la correction'));
    await tester.pump();
    expect(find.text('Entre la quantité comptée en rayon.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '10');
    await tester.pump();
    expect(find.text('Le stock passera de 12 à 10 (−2).'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('boutique : refuse un nom vide', (tester) async {
    await afficher(tester, const WebShopCreateForm(boutiqueActive: 's1'));
    await tester.tap(find.text('Créer la boutique'));
    await tester.pump();
    expect(find.textContaining('Donne un nom'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final patron in [true, false]) {
    testWidgets('fiche : corriger et supprimer, patron=$patron', (
      tester,
    ) async {
      await afficher(
        tester,
        WebProductDetail(
          produit: produit,
          estPatron: patron,
          stockInitialAutorise: true,
          shopId: 's1',
        ),
      );
      final attendu = patron ? findsOneWidget : findsNothing;
      expect(find.text('Corriger le stock'), attendu);
      expect(find.text('Supprimer (créé par erreur)'), attendu);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('fiche hors mode simple : le stock ne se corrige pas ici', (
    tester,
  ) async {
    await afficher(
      tester,
      const WebProductDetail(
        produit: produit,
        estPatron: true,
        stockInitialAutorise: false,
        shopId: 's1',
      ),
    );
    expect(find.text('Corriger le stock'), findsNothing);
    expect(find.text('Supprimer (créé par erreur)'), findsNothing);
  });
}
