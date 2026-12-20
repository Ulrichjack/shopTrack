import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoptrack/web/web_password_form.dart';

void main() {
  group('motDePasseProvisoireAChanger', () {
    test('bloque quand le marqueur est vrai', () {
      // Le patron a créé le compte, donc il connaît ce mot de passe. Tant
      // qu'il n'est pas remplacé, il peut ouvrir une session au nom de la
      // vendeuse — et l'historique d'audit attribuerait ces gestes à celle-ci.
      expect(
        motDePasseProvisoireAChanger(const {'must_change_password': true}),
        isTrue,
      );
    });

    test('laisse passer un compte normal', () {
      expect(motDePasseProvisoireAChanger(null), isFalse);
      expect(motDePasseProvisoireAChanger(const {}), isFalse);
      expect(
        motDePasseProvisoireAChanger(const {'must_change_password': false}),
        isFalse,
      );
    });

    test('n’enferme personne sur une valeur d’un autre type', () {
      // Un marqueur mal écrit côté serveur ne doit pas bloquer pour toujours
      // un compte qui n'a aucun écran pour s'en sortir.
      expect(
        motDePasseProvisoireAChanger(const {'must_change_password': 'true'}),
        isFalse,
      );
      expect(
        motDePasseProvisoireAChanger(const {'must_change_password': 1}),
        isFalse,
      );
    });
  });

  testWidgets('mot de passe imposé : la page reste, pas d’écran blanc', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => fermerFormulaireMotDePasse(context),
            child: const Text('page'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('page'));
    await tester.pumpAndSettle();
    expect(find.text('page'), findsOneWidget);
  });

  testWidgets('ouvert en boîte de dialogue, il se ferme', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<bool>(
              context: context,
              builder: (dialogue) => TextButton(
                onPressed: () => fermerFormulaireMotDePasse(dialogue),
                child: const Text('fermer'),
              ),
            ),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('fermer'));
    await tester.pumpAndSettle();
    expect(find.text('fermer'), findsNothing);
    expect(find.text('ouvrir'), findsOneWidget);
  });
}
