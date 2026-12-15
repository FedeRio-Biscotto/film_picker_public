import 'package:film_picker/screens/info_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

/// Verifica che la schermata Info/Crediti mostri l'attribuzione TMDB richiesta
/// dai termini d'uso del servizio: frase ufficiale in inglese (esatta),
/// traduzione italiana, logo ufficiale da assets e dicitura "codice sorgente
/// pubblico, uso non commerciale" (mai "open source").
void main() {
  testWidgets('Info/Crediti mostra attribuzione TMDB, logo e dicitura licenza',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: InfoScreen()));

    // Frase ufficiale TMDB — esatta, senza modifiche.
    expect(
      find.textContaining(
          'This application uses TMDB and the TMDB APIs but is not endorsed, '
          'certified, or otherwise approved by TMDB.'),
      findsOneWidget,
    );
    // Traduzione italiana.
    expect(
      find.textContaining('non è approvata, certificata o sostenuta da TMDB'),
      findsOneWidget,
    );
    // Logo ufficiale da assets (SVG, non ricreato).
    expect(find.byType(SvgPicture), findsOneWidget);
    // Nome app + versione + dicitura (mai "open source").
    expect(find.text('Film Picker'), findsOneWidget);
    expect(find.text('Versione 1.0.0'), findsOneWidget);
    expect(find.text('Codice sorgente pubblico, uso non commerciale'),
        findsOneWidget);
    // Link a repository e licenza.
    expect(
        find.textContaining('github.com/FedeRio-Biscotto/Film_Picker_public'),
        findsWidgets);
    expect(find.textContaining('PolyForm Noncommercial 1.0.0'), findsOneWidget);
  });
}
