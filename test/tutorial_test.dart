import 'package:film_picker/app.dart';
import 'package:film_picker/controllers/app_controller.dart';
import 'package:film_picker/services/database_memory.dart';
import 'package:film_picker/tutorial/tutorial_controller.dart';
import 'package:film_picker/tutorial/tutorial_step.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Test del tutorial in-app: flag di persistenza (primo avvio ON, "Salta" e
/// ultimo "Ok" → OFF, riattivazione → ON), logica del controller e
/// comportamento dell'overlay all'avvio.
///
/// Nota: nei test widget NON si chiama AppController.init() (il secure
/// storage sotto fake-async non completa); si imposta forceMock per evitare
/// rete. I test di persistenza usano MemoryDatabase (niente I/O reale).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Flag tutorial (tutorial_enabled)', () {
    test('primo avvio: chiave assente nel DB → ON', () async {
      final db = MemoryDatabase();
      await db.init();
      final app = AppController(db);
      await app.init();
      expect(app.tutorialEnabled, isTrue);
    });

    test('OFF persiste alla riapertura', () async {
      final db = MemoryDatabase();
      await db.init();
      final app = AppController(db);
      await app.init();
      await app.setTutorialEnabled(false);
      expect(app.tutorialEnabled, isFalse);
      expect(await db.getSetting('tutorial_enabled'), 'false');
      // "Riavvio": nuovo controller sullo stesso DB → resta OFF.
      final app2 = AppController(db);
      await app2.init();
      expect(app2.tutorialEnabled, isFalse);
    });

    test('riattivazione → ON persistito', () async {
      final db = MemoryDatabase();
      await db.init();
      final app = AppController(db);
      await app.init();
      await app.setTutorialEnabled(false);
      await app.setTutorialEnabled(true);
      expect(app.tutorialEnabled, isTrue);
      expect(await db.getSetting('tutorial_enabled'), 'true');
    });
  });

  group('TutorialController (senza navigator: navigazione no-op)', () {
    late AppController app;
    late TutorialController tutorial;

    setUp(() async {
      final db = MemoryDatabase();
      await db.init();
      app = AppController(db);
      tutorial = TutorialController(app);
    });

    test('start → attivo dal passo 0', () async {
      expect(tutorial.active, isFalse);
      await tutorial.start();
      expect(tutorial.active, isTrue);
      expect(tutorial.stepIndex, 0);
    });

    test('"Salta tutorial" → chiude e mette il flag OFF', () async {
      await tutorial.start();
      await tutorial.skip();
      expect(tutorial.active, isFalse);
      expect(app.tutorialEnabled, isFalse);
    });

    test('ultimo "Ok" → chiude e mette il flag OFF', () async {
      await tutorial.start();
      for (var i = 0; i < kTutorialSteps.length - 1; i++) {
        await tutorial.next();
      }
      expect(tutorial.stepIndex, kTutorialSteps.length - 1);
      await tutorial.next(); // "Ok" finale
      expect(tutorial.active, isFalse);
      expect(app.tutorialEnabled, isFalse);
    });

    test('riavvio dopo skip: riparte dal passo 0', () async {
      await tutorial.start();
      await tutorial.next();
      await tutorial.next();
      await tutorial.skip();
      await tutorial.start();
      expect(tutorial.stepIndex, 0);
      expect(tutorial.active, isTrue);
    });
  });

  group('Passi del tutorial', () {
    test('6-8 passi, testi brevi, ultimo con "Ok"', () {
      expect(kTutorialSteps.length, inInclusiveRange(6, 8));
      expect(kTutorialSteps.last.isLast, isTrue);
      expect(kTutorialSteps.last.actionLabel, 'Ok');
      for (final step in kTutorialSteps) {
        expect(step.title.trim(), isNotEmpty);
        expect(step.description.trim(), isNotEmpty);
      }
    });
  });

  group('Tutorial UI (primo avvio)', () {
    // Lascia girare il loop di misura dell'overlay: il misuratore attende la
    // fine della transizione di route (~300ms), 3 tick di rect stabile e poi
    // mostra il fumetto. Servono ~2s di pump per coprire il percorso completo.
    Future<void> settleOverlay(WidgetTester tester) async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
    }

    testWidgets('overlay presente all\'avvio, "Salta tutorial" lo spegne',
        (tester) async {
      final db = MemoryDatabase();
      await db.init();
      final app = AppController(db);
      app.forceMock = true; // dati demo: zero rete
      // tutorialEnabled default true = primo avvio.
      await tester.pumpWidget(FilmPickerApp(app: app));
      await tester.pump(); // HomeScreen costruita
      await tester.pump(); // post-frame: tutorial.start()
      await settleOverlay(tester);

      expect(find.byKey(const Key('tutorial-salta')), findsOneWidget);
      expect(find.byKey(const Key('tutorial-avanti')), findsOneWidget);

      await tester.tap(find.byKey(const Key('tutorial-salta')));
      await tester.pumpAndSettle();

      expect(app.tutorialEnabled, isFalse);
      expect(find.byKey(const Key('tutorial-salta')), findsNothing);
      // La home resta utilizzabile.
      expect(find.text('Scegli la serata'), findsOneWidget);
    });

    testWidgets('"Ok" lungo tutti i passi chiude e torna alla home',
        (tester) async {
      final db = MemoryDatabase();
      await db.init();
      final app = AppController(db);
      app.forceMock = true;
      await tester.pumpWidget(FilmPickerApp(app: app));
      await tester.pump();
      await tester.pump();
      await settleOverlay(tester);

      // Avanza su tutti gli passi (ogni tap naviga + rimisura il target).
      for (var i = 0; i < kTutorialSteps.length; i++) {
        expect(find.byKey(const Key('tutorial-avanti')), findsOneWidget,
            reason: 'passo ${i + 1}');
        await tester.tap(find.byKey(const Key('tutorial-avanti')));
        await tester.pump();
        await settleOverlay(tester);
      }

      expect(app.tutorialEnabled, isFalse);
      expect(find.byKey(const Key('tutorial-salta')), findsNothing);
      // Tornato alla home (prima route).
      expect(find.text('Scegli la serata'), findsOneWidget);
    });
  });
}
