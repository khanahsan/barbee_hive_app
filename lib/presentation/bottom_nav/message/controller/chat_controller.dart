import 'dart:developer';

import 'package:barbee_hive_app/data/api/chat/chat_notify_api.dart';
import 'package:barbee_hive_app/data/model/user_profile_response.dart'
    as profile_model;
import 'package:barbee_hive_app/infrastructure/constants/shared_pref_keys.dart';
import 'package:barbee_hive_app/infrastructure/helpers/shared_preference_helper.dart';
import 'package:barbee_hive_app/infrastructure/services/current_user_subscription_controller.dart';
import 'package:barbee_hive_app/infrastructure/services/subscription_feature_guard.dart';
import 'package:barbee_hive_app/infrastructure/utils/utilities.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';

class ChatController extends GetxController {
  static const String _messageUsageCollection = 'message_usage';
  final CurrentUserSubscriptionController currentUserSubscriptionController =
      Get.find<CurrentUserSubscriptionController>();

  var isEmployer = false.obs;
  var currentUserId = "".obs;
  var currentUserName = "".obs;
  var currentUserImage = "".obs;
  var currentUserRole = "".obs;
  var currentUserRoleId = 0.obs;
  var chats = <QueryDocumentSnapshot>[].obs;
  var isLoading = true.obs;
  RxString userProfileImage = ''.obs;
  final RxInt sentMessageCount = 0.obs;
  final RxList<String> dailyUniqueRecipients = <String>[].obs;
  final RxMap<String, int> dailyMessageCounts = <String, int>{}.obs;

  bool _parseReceiveMessages(dynamic value) {
    if (value is bool) return value;
    if (value is int) return value == 1;
    if (value is String) {
      final normalized = value.trim().toLowerCase();
      return normalized == 'true' || normalized == '1';
    }
    return true;
  }

  @override
  void onInit() {
    super.onInit();
    loadCurrentUser();
    loadUserData();
  }

  Future<void> loadUserData() async {
    userProfileImage.value =
        SharedPreferenceHelper.getString(SharedPrefKeys.userProfileImage) ?? '';
  }

  /// Load current user details from Firebase + SharedPrefs
  Future<void> loadCurrentUser() async {
    try {
      isLoading.value = true;
      final role = SharedPreferenceHelper.getInt(SharedPrefKeys.userRole);
      final userId = SharedPreferenceHelper.getInt(SharedPrefKeys.userId) ?? 0;
      final uid = FirebaseAuth.instance.currentUser?.uid ?? "";
      currentUserId.value = uid;
      isEmployer.value = role == 2;
      currentUserRoleId.value = role ?? 0;

      print("UIDIDID : $uid");

      if (uid.isNotEmpty) {
        final userDoc =
            await FirebaseFirestore.instance.collection('users').doc(uid).get();
        if (userDoc.exists) {
          currentUserName.value = userDoc['name'] ?? '';
          currentUserImage.value = userDoc['profileImage'] ?? '';
          currentUserRole.value = userDoc['role'] ?? '';
        }
        print("✅ Current User ID: ${currentUserId.value}");
        print("✅ Role: ${isEmployer.value ? 'Employer' : 'Employee'}");
        print("✅ Name: ${currentUserName.value}");
        print("✅ Image: ${currentUserImage.value}");

        // ✅ Start listening to chats after user is loaded
        listenToChats();
      }

      if (userId != 0) {
        await currentUserSubscriptionController.refresh();
      }

      if (uid.isNotEmpty) {
        await refreshSentMessageCount();
      }
    } finally {
      isLoading.value = false;
    }
  }

  profile_model.Subscription? get currentSubscription =>
      currentUserSubscriptionController.currentSubscription;

  SubscriptionFeatureGuard get featureGuard => SubscriptionFeatureGuard(
    subscription: currentSubscription,
    userRole: currentUserRoleId.value,
  );

  Future<void> refreshSentMessageCount() async {
    await _syncMessageQuotaState();
  }

  bool get hasReachedFreePlanMessageLimit =>
      !featureGuard.canSendLimitedMessage(
        sentMessageCount: sentMessageCount.value,
      );

  DocumentReference<Map<String, dynamic>> get _messageUsageRef =>
      FirebaseFirestore.instance
          .collection(_messageUsageCollection)
          .doc(currentUserId.value);

  DocumentReference<Map<String, dynamic>> get _dailyMessageUsageRef =>
      _messageUsageRef.collection('daily').doc(_todayKey);

  String get _todayKey {
    final now = DateTime.now();
    final month = now.month.toString().padLeft(2, '0');
    final day = now.day.toString().padLeft(2, '0');
    return '${now.year}-$month-$day';
  }

  Future<void> _refreshSubscriptionAndQuota() async {
    final userId = SharedPreferenceHelper.getInt(SharedPrefKeys.userId) ?? 0;

    if (userId != 0) {
      await currentUserSubscriptionController.refresh();
    }

    await _syncMessageQuotaState();
  }

  Future<void> _syncMessageQuotaState() async {
    if (currentUserId.value.isEmpty) return;

    if (!featureGuard.hasLimitedMessaging) {
      sentMessageCount.value = 0;
      dailyUniqueRecipients.clear();
      dailyMessageCounts.clear();
      return;
    }

    try {
      final quotaKey = featureGuard.messageQuotaKey;
      final doc = await _dailyMessageUsageRef.get();
      final data = doc.data();

      if (data == null || data['quotaKey'] != quotaKey) {
        await _dailyMessageUsageRef.set({
          'quotaKey': quotaKey,
          'date': _todayKey,
          'messagesUsed': 0,
          'uniqueRecipients': <String>[],
          'messageCounts': <String, int>{},
          'planName': currentSubscription?.planName ?? '',
          'planId': currentSubscription?.planId ?? 0,
          'subscriptionId': currentSubscription?.id ?? 0,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        sentMessageCount.value = 0;
        dailyUniqueRecipients.clear();
        dailyMessageCounts.clear();
        return;
      }

      sentMessageCount.value = (data['messagesUsed'] as num?)?.toInt() ?? 0;
      dailyUniqueRecipients.assignAll(
        (data['uniqueRecipients'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(),
      );
      dailyMessageCounts.assignAll(
        Map<String, dynamic>.from(
          data['messageCounts'] ?? const {},
        ).map((key, value) => MapEntry(key, (value as num).toInt())),
      );
    } catch (e) {
      log('Failed to sync message quota: $e');
    }
  }

  String? getMessageLimitErrorForReceiver(String receiverId) {
    // Read the observables before any early return. The send button calls this
    // from inside an Obx, and Obx throws (rendering a red error box over the
    // message field, which then swallows its taps) when a build reads nothing
    // reactive. Returning early on a paid plan used to do exactly that.
    final currentCount = dailyMessageCounts[receiverId] ?? 0;
    final isNewRecipient = !dailyUniqueRecipients.contains(receiverId);

    if (!featureGuard.hasLimitedMessaging) return null;

    if (isNewRecipient &&
        dailyUniqueRecipients.length >=
            SubscriptionFeatureGuard.limitedEmployerDailyRecipientLimit) {
      return 'You can only message ${SubscriptionFeatureGuard.limitedEmployerDailyRecipientLimit} users per day. Come back tomorrow or upgrade.';
    }

    if (currentCount >=
        SubscriptionFeatureGuard.limitedEmployerDailyMessagesPerRecipient) {
      return 'You can send only ${SubscriptionFeatureGuard.limitedEmployerDailyMessagesPerRecipient} messages per user per day. Come back tomorrow or upgrade.';
    }

    return null;
  }

  bool hasReachedMessageLimitForReceiver(String receiverId) =>
      getMessageLimitErrorForReceiver(receiverId) != null;

  Future<void> _incrementMessageQuotaUsage(String receiverId) async {
    if (currentUserId.value.isEmpty ||
        !featureGuard.hasLimitedMessaging) {
      return;
    }

    final quotaKey = featureGuard.messageQuotaKey;

    try {
      final updatedUsage = await FirebaseFirestore.instance.runTransaction<
        Map<String, dynamic>
      >((transaction) async {
        final snapshot = await transaction.get(_dailyMessageUsageRef);
        final data = snapshot.data();
        final storedQuotaKey = data?['quotaKey'] as String?;
        final currentCount = (data?['messagesUsed'] as num?)?.toInt() ?? 0;
        final uniqueRecipients =
            storedQuotaKey == quotaKey
                ? (data?['uniqueRecipients'] as List<dynamic>? ?? const [])
                    .map((e) => e.toString())
                    .toList()
                : <String>[];
        final messageCounts =
            storedQuotaKey == quotaKey
                ? Map<String, dynamic>.from(data?['messageCounts'] ?? const {})
                : <String, dynamic>{};

        if (!uniqueRecipients.contains(receiverId)) {
          uniqueRecipients.add(receiverId);
        }

        final receiverCount = (messageCounts[receiverId] as num?)?.toInt() ?? 0;
        messageCounts[receiverId] = receiverCount + 1;
        final nextCount = currentCount + 1;

        transaction.set(_dailyMessageUsageRef, {
          'quotaKey': quotaKey,
          'date': _todayKey,
          'messagesUsed': nextCount,
          'uniqueRecipients': uniqueRecipients,
          'messageCounts': messageCounts,
          'planName': currentSubscription?.planName ?? '',
          'planId': currentSubscription?.planId ?? 0,
          'subscriptionId': currentSubscription?.id ?? 0,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        return {
          'messagesUsed': nextCount,
          'uniqueRecipients': uniqueRecipients,
          'messageCounts': messageCounts,
        };
      });

      sentMessageCount.value = (updatedUsage['messagesUsed'] as int?) ?? 0;
      dailyUniqueRecipients.assignAll(
        (updatedUsage['uniqueRecipients'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(),
      );
      dailyMessageCounts.assignAll(
        Map<String, dynamic>.from(
          updatedUsage['messageCounts'] ?? const {},
        ).map((key, value) => MapEntry(key, (value as num).toInt())),
      );
    } catch (e) {
      log('Failed to increment message quota: $e');
    }
  }

  void listenToChats() {
    final uid = currentUserId.value;
    if (uid.isEmpty) return;

    FirebaseFirestore.instance
        .collection('chats')
        .where('userIds', arrayContains: uid)
        .orderBy('updatedAt', descending: true)
        .snapshots()
        .listen((snapshot) {
          chats.value = snapshot.docs;

          print("📩 LISTEN TO CHATS: Total Chats = ${snapshot.docs.length}");

          for (var doc in snapshot.docs) {
            print("🟦 Chat ID: ${doc.id}");
            print("👥 Participants: ${doc['participants']}");
            print("💬 Last Message: ${doc['lastMessage']}");
            print("⏰ Updated At: ${doc['updatedAt']}");
            print("──────────────────────────");
          }
        });
  }

  /// True when [chat] holds a message this user has not read.
  ///
  /// The conversation list and the bottom nav both ask this, so the rule
  /// lives here rather than being spelled out twice and drifting apart.
  bool isChatUnread(Map<String, dynamic> chat) {
    final lastMessage = chat['lastMessage']?.toString() ?? '';
    if (lastMessage.isEmpty) return false;

    // Your own message is not unread for you.
    if (chat['lastMessageSenderId']?.toString() == currentUserId.value) {
      return false;
    }

    final readBy = (chat['readBy'] as List?) ?? const [];
    return !readBy.contains(currentUserId.value);
  }

  /// True when any chat has something unread, for the bottom nav's dot.
  bool get hasUnreadChats {
    // Read the whole list up front so an Obx around this registers it even
    // when there are no chats: an Obx whose build reads nothing reactive
    // throws, and renders a red error box where the widget should be.
    final docs = chats.toList();

    return docs.any((doc) {
      final data = doc.data();
      return data is Map<String, dynamic> && isChatUnread(data);
    });
  }

  /// Helper: generate consistent chat ID for any user pair
  // String generateChatId(String uid1, String uid2, String chatType) {
  //   if (chatType == 'employer_employee') {
  //     // keep order as employer-employee
  //     return "$uid1-$uid2";
  //   } else {
  //     // sort alphabetically for same-role chats
  //     final ids = [uid1, uid2]..sort();
  //     return ids.join('-');
  //   }
  // }

  String generateChatId(String uid1, String uid2) {
    final ids = [uid1, uid2]..sort();
    return ids.join('-');
  }

  /// Stream all chats for this user
  Stream<QuerySnapshot>? getChatsStream() {
    final uid = currentUserId.value;
    if (uid.isEmpty) return null;

    // ✅ Only fetch chats where the current user is one of the participants
    return FirebaseFirestore.instance
        .collection('chats')
        .where('participants.$uid', isNotEqualTo: null)
        .orderBy('updatedAt', descending: true)
        .snapshots();
  }

  /// Stream of messages for a chat
  Stream<QuerySnapshot> getMessagesStream(String chatId) {
    return FirebaseFirestore.instance
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .orderBy('timestamp', descending: true)
        .snapshots();
  }

  /// Chat document stream (metadata)
  Stream<DocumentSnapshot> getChatStream(String chatId) {
    return FirebaseFirestore.instance
        .collection('chats')
        .doc(chatId)
        .snapshots();
  }

  /// Start a chat (only creates if it doesn't exist)
  Future<String> startChat(
    Map<String, dynamic> otherUser, {
    String chatType = 'employer_employee',
  }) async {
    await loadCurrentUser(); // ensure data is up-to-date

    final String myUid = currentUserId.value.trim();
    final String otherUid = (otherUser['uid'] ?? '').toString().trim();

    // 🔒 Validate before proceeding
    if (myUid.isEmpty || otherUid.isEmpty) {
      print(
        "❌ Chat creation failed: Empty UID(s). myUid='$myUid', otherUid='$otherUid'",
      );
      return '';
    }

    final generatedChatId = generateChatId(myUid, otherUid);

    final canReceiveMessages = await otherUserCanReceiveMessages(otherUid);
    if (!canReceiveMessages) {
      Utilities.showSnackBar(
        title: "Messaging Disabled",
        message: "This user is not accepting messages right now.",
        isSuccess: false,
      );
      return '';
    }

    log("GENERATE CHAT ID: $generatedChatId");
    final chatRef = FirebaseFirestore.instance
        .collection('chats')
        .doc(generatedChatId);
    final chatDoc = await chatRef.get();

    if (!chatDoc.exists) {
      final participants = {
        myUid: {
          'name':
              currentUserName.value.isNotEmpty
                  ? currentUserName.value
                  : 'Unknown',
          'image':
              currentUserImage.value.isNotEmpty ? currentUserImage.value : '',
        },
        otherUid: {
          'name': otherUser['name'] ?? 'Unknown',
          'image': otherUser['profileImage'] ?? '',
        },
      };

      print("🟢 Creating chat for $myUid <-> $otherUid");

      await chatRef.set({
        'chatId': generatedChatId,
        'participants': participants,
        'userIds': [myUid, otherUid],
        'lastMessage': '',
        'blockedBy': null,
        'disableChat': false,
        'updatedAt': FieldValue.serverTimestamp(),
        'chatType': chatType,
      });
    }

    return generatedChatId;
  }

  Future<Map<String, dynamic>> otherUserLiveData(String uid) async {
    final doc =
        await FirebaseFirestore.instance.collection('users').doc(uid).get();

    if (!doc.exists) {
      return {
        'name': 'User',
        'profileImage': '',
        'role': 0,
        'receiveMessages': true,
      };
    }

    return {
      'name': doc['name'] ?? 'User',
      'profileImage': doc['profileImage'] ?? '',
      'role': doc['role'] ?? 0,
      'receiveMessages': _parseReceiveMessages(
        doc.data()?['receiveMessages'] ?? doc.data()?['receive_messages'],
      ),
    };
  }

  Future<Map<String, dynamic>> currentUserLiveData(String userId) async {
    final doc =
        await FirebaseFirestore.instance.collection("users").doc(userId).get();
    return doc.data() ?? {};
  }

  Future<bool> otherUserCanReceiveMessages(String uid) async {
    final doc =
        await FirebaseFirestore.instance.collection('users').doc(uid).get();
    if (!doc.exists) return true;

    final data = doc.data() ?? {};
    return _parseReceiveMessages(
      data['receiveMessages'] ?? data['receive_messages'],
    );
  }

  // Future<String> startChat(
  //   Map<String, dynamic> otherUser, {
  //   String chatType = 'employer_employee',
  // }) async {
  //   if (currentUserName.value.isEmpty || currentUserImage.value.isEmpty) {
  //     await loadCurrentUser();
  //   }
  //
  //   final generatedChatId = generateChatId(
  //     currentUserId.value,
  //     otherUser['uid'],
  //     chatType,
  //   );
  //
  //   final chatRef = FirebaseFirestore.instance
  //       .collection('chats')
  //       .doc(generatedChatId);
  //   final chatDoc = await chatRef.get();
  //
  //   if (!chatDoc.exists) {
  //     final participants = {
  //       currentUserId.value: {
  //         'name': currentUserName.value,
  //         'image': currentUserImage.value,
  //       },
  //       otherUser['uid']: {
  //         'name': otherUser['name'],
  //         'image': otherUser['profileImage'] ?? '',
  //       },
  //     };
  //
  //     await chatRef.set({
  //       'chatId': generatedChatId,
  //       'participants': participants,
  //       'userIds': [currentUserId.value, otherUser['uid']],
  //       'lastMessage': '',
  //       'blockedBy': null,
  //       'updatedAt': FieldValue.serverTimestamp(),
  //       'chatType': chatType,
  //     });
  //   }
  //
  //   return generatedChatId;
  // }

  /// NEW CODE
  // Future<void> sendMessage(
  //     String chatId,
  //     String text,
  //     Map<String, dynamic>? otherUserData,
  //     String chatType,
  //     ) async {
  //   if (text.trim().isEmpty) return;
  //
  //   final uid = currentUserId.value;
  //   final today = DateTime.now();
  //   final todayStr = "${today.year}-${today.month}-${today.day}";
  //
  //   final limitDocRef = FirebaseFirestore.instance
  //       .collection('message_limits')
  //       .doc(uid)
  //       .collection('stats')
  //       .doc(todayStr);
  //
  //   final limitDoc = await limitDocRef.get();
  //
  //   List<dynamic> uniqueRecipients = [];
  //   Map<String, dynamic> messageCounts = {};
  //
  //   if (limitDoc.exists) {
  //     uniqueRecipients = limitDoc['uniqueRecipients'] ?? [];
  //     messageCounts = Map<String, dynamic>.from(
  //       limitDoc['messageCounts'] ?? {},
  //     );
  //   }
  //
  //   final receiverId =
  //       otherUserData?['uid'] ??
  //           chatId.split('-').firstWhere((id) => id != uid);
  //
  //   // ❌ ALL LIMIT LOGIC REMOVED
  //   // (No unique recipient check, no per-user message count limit)
  //
  //   // Proceed with sending message
  //   final chatRef = FirebaseFirestore.instance.collection('chats').doc(chatId);
  //   final chatDoc = await chatRef.get();
  //
  //   if (!chatDoc.exists && otherUserData != null) {
  //     await startChat(otherUserData, chatType: chatType);
  //   }
  //
  //   await chatRef.collection('messages').add({
  //     'senderId': uid,
  //     'text': text,
  //     'timestamp': FieldValue.serverTimestamp(),
  //   });
  //
  //   await chatRef.update({
  //     'lastMessage': text,
  //     'updatedAt': FieldValue.serverTimestamp(),
  //   });
  //
  //   // Still tracking counts but NOT applying limits
  //   bool newRecipient = !uniqueRecipients.contains(receiverId);
  //   int currentCount = messageCounts[receiverId]?.toInt() ?? 0;
  //
  //   if (newRecipient) uniqueRecipients.add(receiverId);
  //   messageCounts[receiverId] = currentCount + 1;
  //
  //   await limitDocRef.set({
  //     'date': todayStr,
  //     'uniqueRecipients': uniqueRecipients,
  //     'messageCounts': messageCounts,
  //   }, SetOptions(merge: true));
  // }

  /// Send a message (create chat if missing) (LIMIT ONE)
  // Future<void> sendMessage(
  //   String chatId,
  //   String text,
  //   Map<String, dynamic>? otherUserData,
  //   String chatType,
  // ) async {
  //   if (text.trim().isEmpty) return;
  //
  //   final uid = currentUserId.value;
  //   final today = DateTime.now();
  //   final todayStr = "${today.year}-${today.month}-${today.day}";
  //
  //   final limitDocRef = FirebaseFirestore.instance
  //       .collection('message_limits')
  //       .doc(uid)
  //       .collection('stats')
  //       .doc(todayStr);
  //
  //   final limitDoc = await limitDocRef.get();
  //
  //   List<dynamic> uniqueRecipients = [];
  //   Map<String, dynamic> messageCounts = {};
  //
  //   if (limitDoc.exists) {
  //     uniqueRecipients = limitDoc['uniqueRecipients'] ?? [];
  //     messageCounts = Map<String, dynamic>.from(
  //       limitDoc['messageCounts'] ?? {},
  //     );
  //   }
  //
  //   final receiverId =
  //       otherUserData?['uid'] ??
  //       chatId.split('-').firstWhere((id) => id != uid);
  //
  //   // 🧮 Track messages per recipient
  //   int currentCount = messageCounts[receiverId]?.toInt() ?? 0;
  //   bool newRecipient = !uniqueRecipients.contains(receiverId);
  //
  //   // 🧱 Apply limits only if the user is an Employer (role == 2)
  //   if (uniqueRecipients.length >= 20 && newRecipient) {
  //     Utilities.showSnackBar(
  //       title: "Limit Reached",
  //       message:
  //           "You can only message 20 users per day. Come back tomorrow or upgrade.",
  //       isSuccess: false,
  //     );
  //     return;
  //   }
  //
  //   if (currentCount >= 3) {
  //     Utilities.showSnackBar(
  //       title: "Daily Message Limit",
  //       message: "You can send only 3 messages per user per day.",
  //       isSuccess: false,
  //     );
  //     return;
  //   }
  //   // if (isEmployer.value) {
  //   //   if (uniqueRecipients.length >= 2 && newRecipient) {
  //   //     Utilities.showSnackBar(
  //   //       title: "Limit Reached",
  //   //       message:
  //   //           "You can only message 20 users per day. Come back tomorrow or upgrade.",
  //   //       isSuccess: false,
  //   //     );
  //   //     return;
  //   //   }
  //   //
  //   //   if (currentCount >= 3) {
  //   //     Utilities.showSnackBar(
  //   //       title: "Daily Message Limit",
  //   //       message: "You can send only 3 messages per user per day.",
  //   //       isSuccess: false,
  //   //     );
  //   //     return;
  //   //   }
  //   // }
  //
  //   // ✅ Proceed with sending message
  //   final chatRef = FirebaseFirestore.instance.collection('chats').doc(chatId);
  //   final chatDoc = await chatRef.get();
  //
  //   if (!chatDoc.exists && otherUserData != null) {
  //     await startChat(otherUserData, chatType: chatType);
  //   }
  //
  //   await chatRef.collection('messages').add({
  //     'senderId': uid,
  //     'text': text,
  //     'timestamp': FieldValue.serverTimestamp(),
  //   });
  //
  //   await chatRef.update({
  //     'lastMessage': text,
  //     'updatedAt': FieldValue.serverTimestamp(),
  //   });
  //
  //   // ✅ Update message usage
  //   if (newRecipient) uniqueRecipients.add(receiverId);
  //   messageCounts[receiverId] = currentCount + 1;
  //
  //   await limitDocRef.set({
  //     'date': todayStr,
  //     'uniqueRecipients': uniqueRecipients,
  //     'messageCounts': messageCounts,
  //   }, SetOptions(merge: true));
  // }

  Future<void> sendMessage(
    String chatId,
    String text,
    Map<String, dynamic>? otherUserData,
    String chatType,
  ) async {
    if (text.trim().isEmpty) return;

    await _refreshSubscriptionAndQuota();

    if (!currentUserSubscriptionController.hasLoaded.value) {
      Utilities.showSnackBar(
        title: "Please wait",
        message: "Checking subscription access.",
        isSuccess: false,
      );
      return;
    }

    log("CHAT TYPE: $chatType");
    log('planName: ${currentSubscription?.planName}');
    log('isFreePlan: ${featureGuard.isFreePlan}');
    log('isEmployer: ${featureGuard.isEmployer}');
    final receiverId =
        otherUserData?['uid']?.toString() ??
        chatId.split('-').firstWhere((id) => id != currentUserId.value);

    final canReceiveMessages = await otherUserCanReceiveMessages(receiverId);
    if (!canReceiveMessages) {
      Utilities.showSnackBar(
        title: "Messaging Disabled",
        message: "This user is not accepting messages right now.",
        isSuccess: false,
      );
      return;
    }

    final limitError = getMessageLimitErrorForReceiver(receiverId);
    if (limitError != null) {
      Utilities.showSnackBar(
        title: "Message Limit Reached",
        message: limitError,
        isSuccess: false,
      );
      return;
    }

    final chatRef = FirebaseFirestore.instance.collection('chats').doc(chatId);
    final chatDoc = await chatRef.get();

    if (chatDoc.exists) {
      final chatData = chatDoc.data() ?? {};
      if (chatData['disableChat'] == true) {
        Utilities.showSnackBar(
          title: "Messaging Disabled",
          message: "This user is not accepting messages right now.",
          isSuccess: false,
        );
        return;
      }

      // Blocking silences the other person, not the employer who blocked.
      // The screen already hides the field from them, but the rule belongs
      // here as well so it does not depend on the screen being right.
      final blockedBy = chatData['blockedBy'];
      if (blockedBy != null && blockedBy != currentUserId.value) {
        Utilities.showSnackBar(
          title: "Messaging Disabled",
          message: "The employer has turned off messages for this chat.",
          isSuccess: false,
        );
        return;
      }
    }

    // ✅ Only create chat if it doesn't exist
    if (!chatDoc.exists && otherUserData != null) {
      final createdChatId = await startChat(otherUserData, chatType: chatType);
      if (createdChatId.isEmpty) {
        return;
      }
    }
    if (!chatDoc.exists && otherUserData == null) {
      log(
        "sendMessage skipped: chat not found and otherUserData missing ($chatId)",
      );
      return;
    }

    // 🟢 Add message
    final messageRef = await chatRef.collection('messages').add({
      'senderId': currentUserId.value,
      'text': text,
      'timestamp': FieldValue.serverTimestamp(),
    });

    // 🟢 Update chat metadata + mark unread for the other user
    await chatRef.update({
      'lastMessage': text,
      'lastMessageSenderId': currentUserId.value,
      'readBy': [currentUserId.value],
      'updatedAt': FieldValue.serverTimestamp(),
    });

    await _incrementMessageQuotaUsage(receiverId);

    // The message is already in Firebase; this only asks the backend to push a
    // notification. It swallows its own errors so a failed push never looks
    // like a failed message.
    await ChatNotifyApi.notify(
      receiverUid: receiverId,
      message: text,
      chatId: chatId,
      messageId: messageRef.id,
    );
  }

  /// Mark chat as read by current user
  Future<void> markChatAsRead(String chatId) async {
    final uid = currentUserId.value;
    if (uid.isEmpty) return;

    final chatRef = FirebaseFirestore.instance.collection('chats').doc(chatId);
    final chatDoc = await chatRef.get();
    if (!chatDoc.exists) {
      log("markChatAsRead skipped: chat not found ($chatId)");
      return;
    }

    await chatRef.update({
      'readBy': FieldValue.arrayUnion([uid]),
    });
  }

  /// Block employee (only if employer)
  Future<void> blockEmployee(String chatId) async {
    if (!isEmployer.value) return;
    await FirebaseFirestore.instance.collection('chats').doc(chatId).update({
      'blockedBy': currentUserId.value,
    });
  }

  /// Unblock employee (only if employer)
  Future<void> unblockEmployee(String chatId) async {
    if (!isEmployer.value) return;
    await FirebaseFirestore.instance.collection('chats').doc(chatId).update({
      'blockedBy': null,
    });
  }

  /// Text shown in place of a message that was deleted for everyone.
  static const String deletedMessagePlaceholder = 'This message was deleted';

  /// Deletes [messageId] for both sides of [chatId].
  ///
  /// Only the sender may do this, and it cannot be undone. The message
  /// document is kept but its text is cleared, so the content is really gone
  /// from the database rather than merely hidden by the app; what is left is a
  /// marker both devices render as "This message was deleted". Keeping the
  /// document also keeps the surrounding messages in order and their date
  /// headers intact.
  ///
  /// Returns true when the message was deleted.
  Future<bool> deleteMessageForEveryone({
    required String chatId,
    required String messageId,
  }) async {
    final messageRef = FirebaseFirestore.instance
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .doc(messageId);

    try {
      final snapshot = await messageRef.get();
      if (!snapshot.exists) return false;

      final data = snapshot.data() ?? <String, dynamic>{};

      // Re-check the sender against the stored document rather than trusting
      // the caller: the screen decides what to offer, this decides what is
      // allowed.
      if (data['senderId'] != currentUserId.value) {
        log('Refusing to delete a message sent by someone else');
        return false;
      }
      if (data['deleted'] == true) return true;

      await messageRef.update({
        'text': '',
        'deleted': true,
        'deletedAt': FieldValue.serverTimestamp(),
      });

      await _refreshChatPreview(chatId);
      return true;
    } catch (e) {
      log('Could not delete the message: $e');
      return false;
    }
  }

  /// Re-reads the newest message and writes it back as the chat's preview.
  ///
  /// Without this the conversation list would keep showing the text of a
  /// message that has just been deleted, since the preview is stored on the
  /// chat document rather than read from the messages.
  Future<void> _refreshChatPreview(String chatId) async {
    try {
      final chatRef = FirebaseFirestore.instance
          .collection('chats')
          .doc(chatId);

      final newest =
          await chatRef
              .collection('messages')
              .orderBy('timestamp', descending: true)
              .limit(1)
              .get();

      if (newest.docs.isEmpty) {
        await chatRef.update({'lastMessage': ''});
        return;
      }

      final data = newest.docs.first.data();
      await chatRef.update({
        'lastMessage':
            data['deleted'] == true
                ? deletedMessagePlaceholder
                : (data['text'] ?? ''),
        'lastMessageSenderId': data['senderId'] ?? '',
      });
    } catch (e) {
      log('Could not refresh the chat preview: $e');
    }
  }
}
