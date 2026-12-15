import 'package:film_picker/app.dart';
import 'package:film_picker/controllers/app_controller.dart';
import 'package:film_picker/services/database_memory.dart';
import 'package:film_picker/tutorial/tutorial_overlay.dart';
import 'package:film_picker/tutorial/tutorial_step.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Verifica la geometria dell'overlay tutorial: ad ogni passo il ritaglio
/// (spotlight) è agganciato al widget reale misurato tramite GlobalKey, il
/// bersaglio è su schermo e il fumetto non lo copre. Superficie a dimensioni
/// di telefono (412x915 logici, tipico di un telefono Android).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Lascia girare il loop di misura dell'overlay (24 tick da 50ms) e poi
  /// stabilizza transizioni/scroll.
  Future<void> settleOverlay(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  testWidgets('ogni passo evidenzia il widget reale senza coprirlo',
      (tester) async {
    const screen = Size(412, 915);
    tester.binding.setSurfaceSize(screen);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final db = MemoryDatabase();
    await db.init();
    final app = AppController(db);
    app.forceMock = true; // dati demo: zero rete
    await tester.pumpWidget(FilmPickerApp(app: app));
    await tester.pump(); // HomeScreen costruita
    await tester.pump(); // post-frame: tutorial.start()
    await settleOverlay(tester);

    for (var i = 0; i < kTutorialSteps.length; i++) {
      final passo = i + 1;
      final step = kTutorialSteps[i];

      // Il bersaglio deve essere stato misurato: niente fallback alla card
      // informativa per un target raggiungibile.
      final target = TutorialOverlay.debugLastTargetRect;
      expect(target, isNotNull, reason: 'passo $passo: target non misurato');

      // Il bersaglio deve stare INTERO su schermo: il bug originale era un
      // riquadro fisso che tagliava o mancava gli elementi, quindi niente
      // bersagli mozzati dai bordi.
      expect(
        target!.left >= 0 &&
            target.right <= screen.width &&
            target.top >= 0 &&
            target.bottom <= screen.height,
        isTrue,
        reason: 'passo $passo: bersaglio tagliato dallo schermo',
      );

      // Fumetto presente e dentro lo schermo.
      final bubble = TutorialOverlay.debugLastBubbleRect;
      expect(bubble, isNotNull, reason: 'passo $passo: niente fumetto');
      expect(
        bubble!.left >= 0 &&
            bubble.top >= 0 &&
            bubble.right <= screen.width &&
            bubble.bottom <= screen.height,
        isTrue,
        reason: 'passo $passo: fumetto fuori dallo schermo',
      );

      if (step.targetKeys.length > 1) {
        // Bersaglio multi-sezione (passo impostazioni: 4 sezioni union =
        // ~754px su 915px di schermo): lo spazio libero restante (72/89px)
        // e' piu' corto del fumetto (~263px), quindi il fumetto PUO'
        // sovrapporsi ai bordi del bersaglio — e' l'unico compromesso
        // geometrico possibile senza mozzare il bersaglio. Requisito
        // realistico: non coprire il centro (dove punta la freccia).
        expect(
          !bubble.contains(target.center),
          isTrue,
          reason: 'passo $passo: il fumetto copre il centro del bersaglio',
        );
      } else {
        // Bersaglio singolo: il fumetto non deve coprirlo per niente.
        expect(bubble.overlaps(target!), isFalse,
            reason: 'passo $passo: il fumetto copre il bersaglio');
      }

      expect(find.byKey(const Key('tutorial-avanti')), findsOneWidget,
          reason: 'passo $passo: pulsante avanti mancante');
      await tester.tap(find.byKey(const Key('tutorial-avanti')));
      await tester.pump();
      await settleOverlay(tester);
    }

    // L'ultimo "Ok" chiude il tutorial e lo disattiva.
    expect(app.tutorialEnabled, isFalse);
    expect(find.byKey(const Key('tutorial-salta')), findsNothing);
  });
}
