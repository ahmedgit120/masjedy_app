import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/mosque_list_card.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';

class MosqueCard extends StatelessWidget {
  final MosqueModel mosque;
  final VoidCallback onTap;

  const MosqueCard({super.key, required this.mosque, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return MosqueListCard(
      name: mosque.name,
      distanceLabel:
          '${mosque.distanceLabel} · ${mosque.bearingLabelKey.tr()}',
      subtitle: mosque.address.isEmpty ? null : mosque.address,
      statusLabel: mosque.openingHours,
      amenities: mosque.amenities,
      imageUrl: mosque.imageUrl,
      imageCredit: mosque.image?.creditLabel,
      onTap: onTap,
    );
  }
}
