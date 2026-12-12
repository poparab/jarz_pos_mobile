import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/shared/media/studio_pager.dart';

Finder key(String k) => find.byKey(ValueKey(k));

/// A three-page pager built the way the Studio builds its carousels.
class _Host extends StatefulWidget {
  const _Host({this.rtl = false});
  final bool rtl;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  final PageController pc = PageController();
  int page = 0;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      locale: const Locale('en'),
      scrollBehavior: const StudioScrollBehavior(),
      localizationsDelegates: const [
        DefaultWidgetsLocalizations.delegate,
        DefaultMaterialLocalizations.delegate,
      ],
      builder: (context, child) => Directionality(
        textDirection: widget.rtl ? TextDirection.rtl : TextDirection.ltr,
        child: child!,
      ),
      home: Scaffold(
        body: Column(
          children: [
            SizedBox(
              width: 300,
              height: 300,
              child: StudioPagerNav(
                autofocus: true,
                alwaysShowArrows: true,
                count: 3,
                index: page,
                onGo: (i) => studioPagerGo(pc, i),
                child: PageView.builder(
                  key: const ValueKey('pages'),
                  controller: pc,
                  itemCount: 3,
                  onPageChanged: (i) => setState(() => page = i),
                  itemBuilder: (_, i) => Center(child: Text('slide $i')),
                ),
              ),
            ),
            StudioPagerDots(
              count: 3,
              index: page,
              onSelected: (i) => studioPagerGo(pc, i),
            ),
          ],
        ),
      ),
    );
  }
}

void main() {
  testWidgets('arrows step through the slides and hide at the ends', (
    tester,
  ) async {
    await tester.pumpWidget(const _Host());
    expect(key('pager-prev'), findsNothing);
    expect(find.text('1 of 3'), findsOneWidget);
    await tester.tap(key('pager-next'));
    await tester.pumpAndSettle();
    expect(find.text('2 of 3'), findsOneWidget);
    await tester.tap(key('pager-next'));
    await tester.pumpAndSettle();
    expect(find.text('3 of 3'), findsOneWidget);
    expect(key('pager-next'), findsNothing);
    await tester.tap(key('pager-prev'));
    await tester.pumpAndSettle();
    expect(find.text('2 of 3'), findsOneWidget);
  });

  testWidgets('a dot jumps to its slide', (tester) async {
    await tester.pumpWidget(const _Host());
    await tester.tap(key('pager-dot-2'));
    await tester.pumpAndSettle();
    expect(find.text('3 of 3'), findsOneWidget);
    expect(find.text('slide 2'), findsOneWidget);
  });

  testWidgets('Left and Right keys move the slides', (tester) async {
    await tester.pumpWidget(const _Host());
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('2 of 3'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('1 of 3'), findsOneWidget);
    // Left at the first slide stays put.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('1 of 3'), findsOneWidget);
  });

  testWidgets('a mouse drag swipes the carousel', (tester) async {
    await tester.pumpWidget(const _Host());
    final g = await tester.startGesture(
      tester.getCenter(key('pages')),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(-120, 0));
    await tester.pump();
    await g.moveBy(const Offset(-120, 0));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(find.text('2 of 3'), findsOneWidget);
  });

  testWidgets('Arabic: Left is next, and the next arrow sits on the left', (
    tester,
  ) async {
    await tester.pumpWidget(const _Host(rtl: true));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('1 of 3'), findsOneWidget); // Right at the first = back
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('2 of 3'), findsOneWidget);
    final next = tester.getCenter(key('pager-next').hitTestable());
    final prev = tester.getCenter(key('pager-prev').hitTestable());
    expect(next.dx, lessThan(prev.dx));
  });
}
