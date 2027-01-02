// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/widgets/tablet_width.dart';
import 'package:mosques_app/core/cubit/location_permission_cubit.dart';
import 'package:mosques_app/core/cubit/location_permission_state.dart';
import 'package:mosques_app/features/bottom_nav/viewmodels/bottom_nav_cubit.dart';
import 'package:mosques_app/features/bottom_nav/viewmodels/bottom_nav_states.dart';
import 'package:mosques_app/features/bottom_nav/views/widgets/glass_nav_bar.dart';
import 'package:mosques_app/features/favorite/viewmodels/favorite_cubit.dart';
import 'package:mosques_app/features/favorite/views/favorite_screen.dart';
import 'package:mosques_app/features/home/model/home_repo.dart';
import 'package:mosques_app/features/home/view/cubit/home_cubit.dart';
import 'package:mosques_app/features/home/view/home_screen.dart';
import 'package:mosques_app/features/more/views/more_screen.dart';
import 'package:mosques_app/features/worship_hub/worship_hub_screen.dart';
import 'package:mosques_app/features/mosque_search/viewmodels/mosque_search_cubit.dart';
import 'package:mosques_app/features/mosque_search/views/mosque_search_screen.dart';

class BottomNavScreen extends StatelessWidget {
  const BottomNavScreen({super.key});

  static const List<Widget> _screens = [
    HomeScreen(),
    MosqueSearchScreen(),
    WorshipHubScreen(),
    FavoriteScreen(),
    MoreScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (ctx) => HomeCubit(
            repository: HomeRepository(),
            locationPermissionCubit: ctx.read<LocationPermissionCubit>(),
          )..loadPrayerTimes(),
        ),
        BlocProvider(create: (_) => BottomNavCubit()),
        BlocProvider(create: (_) => MosqueSearchCubit()),
        BlocProvider(create: (_) => FavoriteCubit()..loadFavorites()),
      ],
      child: BlocListener<BottomNavCubit, BottomNavState>(
        listener: (context, state) {
          if (state is BottomNavChanged) {
            if (state.index == 1) {
              final permCubit = context.read<LocationPermissionCubit>();
              // Re-ask on every entry while not granted (allow-once
              // grants lapse), but only track when actually granted.
              permCubit.ensurePermissionForAppOpen().then((permission) {
                if (!context.mounted) return;
                // Tab race: user may have left the mosques tab while the
                // permission dialog was up — never start GPS off-tab.
                if (context.read<BottomNavCubit>().currentIndex != 1) {
                  context.read<MosqueSearchCubit>().stopTracking();
                  return;
                }
                if (permission is LocationPermissionGranted) {
                  context.read<MosqueSearchCubit>().startTracking();
                } else {
                  context.read<MosqueSearchCubit>().stopTracking();
                }
              });
            } else {
              // Stop GPS stream while on any other tab — battery saving.
              context.read<MosqueSearchCubit>().stopTracking();
            }
          }
        },
        child: BlocBuilder<BottomNavCubit, BottomNavState>(
          builder: (context, state) {
            final cubit = context.read<BottomNavCubit>();
            return PopScope(
              canPop: cubit.currentIndex == 0,
              onPopInvoked: (didPop) {
                if (!didPop && cubit.currentIndex != 0) {
                  cubit.changeTab(0);
                }
              },
              child: Scaffold(
                backgroundColor: AppColor.surfaceDim,
                extendBody: true,
                floatingActionButtonLocation:
                    FloatingActionButtonLocation.endFloat,
                // Tablet/landscape: cap + center the tab content
                // instead of stretching it edge to edge.
                body: TabletWidth(
                  child: IndexedStack(
                    index: cubit.currentIndex,
                    children: _screens,
                  ),
                ),
                bottomNavigationBar: GlassNavBar(
                  currentIndex: cubit.currentIndex,
                  onTap: cubit.changeTab,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
