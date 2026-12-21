import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:frontend_flutter/gen_l10n/app_localizations.dart';
import 'package:frontend_flutter/model/data_page.dart';
import 'package:frontend_flutter/widget/community/community_cubit.dart';
import 'package:frontend_flutter/widget/element/custom_button.dart';
import 'package:frontend_flutter/widget/element/custom_picker.dart';

import '../../model/availability_rules.dart';
import '../../model/community.dart';
import '../../model/data_response.dart';
import '../../model/item.dart';
import '../../util/date_util.dart';
import '../element/custom_image.dart';
import '../element/custom_text_form_field.dart';
import '../element/loading_overlay.dart';
import 'availability_editor.dart';
import 'item_edit_cubit.dart';

class ItemEditScreen extends StatelessWidget {
  late final Item? _initialItem;

  ItemEditScreen({super.key, Item? item}) {
    _initialItem = item;
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(
            create: (BuildContext context) =>
                ItemEditCubit.ofInitialState(item: _initialItem)),
        BlocProvider(
            create: (BuildContext context) => CommunityCubit.ofInitialState()),
      ],
      child: LoadingOverlay(child: _ItemEditScreenStateful()),
    );
  }
}

class _ItemEditScreenStateful extends StatefulWidget {
  @override
  State<StatefulWidget> createState() {
    return _ItemEditScreenState();
  }
}

class _ItemEditScreenState extends State<_ItemEditScreenStateful> {
  final _nameController = TextEditingController();
  final _streetController = TextEditingController();
  final _houseNumberController = TextEditingController();
  final _postalCodeController = TextEditingController();
  final _cityController = TextEditingController();
  final _descriptionController = TextEditingController();
  bool _isActive = true;

  /// On unless the owner switches it off - see Item.requiresApproval.
  bool _requiresApproval = true;
  Item? _item;
  DataPage<Community>? _communityPage;
  String? _errorMessage;
  final Map<ItemCategory, bool> _selectedCategories = {};

  /// The windows the owner is editing, seeded from the item by the cubit listener below. The editor itself
  /// holds no state, so this is the only place the value lives.
  List<AvailabilityDraft> _drafts = const [];

  int _pickedCommunity = 0;
  bool _communityTouched = false;
  DateTime? _selectedDate;
  bool _dateTouched = false;

  /// Whether the form has been filled from the item yet. The cubit asks for the item and its picture at the
  /// same moment, so the listener runs more than once before the owner has done anything, and a second run
  /// must not undo the first.
  bool _seeded = false;
  Uint8List? _imageData;

  _ItemEditScreenState() {
    for (var element in ItemCategory.values) {
      _selectedCategories[element] = false;
    }
  }

  /// The row of my communities the form should use: the item's own until the owner picks otherwise, falling
  /// back to the picked index when the item's community is not mine at all (which the picker cannot show).
  ///
  /// Before this existed the picker sat on 0 and the body took `content[0].uuid`, so saving an item that
  /// lives in the second community quietly moved it into the first.
  int _communityIndex(DataPage<Community>? page, Item? item) {
    if (page == null || page.content.isEmpty) return -1;
    if (_communityTouched) return _pickedCommunity;
    final index = page.content
        .indexWhere((community) => community.uuid == item?.communityUuid);
    return index >= 0 ? index : _pickedCommunity;
  }

  /// The date the form should use, for the same reason: `_selectedDate` starts null, and a null on save means
  /// "no end date", so an untouched form was clearing the owner's date every time.
  DateTime? _untilDate(Item? item) =>
      _dateTouched ? _selectedDate : item?.availableUntil;

  Future<void> _selectDate(BuildContext context) async {
    // Start on the stored date so the owner sees what the item says rather than today. The floor stays at
    // today on purpose: an end date that has already passed cannot be re-chosen to mean anything, and an item
    // whose date has gone by is extended forwards, not backwards.
    final stored = _untilDate(_item);
    final today = DateTime.now();
    final initial = (stored != null && stored.isAfter(today)) ? stored : today;
    final pickedDate = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: today,
        lastDate: DateTime(2050));
    if (pickedDate != null && pickedDate != _untilDate(_item)) {
      setState(() {
        _dateTouched = true;
        _selectedDate = pickedDate;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
        listeners: [
          BlocListener<ItemEditCubit, DataResponse<Item>>(
              listener: (context, state) {
            setState(() {
              _item = state.data;
              _imageData = state.data?.imageData;
              _errorMessage = state.errorMessage;
              // Seed the form once, from the first response that actually carries the item. The cubit emits
              // again when the picture arrives - it fires getItem and _getItemImage side by side in its
              // constructor - and re-running this block on that second emission used to overwrite whatever the
              // owner had already typed: the description, both switches, the categories, and since plan 2d the
              // windows they were composing. An image response has nothing to do with any of those.
              if (_seeded || state.data == null) return;
              _seeded = true;
              if (_item?.description != null) {
                _descriptionController.text = _item!.description!;
              }
              for (var element in _item?.itemCategories ?? []) {
                _selectedCategories[element] = true;
              }
              _isActive = _item?.isActive ?? true;
              _requiresApproval = _item?.requiresApproval ?? true;
              _drafts = windowsToDraft(_item?.availability ?? const []);
            });
          }),
          BlocListener<CommunityCubit, DataResponse<DataPage<Community>>>(
              listener: (context, state) {
            setState(() {
              _communityPage = state.data;
              if (_errorMessage != null) _errorMessage = state.errorMessage;
            });
          }),
        ],
        child: StatefulBuilder(builder: (context, setState) {
          LoadingOverlay.of(context).hide();
          return Scaffold(
              appBar: AppBar(
                title: Text(_item == null
                    ? AppLocalizations.of(context)!.itemEditScreen_title_create
                    : AppLocalizations.of(context)!.itemEditScreen_title_edit),
              ),
              body: Container(
                  padding: const EdgeInsets.all(30.0),
                  alignment: Alignment.topCenter,
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                            child: SingleChildScrollView(
                                child: Column(
                                    mainAxisAlignment: MainAxisAlignment.start,
                                    children: [
                              Stack(alignment: Alignment.center, children: [
                                CustomImage(_imageData, showDefault: false),
                                IconButton(
                                  icon: const Icon(Icons.add_a_photo),
                                  onPressed: (() async {
                                    final imageData = await context
                                        .read<ItemEditCubit>()
                                        .pickFiles();
                                    setState(() {
                                      _imageData = imageData;
                                    });
                                  }),
                                ),
                              ]),
                              Row(children: [
                                CustomTextFormField(
                                    AppLocalizations.of(context)!.name,
                                    initialValue: _item?.name,
                                    controller: _nameController),
                              ]),
                              Row(
                                children: [
                                  CustomTextFormField(
                                      AppLocalizations.of(context)!.street,
                                      initialValue: _item?.street,
                                      controller: _streetController),
                                  CustomTextFormField(
                                      AppLocalizations.of(context)!.houseNumber,
                                      initialValue: _item?.houseNumber,
                                      controller: _houseNumberController),
                                ],
                              ),
                              Row(
                                children: [
                                  CustomTextFormField(
                                      AppLocalizations.of(context)!.postalCode,
                                      initialValue: _item?.postalCode,
                                      controller: _postalCodeController),
                                  CustomTextFormField(
                                      AppLocalizations.of(context)!.city,
                                      initialValue: _item?.city,
                                      controller: _cityController),
                                ],
                              ),
                              const SizedBox(height: 24),
                              for (var category
                                  in _selectedCategories.keys) ...[
                                Row(
                                  children: [
                                    Text(
                                      category.getName(context),
                                      style: const TextStyle(fontSize: 12.0),
                                    ),
                                    const Spacer(),
                                    Switch(
                                        activeThumbColor: Colors.brown[300],
                                        value: _selectedCategories[category] ??
                                            false,
                                        onChanged: (selected) {
                                          setState(() {
                                            _selectedCategories[category] =
                                                selected;
                                          });
                                        })
                                  ],
                                )
                              ],
                              const SizedBox(height: 24),
                              Row(children: [
                                Text(
                                  AppLocalizations.of(context)!
                                      .itemEditScreen_isActive,
                                  style: const TextStyle(fontSize: 12.0),
                                ),
                                const SizedBox(height: 24),
                                Switch(
                                    activeThumbColor: Colors.brown[300],
                                    value: _isActive,
                                    onChanged: (value) {
                                      setState(() {
                                        _isActive = value;
                                      });
                                    }),
                              ]),
                              const SizedBox(height: 12),
                              Row(children: [
                                Text(
                                  AppLocalizations.of(context)!
                                      .itemEditScreen_requiresApproval,
                                  style: const TextStyle(fontSize: 12.0),
                                ),
                                const Spacer(),
                                Switch(
                                    activeThumbColor: Colors.brown[300],
                                    value: _requiresApproval,
                                    onChanged: (value) {
                                      setState(() {
                                        _requiresApproval = value;
                                      });
                                    }),
                              ]),
                              const SizedBox(height: 24),
                              Row(
                                children: [
                                  Text(
                                    AppLocalizations.of(context)!
                                        .itemEditScreen_selectedCommunity,
                                    style: const TextStyle(fontSize: 12.0),
                                  ),
                                  const Spacer(),
                                  if (_communityPage?.content.isNotEmpty ==
                                      true) ...[
                                    Builder(builder: (context) {
                                      final index = _communityIndex(
                                          _communityPage, _item);
                                      return CustomPicker(
                                          _communityPage?.content
                                                  .map((e) => e.name!)
                                                  .toList() ??
                                              List.empty(), (picked) {
                                        setState(() {
                                          _communityTouched = true;
                                          _pickedCommunity = picked;
                                        });
                                      },
                                          // The value-derived key is what makes the picker show the item's own
                                          // community once getItem has answered, instead of the label its
                                          // internal state was last left on.
                                          key: ValueKey(
                                              'community-picker-$index'),
                                          initialIndex: index);
                                    }),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 24),
                              TextFormField(
                                controller: _descriptionController,
                                maxLines: 5,
                                decoration: InputDecoration(
                                    hintText: AppLocalizations.of(context)!
                                        .itemEditScreen_descriptionHint),
                              ),
                              const SizedBox(height: 24),
                              Row(children: [
                                Text(AppLocalizations.of(context)!
                                    .itemEditScreen_availableUntil),
                                const Spacer(),
                                TextButton(
                                    style: TextButton.styleFrom(
                                        foregroundColor: Colors.brown[300]),
                                    onPressed: () => _selectDate(context),
                                    child: Text(DateUtil.toDateString(
                                            _untilDate(_item)) ??
                                        '-')),
                              ]),
                              // The other half of the control: without this, setting an end date on a phone is
                              // a one-way door. Past that day every booking is refused, so an owner who cannot
                              // take the date off has closed their item to the neighbourhood permanently - with
                              // nothing on screen to explain why. The web has had this button since plan 2d.
                              if (_untilDate(_item) != null)
                                Row(children: [
                                  const Spacer(),
                                  TextButton(
                                      key: const Key('available-until-clear'),
                                      style: TextButton.styleFrom(
                                          foregroundColor: Colors.brown[300]),
                                      onPressed: () => setState(() {
                                            _dateTouched = true;
                                            _selectedDate = null;
                                          }),
                                      child: Text(AppLocalizations.of(context)!
                                          .itemEditScreen_availableUntilClear)),
                                ]),
                              const SizedBox(height: 24),
                              AvailabilityEditor(
                                drafts: _drafts,
                                rejection: validateAvailability(_drafts),
                                onChanged: (next) =>
                                    setState(() => _drafts = next),
                              ),
                            ]))),
                        const SizedBox(height: 24),
                        if (_errorMessage != null) ...[
                          Text(
                            AppLocalizations.of(context)!
                                .errorMessage(_errorMessage!),
                            style: const TextStyle(color: Colors.red),
                          ),
                          const SizedBox(height: 24),
                        ],
                        CustomButton(
                            AppLocalizations.of(context)!.save, Icons.save,
                            () async {
                          final communityIndex =
                              _communityIndex(_communityPage, _item);
                          final updatedItem = Item(
                            uuid: _item?.uuid,
                            // The server replaces the column from this body, so the windows have to come from
                            // the form or saving clears them. They are seeded out of getItem's answer and
                            // handed back through the same module the editor edits, so a window the owner
                            // never looked at still round-trips, and one they did is written by toWireTime —
                            // the only place a `Z` gets written.
                            availability: draftToWindows(_drafts),
                            name: _nameController.text,
                            itemCategories: _selectedCategories.entries
                                .where((element) => element.value)
                                .map((e) => e.key)
                                .toList(),
                            street: _streetController.text,
                            houseNumber: _houseNumberController.text,
                            postalCode: _postalCodeController.text,
                            city: _cityController.text,
                            isActive: _isActive,
                            requiresApproval: _requiresApproval,
                            communityUuid: communityIndex >= 0
                                ? _communityPage!.content[communityIndex].uuid
                                : null,
                            availableUntil: _untilDate(_item),
                            description: _descriptionController.text,
                          );
                          LoadingOverlay.of(context).show();
                          if (_item == null) {
                            await context
                                .read<ItemEditCubit>()
                                .createItem(updatedItem);
                          } else {
                            await context
                                .read<ItemEditCubit>()
                                .updateItem(updatedItem);
                          }
                          if (context.mounted) {
                            LoadingOverlay.of(context).hide();
                            Navigator.pop(context);
                          }
                        },
                            // A set the rules reject must not go out at all: the API answers one with 200 and
                            // the next read is no restriction whatsoever.
                            isEnabled: validateAvailability(_drafts) == null),
                        if (_item != null) ...[
                          const SizedBox(height: 16),
                          CustomButton(
                              AppLocalizations.of(context)!
                                  .itemEditScreen_delete,
                              Icons.delete, () async {
                            LoadingOverlay.of(context).show();
                            await context
                                .read<ItemEditCubit>()
                                .deleteItem(_item!);
                            if (context.mounted) {
                              LoadingOverlay.of(context).hide();
                              Navigator.pop(context);
                            }
                          }),
                        ],
                      ])));
        }));
  }
}
