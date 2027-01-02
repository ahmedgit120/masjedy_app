import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/mosque_list_card.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';

class MosqueCard extends StatelessWidget {
  final MosqueModel mosque;
  final VoidCallback onTap;
  final ImageProvider? imageProvider;

  const MosqueCard({
    super.key,
    required this.mosque,
    required this.onTap,
    this.imageProvider,
  });

  @override
  Widget build(BuildContext context) {
    return MosqueListCard(
      name: mosque.name,
      distanceLabel:
          '${mosque.distanceLabelFor(arabic: context.locale.languageCode == 'ar')}'
          ' · ${mosque.bearingLabelKey.tr()}',
      // Never repeat the name as its own address line.
      subtitle:
          mosque.address.trim().isEmpty ||
              mosque.address.trim().toLowerCase() ==
                  mosque.name.trim().toLowerCase()
          ? null
          : mosque.address,
      statusLabel: mosque.openingHours,
      amenities: mosque.amenities,
      imageUrl: mosque.imageUrl,
      imageProvider: imageProvider,
      onTap: onTap,
    );
  }
}
