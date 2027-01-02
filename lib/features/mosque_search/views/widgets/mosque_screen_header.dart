import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:mosques_app/core/constants/app_colors.dart';

class MosqueScreenHeader extends StatelessWidget {
  const MosqueScreenHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 44.w,
          height: 44.w,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColor.primaryColor1.withValues(alpha: 0.14),
            border: Border.all(
              color: AppColor.primaryColor1.withValues(alpha: 0.45),
            ),
          ),
          child: Icon(
            Icons.mosque_rounded,
            color: AppColor.primaryColor1,
            size: 24.sp,
          ),
        ),
        SizedBox(width: 12.w),
        Text(
          'nearby_sanctuaries'.tr(),
          style: TextStyle(
            color: AppColor.onSurface,
            fontSize: 22.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}
