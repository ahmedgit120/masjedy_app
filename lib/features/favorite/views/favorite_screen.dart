import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/motion/app_motion.dart';
import 'package:mosques_app/core/routing/routes.dart';
import 'package:mosques_app/core/widgets/mosque_list_card.dart';
import 'package:mosques_app/features/bottom_nav/views/widgets/glass_nav_bar.dart';
import 'package:mosques_app/features/favorite/models/favorite_model.dart';
import 'package:mosques_app/features/favorite/viewmodels/favorite_cubit.dart';
import 'package:mosques_app/features/favorite/viewmodels/favorite_states.dart';

class FavoriteScreen extends StatelessWidget {
  const FavoriteScreen({super.key, this.imageProviderFor});

  /// Test/preview hook overriding network loading of card photos,
  /// same pattern as the mosque list.
  final ImageProvider? Function(FavoriteModel favorite)? imageProviderFor;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColor.surfaceDim,
      body: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w),
          child: BlocBuilder<FavoriteCubit, FavoriteState>(
            builder: (context, state) {
              if (state is FavoriteLoading || state is FavoriteInitial) {
                return Center(
                  child: CircularProgressIndicator(
                    color: AppColor.primaryColor1,
                  ),
                );
              }

              if (state is FavoriteError) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        color: AppColor.errorColor,
                        size: 40.sp,
                      ),
                      SizedBox(height: 12.h),
                      // Plain localized message only: state.message
                      // carries the raw exception (technical detail
                      // for logs, never for the user).
                      Text(
                        'favorites_load_error'.tr(),
                        style: TextStyle(
                          color: AppColor.onSurfaceVariant,
                          fontSize: 14.sp,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: 16.h),
                      ElevatedButton(
                        onPressed: () =>
                            context.read<FavoriteCubit>().loadFavorites(),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColor.primaryColor1,
                          foregroundColor: AppColor.onPrimary,
                        ),
                        child: Text('retry'.tr()),
                      ),
                    ],
                  ),
                );
              }

              if (state is FavoriteSuccess) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: 20.h),
                    _FavoritesHero(count: state.favorites.length),
                    SizedBox(height: 20.h),
                    if (state.favorites.isEmpty)
                      const Expanded(child: _EmptyFavorites())
                    else
                      Expanded(
                        child: ListView.separated(
                          padding: EdgeInsets.only(
                            bottom: GlassNavBar.clearance(context),
                          ),
                          itemCount: state.favorites.length,
                          separatorBuilder: (_, _) => SizedBox(height: 12.h),
                          itemBuilder: (context, index) {
                            final favorite = state.favorites[index];
                            return StaggeredAppear(
                              index: index,
                              child: MosqueListCard(
                                key: ValueKey(favorite.id),
                                name: favorite.name,
                                distanceLabel: favorite.distanceLabelFor(
                                  arabic: context.locale.languageCode == 'ar',
                                ),
                                subtitle: favorite.address.isEmpty
                                    ? null
                                    : favorite.address,
                                statusLabel: favorite.openingHours,
                                amenities: favorite.amenities,
                                imageUrl: favorite.imageUrl,
                                imageProvider: imageProviderFor?.call(favorite),
                                trailing: _RemoveFavoriteButton(
                                  onPressed: () => context
                                      .read<FavoriteCubit>()
                                      .toggleFavorite(favorite),
                                ),
                                onTap: () => Navigator.of(context).pushNamed(
                                  Routes.mosqueDetails,
                                  arguments: favorite.toMosqueModel(),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                );
              }

              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
  }
}

/// Theme-aware hero: navy/gold in dark, cream/gold in light
/// (never a navy block sitting on the light theme).
class _FavoritesHero extends StatelessWidget {
  const _FavoritesHero({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 16.h),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: AppColor.isDark
              ? [AppColor.surfaceContainerHigh, AppColor.surfaceContainer]
              : [AppColor.surfaceContainer, AppColor.surfaceContainerHigh],
        ),
        borderRadius: BorderRadius.circular(24.r),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 54.w,
            height: 54.w,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColor.primaryColor1.withValues(alpha: 0.16),
              border: Border.all(
                color: AppColor.primaryColor1.withValues(alpha: 0.45),
              ),
            ),
            child: Icon(
              Icons.favorite_rounded,
              color: AppColor.primaryColor1,
              size: 27.sp,
            ),
          ),
          SizedBox(width: 14.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'favorites'.tr(),
                  style: TextStyle(
                    color: AppColor.onSurface,
                    fontSize: 24.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 6.h),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.w,
                    vertical: 3.h,
                  ),
                  decoration: BoxDecoration(
                    color: AppColor.primaryColor1.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999.r),
                    border: Border.all(
                      color: AppColor.primaryColor1.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    '$count${'saved_mosques_count'.tr()}',
                    style: TextStyle(
                      color: AppColor.primaryColor1,
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RemoveFavoriteButton extends StatelessWidget {
  const _RemoveFavoriteButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColor.secondaryColor.withValues(alpha: 0.14),
        border: Border.all(
          color: AppColor.secondaryColor.withValues(alpha: 0.35),
        ),
      ),
      child: IconButton(
        splashRadius: 20,
        tooltip: 'remove_from_favorites'.tr(),
        splashColor: AppColor.secondaryColor.withValues(alpha: 0.10),
        highlightColor: AppColor.secondaryColor.withValues(alpha: 0.05),
        onPressed: onPressed,
        icon: Icon(
          Icons.favorite_rounded,
          color: AppColor.secondaryColor,
          size: 20.sp,
        ),
      ),
    );
  }
}

class _EmptyFavorites extends StatelessWidget {
  const _EmptyFavorites();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.only(bottom: GlassNavBar.clearance(context)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 96.w,
              height: 96.w,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColor.primaryColor1.withValues(alpha: 0.22),
                    AppColor.primaryColor1.withValues(alpha: 0.06),
                  ],
                ),
                border: Border.all(
                  color: AppColor.primaryColor1.withValues(alpha: 0.45),
                ),
              ),
              child: Icon(
                Icons.mosque_rounded,
                color: AppColor.primaryColor1,
                size: 46.sp,
              ),
            ),
            SizedBox(height: 18.h),
            Text(
              'no_saved_mosques'.tr(),
              style: TextStyle(
                color: AppColor.onSurface,
                fontSize: 17.sp,
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            SizedBox(height: 8.h),
            Text(
              'no_saved_mosques_hint'.tr(),
              style: TextStyle(
                color: AppColor.onSurfaceVariant,
                fontSize: 13.sp,
                height: 1.5,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
