import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/routing/routes.dart';
import 'package:mosques_app/core/widgets/mosque_list_card.dart';
import 'package:mosques_app/features/bottom_nav/views/widgets/glass_nav_bar.dart';
import 'package:mosques_app/features/favorite/viewmodels/favorite_cubit.dart';
import 'package:mosques_app/features/favorite/viewmodels/favorite_states.dart';

class FavoriteScreen extends StatelessWidget {
  const FavoriteScreen({super.key});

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
                  child: Text(
                    state.message,
                    style: TextStyle(
                      color: AppColor.onSurfaceVariant,
                      fontSize: 14.sp,
                    ),
                    textAlign: TextAlign.center,
                  ),
                );
              }

              if (state is FavoriteSuccess) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(height: 20.h),
                    Text(
                      'favorites'.tr(),
                      style: TextStyle(
                        color: AppColor.onSurface,
                        fontSize: 24.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 6.h),
                    Text(
                      '${state.favorites.length}${'saved_mosques_count'.tr()}',
                      style: TextStyle(
                        color: AppColor.onSurfaceVariant,
                        fontSize: 13.sp,
                      ),
                    ),
                    SizedBox(height: 24.h),
                    if (state.favorites.isEmpty)
                      Expanded(
                        child: Center(
                          child: Text(
                            'no_saved_mosques'.tr(),
                            style: TextStyle(
                              color: AppColor.onSurfaceVariant,
                              fontSize: 16.sp,
                            ),
                          ),
                        ),
                      )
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
                            return MosqueListCard(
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
                              trailing: IconButton(
                                splashRadius: 20,
                                splashColor: AppColor.secondaryColor.withValues(
                                  alpha: 0.10,
                                ),
                                highlightColor: AppColor.secondaryColor
                                    .withValues(alpha: 0.05),
                                onPressed: () => context
                                    .read<FavoriteCubit>()
                                    .toggleFavorite(favorite),
                                icon: Icon(
                                  Icons.favorite_rounded,
                                  color: AppColor.secondaryColor,
                                  size: 20.sp,
                                ),
                              ),
                              onTap: () => Navigator.of(context).pushNamed(
                                Routes.mosqueDetails,
                                arguments: favorite.toMosqueModel(),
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
