import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter/gen_l10n/app_localizations.dart';
import 'package:frontend_flutter/model/availability_rules.dart';
import 'package:frontend_flutter/widget/item/availability_editor.dart';

// The item_edit_screen_test helper plus a Scaffold: the editor contains CustomPickers, and DropdownButton
// asserts on a Material ancestor that a bare home: does not provide. The delegates are the app's own, because
// the editor's copy comes from AppLocalizations — asserting English here is asserting the catalogue, which is
// the point: the six rejection sentences are the ones the web app shows too.
Widget _wrap(Widget child) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('en', '')],
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

/// Holds the drafts the way the screen will, so the editor really is the stateless thing it claims to be,
/// and hands every onChanged payload to the test.
class _Harness extends StatefulWidget {
  const _Harness({required this.initial, this.rejection, this.onEmit});
  final List<AvailabilityDraft> initial;
  final AvailabilityRejection? rejection;
  final void Function(List<AvailabilityDraft> drafts)? onEmit;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late List<AvailabilityDraft> _drafts = widget.initial;

  @override
  Widget build(BuildContext context) => AvailabilityEditor(
      drafts: _drafts,
      rejection: widget.rejection,
      onChanged: (next) => setState(() {
            widget.onEmit?.call(next);
            _drafts = next;
          }));
}

/// Opens the picker `key` and chooses the entry labelled `label`. `DropdownButton` renders its menu in an
/// overlay that also contains the closed button's own item, hence `.last`.
Future<void> _pick(WidgetTester tester, Key key, String label) async {
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  // an owner who reads "no windows" as "not set up yet" would otherwise ship an item bookable at any time
  testWidgets('an empty list says what it means instead of showing nothing',
      (tester) async {
    await tester.pumpWidget(_wrap(_Harness(initial: const [])));
    expect(
        find.text('Leave this empty to allow bookings on any day. A booking '
            'has to fit inside one window, and a window cannot wrap from the '
            'end of the week to the start.'),
        findsOneWidget);
    expect(find.text('Remove'), findsNothing);
  });

  testWidgets('adding a window adds a complete, valid row', (tester) async {
    await tester.pumpWidget(_wrap(_Harness(initial: const [])));
    await tester.tap(find.byKey(const Key('availability-add')));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<AvailabilityEditor>(find.byType(AvailabilityEditor))
            .drafts,
        [AvailabilityDraft.empty()]);
    // Two, not one: the default row is Mon 09:00-17:00, so both day pickers say Mon. An assertion that said
    // findsOneWidget here would be asserting that the row had lost its end day.
    expect(find.text('Mon'), findsNWidgets(2));
    expect(find.text('09'), findsOneWidget);
  });

  testWidgets('changing the To day reaches the callback as the wire value',
      (tester) async {
    late List<AvailabilityDraft> emitted;
    await tester.pumpWidget(_wrap(_Harness(
        initial: [AvailabilityDraft.empty()],
        onEmit: (next) => emitted = next)));
    await _pick(tester, const Key('availability-end-day-0'), 'Fri');
    expect(emitted.single.endDayOfWeek, 5);
    expect(emitted.single.startDayOfWeek, 1);
  });

  testWidgets('changing a time is two picks and lands as minutes of day',
      (tester) async {
    late List<AvailabilityDraft> emitted;
    await tester.pumpWidget(_wrap(_Harness(
        initial: [AvailabilityDraft.empty()],
        onEmit: (next) => emitted = next)));
    await _pick(tester, const Key('availability-start-hour-0'), '07');
    expect(emitted.single.startMinutes, 420);
    await _pick(tester, const Key('availability-start-minute-0'), '30');
    expect(emitted.single.startMinutes, 450);
  });

  // A window from the API can be at 09:07. Showing 09:00 for it would let the owner save a change to a time
  // they never picked, so the off-grid minute joins its own list of choices instead of being rounded away.
  testWidgets('a time that is not on the grid is shown as itself',
      (tester) async {
    await tester.pumpWidget(_wrap(_Harness(initial: const [
      AvailabilityDraft(
          startDayOfWeek: 1,
          endDayOfWeek: 2,
          startMinutes: 547,
          endMinutes: 1020),
    ])));
    expect(find.text('09'), findsOneWidget);
    expect(find.text('07'), findsOneWidget);
  });

  testWidgets('an overlapping set names both windows', (tester) async {
    await tester.pumpWidget(_wrap(_Harness(
        initial: [
          AvailabilityDraft.empty(),
          AvailabilityDraft.empty(),
        ],
        rejection: const AvailabilityRejection(
            AvailabilityRejectionCode.overlaps, 0,
            other: 1))));
    expect(
        find.text(
            'Window 1 and window 2 touch or overlap. Leave a gap between them.'),
        findsOneWidget);
  });

  // Three rows and the middle one goes: with two rows, "remove the row you were told about" and "remove the
  // first row" give the same answer for the row the test taps, so a test that removes position 0 passes even
  // when the implementation ignores the index (one here did).
  testWidgets('removing a row takes that row and leaves the others',
      (tester) async {
    late List<AvailabilityDraft> emitted;
    final monday = AvailabilityDraft.empty();
    final wednesday = monday.copyWith(startDayOfWeek: 3, endDayOfWeek: 3);
    final friday = monday.copyWith(startDayOfWeek: 5, endDayOfWeek: 5);
    await tester.pumpWidget(_wrap(_Harness(
      initial: [monday, wednesday, friday],
      onEmit: (next) => emitted = next,
    )));
    await tester.tap(find.byKey(const Key('availability-remove-1')));
    await tester.pumpAndSettle();
    expect(emitted, [monday, friday]);
  });

  // The two halves of a time are separate pickers over one stored number, so each has to leave the other
  // alone. This is the case that proves it: for a row at 09:07, an hour picker that zeroed the minutes would
  // answer 600, and 600 is what the owner would save for a window they never set.
  testWidgets('picking the hour keeps a minute that is off the grid',
      (tester) async {
    late List<AvailabilityDraft> emitted;
    await tester.pumpWidget(_wrap(_Harness(initial: const [
      AvailabilityDraft(
          startDayOfWeek: 1,
          endDayOfWeek: 1,
          startMinutes: 547,
          endMinutes: 1020),
    ], onEmit: (next) => emitted = next)));
    await _pick(tester, const Key('availability-start-hour-0'), '10');
    expect(emitted.single.startMinutes, 607);
  });

  testWidgets('picking the minute keeps the hour', (tester) async {
    late List<AvailabilityDraft> emitted;
    await tester.pumpWidget(_wrap(_Harness(initial: const [
      AvailabilityDraft(
          startDayOfWeek: 1,
          endDayOfWeek: 1,
          startMinutes: 547,
          endMinutes: 1020),
    ], onEmit: (next) => emitted = next)));
    await _pick(tester, const Key('availability-start-minute-0'), '45');
    expect(emitted.single.startMinutes, 585);
    expect(emitted.single.endMinutes, 1020);
  });
}
