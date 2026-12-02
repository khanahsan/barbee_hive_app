import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:barbee_hive_app/infrastructure/constants/app_colors.dart';
import 'package:barbee_hive_app/infrastructure/constants/app_images.dart';
import 'package:barbee_hive_app/presentation/bottom_nav/message/controller/chat_controller.dart';
import 'package:get/get.dart';
import 'package:my_responsive_ui/my_responsive_ui.dart';

class CustomBottomNavBar extends StatelessWidget {
  final int currentIndex;
  final Function(int) onTap;

  const CustomBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(30.r),
      child: Container(
        height: 90.h,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [AppColors.black, AppColors.boxBorder, AppColors.black],
            // Example gradient colors
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
        ),
        child: SafeArea(
          child: BottomNavigationBar(
            currentIndex: currentIndex,
            onTap: onTap,
            backgroundColor: Colors.transparent,
            type: BottomNavigationBarType.fixed,
            selectedItemColor: AppColors.colorFF8600,
            unselectedItemColor: Colors.white,
            showSelectedLabels: false,
            showUnselectedLabels: false,
            items: [
              BottomNavigationBarItem(
                icon: SvgPicture.asset(
                  AppAssets.beeIcon,
                  colorFilter: ColorFilter.mode(
                    currentIndex == 0 ? AppColors.colorFF8600 : Colors.white,
                    BlendMode.srcIn,
                  ),
                  height: 30.h,
                  width: 30.w,
                  fit: BoxFit.cover,
                ),
                label: "",
              ),
              BottomNavigationBarItem(
                icon: SvgPicture.asset(
                  AppAssets.findIcon,
                  colorFilter: ColorFilter.mode(
                    currentIndex == 1 ? AppColors.colorFF8600 : Colors.white,
                    BlendMode.srcIn,
                  ),
                  height: 25.h,
                  width: 25.w,
                  fit: BoxFit.cover,
                ),
                label: "",
              ),

              BottomNavigationBarItem(
                icon: SvgPicture.asset(
                  AppAssets.favIcon,
                  colorFilter: ColorFilter.mode(
                    currentIndex == 2 ? AppColors.colorFF8600 : Colors.white,
                    BlendMode.srcIn,
                  ),
                  height: 25.h,
                  width: 25.w,
                  fit: BoxFit.cover,
                ),
                label: "",
              ),

              BottomNavigationBarItem(
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    SvgPicture.asset(
                      AppAssets.chatIcon,
                      colorFilter: ColorFilter.mode(
                        currentIndex == 3
                            ? AppColors.colorFF8600
                            : Colors.white,
                        BlendMode.srcIn,
                      ),
                      height: 25.h,
                      width: 25.w,
                      fit: BoxFit.cover,
                    ),

                    /// UNREAD DOT
                    ///
                    /// Positioned stays outside the Obx because it has to be a
                    /// direct child of the Stack.
                    Positioned(
                      right: -3,
                      top: -3,
                      child: Obx(
                        () =>
                            Get.find<ChatController>().hasUnreadChats
                                ? Container(
                                  width: 8.r,
                                  height: 8.r,
                                  decoration: const BoxDecoration(
                                    color: Colors.red,
                                    shape: BoxShape.circle,
                                  ),
                                )
                                : const SizedBox.shrink(),
                      ),
                    ),
                  ],
                ),
                label: "",
              ),
              BottomNavigationBarItem(
                icon: SvgPicture.asset(
                  currentIndex == 4 ? AppAssets.premiumActiveIcon : AppAssets.premiumIcon,
                  // colorFilter: ColorFilter.mode(
                  //   currentIndex == 3 ? AppColors.primary : Colors.white,
                  //   BlendMode.srcIn,
                  // ),
                  height: 45.h,
                  width: 45.w,
                  fit: BoxFit.fill,
                ),
                label: "",
              ),
            ],
          ),
        ),
      ),
    );
  }
}
