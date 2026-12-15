import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'tutorial_controller.dart';
import 'tutorial_step.dart';

/// Host dell'overlay tutorial: va montato SOPRA il navigator (nel `builder`
/// di MaterialApp in app.dart) così barriera, fumetto e pulsante "Salta"
/// restano visibili su qualunque route il tutorial stia mostrando.
class TutorialOverlayHost extends StatelessWidget {
  const TutorialOverlayHost({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<TutorialController>(
      builder: (context, tutorial, _) {
        if (!tutorial.active) return const SizedBox.shrink();
        return TutorialOverlay(controller: tutorial);
      },
    );
  }
}

/// Overlay di un passo: barriera scura con ritaglio (spotlight) sul target
/// (più chiavi target vengono unite in un unico ritaglio), fumetto con
/// freccia sopra o sotto il target senza coprirlo, card informativa centrata
/// quando non c'è un widget da indicare, e "Salta tutorial" in alto a
/// sinistra dentro la safe area. Se il target è fuori dallo schermo viene
/// prima portato in vista con lo scroll.
class TutorialOverlay extends StatefulWidget {
  const TutorialOverlay({super.key, required this.controller});

  final TutorialController controller;

  /// Hook di debug/test: ultimo rect del target misurato dall'overlay (null
  /// se il passo è in card informativa o il target non è stato trovato).
  static Rect? debugLastTargetRect;

  /// Hook di debug/test: ultimo rect del fumetto (null se non c'è fumetto).
  static Rect? debugLastBubbleRect;

  @override
  State<TutorialOverlay> createState() => _TutorialOverlayState();
}

class _TutorialOverlayState extends State<TutorialOverlay>
    with WidgetsBindingObserver {
  /// Rect del target misurato (null finché non misurato o se il passo non
  /// ha un target).
  Rect? _target;

  /// True se il passo ha un target ma non è stato trovato su schermo (es.
  /// sezione scrollata su telefono piccolo): l'overlay ripiega sulla card
  /// informativa invece di lasciare solo la barriera.
  bool _targetUnavailable = false;

  /// Rect del fumetto misurato dopo il layout: serve al painter per disegno
  /// la freccia che punta al target.
  Rect? _bubbleRect;

  Size _lastSize = Size.zero;

  Timer? _measureTimer;

  /// True dopo aver richiesto lo scroll per portare il target in vista: al
  /// massimo una volta per passo, così non si va in loop se lo scroll non
  /// risolve (si ripiega sulla card informativa).
  bool _scrollRequested = false;

  /// Cronometro dal via del passo corrente: serve alla scadenza [_deadlineMs].
  final Stopwatch _stepWatch = Stopwatch();

  // --- Stato del misuratore del passo corrente: viene AZZERATO a ogni
  // cambio passo, riavvio, rotazione o resize (niente stato residuo tra i
  // passi: era la causa dello spotlight congelato sul target precedente). ---

  /// Indice del passo in fase di misura (-1 = nessuno). Il controller è la
  /// stessa istanza (Consumer) e `currentStep` è un getter live: in
  /// didUpdateWidget il confronto tra oldWidget e widget dà sempre
  /// "identici", quindi il cambio passo si rileva da questo indice.
  int _measuringStep = -1;

  /// Ultimo rect misurato e tick consecutivi con lo stesso rect: il layout è
  /// stabile quando lo stesso rect si ripete per [_stableTicksNeeded] tick
  /// di fila (transizione di route, scroll e caricamenti sono finiti).
  Rect? _lastRect;
  int _stableTicks = 0;

  /// Retry a ogni tick finché il target non è pronto (context montato,
  /// RenderBox collegato con size, rect stabile); [_deadlineMs] è un timeout
  /// generoso oltre il quale si ripiega sulla card informativa. Niente
  /// finestre fisse: il target può arrivare con la transizione di route
  /// (~300ms), con lo scroll o con il caricamento dei dati.
  static const Duration _measureInterval = Duration(milliseconds: 50);
  static const int _stableTicksNeeded = 3;
  static const int _deadlineMs = 5000;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startMeasureLoop();
  }

  @override
  void didUpdateWidget(covariant TutorialOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Cambio passo (o riavvio del tutorial): si azzera tutto e si rimisura
    // da zero. Il confronto è sull'indice, non sull'identità del passo (vedi
    // [_measuringStep]).
    if (widget.controller.stepIndex != _measuringStep) {
      _resetMeasureState();
      _startMeasureLoop();
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    // Rotazione o resize della finestra: il target va rimisurato da zero.
    _resetMeasureState();
    _startMeasureLoop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _measureTimer?.cancel();
    super.dispose();
  }

  /// Azzera tutto lo stato del misuratore. Da chiamare solo prima di
  /// [_startMeasureLoop].
  void _resetMeasureState() {
    _measureTimer?.cancel();
    _measureTimer = null;
    _target = null;
    _targetUnavailable = false;
    _bubbleRect = null;
    _scrollRequested = false;
    _lastRect = null;
    _stableTicks = 0;
    _measuringStep = widget.controller.stepIndex;
    TutorialOverlay.debugLastTargetRect = null;
    TutorialOverlay.debugLastBubbleRect = null;
  }

  /// Avvia (o riavvia) la misura del passo corrente. Lo stato è già stato
  /// azzerato da [_resetMeasureState]; qui partono il cronometro e il tick
  /// periodico che riprova finché il target non è pronto.
  void _startMeasureLoop() {
    _measureTimer?.cancel();
    _measuringStep = widget.controller.stepIndex;
    _stepWatch
      ..reset()
      ..start();
    _measureTimer = Timer.periodic(_measureInterval, (_) => _measureTick());
  }

  /// Un tick di misura: prova a calcolare l'unione dei rect dei target del
  /// passo. Il passo è pronto quando i target sono montati con un RenderBox
  /// collegato, la route di destinazione ha finito la transizione e lo stesso
  /// rect si ripete per [_stableTicksNeeded] tick consecutivi. Oltre la
  /// scadenza si ripiega sulla card informativa (vedi [_expireOrFail]).
  void _measureTick() {
    if (!mounted) {
      _measureTimer?.cancel();
      return;
    }
    final keys = widget.controller.currentStep.targetKeys;
    if (keys.isEmpty) return; // passo in card informativa: niente da misurare
    final elapsed = _stepWatch.elapsedMilliseconds;

    // 1) Tutti i target devono essere montati con un RenderBox collegato.
    Rect? union;
    for (final key in keys) {
      final renderObject = key.currentContext?.findRenderObject();
      if (renderObject is! RenderBox ||
          !renderObject.hasSize ||
          !renderObject.attached) {
        // Non ancora pronto (route in push, widget in caricamento): si
        // riprova al tick successivo.
        union = null;
        break;
      }
      final origin = renderObject.localToGlobal(Offset.zero);
      final candidate = Rect.fromLTWH(
        origin.dx,
        origin.dy,
        renderObject.size.width,
        renderObject.size.height,
      );
      union = union == null ? candidate : union.expandToInclude(candidate);
    }
    if (union == null) {
      _expireOrFail(elapsed);
      return;
    }

    // 2) La route che contiene il target deve aver finito la transizione:
    //    durante il push il rect è in movimento e non va fissato.
    if (!_routeSettled(keys)) {
      _expireOrFail(elapsed);
      return;
    }

    // 3) Il target deve essere almeno in parte su schermo: se è una sezione
    //    scrollata, prima proviamo a portarla in vista (una sola volta).
    final screen = MediaQuery.sizeOf(context);
    if (!_visible(union, screen)) {
      _scrollIntoView(keys);
      _expireOrFail(elapsed);
      return;
    }

    // 4) Stabilità: stesso rect per N tick consecutivi → layout fermo.
    if (_lastRect == union) {
      _stableTicks++;
    } else {
      _lastRect = union;
      _stableTicks = 1;
    }
    if (_stableTicks < _stableTicksNeeded) {
      _expireOrFail(elapsed);
      return;
    }

    // Pronto: fissa il target (lo spotlight si aggancia al widget reale).
    _measureTimer?.cancel();
    _measureTimer = null;
    setState(() {
      _target = union;
      _targetUnavailable = false;
    });
    TutorialOverlay.debugLastTargetRect = union;
  }

  /// La route che contiene il target ha finito la transizione? Se l'animazione
  /// non è conclusa il rect è in movimento: meglio aspettare un altro tick.
  bool _routeSettled(List<GlobalKey> keys) {
    for (final key in keys) {
      final ctx = key.currentContext;
      if (ctx == null) continue;
      final route = ModalRoute.of(ctx);
      if (route == null) continue;
      final animation = route.animation;
      return animation == null ||
          animation.status == AnimationStatus.completed ||
          animation.status == AnimationStatus.dismissed;
    }
    // Nessun route d'antenato (target sulla home): niente transizione.
    return true;
  }

  bool _visible(Rect rect, Size screen) =>
      rect.left < screen.width &&
      rect.right > 0 &&
      rect.top < screen.height &&
      rect.bottom > 0;

  /// Tick non prolifico: oltre la scadenza [_deadlineMs] si chiude la misura.
  /// Se c'è un rect visibile (anche se non "stabile", es. elemento con
  /// animazione continua) lo usiamo: è meglio di una card centrata. Altrimenti
  /// ripieghiamo sulla card informativa.
  void _expireOrFail(int elapsedMs) {
    if (elapsedMs < _deadlineMs) return; // riprova al tick successivo
    _measureTimer?.cancel();
    _measureTimer = null;
    final rect = _lastRect;
    if (rect != null && _visible(rect, MediaQuery.sizeOf(context))) {
      setState(() => _target = rect);
      TutorialOverlay.debugLastTargetRect = rect;
      return;
    }
    setState(() => _targetUnavailable = true);
  }

  /// Scrolla il primo target con contesto al centro dello schermo: al tick
  /// successivo la rimisurazione aggancia il ritaglio. Al massimo una volta
  /// per passo (vedi [_scrollRequested]): se lo scroll non risolve si
  /// ripiega sulla card informativa invece di loopare all'infinito.
  void _scrollIntoView(List<GlobalKey> keys) {
    if (_scrollRequested) return;
    _scrollRequested = true;
    for (final key in keys) {
      final ctx = key.currentContext;
      if (ctx == null) continue;
      try {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.5,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      } catch (_) {
        // Nessun Scrollable antenato (target fisso): al tick successivo si
        // rimisura e, se resta fuori, si ripiega sulla card informativa.
      }
      break;
    }
  }

  /// Il delegate del fumetto riporta la sua rect durante il layout: la
  /// memorizziamo con un post-frame (niente setState during layout) e la
  /// usiamo per disegnare la freccia.
  void _onBubbleRect(Rect rect) {
    if (_bubbleRect == rect) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _bubbleRect != rect) {
        setState(() => _bubbleRect = rect);
        TutorialOverlay.debugLastBubbleRect = rect;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final step = widget.controller.currentStep;
    // Card informativa se il passo non ha target, o se il target c'è ma non
    // è raggiungibile su schermo (es. sezione scrollata su telefono piccolo).
    final infoMode = step.targetKeys.isEmpty || _targetUnavailable;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (size != _lastSize) {
          // Resize (finestra Windows trascinata): rimisura il target. Al
          // primo layout _lastSize è Size.zero e initState ha già avviato la
          // misura: non riavviare (evita il doppio loop all'avvio).
          final firstLayout = _lastSize == Size.zero;
          _lastSize = size;
          if (!firstLayout) {
            _resetMeasureState();
            _startMeasureLoop();
          }
        }
        final showBubble = !infoMode && _target != null;
        return Stack(
          children: [
            // Barriera scura: assorbe i tap (durante il tutorial si premono
            // Continua/Ok, non il pulsante reale) e ritaglia il target.
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: CustomPaint(
                  painter: _SpotlightPainter(
                    target: _target,
                    bubble: showBubble ? _bubbleRect : null,
                    arrowColor: Theme.of(context).colorScheme.surface,
                  ),
                ),
              ),
            ),
            if (showBubble)
              _Bubble(
                step: step,
                controller: widget.controller,
                target: _target!,
                screen: size,
                onRect: _onBubbleRect,
              ),
            if (infoMode) _InfoCard(step: step, controller: widget.controller),
            _SkipButton(controller: widget.controller),
          ],
        );
      },
    );
  }
}

/// Barriera scura con ritaglio attorno al target + coda/freccia del fumetto
/// che punta al target. Se non c'è target, barriera piena.
class _SpotlightPainter extends CustomPainter {
  _SpotlightPainter({
    required this.target,
    required this.bubble,
    required this.arrowColor,
  });

  final Rect? target;
  final Rect? bubble;
  final Color arrowColor;

  static const double _holePadding = 10;
  static const double _holeRadius = 14;
  static const double _arrowLength = 10;

  @override
  void paint(Canvas canvas, Size size) {
    final barrier = Paint()..color = const Color(0xA6000000);
    final rect = target;
    if (rect == null) {
      canvas.drawRect(Offset.zero & size, barrier);
      return;
    }
    final hole = RRect.fromRectAndRadius(
      rect.inflate(_holePadding),
      const Radius.circular(_holeRadius),
    );
    final path = Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      Path()..addRRect(hole),
    );
    canvas.drawPath(path, barrier);
    // Bordo luminoso sul ritaglio: evidenzia il pulsante vero.
    canvas.drawRRect(
      hole,
      Paint()
        ..color = Colors.white.withAlpha(230)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    _paintArrow(canvas);
  }

  /// Coda del fumetto: triangolo dal bordo del fumetto verso il target.
  void _paintArrow(Canvas canvas) {
    final b = bubble;
    final t = target;
    if (b == null || t == null) return;
    final centerX = (t.center.dx - b.left).clamp(12.0, b.width - 12.0);
    if (b.top >= t.bottom) {
      // Fumetto sotto il target: freccia verso l'alto.
      final baseY = b.top;
      final path = Path()
        ..moveTo(b.left + centerX - 8, baseY)
        ..lineTo(b.left + centerX + 8, baseY)
        ..lineTo(b.left + centerX, baseY - _arrowLength)
        ..close();
      canvas.drawPath(path, Paint()..color = arrowColor);
    } else if (b.bottom <= t.top) {
      // Fumetto sopra il target: freccia verso il basso.
      final baseY = b.bottom;
      final path = Path()
        ..moveTo(b.left + centerX - 8, baseY)
        ..lineTo(b.left + centerX + 8, baseY)
        ..lineTo(b.left + centerX, baseY + _arrowLength)
        ..close();
      canvas.drawPath(path, Paint()..color = arrowColor);
    }
    // Altrimenti (target molto grande, fumetto a lato): niente freccia,
    // il ritaglio evidenzia comunque il pulsante.
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) =>
      old.target != target ||
      old.bubble != bubble ||
      old.arrowColor != arrowColor;
}

/// Fumetto del passo corrente: posizionato accanto al target dal delegate,
/// con contatore passo, titolo, descrizione e pulsante d'azione.
class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.step,
    required this.controller,
    required this.target,
    required this.screen,
    required this.onRect,
  });

  final TutorialStep step;
  final TutorialController controller;
  final Rect target;
  final Size screen;
  final void Function(Rect rect) onRect;

  static const double maxWidth = 340;
  static const double margin = 16;

  @override
  Widget build(BuildContext context) {
    final width = screen.width - 2 * margin < maxWidth
        ? screen.width - 2 * margin
        : maxWidth;
    return CustomSingleChildLayout(
      delegate: _BubbleLayoutDelegate(
        target: target,
        screen: screen,
        onRect: onRect,
      ),
      child: SizedBox(
        width: width,
        child: _BubbleCard(step: step, controller: controller),
      ),
    );
  }
}

/// Posiziona il fumetto: centrato sul target (clampato ai margini), sotto
/// se c'è spazio, altrimenti sopra; se il target è troppo grande, in basso.
class _BubbleLayoutDelegate extends SingleChildLayoutDelegate {
  _BubbleLayoutDelegate({
    required this.target,
    required this.screen,
    required this.onRect,
  });

  final Rect target;
  final Size screen;
  final void Function(Rect rect) onRect;

  static const double margin = 16;
  static const double gap = 14;

  @override
  Size getSize(BoxConstraints constraints) => constraints.biggest;

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = _clamp(
      target.center.dx - childSize.width / 2,
      margin,
      size.width - childSize.width - margin,
    );
    final fitsBelow =
        target.bottom + gap + childSize.height + margin <= size.height;
    double top;
    if (fitsBelow) {
      top = target.bottom + gap;
    } else {
      top = target.top - gap - childSize.height;
      if (top < margin) {
        top = size.height - childSize.height - margin;
      }
    }
    final position = Offset(left, top);
    onRect(Rect.fromLTWH(
        position.dx, position.dy, childSize.width, childSize.height));
    return position;
  }

  @override
  bool shouldRelayout(_BubbleLayoutDelegate old) =>
      old.target != target || old.screen != screen;
}

double _clamp(double value, double min, double max) {
  if (value < min) return min;
  if (value > max) return max;
  return value;
}

/// Contenuto comune di fumetto e card informativa.
class _BubbleCard extends StatelessWidget {
  const _BubbleCard({required this.step, required this.controller});

  final TutorialStep step;
  final TutorialController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${controller.stepIndex + 1}/${controller.totalSteps}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              step.title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              step.description,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.35),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                key: const Key('tutorial-avanti'),
                onPressed: controller.next,
                child: Text(step.actionLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Card informativa centrata: ripiego per i passi il cui target non è stato
/// misurato (target non montato, fuori schermo oltre il timeout o passo senza
/// chiavi).
class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.step, required this.controller});

  final TutorialStep step;
  final TutorialController controller;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: _BubbleCard(step: step, controller: controller),
        ),
      ),
    );
  }
}

/// "Salta tutorial": in alto a sinistra, dentro la safe area (status bar
/// esclusa). Piccolo e semitrasparente; la barriera sotto assorbe i tap,
/// quindi non interferisce con gli eventuali comandi della app bar.
class _SkipButton extends StatelessWidget {
  const _SkipButton({required this.controller});

  final TutorialController controller;

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.of(context).padding;
    return Positioned(
      left: padding.left + 12,
      top: padding.top + 8,
      child: TextButton(
        key: const Key('tutorial-salta'),
        style: TextButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: const Color(0x66000000),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: controller.skip,
        child: const Text(
          'Salta tutorial',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
