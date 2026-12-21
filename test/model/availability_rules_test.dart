import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter/model/availability_rules.dart';
import 'package:frontend_flutter/model/item_time_interval.dart';

// The 23 rows below are the contract the lending-window editor enforces, and they are the same 23 rows as
// frontend-nextjs/app/lib/availability.test.ts — same labels, same verdicts, same order. Fourteen were sent to
// the packaged artifact on 2026-11-25 and read back: see backend-quarkus/docs/runbook.md,
// "2026-11-25, plan 2d pre-flight", cited below as RB 1..14 in that table's own order. Three rows are labelled
// derived: they follow from the measured ones and were not themselves sent. Four are client-side guards for
// shapes the server was never probed with. If you change a row here, change it there in the same commit.
AvailabilityDraft r(int? sd, int? ed, String? st, String? et) =>
    AvailabilityDraft(
      startDayOfWeek: sd,
      endDayOfWeek: ed,
      startMinutes: st == null ? null : parseWireTime(st),
      endMinutes: et == null ? null : parseWireTime(et),
    );

void main() {
  // Not `const`: `r(...)` calls parseWireTime, so the rows are built at runtime.
  final cases = <({
    String label,
    List<AvailabilityDraft> drafts,
    AvailabilityRejection? rejection,
    String source,
  })>[
    (
      label: 'Mon-Wed 09:00-17:00',
      drafts: [r(1, 3, '09:00Z', '17:00Z')],
      rejection: null,
      source: 'measured RB 1',
    ),
    (
      label: 'Tue 10:00-12:00',
      drafts: [r(2, 2, '10:00Z', '12:00Z')],
      rejection: null,
      source: 'measured RB 2',
    ),
    (
      label: 'Tue 10:00-10:00 (zero length)',
      drafts: [r(2, 2, '10:00Z', '10:00Z')],
      rejection:
          const AvailabilityRejection(AvailabilityRejectionCode.emptyWindow, 0),
      source: 'measured RB 6 (200, reads back [])',
    ),
    (
      label: 'Fri->Mon 09:00-17:00 (inverted week)',
      drafts: [r(5, 1, '09:00Z', '17:00Z')],
      rejection: const AvailabilityRejection(
          AvailabilityRejectionCode.invertedWeek, 0),
      source: 'measured RB 13 (kept, matches nothing)',
    ),
    (
      label: 'Mon-Wed 09-17 + Tue-Thu 08-12',
      drafts: [r(1, 3, '09:00Z', '17:00Z'), r(2, 4, '08:00Z', '12:00Z')],
      rejection: const AvailabilityRejection(
          AvailabilityRejectionCode.overlaps, 0,
          other: 1),
      source: 'derived from RB 9 and RB 12; this pair was not sent',
    ),
    (
      label: 'Mon 09-12 + Thu 14-18',
      drafts: [r(1, 1, '09:00Z', '12:00Z'), r(4, 4, '14:00Z', '18:00Z')],
      rejection: null,
      source: 'measured RB 3',
    ),
    (
      label: 'Mon-Sun 00:00-23:59 (whole week)',
      drafts: [r(1, 7, '00:00Z', '23:59Z')],
      rejection: null,
      source: 'measured RB 4',
    ),
    (
      label: 'Mon 23:59 -> Tue 00:01',
      drafts: [r(1, 2, '23:59Z', '00:01Z')],
      rejection: null,
      source: 'measured RB 5',
    ),
    (
      label: 'Mon 09-12 + Mon 12-17 (touching)',
      drafts: [r(1, 1, '09:00Z', '12:00Z'), r(1, 1, '12:00Z', '17:00Z')],
      rejection: const AvailabilityRejection(
          AvailabilityRejectionCode.overlaps, 0,
          other: 1),
      source: 'measured RB 7 (200, reads back [])',
    ),
    (
      label: 'Mon 09-12 + Mon 12:01-17 (one-minute gap)',
      drafts: [r(1, 1, '09:00Z', '12:00Z'), r(1, 1, '12:01Z', '17:00Z')],
      rejection: null,
      source: 'measured RB 11',
    ),
    (
      label: 'the same window twice',
      drafts: [r(1, 3, '09:00Z', '17:00Z'), r(1, 3, '09:00Z', '17:00Z')],
      rejection: const AvailabilityRejection(
          AvailabilityRejectionCode.overlaps, 0,
          other: 1),
      source: 'measured RB 8 (200, reads back [])',
    ),
    (
      label: 'Mon-Wed 09-17 nested in Mon-Thu 08-18',
      drafts: [r(1, 3, '09:00Z', '17:00Z'), r(1, 4, '08:00Z', '18:00Z')],
      rejection: const AvailabilityRejection(
          AvailabilityRejectionCode.overlaps, 0,
          other: 1),
      source: 'measured RB 9 (200, reads back [])',
    ),
    (
      label: 'Mon-Wed 09-12 + Wed 13-17 (days touch, times apart)',
      drafts: [r(1, 3, '09:00Z', '12:00Z'), r(3, 3, '13:00Z', '17:00Z')],
      rejection: null,
      source: 'measured RB 12',
    ),
    (
      label: 'whole week + Tue 10-11',
      drafts: [r(1, 7, '00:00Z', '23:59Z'), r(2, 2, '10:00Z', '11:00Z')],
      // The pairwise scan meets the containment when it looks at window 2, so window 2 is the one named.
      // The pair is symmetric — the copy names both numbers either way.
      rejection: const AvailabilityRejection(
          AvailabilityRejectionCode.overlaps, 1,
          other: 0),
      source: 'measured RB 10 (200, reads back [])',
    ),
    (
      label: 'Tue 12:00-10:00 (same day, backwards clock)',
      drafts: [r(2, 2, '12:00Z', '10:00Z')],
      rejection: const AvailabilityRejection(
          AvailabilityRejectionCode.endsBeforeStart, 0),
      source: 'measured RB 14 (kept, matches nothing)',
    ),
    (
      label: 'Mon 09-12 + Wed 09-12 + Fri 09-12',
      drafts: [
        r(1, 1, '09:00Z', '12:00Z'),
        r(3, 3, '09:00Z', '12:00Z'),
        r(5, 5, '09:00Z', '12:00Z'),
      ],
      rejection: null,
      source: 'derived from RB 3 and RB 12; not sent',
    ),
    (
      label: 'Tue 08-09 + Tue 13-14 (second pair, same day)',
      drafts: [r(2, 2, '08:00Z', '09:00Z'), r(2, 2, '13:00Z', '14:00Z')],
      rejection: null,
      source: 'derived from RB 3 and RB 11; not sent',
    ),
    (
      label: 'wire startTimeAt "9:00Z" (no leading zero)',
      drafts: [r(1, 2, '9:00Z', '17:00Z')],
      rejection:
          const AvailabilityRejection(AvailabilityRejectionCode.timeInvalid, 0),
      source: 'guard: the server was never probed with it',
    ),
    (
      label: 'wire endTimeAt ""',
      drafts: [r(1, 2, '09:00Z', '')],
      rejection:
          const AvailabilityRejection(AvailabilityRejectionCode.timeInvalid, 0),
      source: 'guard: the server was never probed with it',
    ),
    (
      label: 'startDayOfWeek 0',
      drafts: [r(0, 3, '09:00Z', '17:00Z')],
      rejection:
          const AvailabilityRejection(AvailabilityRejectionCode.dayInvalid, 0),
      source: 'guard: outside java.time.DayOfWeek',
    ),
    (
      label: 'endDayOfWeek 8',
      drafts: [r(1, 8, '09:00Z', '17:00Z')],
      rejection:
          const AvailabilityRejection(AvailabilityRejectionCode.dayInvalid, 0),
      source: 'guard: outside java.time.DayOfWeek',
    ),
    // Everything above pins *verdicts*. The two rows here pin the *order* of the checks instead, because both
    // rule files call that order load-bearing and nothing else in the table can see it: swapping the time and
    // day checks, or running the same-day checks before the inverted-week one, leaves every existing verdict
    // untouched in both clients. A one-sided reorder in a rule set that lives in two repositories is exactly
    // the drift the shared table exists to catch, so the order gets rows of its own.
    (
      label: 'no time and day 0 (time checked before day)',
      drafts: [r(0, 3, null, '17:00Z')],
      rejection:
          const AvailabilityRejection(AvailabilityRejectionCode.timeInvalid, 0),
      source: 'guard: pins the check order, not a measured shape',
    ),
    (
      label: 'Fri->Mon 09-09 (inverted week before empty window)',
      drafts: [r(5, 1, '09:00Z', '09:00Z')],
      rejection: const AvailabilityRejection(
          AvailabilityRejectionCode.invertedWeek, 0),
      source: 'guard: pins the check order, not a measured shape',
    ),
  ];

  // One test per row, so a regression names itself instead of hiding behind the first failure of a loop.
  for (final caseRow in cases) {
    test('${caseRow.label} (${caseRow.source})', () {
      expect(validateAvailability(caseRow.drafts), caseRow.rejection);
    });
  }

  test('discards the offset the way the server does', () {
    expect(parseWireTime('08:30+01:00'), 510);
    expect(parseWireTime('08:30Z'), 510);
  });

  test('writes the one time form measured to be accepted', () {
    expect(toWireTime(540), '09:00Z');
    expect(toWireTime(0), '00:00Z');
    expect(parseWireTime(toWireTime(1439)), 1439);
  });

  test('round-trips the artifact answer unchanged', () {
    const wire = [
      ItemTimeInterval(
          startDayOfWeek: 1,
          endDayOfWeek: 3,
          startTimeAt: '09:00Z',
          endTimeAt: '17:00Z'),
      ItemTimeInterval(
          startDayOfWeek: 5,
          endDayOfWeek: 5,
          startTimeAt: '23:59Z',
          endTimeAt: '23:59Z'),
    ];
    expect(draftToWindows(windowsToDraft(wire)), wire);
  });

  test('an unreadable wire time becomes a null field, not a zero', () {
    final draft = windowsToDraft(const [
      ItemTimeInterval(
          startDayOfWeek: 1,
          endDayOfWeek: 2,
          startTimeAt: '9:00Z',
          endTimeAt: '17:00Z'),
    ]).single;
    expect(draft.startMinutes, isNull);
    expect(
      validateAvailability([draft]),
      const AvailabilityRejection(AvailabilityRejectionCode.timeInvalid, 0),
    );
  });

  test('a new row is a complete, valid window', () {
    const draft = AvailabilityDraft(
        startDayOfWeek: 1,
        endDayOfWeek: 1,
        startMinutes: 540,
        endMinutes: 1020);
    expect(AvailabilityDraft.empty(), draft);
    expect(validateAvailability([draft]), isNull);
  });

  // The three branches of TimeIntervalModel.contains, one assertion each. Row 8 of the table above is the
  // case that catches a naive "end must be later than start" shortcut: Mon 23:59 -> Tue 00:01 is legal.
  test('mirrors contains(): same-day windows are inclusive at both ends', () {
    final tuesday = r(2, 2, '10:00Z', '12:00Z');
    expect(containsMinute(tuesday, 2, 600), isTrue);
    expect(containsMinute(tuesday, 2, 720), isTrue);
    expect(containsMinute(tuesday, 2, 599), isFalse);
    expect(containsMinute(tuesday, 3, 660), isFalse);
  });

  test('mirrors contains(): a span compares only the endpoints of its own days',
      () {
    final span = r(1, 3, '09:00Z', '17:00Z');
    expect(containsMinute(span, 1, 539), isFalse);
    expect(containsMinute(span, 1, 540), isTrue);
    expect(containsMinute(span, 2, 0), isTrue);
    expect(containsMinute(span, 3, 1020), isTrue);
    expect(containsMinute(span, 3, 1021), isFalse);
  });

  test('mirrors contains(): there is no wrap-around across the week', () {
    final overnight = r(1, 2, '23:59Z', '00:01Z');
    expect(containsMinute(overnight, 1, 1439), isTrue);
    expect(containsMinute(overnight, 2, 1), isTrue);
    expect(containsMinute(overnight, 2, 2), isFalse);
    expect(containsMinute(overnight, 3, 0), isFalse);
    final backwards = r(5, 1, '09:00Z', '17:00Z');
    expect(containsMinute(backwards, 6, 600), isFalse);
  });

  test('an unreadable row contains nothing', () {
    expect(containsMinute(r(null, 3, '09:00Z', '17:00Z'), 2, 600), isFalse);
    expect(containsMinute(r(1, 3, null, '17:00Z'), 2, 600), isFalse);
  });
}
