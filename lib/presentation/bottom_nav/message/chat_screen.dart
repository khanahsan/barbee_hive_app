import 'dart:developer';

import 'package:barbee_hive_app/infrastructure/constants/app_colors.dart';
import 'package:barbee_hive_app/infrastructure/constants/app_images.dart';
import 'package:barbee_hive_app/infrastructure/helpers/ads_services.dart';
import 'package:barbee_hive_app/infrastructure/widgets/app_text_field.dart';
import 'package:barbee_hive_app/infrastructure/widgets/custom_appbar.dart';
import 'package:barbee_hive_app/infrastructure/widgets/custom_btn.dart';
import 'package:barbee_hive_app/infrastructure/widgets/custom_text.dart';
import 'package:barbee_hive_app/infrastructure/widgets/hexagon_clipper.dart';
import 'package:barbee_hive_app/presentation/bottom_nav/message/controller/chat_controller.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:intl/intl.dart';
import 'package:my_responsive_ui/my_responsive_ui.dart';

class ChatScreen extends StatelessWidget {
  // final String? chatId;
  final String otherUserId;
  final String chatType;

  ChatScreen({
    super.key,
    // this.chatId = '',
    required this.otherUserId,
    this.chatType = 'employer_employee',
  });

  final ChatController chatController = Get.find();
  final TextEditingController messageController = TextEditingController();

  String formatTimestamp(Timestamp timestamp) {
    final dateTime = timestamp.toDate();
    return "${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}";
  }

  String formatDateHeader(Timestamp timestamp) {
    return DateFormat('EEE, MMM d').format(timestamp.toDate());
  }

  bool _isSameDay(Timestamp? a, Timestamp? b) {
    if (a == null || b == null) return false;
    return DateUtils.isSameDay(a.toDate(), b.toDate());
  }

  /// Asks before deleting a message for both sides, then deletes it.
  ///
  /// Deleting for everyone cannot be undone and changes what the other person
  /// sees, so it is never done on the long press alone.
  Future<void> _confirmDeleteMessage({
    required BuildContext context,
    required ChatController chatController,
    required String chatId,
    required String messageId,
  }) async {
    final confirmed = await Get.dialog<bool>(
      Dialog(
        insetPadding: EdgeInsets.symmetric(horizontal: 30.w),
        backgroundColor: AppColors.textFieldBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(15.r),
          side: const BorderSide(color: AppColors.colorFF8600, width: 1.5),
        ),
        child: Stack(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(height: 10.h),
                CustomText(
                  title: 'Delete message?',
                  color: AppColors.colorFFFFFF,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
                SizedBox(height: 10.h),
                CustomText(
                  textAlign: TextAlign.center,
                  title:
                      'This message will be removed for you and for '
                      'the other person. This cannot be undone.',
                  color: AppColors.lightgrey,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
                SizedBox(height: 20.h),
                Row(
                  children: [
                    Expanded(
                      child: CustomBtn(
                        buttonHeight: 52.h,
                        btnTitle: 'Cancel',
                        btnBackgroundColor: AppColors.textFieldBackground,
                        borderColor: AppColors.colorFF8600,
                        borderWidth: 1.5,
                        fontWeight: FontWeight.w800,
                        btnTxtColor: AppColors.colorFFFFFF,
                        onPressed: () => Get.back<bool>(result: false),
                      ),
                    ),
                    SizedBox(width: 12.w),
                    Expanded(
                      child: CustomBtn(
                        buttonHeight: 52.h,
                        btnTitle: 'Confirm',
                        btnBackgroundColor: AppColors.colorFF8600,
                        fontWeight: FontWeight.w800,
                        btnTxtColor: AppColors.colorFFFFFF,
                        onPressed: () => Get.back<bool>(result: true),
                      ),
                    ),
                  ],
                ),
              ],
            ).paddingSymmetric(horizontal: 15.w, vertical: 25.h),

            // Close button (X)
            Positioned(
              right: 10.w,
              top: 10.h,
              child: GestureDetector(
                onTap: () => Get.back<bool>(result: false),
                child: const Icon(Icons.close, color: Colors.grey),
              ),
            ),
          ],
        ),
      ),
      barrierDismissible: true,
    );

    if (confirmed != true) return;

    final deleted = await chatController.deleteMessageForEveryone(
      chatId: chatId,
      messageId: messageId,
    );

    if (!deleted) {
      Get.snackbar(
        'Could not delete',
        'The message could not be deleted. Please try again.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: AppColors.color27272A,
        colorText: AppColors.colorFFFFFF,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<dynamic>>(
      // future: chatController.otherUserLiveData(otherUserId),
      future: Future.wait([
        chatController.currentUserLiveData(chatController.currentUserId.value),
        // CURRENT USER
        chatController.otherUserLiveData(otherUserId),
        // OTHER USER
      ]),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          // Same black and same spinner colour as the loaded screen. Left on
          // the theme defaults this was a white screen with a purple spinner,
          // shown for as long as the two user documents took to arrive.
          return Scaffold(
            backgroundColor: Colors.black,
            body: Center(
              child: CircularProgressIndicator(color: AppColors.color4C4C4C),
            ),
          );
        }

        final currentUser = snapshot.data![0] as Map<String, dynamic>;
        final currentUserRole = currentUser["role"] ?? 0;

        final otherUser = snapshot.data![1] as Map<String, dynamic>;
        final otherUserName = otherUser["name"] ?? "User";
        final otherUserImage = otherUser["profileImage"] ?? "";
        final otherUserRole = otherUser["role"] ?? 0;

        final chatId = chatController.generateChatId(
          chatController.currentUserId.value,
          otherUserId,
        );

        // Mark chat as read when opening
        chatController.markChatAsRead(chatId);

        log("CURRENT USER ROLE: $currentUserRole");
        log("OTHER USER ROLE: $otherUserRole");

        return StreamBuilder<DocumentSnapshot>(
          stream:
              FirebaseFirestore.instance
                  .collection("chats")
                  .doc(chatId)
                  .snapshots(),
          builder: (context, chatSnapshot) {
            if (!chatSnapshot.hasData) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }

            final chatData =
                chatSnapshot.data!.data() as Map<String, dynamic>? ?? {};
            final blockedBy = chatData["blockedBy"];
            final isBlocked = blockedBy != null;
            // Blocking silences the other person, not the employer who did
            // it, so which side is looking decides whether the field shows.
            final blockedByMe =
                isBlocked && blockedBy == chatController.currentUserId.value;
            final isChatDisabled = chatData["disableChat"] == true;

            log("IS BLOCKED VALUE: ${isBlocked}");
            log("IS CHAT DISABLED VALUE: ${isChatDisabled}");

            final amIEmployer = chatController.isEmployer.value;
            final canBlock = amIEmployer && otherUserRole != 2; // FIXED

            return Scaffold(
              backgroundColor: Colors.black,
              appBar: customAppbar(
                profileImagePath: otherUserImage,
                context: context,
                leadingTapFunction: () {
                  // Leave the screen without the keyboard trailing along.
                  FocusScope.of(context).unfocus();
                  Get.back();
                },
                title: otherUserName,
                showActions: canBlock,
                // FIXED
                leadingIconPath: AppAssets.backIcon,
                actions:
                    canBlock
                        ? [
                          Transform.scale(
                            scale: 0.7,
                            child: Theme(
                              data: Theme.of(
                                context,
                              ).copyWith(useMaterial3: false),
                              child: Switch(
                                inactiveTrackColor: AppColors.colorFFFFFF,
                                activeColor: AppColors.colorFFFFFF,
                                activeThumbColor: AppColors.colorFF8600,
                                activeTrackColor: AppColors.colorFFFFFF,
                                inactiveThumbColor: AppColors.colorFF8600,
                                value: isBlocked,
                                onChanged: (value) {
                                  if (value) {
                                    chatController.blockEmployee(chatId);
                                  } else {
                                    chatController.unblockEmployee(chatId);
                                  }
                                },
                              ),
                            ),
                          ),
                        ]
                        : null,
              ),

              // Tapping anywhere outside the message box closes the keyboard.
              // Children are hit-tested first, so buttons and the message list
              // still get their own taps.
              body: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => FocusScope.of(context).unfocus(),
                child: Column(
                  children: [
                    // Banner Ad at top
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 15.w,
                        vertical: 10.h,
                      ),
                      child: const ChatBannerAdWidget(),
                    ),
                    // messages
                    Expanded(
                      child: StreamBuilder<QuerySnapshot>(
                        stream:
                            FirebaseFirestore.instance
                                .collection("chats")
                                .doc(chatId)
                                .collection("messages")
                                .orderBy("timestamp", descending: true)
                                .snapshots(),
                        builder: (context, messageSnapshot) {
                          if (!messageSnapshot.hasData) {
                            return Center(
                              child: CircularProgressIndicator(
                                color: AppColors.color4C4C4C,
                              ),
                            );
                          }

                          final messages = messageSnapshot.data!.docs;

                          if (messages.isEmpty) {
                            return const Center(
                              child: Text(
                                "No messages yet",
                                style: TextStyle(color: Colors.white),
                              ),
                            );
                          }

                          return ListView.separated(
                            padding: EdgeInsets.only(top: 10, bottom: 15),
                            reverse: true,
                            separatorBuilder: (_, __) => SizedBox(height: 15.h),
                            itemCount: messages.length,
                            itemBuilder: (context, index) {
                              final msg =
                                  messages[index].data()
                                      as Map<String, dynamic>;
                              final isMe =
                                  msg["senderId"] ==
                                  chatController.currentUserId.value;
                              final isDeleted = msg["deleted"] == true;
                              final messageId = messages[index].id;
                              final Timestamp? currentTimestamp =
                                  msg["timestamp"];
                              final Timestamp? nextTimestamp =
                                  index + 1 < messages.length
                                      ? (messages[index + 1].data()
                                          as Map<String, dynamic>)["timestamp"]
                                      : null;
                              final showDateHeader =
                                  currentTimestamp != null &&
                                  (index == messages.length - 1 ||
                                      !_isSameDay(
                                        currentTimestamp,
                                        nextTimestamp,
                                      ));

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (showDateHeader)
                                    Center(
                                      child: CustomText(
                                        title: formatDateHeader(
                                          currentTimestamp,
                                        ),
                                        color: AppColors.colorEBEBF5,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  if (showDateHeader) SizedBox(height: 10.h),
                                  Row(
                                    mainAxisAlignment:
                                        isMe
                                            ? MainAxisAlignment.end
                                            : MainAxisAlignment.start,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      if (!isMe) ...[
                                        HexagonAvatar(
                                          imagePath: otherUserImage,
                                          width: 50.w,
                                          height: 60.h,
                                        ),
                                        SizedBox(width: 5.w),
                                      ],

                                      // Long-pressing your own message offers
                                      // to delete it for both sides. Someone
                                      // else's message, and one already
                                      // deleted, has nothing to offer.
                                      GestureDetector(
                                        onLongPress:
                                            isMe && !isDeleted
                                                ? () => _confirmDeleteMessage(
                                                  context: context,
                                                  chatController:
                                                      chatController,
                                                  chatId: chatId,
                                                  messageId: messageId,
                                                )
                                                : null,
                                        // This ensures the bubble takes only necessary width
                                        child: IntrinsicWidth(
                                        stepWidth: 0,
                                        child: ConstrainedBox(
                                          constraints: BoxConstraints(
                                            maxWidth:
                                                MediaQuery.of(
                                                  context,
                                                ).size.width *
                                                0.6, // max 70% width
                                          ),
                                          child: Container(
                                            padding: EdgeInsets.symmetric(
                                              horizontal: 12.w,
                                              vertical: 10.h,
                                            ),
                                            decoration: BoxDecoration(
                                              color:
                                                  isMe
                                                      ? AppColors.colorFF8600
                                                      : AppColors.color27272A,
                                              borderRadius:
                                                  BorderRadius.circular(10.r),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                if (!isMe)
                                                  CustomText(
                                                    title: otherUserName,
                                                    color:
                                                        AppColors.colorFF8600,
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12,
                                                  ),
                                                SizedBox(height: 3.h),
                                                CustomText(
                                                  title:
                                                      isDeleted
                                                          ? ChatController
                                                              .deletedMessagePlaceholder
                                                          : (msg["text"] ?? ""),
                                                  color:
                                                      isDeleted
                                                          ? Colors.white70
                                                          : Colors.white,
                                                  fontStyle:
                                                      isDeleted
                                                          ? FontStyle.italic
                                                          : FontStyle.normal,
                                                  fontSize: 15,
                                                  maxLines: null,
                                                  softWrap: true,
                                                ),
                                                SizedBox(height: 5.h),
                                                Align(
                                                  alignment:
                                                      Alignment.centerRight,
                                                  child: CustomText(
                                                    title:
                                                        msg["timestamp"] != null
                                                            ? formatTimestamp(
                                                              msg["timestamp"],
                                                            )
                                                            : "",
                                                    color: Colors.white70,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              );

                              /*        return Row(
                                mainAxisAlignment: isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  if (!isMe) ...[
                                    HexagonAvatar(
                                      imagePath: otherUserImage,
                                      width: 50.w,
                                      height: 60.h,
                                    ),
                                    SizedBox(width: 5.w),
                                  ],
                                  Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: isMe ? 10.w : 20.w, // Add more padding on left for "me"
                                      vertical: 10.h,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isMe ? AppColors.colorFF8600 : AppColors.color27272A,
                                      borderRadius: BorderRadius.circular(10.r),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (!isMe)
                                          CustomText(
                                            title: otherUserName,
                                            color: AppColors.colorFF8600,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12,
                                          ),
                                        // Align text to the left for "me" messages
                                        Align(
                                          alignment: isMe ? Alignment.centerLeft : Alignment.centerLeft, // Align to left for both cases
                                          child: CustomText(
                                            title: msg["text"] ?? "",
                                            color: Colors.white,
                                            fontSize: 15,
                                            softWrap: true,
                                          ),
                                        ),
                                        SizedBox(height: 5.h),

                                        // Align timestamp to the right for "me" messages
                                        Align(
                                          alignment: isMe ? Alignment.centerRight : Alignment.centerRight, // Align timestamp to the right
                                          child: CustomText(
                                            title: msg["timestamp"] != null
                                                ? formatTimestamp(msg["timestamp"])
                                                : "",
                                            color: Colors.white70,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              );*/
                            },
                          );
                        },
                      ),
                    ),

                    /// TELL THE EMPLOYER THEIR SIDE STILL WORKS
                    if (blockedByMe && !isChatDisabled)
                      CustomText(
                        textAlign: TextAlign.center,
                        title: "Messages from this user is blocked",
                        color: AppColors.expiredBannerColor,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ).paddingSymmetric(vertical: 8.h),

                    /// SHOW BLOCK / DISABLE CHAT STATUS
                    ///
                    /// Disabling a chat stops both sides. Blocking stops only
                    /// the other person: the employer who blocked keeps the
                    /// message field.
                    if (isChatDisabled || (isBlocked && !blockedByMe))
                      CustomText(
                        title:
                            isChatDisabled
                                ? "This chat has been disabled."
                                : "The messages have been blocked",
                        color: AppColors.expiredBannerColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ).paddingSymmetric(vertical: 25.h)
                    /// SHOW MESSAGE FIELD
                    else
                      SafeArea(
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 6.w,
                            vertical: 5.h,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10.r),
                            border: Border.all(color: AppColors.color545458),
                          ),
                          child: Stack(
                            children: [
                              AppTextField(
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 3.w,
                                  vertical: 6.h,
                                ),
                                fillColor: AppColors.color000000,
                                filled: true,
                                hintText: 'Type here...',
                                controller: messageController,
                                keyboardType: TextInputType.multiline,
                                textInputAction: TextInputAction.newline,
                                minLines: 1,
                                maxLines: 5,
                                focusedBorderColor: Colors.transparent,
                                enabledBorderColor: Colors.transparent,
                              ),

                              Positioned(
                                bottom: 1.h,
                                right: 1.w,
                                child: Obx(
                                  () => GestureDetector(
                                    behavior: HitTestBehavior.translucent,
                                    onTap: () {
                                      final limitReached = chatController
                                          .hasReachedMessageLimitForReceiver(
                                            otherUserId,
                                          );
                                      final limitMessage = chatController
                                          .getMessageLimitErrorForReceiver(
                                            otherUserId,
                                          );

                                      if (limitReached) {
                                        Get.snackbar(
                                          'Message Limit Reached',
                                          limitMessage ??
                                              'Message limit reached. Come back tomorrow or upgrade.',
                                          backgroundColor: Colors.red,
                                          colorText: Colors.white,
                                        );
                                        return;
                                      }

                                      final text =
                                          messageController.text.trim();
                                      if (text.isNotEmpty) {
                                        chatController.sendMessage(
                                          chatId,
                                          text,
                                          {
                                            "uid": otherUserId,
                                            "name": otherUser["name"] ?? "",
                                            "profileImage":
                                                otherUser["profileImage"] ?? "",
                                            "role": otherUser["role"] ?? "",
                                          },
                                          "${currentUserRole}_$otherUserRole",
                                        );
                                        messageController.clear();
                                      }
                                    },
                                    child: Container(
                                      width: 30.w,
                                      height: 30.h,
                                      decoration: BoxDecoration(
                                        color:
                                            chatController
                                                    .hasReachedMessageLimitForReceiver(
                                                      otherUserId,
                                                    )
                                                ? AppColors.color545458
                                                : AppColors.colorFF8600,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        Icons.arrow_forward,
                                        color: AppColors.colorFFFFFF,
                                        size: 22.sp,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ).paddingSymmetric(horizontal: 10.w, vertical: 10.h),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class ChatBannerAdWidget extends StatefulWidget {
  const ChatBannerAdWidget({super.key});

  @override
  State<ChatBannerAdWidget> createState() => _ChatBannerAdWidgetState();
}

class _ChatBannerAdWidgetState extends State<ChatBannerAdWidget> {
  BannerAd? _bannerAd;
  bool _isLoaded = false;

  @override
  void initState() {
    super.initState();
    AdsHelper().loadBannerAd(
      onAdLoaded: (ad) {
        if (!mounted) return;
        setState(() {
          _bannerAd = ad;
          _isLoaded = true;
        });
      },
      onAdFailed: () {
        if (!mounted) return;
        setState(() {
          _isLoaded = false;
        });
      },
    );
  }

  @override
  void dispose() {
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isLoaded || _bannerAd == null) {
      return const SizedBox.shrink();
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: _bannerAd!.size.width.toDouble(),
        height: _bannerAd!.size.height.toDouble(),
        child: AdWidget(ad: _bannerAd!),
      ),
    );
  }
}
