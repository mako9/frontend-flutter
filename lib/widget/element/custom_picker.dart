import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

typedef PickerIndexCallback = void Function(int index);

/// A dropdown over a list of labels, reporting the *index* chosen.
///
/// [initialIndex] exists because the availability editor shows windows the item already has: a picker that
/// can only ever start on its first value would display the wrong day or minute for every stored row, and the
/// owner would save what they were shown rather than what they had. Give it a value-derived `key` as well and
/// the selection re-seeds when the value changes — the base class already took a key and dropped it, which is
/// why the editor's pickers have one.
///
/// A list with nothing in it, or an index outside it, renders nothing instead of throwing.
///
/// `DropdownButton(value: _values[_selectedIndex])` raises a `RangeError` on an empty list, so the guard is
/// cheap insurance for the next caller — though it is worth recording that it was not a live bug: the one call
/// site in `item_edit_screen.dart` builds its picker only when the community page is non-empty. The thing that
/// *was* missing is [initialIndex]: without it the picker could not display the value it was handed, which an
/// editor that seeds rows from an item cannot do without.
class CustomPicker extends StatelessWidget {
  late final List<String> _values;
  late final PickerIndexCallback _onSelect;
  late final int _initialIndex;

  CustomPicker(List<String> values, PickerIndexCallback onSelect,
      {super.key, int initialIndex = 0}) {
    _values = values;
    _onSelect = onSelect;
    _initialIndex = initialIndex;
  }

  @override
  Widget build(BuildContext context) {
    switch (Theme.of(context).platform) {
      case TargetPlatform.iOS:
        return _CustomCupertinoPicker(_values, _onSelect,
            key: key, initialIndex: _initialIndex);
      default:
        return _CustomMaterialPicker(_values, _onSelect,
            key: key, initialIndex: _initialIndex);
    }
  }
}

class _CustomCupertinoPicker extends StatefulWidget {
  late final List<String> _values;
  late final PickerIndexCallback _onSelect;
  late final int _initialIndex;

  _CustomCupertinoPicker(List<String> values, PickerIndexCallback onSelect,
      {super.key, int initialIndex = 0}) {
    _values = values;
    _onSelect = onSelect;
    _initialIndex = initialIndex;
  }

  @override
  State<StatefulWidget> createState() => _CustomCupertinoPickerState();
}

class _CustomCupertinoPickerState extends State<_CustomCupertinoPicker> {
  late int _selectedIndex;

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget._initialIndex;
  }

  bool get _hasSelection =>
      _selectedIndex >= 0 && _selectedIndex < widget._values.length;

  // This shows a CupertinoModalPopup with a reasonable fixed height which hosts CupertinoPicker.
  void _showDialog(Widget child) {
    showCupertinoModalPopup<void>(
        context: context,
        builder: (BuildContext context) => Container(
              height: 216,
              padding: const EdgeInsets.only(top: 6.0),
              // The Bottom margin is provided to align the popup above the system navigation bar.
              margin: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              // Provide a background color for the popup.
              color: CupertinoColors.systemBackground.resolveFrom(context),
              // Use a SafeArea widget to avoid system overlaps.
              child: SafeArea(
                top: false,
                child: child,
              ),
            ));
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasSelection) return const SizedBox.shrink();
    return DefaultTextStyle(
      style: TextStyle(
        color: CupertinoColors.label.resolveFrom(context),
        fontSize: 22.0,
      ),
      child: Center(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            CupertinoButton(
              padding: EdgeInsets.zero,
              // Display a CupertinoPicker with list of values.
              onPressed: () => _showDialog(
                CupertinoPicker(
                  magnification: 1.22,
                  squeeze: 1.2,
                  useMagnifier: true,
                  itemExtent: 32.0,
                  // This is called when selected item is changed.
                  onSelectedItemChanged: (int selectedItem) {
                    setState(() {
                      _selectedIndex = selectedItem;
                      widget._onSelect(selectedItem);
                    });
                  },
                  children:
                      List<Widget>.generate(widget._values.length, (int index) {
                    return Center(
                      child: Text(
                        widget._values[index],
                      ),
                    );
                  }),
                ),
              ),
              // This displays the selected value name.
              child: Text(
                widget._values[_selectedIndex],
                style: const TextStyle(
                  fontSize: 22.0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomMaterialPicker extends StatefulWidget {
  late final List<String> _values;
  late final PickerIndexCallback _onSelect;
  late final int _initialIndex;

  _CustomMaterialPicker(List<String> values, PickerIndexCallback onSelect,
      {super.key, int initialIndex = 0}) {
    _values = values;
    _onSelect = onSelect;
    _initialIndex = initialIndex;
  }

  @override
  State<_CustomMaterialPicker> createState() => _CustomMaterialPickerState();
}

class _CustomMaterialPickerState extends State<_CustomMaterialPicker> {
  late int _selectedIndex;

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget._initialIndex;
  }

  bool get _hasSelection =>
      _selectedIndex >= 0 && _selectedIndex < widget._values.length;

  @override
  Widget build(BuildContext context) {
    if (!_hasSelection) return const SizedBox.shrink();
    return DropdownButton<String>(
      value: widget._values[_selectedIndex],
      icon: const Icon(Icons.arrow_downward),
      elevation: 16,
      style: TextStyle(color: Colors.brown[300]),
      underline: Container(
        height: 2,
        color: Colors.brown[300],
      ),
      onChanged: (String? value) {
        // This is called when the user selects an item.
        setState(() {
          if (value != null) {
            final index = widget._values.indexOf(value);
            _selectedIndex = index;
            widget._onSelect(index);
          }
        });
      },
      items: widget._values.map<DropdownMenuItem<String>>((String value) {
        return DropdownMenuItem<String>(
          value: value,
          child: Text(value),
        );
      }).toList(),
    );
  }
}
