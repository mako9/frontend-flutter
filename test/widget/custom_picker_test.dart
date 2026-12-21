import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter/widget/element/custom_picker.dart';

// The same three-line helper as test/widget/item_edit_screen_test.dart:20, copied rather than factored into a
// shared test util for three lines — with a Scaffold, because a bare `home:` has no Material ancestor and
// DropdownButton asserts on one. In the app the picker always sits inside a screen's Scaffold. Material is the
// default test platform, so these exercise the _CustomMaterialPicker branch; the Cupertino branch carries the
// same two guards.
Widget _wrap(Widget child) =>
    MaterialApp(home: Scaffold(body: Center(child: child)));

void main() {
  testWidgets('starts on the index it is given, not on the first value',
      (tester) async {
    await tester.pumpWidget(
        _wrap(CustomPicker(const ['a', 'b', 'c'], (_) {}, initialIndex: 2)));
    expect(find.text('c'), findsOneWidget);
  });

  // Coverage rather than a fixed crash: `item_edit_screen.dart` only builds its community picker when the page
  // is non-empty, so no owner ever saw this throw. It is guarded because `DropdownButton(value: _values[i])`
  // throws a RangeError on an empty list, and a future caller's list can legitimately be empty.
  testWidgets('an empty list renders nothing instead of throwing',
      (tester) async {
    await tester.pumpWidget(_wrap(CustomPicker(const [], (_) {})));
    expect(find.byType(CustomPicker), findsOneWidget);
  });

  testWidgets('an index past the end renders nothing instead of throwing',
      (tester) async {
    await tester
        .pumpWidget(_wrap(CustomPicker(const ['a'], (_) {}, initialIndex: 5)));
    expect(find.text('a'), findsNothing);
  });

  // The reason the seed exists: the editor shows the value the item already has, and picking from it reports
  // the index of the list it was built from, which is what the caller maps back to a day or a minute.
  testWidgets('picking reports the index within the list it was given',
      (tester) async {
    final picked = <int>[];
    await tester.pumpWidget(_wrap(
        CustomPicker(const ['1', '2', '3'], picked.add, initialIndex: 1)));
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3').last);
    await tester.pumpAndSettle();
    expect(picked, [2]);
  });
}
