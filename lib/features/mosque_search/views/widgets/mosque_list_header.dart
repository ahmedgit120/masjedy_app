import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:mosques_app/core/constants/app_colors.dart';

class MosqueListHeader extends StatelessWidget {
  final int count;

  const MosqueListHeader({super.key, required this.count});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 5.h),
        decoration: BoxDecoration(
          color: AppColor.primaryColor1.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(50.r),
          border: Border.all(
            color: AppColor.primaryColor1.withValues(alpha: 0.4),
          ),
        ),
        child: Text(
          'found_count'.tr(args: ['$count']),
          style: TextStyle(
            color: AppColor.primaryColor1,
            fontSize: 13.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
