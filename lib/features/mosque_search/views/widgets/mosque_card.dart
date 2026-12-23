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
      distanceLabel: '${mosque.distanceLabel} · ${mosque.bearingLabelKey.tr()}',
      subtitle: mosque.address.isEmpty ? null : mosque.address,
      statusLabel: mosque.openingHours,
      amenities: mosque.amenities,
      imageUrl: mosque.imageUrl,
      imageCredit: (mosque.image?.requiresAttribution ?? false)
          ? mosque.image!.creditLabel
          : null,
      imageProvider: imageProvider,
      onTap: onTap,
    );
  }
}
