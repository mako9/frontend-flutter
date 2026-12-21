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
    final until = DateTime(2027, 3, 5);
    final item = Item(uuid: 'i4', name: 'Ladder', availableUntil: until);
    when(mockItemService.getItem('i4')).thenAnswer(
        (_) async => DataResponse<Item>(data: item, errorMessage: null));
    when(mockItemService.getItemImage('i4')).thenAnswer(
        (_) async => DataResponse<Uint8List?>(data: null, errorMessage: null));
    when(mockItemService.updateItem(any)).thenAnswer(
        (_) async => DataResponse<Item>(data: item, errorMessage: null));

    await tester.pumpWidget(_wrap(ItemEditScreen(item: item)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final sent =
        verify(mockItemService.updateItem(captureAny)).captured.single as Item;
    expect(sent.availableUntil, until);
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
