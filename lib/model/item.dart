import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:frontend_flutter/gen_l10n/app_localizations.dart';
import 'package:frontend_flutter/model/item_time_interval.dart';
import 'package:frontend_flutter/model/listable_model.dart';
import 'package:frontend_flutter/util/json_util.dart';

class Item implements ListableModel {
  final String? uuid;
  final String? name;
  final List<ItemCategory>? itemCategories;
  final String? street;
  final String? houseNumber;
  final String? postalCode;
  final String? city;
  final bool? isActive;
  final String? communityUuid;
  final String? userUuid;

  /// When the item can be lent out, as the backend sent it. Empty means *no restriction*, not
  /// "never": `checkItemAvailability` only applies the interval check when the list is non-empty
  /// (`ItemService.kt:485`), so an item with no windows is bookable for any date. `widget/item/availability_editor.dart`
  /// is where the windows are composed, and its hint says out loud that empty means "any day" — which makes it
  /// a choice from now on. Every item that predates the editor is unrestricted without anyone having chosen
  /// it, and no client can tell the two apart from the payload.
  ///
  /// Never null, and always sent back the way it arrived: `PATCH /api/user/item/{uuid}` replaces the column
  /// from the request body, so windows the app does not display are still windows it must not lose.
  final List<ItemTimeInterval> availability;
  final DateTime? availableUntil;
  final String? description;
  final bool isOwner;

  /// Lending here is a favour the owner says yes to, so an item that says nothing about approval
  /// requires it. The server defaults agree (ItemRequestDto / ItemModel / changelog-3.1.sql).
  final bool requiresApproval;
  Uint8List? imageData;

  Item({
    this.uuid,
    this.name,
    this.itemCategories,
    this.street,
    this.houseNumber,
    this.postalCode,
    this.city,
    this.isActive,
    this.communityUuid,
    this.userUuid,
    this.availability = const [],
    this.availableUntil,
    this.description,
    this.isOwner = false,
    this.requiresApproval = true,
    this.imageData,
  });

  factory Item.fromJson(Map<String, dynamic> json) {
    List<dynamic>? jsonCategories = json['categories'];
    final List<ItemCategory>? categories =
        jsonCategories?.map((e) => ItemCategory.fromJson(e)).toList();
    return Item(
      uuid: json['uuid'],
      name: json['name'],
      itemCategories: categories,
      street: json['street'],
      houseNumber: json['houseNumber'],
      postalCode: json['postalCode'],
      city: json['city'],
      isActive: json['isActive'],
      communityUuid: json['communityUuid'],
      userUuid: json['userUuid'],
      availability: (json['availability'] as List?)
              ?.map((e) => ItemTimeInterval.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
      // The API answers a UTC instant, and DateTime.parse keeps it in UTC. The owner picked a *day*, so the
      // app has to read that instant back in the owner's own timezone or the label shows the day before the
      // one they chose - for every owner east of Greenwich, which is every pilot owner so far. The write path
      // never drifted (JsonUtil writes the instant's own offset), so this was invisible in the payload and
      // visible only on screen, and it disagreed with the web's date input, which is always local.
      availableUntil:
          JsonUtil.parseDateString(json['availableUntil'])?.toLocal(),
      description: json['description'],
      isOwner: json['isOwner'] ?? false,
      requiresApproval: json['requiresApproval'] ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'categories': itemCategories?.map((e) => e.apiName).toList(),
        'street': street,
        'houseNumber': houseNumber,
        'postalCode': postalCode,
        'city': city,
        'isActive': isActive,
        'communityUuid': communityUuid,
        'availability': availability.map((e) => e.toJson()).toList(),
        'availableUntil': JsonUtil.parseDateTime(availableUntil),
        'description': description,
        'requiresApproval': requiresApproval,
      };

  @override
  String title() {
    return name ?? 'Unknown';
  }

  @override
  bool isSelected = false;
}

enum ItemCategory {
  housekeeping,
  gardening,
  tool,
  electricDevice,
  other;

  String get apiName {
    final buffer = StringBuffer();
    for (var i = 0; i < name.length; i++) {
      final char = name[i];
      if (char != char.toLowerCase()) {
        buffer.write('_');
      }
      buffer.write(char.toUpperCase());
    }
    return buffer.toString();
  }

  factory ItemCategory.fromJson(dynamic value) {
    final stringValue = value.toString().toLowerCase().replaceAll('_', '');
    try {
      return ItemCategory.values
          .firstWhere((element) => element.name.toLowerCase() == stringValue);
    } catch (_) {
      // default category is other
      return ItemCategory.other;
    }
  }

  String getName(BuildContext context) {
    switch (this) {
      case ItemCategory.housekeeping:
        return AppLocalizations.of(context)!.itemCategory_housekeeping;
      case ItemCategory.gardening:
        return AppLocalizations.of(context)!.itemCategory_gardening;
      case ItemCategory.tool:
        return AppLocalizations.of(context)!.itemCategory_tool;
      case ItemCategory.electricDevice:
        return AppLocalizations.of(context)!.itemCategory_electricDevice;
      case ItemCategory.other:
        return AppLocalizations.of(context)!.itemCategory_other;
    }
  }
}
