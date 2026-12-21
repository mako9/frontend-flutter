/// The rules for a set of weekly lending windows, and the only place the app reads or writes their `HH:mm`
/// times. They are a translation of `frontend-nextjs/app/lib/availability.ts`, which is a translation of
/// `TimeIntervalModel` in the backend: same codes, same check order, same verdicts, and the 23-case table in
/// `test/model/availability_rules_test.dart` is the same table as
/// `frontend-nextjs/app/lib/availability.test.ts`. Two owners, two clients, one item - a set refused on one
/// and accepted on the other means the owner's restriction silently disappears when they switch phones.
///
/// What the backend does with a set it dislikes is the reason this exists at all: it answers HTTP 200, and
/// the next read is `availability: []`, which the booking rules read as "bookable on any date"
/// (`TimeIntervalModel.kt:43-53`, `ItemService.kt:485`, and `docs/runbook.md`'s 2026-11-25 table). So the
/// check happens here, before the request. Teaching the API to answer 400 instead is plan 2b's.
///
/// The names differ where the languages differ — [AvailabilityDraft.empty] is `emptyDraft()` over there, and
/// [validateAvailability] is `validateWindows`. The rules do not. If you are reading one client to check the
/// other, compare the checks and the table, not the spellings.
///
/// Times always go out as `HH:mmZ`, the form measured to be accepted, and come in as the local part of
/// whatever `HH:mm` arrives with the offset discarded, which is what the server does too
/// (`TimeIntervalModel.kt:38`). Every stored value the API answers is UTC, so no non-`Z` value can be read
/// here except one a person typed at the API. (The Flutter date/time fields elsewhere in this app do use
/// `JsonUtil`, which writes the device's own offset — that is a different field, `availableUntil`, and
/// `JsonUtil.parseDateTime` is its only writer. Do not route a window time through it: `HH:mmZ` is the only
/// window-time form measured to be accepted.)
library;

import 'package:frontend_flutter/model/item_time_interval.dart';

/// A window as the editor holds it, before it is a request body. Every field is nullable because `null` is
/// the one honest value for "this arrived from the API in a shape we could not read" — a row of that kind is
/// reported by [validateAvailability] rather than silently turned into midnight. No control in the editor can
/// produce a null *day*; a null *time* is what "the owner cleared the field" means.
class AvailabilityDraft {
  final int? startDayOfWeek;
  final int? endDayOfWeek;
  final int? startMinutes;
  final int? endMinutes;

  const AvailabilityDraft({
    this.startDayOfWeek,
    this.endDayOfWeek,
    this.startMinutes,
    this.endMinutes,
  });

  /// A new row is complete and valid (Mon 09:00-17:00), so "Add window" can never block its own save button.
  factory AvailabilityDraft.empty() => const AvailabilityDraft(
        startDayOfWeek: 1,
        endDayOfWeek: 1,
        startMinutes: 540,
        endMinutes: 1020,
      );

  AvailabilityDraft copyWith({
    int? startDayOfWeek,
    int? endDayOfWeek,
    int? startMinutes,
    int? endMinutes,
  }) =>
      AvailabilityDraft(
        startDayOfWeek: startDayOfWeek ?? this.startDayOfWeek,
        endDayOfWeek: endDayOfWeek ?? this.endDayOfWeek,
        startMinutes: startMinutes ?? this.startMinutes,
        endMinutes: endMinutes ?? this.endMinutes,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AvailabilityDraft &&
          other.startDayOfWeek == startDayOfWeek &&
          other.endDayOfWeek == endDayOfWeek &&
          other.startMinutes == startMinutes &&
          other.endMinutes == endMinutes;

  @override
  int get hashCode =>
      Object.hash(startDayOfWeek, endDayOfWeek, startMinutes, endMinutes);

  @override
  String toString() => 'AvailabilityDraft(day $startDayOfWeek-$endDayOfWeek, '
      '$startMinutes..$endMinutes minute of day)';
}

/// The six ways a window set is wrong. Same six, same spelling, as the web's `AvailabilityRejection`, because
/// the editor copy keys off them in both clients.
enum AvailabilityRejectionCode {
  timeInvalid,
  dayInvalid,
  invertedWeek,
  emptyWindow,
  endsBeforeStart,
  overlaps,
}

/// The first thing wrong with a set, naming the window — and for an overlap, both of them, because "these two
/// touch" is not actionable advice about one of them.
///
/// Value equality exists so a test asserts a whole rejection: the wrong row number is exactly as wrong as the
/// wrong code.
class AvailabilityRejection {
  final AvailabilityRejectionCode code;
  final int index;
  final int? other;

  const AvailabilityRejection(this.code, this.index, {this.other});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AvailabilityRejection &&
          other.code == code &&
          other.index == index &&
          other.other == this.other;

  @override
  int get hashCode => Object.hash(code, index, other);

  @override
  String toString() => 'AvailabilityRejection($code, $index, other: $other)';
}

final RegExp _wireTime =
    RegExp(r'^(\d{2}):(\d{2})(?::\d{2})?(?:Z|[+-]\d{2}:\d{2})?$');

/// Minutes past local midnight, or null for text that is not a whole `HH:mm`. The offset, if any, is
/// discarded — `TimeIntervalModel.kt:38` does the same, so a value the server would read one way cannot be
/// read another way here.
int? parseWireTime(String text) {
  final parts = _wireTime.firstMatch(text);
  if (parts == null) return null;
  final hours = int.parse(parts.group(1)!);
  final minutes = int.parse(parts.group(2)!);
  if (hours > 23 || minutes > 59) return null;
  return hours * 60 + minutes;
}

String toWireTime(int minutes) {
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return '${hours.toString().padLeft(2, '0')}:'
      '${rest.toString().padLeft(2, '0')}Z';
}

List<AvailabilityDraft> windowsToDraft(List<ItemTimeInterval> windows) =>
    windows
        .map((window) => AvailabilityDraft(
              startDayOfWeek: window.startDayOfWeek,
              endDayOfWeek: window.endDayOfWeek,
              startMinutes: parseWireTime(window.startTimeAt),
              endMinutes: parseWireTime(window.endTimeAt),
            ))
        .toList();

/// Only ever call this for a set [validateAvailability] accepted. The null-assertions below are honest for such
/// a set and a lie for any other, which is why there is no null check here to hide behind: an unvalidated set
/// must be refused by the caller, not serialised with invented values.
List<ItemTimeInterval> draftToWindows(List<AvailabilityDraft> drafts) => drafts
    .map((draft) => ItemTimeInterval(
          startDayOfWeek: draft.startDayOfWeek!,
          endDayOfWeek: draft.endDayOfWeek!,
          startTimeAt: toWireTime(draft.startMinutes!),
          endTimeAt: toWireTime(draft.endMinutes!),
        ))
    .toList();

/// `TimeIntervalModel.contains` (:82-93): day and time-of-day only, inclusive, no wrap-around.
bool containsMinute(AvailabilityDraft row, int dayOfWeek, int minuteOfDay) {
  final startDay = row.startDayOfWeek;
  final endDay = row.endDayOfWeek;
  final start = row.startMinutes;
  final end = row.endMinutes;
  if (startDay == null || endDay == null || start == null || end == null) {
    return false;
  }
  if (startDay == endDay) {
    return dayOfWeek == startDay && minuteOfDay >= start && minuteOfDay <= end;
  }
  if (dayOfWeek == startDay && minuteOfDay < start) return false;
  if (dayOfWeek == endDay && minuteOfDay > end) return false;
  return dayOfWeek >= startDay && dayOfWeek <= endDay;
}

/// The first rejection, or null. The order matters as much as the rules: both clients check in this order so
/// the same bad set produces the same first message whichever device it was composed on.
AvailabilityRejection? validateAvailability(List<AvailabilityDraft> drafts) {
  for (var index = 0; index < drafts.length; index++) {
    final row = drafts[index];
    if (row.startMinutes == null || row.endMinutes == null) {
      return AvailabilityRejection(
          AvailabilityRejectionCode.timeInvalid, index);
    }
    if (row.startDayOfWeek == null ||
        row.endDayOfWeek == null ||
        row.startDayOfWeek! < 1 ||
        row.startDayOfWeek! > 7 ||
        row.endDayOfWeek! < 1 ||
        row.endDayOfWeek! > 7) {
      return AvailabilityRejection(AvailabilityRejectionCode.dayInvalid, index);
    }
    if (row.startDayOfWeek! > row.endDayOfWeek!) {
      return AvailabilityRejection(
          AvailabilityRejectionCode.invertedWeek, index);
    }
    if (row.startDayOfWeek == row.endDayOfWeek) {
      if (row.startMinutes == row.endMinutes) {
        return AvailabilityRejection(
            AvailabilityRejectionCode.emptyWindow, index);
      }
      if (row.endMinutes! < row.startMinutes!) {
        return AvailabilityRejection(
            AvailabilityRejectionCode.endsBeforeStart, index);
      }
    }
  }
  for (var index = 0; index < drafts.length; index++) {
    for (var other = 0; other < drafts.length; other++) {
      if (index == other) continue;
      final candidate = drafts[index];
      if (containsMinute(drafts[other], candidate.startDayOfWeek!,
              candidate.startMinutes!) ||
          containsMinute(
              drafts[other], candidate.endDayOfWeek!, candidate.endMinutes!)) {
        return AvailabilityRejection(AvailabilityRejectionCode.overlaps, index,
            other: other);
      }
    }
  }
  return null;
}
