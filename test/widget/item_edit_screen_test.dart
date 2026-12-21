import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter/di/service_locator.dart';
import 'package:frontend_flutter/gen_l10n/app_localizations.dart';
import 'package:frontend_flutter/model/community.dart';
import 'package:frontend_flutter/model/data_page.dart';
import 'package:frontend_flutter/model/data_response.dart';
import 'package:frontend_flutter/model/item.dart';
import 'package:frontend_flutter/model/item_time_interval.dart';
import 'package:frontend_flutter/service/community_service.dart';
import 'package:frontend_flutter/service/item_service.dart';
import 'package:frontend_flutter/widget/item/item_edit_screen.dart';
import 'package:mockito/mockito.dart';

import '../mock/mock.mocks.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('en', '')],
    home: child,
  );
}

/// The switch sitting in the same row as `label`: the form has one switch per setting, and which is
/// which only follows from the text next to it.
bool _switchValue(WidgetTester tester, String label) {
  final row = find.ancestor(
      of: find.text(label),
      matching:
          find.ancestor(of: find.byType(Switch), matching: find.byType(Row)));
  final switches = find.descendant(of: row, matching: find.byType(Switch));
  expect(switches, findsOneWidget, reason: 'no switch next to "$label"');
  return tester.widget<Switch>(switches).value;
}

/// An item as `GET /api/user/item/{uuid}` answers it, for fixtures that need to exercise the read path.
///
/// Handing a test a hand-built `Item` skips `Item.fromJson`, and that constructor is the only place
/// `availableUntil` is turned from the API's UTC text into a `DateTime` - which is exactly where the day the
/// owner sees is decided. The keys are what the artifact sends, so a fixture that omits one is asserting
/// against a payload no server produces.
Map<String, dynamic> _itemJson({
  required String uuid,
  required String name,
  Object? availableUntil,
  List<Map<String, dynamic>> availability = const [],
  String? communityUuid,
}) =>
    {
      'uuid': uuid,
      'name': name,
      'categories': ['TOOL'],
      'street': null,
      'houseNumber': null,
      'postalCode': null,
      'city': null,
      'isActive': true,
      'communityUuid': communityUuid ?? 'c1',
      'userUuid': 'u1',
      'availability': availability,
      'availableUntil': availableUntil,
      'description': null,
      'isOwner': true,
      'requiresApproval': true,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockItemService mockItemService;
  late CommunityService mockCommunityService;

  final communityPage = DataPage<Community>(
    content: [Community(uuid: 'c1', name: 'Test Community')],
    isFirstPage: true,
    isLastPage: true,
    pageNumber: 0,
    pageSize: 20,
    totalElements: 1,
    totalPages: 1,
  );

  setUpAll(() async {
    getServices();
    mockItemService = MockItemService();
    mockCommunityService = MockCommunityService();
    await getIt.unregister<ItemService>();
    getIt.registerLazySingleton<ItemService>(() => mockItemService);
    await getIt.unregister<CommunityService>();
    getIt.registerLazySingleton<CommunityService>(() => mockCommunityService);

    when(mockCommunityService.getMyCommunities()).thenAnswer((_) async =>
        DataResponse<DataPage<Community>>(
            data: communityPage, errorMessage: null));
    // the cubit loads the picture unasked in edit mode; without a stub mockito hands back a Fake
    when(mockItemService.getItemImage('i2')).thenAnswer(
        (_) async => DataResponse<Uint8List?>(data: null, errorMessage: null));
  });

  // the switch is easy to leave alone, so what an untouched form shows is the real default
  testWidgets('a new item asks for approval and is listed as active',
      (WidgetTester tester) async {
    await tester.pumpWidget(_wrap(ItemEditScreen()));
    await tester.pumpAndSettle();

    expect(_switchValue(tester, 'Requires approval'), isTrue);
    expect(_switchValue(tester, 'Is item active'), isTrue);
  });

  // an item whose owner already switched approval off must not be shown with it back on
  testWidgets('editing an item shows the approval the item actually has',
      (WidgetTester tester) async {
    final saved = Item(
      uuid: 'i2',
      name: 'Ladder',
      requiresApproval: false,
    );
    when(mockItemService.getItem('i2')).thenAnswer(
        (_) async => DataResponse<Item>(data: saved, errorMessage: null));

    await tester.pumpWidget(_wrap(ItemEditScreen(item: saved)));
    await tester.pumpAndSettle();

    expect(_switchValue(tester, 'Requires approval'), isFalse);
  });

  // The save builds its request from the form's own fields, and PATCH replaces the lending window from that
  // body (ItemController.kt:138, ItemRequestDto.availability defaults to emptyList()). So a field the form
  // does not show is a field it erases unless it is carried across - here, the weekly window an owner set on
  // the web.
  //
  // The item the screen is OPENED with is deliberately not the one getItem hands back. In production the
  // opening payload is a page entry, and the page DTO (ItemDto) carries no availability at all, so its windows
  // are always empty: the carry-across works only because getItem has replaced the screen's item by the time
  // Save is possible. Handing both the same object would keep this green after a cleanup like
  // `_item = widget.item`, which in production would wipe every owner's window on the first mobile save.
  testWidgets('saving an edited item keeps the lending windows the server sent',
      (WidgetTester tester) async {
    const windows = [
      ItemTimeInterval(
          startDayOfWeek: 1,
          endDayOfWeek: 3,
          startTimeAt: '09:00Z',
          endTimeAt: '17:00Z')
    ];
    final pageItem = Item(uuid: 'i3', name: 'Ladder');
    final detailItem = Item(uuid: 'i3', name: 'Ladder', availability: windows);
    expect(pageItem.availability, isEmpty,
        reason: 'the page payload must not be what carries the windows');
    when(mockItemService.getItem('i3')).thenAnswer(
        (_) async => DataResponse<Item>(data: detailItem, errorMessage: null));
    when(mockItemService.getItemImage('i3')).thenAnswer(
        (_) async => DataResponse<Uint8List?>(data: null, errorMessage: null));
    when(mockItemService.updateItem(any)).thenAnswer(
        (_) async => DataResponse<Item>(data: detailItem, errorMessage: null));

    await tester.pumpWidget(_wrap(ItemEditScreen(item: pageItem)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final sent =
        verify(mockItemService.updateItem(captureAny)).captured.single as Item;
    expect(sent.availability, windows);
  });

  // PATCH replaces the column, so a field the form does not show is a field it erases. 2c found this for the
  // windows; availableUntil and communityUuid are the same bug and were left out of scope there.
  testWidgets(
      'editing an item keeps its end date when the owner only changes the name',
      (tester) async {
    // PATCH replaces the column, so a field the form does not show is a field it erases. 2c found this for the
    // windows; availableUntil and communityUuid are the same bug and were left out of scope there.
    //
    // The fixture arrives as the API's own JSON rather than a hand-built DateTime, and neither end of the path
    // is asserted by accident: the day the owner is *shown* and the instant that goes *back out* are different
    // values here, and a test that only re-checks the Dart object it started from - as the first version of
    // this one did - stays green while the label is a day early and the wire form carries the wrong offset.
    // Both are asserted, display first: saving pops the screen, and after that every finder matches nothing.
    //
    // The owner picked 30 December 2026, which is what the API stores and answers for that day (runbook,
    // 2026-12-21). RUN THIS FILE WITH TZ=Europe/Berlin: Dart has no way to set the zone from inside a test,
    // and on a UTC runner the two clients agree by accident - which is precisely the blind spot this fixture
    // exists to close. Every ComShare pilot owner so far is at UTC+1, where a UTC calendar date reads as the
    // day before the one the owner chose.
    final item = Item.fromJson(_itemJson(
        uuid: 'i4', name: 'Ladder', availableUntil: '2026-12-29T23:00:00Z'));
    when(mockItemService.getItem('i4')).thenAnswer(
        (_) async => DataResponse<Item>(data: item, errorMessage: null));
    when(mockItemService.getItemImage('i4')).thenAnswer(
        (_) async => DataResponse<Uint8List?>(data: null, errorMessage: null));
    when(mockItemService.updateItem(any)).thenAnswer(
        (_) async => DataResponse<Item>(data: item, errorMessage: null));

    await tester.pumpWidget(_wrap(ItemEditScreen(item: item)));
    await tester.pumpAndSettle();

    // What the owner sees has to be the day they chose, not the day its UTC instant happens to fall on.
    expect(find.text('12/30/2026'), findsOneWidget,
        reason:
            'the stored instant must be displayed in the owner\'s own timezone');

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final sent =
        verify(mockItemService.updateItem(captureAny)).captured.single as Item;
    // Compared as an instant: the point is that the stored day survives the round trip, and asserting the
    // Dart object's zone would only restate DateTime's own arithmetic.
    expect(sent.availableUntil?.toUtc().toIso8601String(),
        '2026-12-29T23:00:00.000Z');
    expect(sent.toJson()['availableUntil'], '2026-12-30T00:00:00+01:00',
        reason:
            'the wire form must carry the owner\'s local midnight, as the web sends it too');
  });

  // An end date that passes closes the item to the neighbours - every booking after it is refused. So the
  // owner needs a way to take it off again. The web has one; a mobile-only owner without it has switched their
  // item off permanently, with no way to see why nothing can book it any more.
  testWidgets('an owner can take the end date off again', (tester) async {
    final item = Item.fromJson(_itemJson(
        uuid: 'i5', name: 'Drill', availableUntil: '2027-03-04T23:00:00Z'));
    when(mockItemService.getItem('i5')).thenAnswer(
        (_) async => DataResponse<Item>(data: item, errorMessage: null));
    when(mockItemService.getItemImage('i5')).thenAnswer(
        (_) async => DataResponse<Uint8List?>(data: null, errorMessage: null));
    when(mockItemService.updateItem(any)).thenAnswer(
        (_) async => DataResponse<Item>(data: item, errorMessage: null));

    await tester.pumpWidget(_wrap(ItemEditScreen(item: item)));
    await tester.pumpAndSettle();
    expect(find.text('3/5/2027'), findsOneWidget);

    // Below the 600px test viewport, like the editor's own add button: scroll to it before tapping.
    await tester.ensureVisible(find.byKey(const Key('available-until-clear')));
    await tester.tap(find.byKey(const Key('available-until-clear')));
    await tester.pumpAndSettle();
    expect(find.text('-'), findsOneWidget,
        reason:
            'the label must say there is no end date before the owner saves');

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final sent =
        verify(mockItemService.updateItem(captureAny)).captured.single as Item;
    expect(sent.availableUntil, isNull,
        reason:
            'clearing the date is the only way to re-open the item for lending');
  });

  /// The switch sitting next to `label`, found the way `_switchValue` finds it, but to tap rather than read.
  Finder switchNextTo(WidgetTester tester, String label) {
    final row = find.ancestor(
        of: find.text(label),
        matching:
            find.ancestor(of: find.byType(Switch), matching: find.byType(Row)));
    return find.descendant(of: row, matching: find.byType(Switch));
  }

  // The cubit asks for the item and its picture at the same moment, so the screen is seeded, then seeded again
  // when the slower of the two answers arrives. Without a guard that second run restores the server's values
  // over whatever the owner has just done - and on a phone the picture is routinely the slow one, so this is
  // the ordinary case rather than a corner of the test harness.
  testWidgets('a late picture does not undo what the owner already changed',
      (tester) async {
    final item = Item.fromJson(_itemJson(uuid: 'i6', name: 'Kettle'));
    when(mockItemService.getItem('i6')).thenAnswer(
        (_) async => DataResponse<Item>(data: item, errorMessage: null));
    when(mockItemService.updateItem(any)).thenAnswer(
        (_) async => DataResponse<Item>(data: item, errorMessage: null));
    // A *timed* delay would not do: pumpAndSettle runs timers, so the picture would land before the owner
    // ever touched anything and this test would pass while proving nothing - which is what the first version
    // of it did. Held by hand instead, so the ordering the test claims is the ordering the test creates.
    final imageGate = Completer<Uint8List?>();
    when(mockItemService.getItemImage('i6')).thenAnswer((_) => imageGate.future
        .then((bytes) =>
            DataResponse<Uint8List?>(data: bytes, errorMessage: null)));

    await tester.pumpWidget(_wrap(ItemEditScreen(item: item)));
    await tester.pumpAndSettle();
    expect(_switchValue(tester, 'Requires approval'), isTrue,
        reason: 'the fixture asks for approval, so there is something to undo');

    await tester.ensureVisible(switchNextTo(tester, 'Requires approval'));
    await tester.tap(switchNextTo(tester, 'Requires approval'));
    await tester.pump();
    expect(_switchValue(tester, 'Requires approval'), isFalse,
        reason: 'the owner has just switched approval off');

    imageGate.complete(null); // the picture arrives now, after the edit
    await tester.pump();
    expect(_switchValue(tester, 'Requires approval'), isFalse,
        reason:
            'an image response must not restore the approval the owner turned off');
  });

  testWidgets(
      'editing an item keeps its community when the owner never touches the picker',
      (tester) async {
    when(mockCommunityService.getMyCommunities())
        .thenAnswer((_) async => DataResponse<DataPage<Community>>(
            data: DataPage<Community>(
              content: [
                Community(uuid: 'c1', name: 'First'),
                Community(uuid: 'c2', name: 'Second')
              ],
              isFirstPage: true,
              isLastPage: true,
              pageNumber: 0,
              pageSize: 20,
              totalElements: 2,
              totalPages: 1,
            ),
            errorMessage: null));
    final item = Item(uuid: 'i5', name: 'Ladder', communityUuid: 'c2');
    when(mockItemService.getItem('i5')).thenAnswer(
        (_) async => DataResponse<Item>(data: item, errorMessage: null));
    when(mockItemService.getItemImage('i5')).thenAnswer(
        (_) async => DataResponse<Uint8List?>(data: null, errorMessage: null));
    when(mockItemService.updateItem(any)).thenAnswer(
        (_) async => DataResponse<Item>(data: item, errorMessage: null));

    await tester.pumpWidget(_wrap(ItemEditScreen(item: item)));
    await tester.pumpAndSettle();

    // The owner has to see the same community the body is about to save. They are separate code paths — the
    // body reads _communityIndex, the picker holds its own selection — so checking only the body would let the
    // form display "First" while moving the item to "Second". Asserted before Save because saving pops the
    // screen, and after that there is nothing left on the widget tree to look at.
    expect(find.text('Second'), findsOneWidget);
    expect(find.text('First'), findsNothing);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    // This is the test that is red before the change: the picker sat on index 0 and the body took
    // content[0].uuid, so an untouched save moved the item from 'Second' to 'First'.
    final sent =
        verify(mockItemService.updateItem(captureAny)).captured.single as Item;
    expect(sent.communityUuid, 'c2');

    // Put the shared one-community page back for the tests that run after this one.
    when(mockCommunityService.getMyCommunities()).thenAnswer((_) async =>
        DataResponse<DataPage<Community>>(
            data: communityPage, errorMessage: null));
  });

  // The add button sits at the end of a form taller than the test window, so it has to be scrolled to before
  // it can be hit — a real owner scrolls too.
  Future<void> addWindow(WidgetTester tester) async {
    final add = find.byKey(const Key('availability-add'));
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
  }

  // A rejected set must never reach the API: it would be answered with 200 and then read back as [] - no
  // restriction at all - which is the opposite of what the owner just asked for.
  testWidgets(
      'an invalid window set blocks the save and says which window is wrong',
      (tester) async {
    final item = Item(uuid: 'i6', name: 'Ladder');
    when(mockItemService.getItem('i6')).thenAnswer(
        (_) async => DataResponse<Item>(data: item, errorMessage: null));
    when(mockItemService.getItemImage('i6')).thenAnswer(
        (_) async => DataResponse<Uint8List?>(data: null, errorMessage: null));

    await tester.pumpWidget(_wrap(ItemEditScreen(item: item)));
    await tester.pumpAndSettle();
    await addWindow(tester);
    await addWindow(tester);

    // Two identical Mon 09:00-17:00 rows: the second touches the first.
    expect(
        find.text(
            'Window 1 and window 2 touch or overlap. Leave a gap between them.'),
        findsOneWidget);
    // CustomButton renders no InkWell at all when it is disabled (custom_button.dart:62), so the tap finds
    // nothing to hit and warnIfMissed has to be off for the assertion below to mean anything.
    await tester.tap(find.text('Save'), warnIfMissed: false);
    await tester.pumpAndSettle();
    verifyNever(mockItemService.updateItem(any));
  });

  testWidgets('a window added here reaches the saved item', (tester) async {
    final item = Item(uuid: 'i7', name: 'Ladder', availability: const []);
    when(mockItemService.getItem('i7')).thenAnswer(
        (_) async => DataResponse<Item>(data: item, errorMessage: null));
    when(mockItemService.getItemImage('i7')).thenAnswer(
        (_) async => DataResponse<Uint8List?>(data: null, errorMessage: null));
    when(mockItemService.updateItem(any)).thenAnswer(
        (_) async => DataResponse<Item>(data: item, errorMessage: null));

    await tester.pumpWidget(_wrap(ItemEditScreen(item: item)));
    await tester.pumpAndSettle();
    await addWindow(tester);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final sent =
        verify(mockItemService.updateItem(captureAny)).captured.single as Item;
    expect(sent.availability, const [
      ItemTimeInterval(
          startDayOfWeek: 1,
          endDayOfWeek: 1,
          startTimeAt: '09:00Z',
          endTimeAt: '17:00Z'),
    ]);
  });
}
