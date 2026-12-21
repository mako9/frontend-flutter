import 'package:flutter/material.dart';
import 'package:frontend_flutter/gen_l10n/app_localizations.dart';
import 'package:frontend_flutter/model/availability_rules.dart';
import 'package:frontend_flutter/widget/element/custom_picker.dart';

/// The owner's weekly lending windows, as editable rows, and the only screen-side code that touches them.
///
/// Rows are built from the shared [CustomPicker] over native widget types, and every row's pickers are keyed
/// by their current value, because a row list that changes length keeps the picker state of whichever
/// position it occupies. The rules are not here: they are in `model/availability_rules.dart`, which is the
/// web module (`frontend-nextjs/app/lib/availability.ts`) translated, and the reason the copy in both
/// clients says the same thing about the same bad set.
///
/// The widget holds no state — [drafts] comes in, [onChanged] hands a new list out — which is what lets the
/// screen own the value, refuse a rejected set, and send the same list it displayed. It does own the *message
/// map*: a screen that translated the six codes a second time is a screen that drifts from the web copy.
///
/// Times are two pickers each (hour, then minute) rather than `showTimePicker`, whose entry mode changes with
/// platform and theme: one two-tap interaction everywhere, nothing to type, and a widget test that is two
/// taps.
class AvailabilityEditor extends StatelessWidget {
  const AvailabilityEditor({
    super.key,
    required this.drafts,
    required this.onChanged,
    required this.rejection,
  });

  final List<AvailabilityDraft> drafts;
  final void Function(List<AvailabilityDraft> drafts) onChanged;
  final AvailabilityRejection? rejection;

  void _patch(int row, AvailabilityDraft Function(AvailabilityDraft) change) {
    final next = List.of(drafts);
    next[row] = change(drafts[row]);
    onChanged(next);
  }

  /// The two halves of a time are edited apart but stored as one number, so each recomputes it from the other
  /// half's current value: picking an hour never resets the minutes, and picking a minute never resets the
  /// hour.
  void _patchHour(int row, bool isStart, int hour) {
    _patch(row, (draft) {
      final current = (isStart ? draft.startMinutes : draft.endMinutes) ?? 0;
      final minutes = hour * 60 + current % 60;
      return isStart
          ? draft.copyWith(startMinutes: minutes)
          : draft.copyWith(endMinutes: minutes);
    });
  }

  void _patchMinute(int row, bool isStart, int minute) {
    _patch(row, (draft) {
      final current = (isStart ? draft.startMinutes : draft.endMinutes) ?? 0;
      final minutes = current ~/ 60 * 60 + minute;
      return isStart
          ? draft.copyWith(startMinutes: minutes)
          : draft.copyWith(endMinutes: minutes);
    });
  }

  void _remove(int row) => onChanged(List.of(drafts)..removeAt(row));

  void _add() => onChanged([...drafts, AvailabilityDraft.empty()]);

  String _message(AppLocalizations l10n, AvailabilityRejection why) {
    final row = '${why.index + 1}';
    switch (why.code) {
      case AvailabilityRejectionCode.timeInvalid:
        return l10n.availability_timeInvalid(row);
      case AvailabilityRejectionCode.dayInvalid:
        return l10n.availability_dayInvalid(row);
      case AvailabilityRejectionCode.invertedWeek:
        return l10n.availability_invertedWeek(row);
      case AvailabilityRejectionCode.emptyWindow:
        return l10n.availability_emptyWindow(row);
      case AvailabilityRejectionCode.endsBeforeStart:
        return l10n.availability_endsBeforeStart(row);
      case AvailabilityRejectionCode.overlaps:
        return l10n.availability_overlaps(row, '${(why.other ?? 0) + 1}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // Monday-first by construction: the index is the wire's DayOfWeek number minus one (1 = Monday … 7 =
    // Sunday, `java.time.DayOfWeek`). The platform's own symbols are not usable here — the only weekday list
    // MaterialLocalizations exposes in this Flutter is `narrowWeekdays`, which is single letters and
    // Sunday-first ('S','M','T','W','T','F','S'), so 'S' would be both Saturday and Sunday in a menu where the
    // owner has to pick one. `intl`'s DateFormat.E() would give locale-correct short names, but only for
    // locales whose date symbols happen to be loaded, which is a second failure mode for seven words.
    final weekdays = [
      l10n.availability_dayMon,
      l10n.availability_dayTue,
      l10n.availability_dayWed,
      l10n.availability_dayThu,
      l10n.availability_dayFri,
      l10n.availability_daySat,
      l10n.availability_daySun,
    ];
    final why = rejection;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.availability_title,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        Text(l10n.availability_hint,
            style: TextStyle(fontSize: 12.0, color: Colors.grey[700])),
        for (var i = 0; i < drafts.length; i++)
          Padding(
            key: Key('availability-row-$i'),
            padding: const EdgeInsets.symmetric(vertical: 8.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _dayRow(l10n, weekdays, i),
                _timeRow(context, l10n, i, true),
                _timeRow(context, l10n, i, false),
              ],
            ),
          ),
        TextButton(
          key: const Key('availability-add'),
          onPressed: _add,
          child: Text(l10n.availability_add),
        ),
        if (why != null)
          Text(_message(l10n, why), style: const TextStyle(color: Colors.red)),
      ],
    );
  }

  Widget _dayRow(AppLocalizations l10n, List<String> weekdays, int i) {
    final draft = drafts[i];
    return Row(children: [
      Expanded(
          child: KeyedSubtree(
              key: Key('availability-start-day-$i'),
              child: CustomPicker(
                  weekdays,
                  (index) =>
                      _patch(i, (d) => d.copyWith(startDayOfWeek: index + 1)),
                  key: ValueKey(
                      'availability-start-day-$i-${draft.startDayOfWeek}'),
                  initialIndex: (draft.startDayOfWeek ?? 1) - 1))),
      const Text(' – '),
      Expanded(
          child: KeyedSubtree(
              key: Key('availability-end-day-$i'),
              child: CustomPicker(
                  weekdays,
                  (index) =>
                      _patch(i, (d) => d.copyWith(endDayOfWeek: index + 1)),
                  key:
                      ValueKey('availability-end-day-$i-${draft.endDayOfWeek}'),
                  initialIndex: (draft.endDayOfWeek ?? 1) - 1))),
      // A labelled TextButton rather than an IconButton with a tooltip: a tooltip's text is not in the widget
      // tree, so "a row you cannot remove" and "a remove button that did not render" are indistinguishable in
      // a test — and the label is also what makes the control findable by the owner.
      TextButton(
        key: Key('availability-remove-$i'),
        onPressed: () => _remove(i),
        child: Text(l10n.availability_remove),
      ),
    ]);
  }

  Widget _timeRow(
      BuildContext context, AppLocalizations l10n, int i, bool isStart) {
    final draft = drafts[i];
    final minutesOfDay = isStart ? draft.startMinutes : draft.endMinutes;
    final label = isStart ? l10n.availability_from : l10n.availability_to;
    final infix = isStart ? 'start' : 'end';
    // The row's own minute list, computed once: the callback below reports the value at the chosen position,
    // which is what lets an off-grid minute be selected and then kept.
    final choices = minuteChoices(minutesOfDay);
    return Row(children: [
      Text('$label ', style: const TextStyle(fontSize: 12.0)),
      Expanded(
          child: KeyedSubtree(
              key: Key('availability-$infix-hour-$i'),
              child: CustomPicker(
                  twoDigits(List.generate(24, (hour) => hour)),
                  // Index == hour only because this list is exactly 0..23.
                  (index) => _patchHour(i, isStart, index),
                  key: ValueKey('availability-$infix-hour-$i-$minutesOfDay'),
                  initialIndex: hourIndex(minutesOfDay)))),
      Expanded(
          child: KeyedSubtree(
              key: Key('availability-$infix-minute-$i'),
              child: CustomPicker(twoDigits(choices),
                  (index) => _patchMinute(i, isStart, choices[index]),
                  key: ValueKey('availability-$infix-minute-$i-$minutesOfDay'),
                  initialIndex: minuteIndex(minutesOfDay)))),
    ]);
  }
}

/// Quarter hours, plus :59 so "all week, until midnight" is reachable from a new row — the whole-week window
/// is what an owner who wants no weekday restriction but a nightly one is looking for, and runbook.md's
/// window table measures it as a working shape.
const List<int> _minutes = [0, 15, 30, 45, 59];

/// The minute choices for one value: the grid, and the value itself if it is off-grid, so a window that
/// arrived at 09:07 from the API shows 07 and not 00, and an owner cannot overwrite a time they never chose.
List<int> minuteChoices(int? minutesOfDay) {
  final minute = (minutesOfDay ?? 0) % 60;
  if (_minutes.contains(minute)) return _minutes;
  return ([..._minutes, minute]..sort());
}

List<String> twoDigits(List<int> values) =>
    [for (final v in values) v.toString().padLeft(2, '0')];

int hourIndex(int? minutesOfDay) => (minutesOfDay ?? 0) ~/ 60;

/// A lookup rather than arithmetic, which is what makes an off-grid minute come back selected: position of the
/// value within [minuteChoices], not `minutes ~/ 15`.
int minuteIndex(int? minutesOfDay) =>
    minuteChoices(minutesOfDay).indexOf((minutesOfDay ?? 0) % 60);
