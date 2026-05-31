import 'dart:typed_data';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:device_preview/device_preview.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'firebase_options.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:audioplayers/audioplayers.dart';

// ---------------------------------------------------------------------------
// النماذج (Models) وقواعد البيانات الوهمية
// ---------------------------------------------------------------------------

class CommentData {
  final String username;
  final String text;
  final String time;

  CommentData({required this.username, required this.text, required this.time});

  factory CommentData.fromJson(Map<String, dynamic> json) => CommentData(
    username: json['username']?.toString() ?? 'مجهول',
    text: json['text']?.toString() ?? '',
    time: json['time']?.toString() ?? 'الآن',
  );

  Map<String, dynamic> toJson() => {'username': username, 'text': text, 'time': time};
}

class PostData {
  final String id;
  final String username;
  final String content;
  final String time;
  int likes;
  bool isLiked;
  bool isRepostedByMe;
  String? imageBase64;
  int repostsCount;
  bool isRepost;
  String? originalAuthor;
  List<CommentData> comments;
  int views;

  PostData({
    required this.id,
    required this.username,
    required this.content,
    required this.time,
    required this.likes,
    this.isLiked = false,
    this.isRepostedByMe = false,
    this.imageBase64,
    this.repostsCount = 0,
    this.isRepost = false,
    this.originalAuthor,
    List<CommentData>? comments,
    this.views = 0,
  }) : comments = comments ?? [];

  int get repliesCount => comments.length;

  factory PostData.fromJson(Map<String, dynamic> json) => PostData(
    id: json['id']?.toString() ?? '0',
    username: json['username']?.toString() ?? 'مجهول',
    content: json['content']?.toString() ?? '',
    time: json['time']?.toString() ?? 'الآن',
    likes: json['likes'] ?? 0,
    isLiked: json['isLiked'] ?? false,
    isRepostedByMe: json['isRepostedByMe'] ?? false,
    imageBase64: json['imageBase64'],
    repostsCount: json['repostsCount'] ?? 0,
    isRepost: json['isRepost'] ?? false,
    originalAuthor: json['originalAuthor'],
    comments: (json['comments'] as List?)?.map((c) => CommentData.fromJson(c)).toList(),
    views: json['views'] ?? 0,
  );

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'content': content,
        'time': time,
        'likes': likes,
        'isLiked': isLiked,
        'isRepostedByMe': isRepostedByMe,
        'imageBase64': imageBase64,
        'repostsCount': repostsCount,
        'isRepost': isRepost,
        'originalAuthor': originalAuthor,
        'comments': comments.map((c) => c.toJson()).toList(),
        'views': views,
      };
}

class UserData {
  final String name;
  bool isBanned;
  DateTime? banExpiration; // تم إضافة هذا المتغير ليعمل كود الحظر بدون أخطاء
  bool isVerified; 
  bool isAdmin;
  bool isSuperAdmin;
  List<String> following;
  List<String> followers;
  String? profileImageBase64;

  UserData({
    required this.name, 
    this.isBanned = false,
    this.banExpiration,
    this.isVerified = false,
    this.isAdmin = false,
    this.isSuperAdmin = false,
    List<String>? following,
    List<String>? followers,
    this.profileImageBase64,
  }) : following = following ?? [], followers = followers ?? [];

  factory UserData.fromJson(Map<String, dynamic> json) => UserData(
    name: json['name']?.toString() ?? 'مجهول',
    isBanned: json['isBanned'] ?? false,
    banExpiration: json['banExpiration'] != null ? DateTime.parse(json['banExpiration']) : null,
    isVerified: json['isVerified'] ?? false,
    isAdmin: json['isAdmin'] ?? false,
    isSuperAdmin: json['isSuperAdmin'] ?? false,
    following: List<String>.from(json['following'] ?? []),
    followers: List<String>.from(json['followers'] ?? []),
    profileImageBase64: json['profileImageBase64'],
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'isBanned': isBanned,
    'banExpiration': banExpiration?.toIso8601String(),
    'isVerified': isVerified,
    'isAdmin': isAdmin,
    'isSuperAdmin': isSuperAdmin,
    'following': following,
    'followers': followers,
    'profileImageBase64': profileImageBase64,
  };
}

// نموذج بيانات الاقتراحات الجديد للإدارة
class SuggestionData {
  final String id;
  final String username;
  final String text;
  final String time;
  String? adminReply;
  bool isApproved;

  SuggestionData({
    required this.id,
    required this.username,
    required this.text,
    required this.time,
    this.adminReply,
    this.isApproved = false,
  });

  factory SuggestionData.fromJson(Map<String, dynamic> json) => SuggestionData(
    id: json['id']?.toString() ?? '0',
    username: json['username']?.toString() ?? 'مجهول',
    text: json['text']?.toString() ?? '',
    time: json['time']?.toString() ?? 'الآن',
    adminReply: json['adminReply']?.toString(),
    isApproved: json['isApproved'] ?? false,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'username': username,
    'text': text,
    'time': time,
    'adminReply': adminReply,
    'isApproved': isApproved,
  };
}

// البيانات الأولية
List<PostData> globalPosts = [];

List<UserData> globalUsers = [];

// قاعدة بيانات الاقتراحات
List<SuggestionData> globalSuggestions = [];

UserData getUserData(String username) {
  return globalUsers.firstWhere((u) => u.name == username, orElse: () {
    final newUser = UserData(name: username);
    globalUsers.add(newUser);
    return newUser;
  });
}

// دالة حفظ البيانات الشاملة
Future<void> saveAppData() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('globalPosts', jsonEncode(globalPosts.map((e) => e.toJson()).toList()));
  await prefs.setString('globalUsers', jsonEncode(globalUsers.map((e) => e.toJson()).toList()));
  await prefs.setString('globalSuggestions', jsonEncode(globalSuggestions.map((e) => e.toJson()).toList()));
}

// دوال التخزين السحابي (Firebase Firestore)
Future<void> savePostToFirebase(PostData post) async {
  try {
    final db = FirebaseFirestore.instance;
    await db.collection('posts').doc(post.id).set(post.toJson());
  } catch (e) {
    print('Error saving post: $e');
  }
}

Future<void> saveUserToFirebase(UserData user) async {
  try {
    final db = FirebaseFirestore.instance;
    await db.collection('users').doc(user.name).set(user.toJson(), SetOptions(merge: true));
  } catch (e) {
    print('Error saving user: $e');
  }
}

Future<void> saveSuggestionToFirebase(SuggestionData suggestion) async {
  try {
    final db = FirebaseFirestore.instance;
    await db.collection('suggestions').doc(suggestion.id).set(suggestion.toJson(), SetOptions(merge: true));
  } catch (e) {
    print('Error saving suggestion: $e');
  }
}

Future<void> updatePostInFirebase(PostData post) async {
  try {
    await FirebaseFirestore.instance.collection('posts').doc(post.id).set(post.toJson(), SetOptions(merge: true));
  } catch (e) {
    print('خطأ في تحديث المنشور: $e');
  }
}

Future<void> deletePostFromFirebase(String postId) async {
  try {
    await FirebaseFirestore.instance.collection('posts').doc(postId).delete();
  } catch (e) {
    print('خطأ في حذف المنشور: $e');
  }
}

// ---------------------------------------------------------------------------
// نقطة البداية التطبيق
// ---------------------------------------------------------------------------
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform, 
    );
  } catch (e) {
    print('Firebase initialization error: $e');
  }
  
  final prefs = await SharedPreferences.getInstance();
  final isLoggedIn = prefs.getBool('isLoggedIn') ?? false;
  final currentUser = prefs.getString('currentUser') ?? '';
  bool isAdmin = prefs.getBool('isAdmin') ?? false;
  bool isSuperAdmin = prefs.getBool('isSuperAdmin') ?? false;

  final savedPosts = prefs.getString('globalPosts');
  if (savedPosts != null) {
    globalPosts = (jsonDecode(savedPosts) as List).map((e) => PostData.fromJson(e)).toList();
  }

  final savedUsers = prefs.getString('globalUsers');
  if (savedUsers != null) {
    globalUsers = (jsonDecode(savedUsers) as List).map((e) => UserData.fromJson(e)).toList();
  }

  final savedSuggestions = prefs.getString('globalSuggestions');
  if (savedSuggestions != null) {
    globalSuggestions = (jsonDecode(savedSuggestions) as List).map((e) => SuggestionData.fromJson(e)).toList();
  }

  // إزالة الحسابات والمنشورات الوهمية المخزنة مسبقاً في ذاكرة الجهاز
  globalPosts.removeWhere((post) => post.username.contains('مستخدم عشوائي'));
  globalUsers.removeWhere((user) => user.name.contains('مستخدم عشوائي'));
  globalPosts.removeWhere((post) => post.username.contains('مستخدم عشوائي') || post.username == 'مجهول' || post.content.trim().isEmpty);
  globalUsers.removeWhere((user) => user.name.contains('مستخدم عشوائي') || user.name == 'مجهول');
  await saveAppData(); // تحديث الذاكرة المحلية بعد الحذف

  final fbUser = FirebaseAuth.instance.currentUser;
  if (fbUser != null && fbUser.email != null && fbUser.email!.toLowerCase() == 'progaming14222@gmail.com') {
    isAdmin = true;
    isSuperAdmin = true;
    await prefs.setBool('isAdmin', true);
    await prefs.setBool('isSuperAdmin', true);
  }

  if (currentUser.isNotEmpty) {
    final user = getUserData(currentUser);
    user.isAdmin = isAdmin || isSuperAdmin;
    user.isSuperAdmin = isSuperAdmin;
    if (isSuperAdmin) user.isVerified = true;
  }

  final keys = prefs.getKeys();
  for (var key in keys) {
    if (key.startsWith('profile_image_')) {
      final username = key.substring('profile_image_'.length);
      final user = getUserData(username);
      user.profileImageBase64 = prefs.getString(key);
    }
    else if (key.startsWith('admin_')) {
      final username = key.substring('admin_'.length);
      getUserData(username).isAdmin = prefs.getBool(key) ?? false;
    }
    // تم إصلاح الكود المقطوع هنا
    else if (key.startsWith('banned_until_')) {
      final username = key.substring('banned_until_'.length);
      final expirationStr = prefs.getString(key);
      if (expirationStr == 'permanent') {
        getUserData(username).isBanned = true;
      } else if (expirationStr != null) {
        final expDate = DateTime.tryParse(expirationStr);
        if (expDate != null && expDate.isAfter(DateTime.now())) {
          getUserData(username).isBanned = true;
          getUserData(username).banExpiration = expDate;
        } else {
          prefs.remove(key); // رفع الحظر تلقائياً بعد انتهاء المدة
        }
      }
    }
  }

  // تم استرجاع تشغيل التطبيق (runApp) الذي تم مسحه
  runApp(
    DevicePreview(
      enabled: kIsWeb, // سيتم تفعيل إطار الجوال فقط عند تشغيل التطبيق على الموقع (الويب)
      builder: (context) => MyApp(isLoggedIn: isLoggedIn, currentUser: currentUser, isAdmin: isAdmin),
    ),
  );
}

class MyApp extends StatelessWidget {
  final bool isLoggedIn;
  final String currentUser;
  final bool isAdmin;
  
  const MyApp({super.key, required this.isLoggedIn, required this.currentUser, required this.isAdmin});

  @override
  Widget build(BuildContext context) {
    return CupertinoApp(
      locale: DevicePreview.locale(context),
      builder: DevicePreview.appBuilder,
      title: 'هرجة',
      debugShowCheckedModeBanner: false,
      theme: const CupertinoThemeData(
        brightness: Brightness.dark,
        primaryColor: CupertinoColors.white,
        scaffoldBackgroundColor: Color(0xFF121212),
      ),
      home: SplashScreen(isLoggedIn: isLoggedIn, currentUser: currentUser, isAdmin: isAdmin),
    );
  }
}

// ---------------------------------------------------------------------------
// شاشة الترحيب (Splash Screen)
// ---------------------------------------------------------------------------
class SplashScreen extends StatefulWidget {
  final bool isLoggedIn;
  final String currentUser;
  final bool isAdmin;
  const SplashScreen({super.key, required this.isLoggedIn, required this.currentUser, required this.isAdmin});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late AnimationController _mainController;
  late AnimationController _waveController;
  
  late Animation<double> _scaleAnimation;
  late Animation<double> _fadeAnimation;
  late Animation<double> _waveAnimation;
  late Animation<Offset> _slideAnimation;

  String _message = '';

  @override
  void initState() {
    super.initState();
    // 1. حركة الدخول الفخمة (ظهور، تكبير، وصعود للأعلى قليلاً)
    _mainController = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
    
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _mainController, curve: const Interval(0.0, 0.6, curve: Curves.easeIn)),
    );
    
    _scaleAnimation = Tween<double>(begin: 0.5, end: 1.0).animate(
      CurvedAnimation(parent: _mainController, curve: const Interval(0.0, 0.8, curve: Curves.easeOutBack)),
    );
    
    _slideAnimation = Tween<Offset>(begin: const Offset(0, 0.3), end: Offset.zero).animate(
      CurvedAnimation(parent: _mainController, curve: const Interval(0.0, 0.8, curve: Curves.easeOutCubic)),
    );

    // 2. حركة التلويح (البطريق يسلم)
    _waveController = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
    _waveAnimation = Tween<double>(begin: -0.15, end: 0.20).animate(
      CurvedAnimation(parent: _waveController, curve: Curves.easeInOut),
    );

    _runAnimation();
  }

  Future<void> _runAnimation() async {
    if (mounted) setState(() => _message = 'منورنا');
    
    // تشغيل حركة الدخول
    await _mainController.forward();
    
    // تشغيل حركة التلويح (البطريق يسلم) وتغيير النص
    if (mounted) setState(() => _message = 'أهلاً بك في هرجة');
    _waveController.repeat(reverse: true);
    
    await Future.delayed(const Duration(milliseconds: 1400));
    
    // إيقاف التلويح والعودة للوضع الطبيعي
    _waveController.stop();
    _waveController.animateTo(0, duration: const Duration(milliseconds: 300));
    if (mounted) setState(() => _message = 'ارحب ');
    
    await Future.delayed(const Duration(milliseconds: 800));
    
    // الدخول للتطبيق
    if (mounted) {
      Navigator.of(context).pushReplacement(
        CupertinoPageRoute(
          builder: (context) => widget.isLoggedIn 
              ? MainAppScreen(isAdmin: widget.isAdmin, currentUser: widget.currentUser)
              : const LoginScreen(),
        )
      );
    }
  }

  @override
  void dispose() {
    _mainController.dispose();
    _waveController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      child: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF0F0F1A), // كحلي غامق جداً
              Color(0xFF121212), // أسود
              Color(0xFF1A1A2E), // كحلي فخم
            ],
          ),
        ),
        child: Center(
          child: AnimatedBuilder(
            animation: _mainController,
            builder: (context, child) {
              return Opacity(
                opacity: _fadeAnimation.value,
                child: SlideTransition(
                  position: _slideAnimation,
                  child: Transform.scale(
                    scale: _scaleAnimation.value,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // دائرة مضيئة خلف الصورة لتعطي طابع الفخامة
                        Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF5E5CE6).withOpacity(0.4),
                                blurRadius: 40,
                                spreadRadius: 10,
                              ),
                            ],
                          ),
                          child: AnimatedBuilder(
                            animation: _waveController,
                            builder: (context, child) {
                              return Transform.rotate(
                                angle: _waveAnimation.value,
                                child: child,
                              );
                            },
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(40), // حواف ناعمة
                              child: Image.asset(
                                'assets/at.png', // يتم استخدام شعار التطبيق هنا
                                width: 140,
                                height: 140,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) => Container(
                                  width: 140,
                                  height: 140,
                                  color: const Color(0xFF5E5CE6),
                                  child: const Icon(CupertinoIcons.person_fill, size: 60, color: CupertinoColors.white),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 40),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 600),
                          switchInCurve: Curves.easeIn,
                          switchOutCurve: Curves.easeOut,
                          child: Text(
                            _message,
                            key: ValueKey<String>(_message),
                            style: const TextStyle(
                              color: CupertinoColors.white, 
                              fontSize: 28, 
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                              shadows: [
                                BoxShadow(
                                  color: Colors.black54,
                                  blurRadius: 15,
                                  offset: Offset(0, 5),
                                )
                              ]
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// شاشة تسجيل الدخول
// ---------------------------------------------------------------------------
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _otpController = TextEditingController();
  String? _verificationId;
  bool _agreedToTerms = false;
  bool _isLogin = true;

  void _showError(String message) {
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('تنبيه هام'),
        content: Text(message),
        actions: [
          CupertinoDialogAction(
            child: const Text('حسناً'),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  Future<void> _completeRegistration(String username, bool isUserAdmin, bool isUserSuperAdmin, SharedPreferences prefs) async {
    final user = getUserData(username);
    user.isAdmin = isUserAdmin || isUserSuperAdmin;
    user.isSuperAdmin = isUserSuperAdmin;

    await prefs.setBool('isLoggedIn', true);
    await prefs.setBool('isAdmin', user.isAdmin);
    await prefs.setBool('isSuperAdmin', user.isSuperAdmin);
    await prefs.setString('currentUser', username);
    if (user.isAdmin) {
      await prefs.setBool('admin_$username', true);
    }

    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      CupertinoPageRoute(
        builder: (context) => MainAppScreen(isAdmin: user.isAdmin, currentUser: username),
      ),
    );
  }

  Future<void> _registerWithCredential(PhoneAuthCredential credential, String email, String password, String username) async {
    final userCredential = await FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );

    try {
      await userCredential.user!.linkWithCredential(credential); // ربط رقم الهاتف بالحساب
      await userCredential.user!.updateDisplayName(username);
    } catch (e) {
      await userCredential.user!.delete(); // حذف الحساب في حال فشل ربط الهاتف (لتجنب الحسابات المعلقة)
      rethrow;
    }
  }

  void _showRegistrationSuccess() {
    showCupertinoDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('تم إنشاء الحساب'),
        content: const Text('تم إنشاء حسابك وتوثيق رقم الهاتف بنجاح! يمكنك الآن تسجيل الدخول.'),
        actions: [
          CupertinoDialogAction(
            child: const Text('حسناً', style: TextStyle(color: CupertinoColors.activeBlue)),
            onPressed: () {
              Navigator.pop(context);
              setState(() {
                _isLogin = true;
                _passwordController.clear();
                _otpController.clear();
                _phoneController.clear();
              });
            },
          ),
        ],
      ),
    );
  }

  void _handleRegistrationError(dynamic e) {
    if (e is FirebaseAuthException) {
      if (e.code == 'email-already-in-use') {
        _showError('البريد الإلكتروني مستخدم مسبقاً.');
      } else if (e.code == 'invalid-verification-code') {
        _showError('رمز التحقق غير صحيح أو منتهي الصلاحية.');
      } else if (e.code == 'account-exists-with-different-credential') {
        _showError('هذا البريد الإلكتروني مسجل مسبقاً بحساب آخر. الرجاء استخدام بريد مختلف أو تسجيل الدخول.');
      } else if (e.code == 'credential-already-in-use') {
        _showError('رقم الهاتف هذا مستخدم بالفعل في حساب آخر.');
      } else {
        _showError('حدث خطأ في المصادقة: ${e.message}');
      }
    } else {
      _showError('حدث خطأ أثناء إنشاء الحساب: $e');
    }
  }

  void _showOtpDialog(String email, String password, String username) {
    showCupertinoDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('رمز التحقق'),
        content: Column(
          children: [
            const SizedBox(height: 10),
            const Text('تم إرسال رمز التحقق (SMS) إلى رقم هاتفك. الرجاء إدخاله أدناه:'),
            const SizedBox(height: 15),
            CupertinoTextField(
              controller: _otpController,
              placeholder: '123456',
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              style: const TextStyle(color: CupertinoColors.white, letterSpacing: 4, fontSize: 20, fontWeight: FontWeight.bold),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E1E),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ],
        ),
        actions: [
          CupertinoDialogAction(
            child: const Text('إلغاء', style: TextStyle(color: CupertinoColors.systemRed)),
            onPressed: () => Navigator.pop(dialogContext),
          ),
          CupertinoDialogAction(
            child: const Text('تأكيد', style: TextStyle(color: CupertinoColors.activeBlue)),
            onPressed: () async {
              Navigator.pop(dialogContext);
              final code = _otpController.text.trim();
              if (code.isNotEmpty && _verificationId != null) {
                showCupertinoDialog(
                  context: context,
                  barrierDismissible: false,
                  builder: (ctx) => const Center(child: CupertinoActivityIndicator(radius: 20)),
                );
                
                try {
                  final credential = PhoneAuthProvider.credential(verificationId: _verificationId!, smsCode: code);
                  await _registerWithCredential(credential, email, password, username);
                  
                  if (mounted) {
                    Navigator.pop(context); // إخفاء التحميل
                    _showRegistrationSuccess();
                  }
                } catch (e) {
                  if (mounted) {
                    Navigator.pop(context); // إخفاء التحميل
                    _handleRegistrationError(e);
                  }
                }
              }
            },
          ),
        ],
      ),
    );
  }

  Future<void> _processAuth() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || !email.contains('@')) {
      _showError('الرجاء إدخال بريد إلكتروني صحيح.');
      return;
    }

    if (password.length < 6) {
      _showError('الرقم السري يجب أن يكون 6 خانات على الأقل.');
      return;
    }

    final prefs = await SharedPreferences.getInstance();

    try {
      if (_isLogin) {
        final emailLower = email.toLowerCase();
        final isSuperAdmin = emailLower == 'progaming14222@gmail.com';

        if (emailLower == 'admin@admin.com' && password == 'Admin123!') {
          _completeRegistration('admin', true, false, prefs);
          return;
        }

        final userCredential = await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email,
          password: password,
        );

        if (!userCredential.user!.emailVerified) {
          _showError('يرجى توثيق بريدك الإلكتروني أولاً. راجع صندوق الوارد الخاص بك.');
          return;
        }

        final username = userCredential.user!.displayName ?? email.split('@')[0];
        
        final userObj = getUserData(username);
        if (userObj.isBanned) {
          _showError('عذراً، هذا الحساب محظور من قبل الإدارة ولن تتمكن من الدخول.');
          await FirebaseAuth.instance.signOut();
          return;
        }

        if (isSuperAdmin) {
          userObj.isAdmin = true;
          userObj.isSuperAdmin = true;
          userObj.isVerified = true;
        }

        _completeRegistration(username, userObj.isAdmin, isSuperAdmin, prefs);

      } else {
        final username = _nameController.text.trim();
        final phone = _phoneController.text.trim();
        if (username.isEmpty) {
          _showError('الرجاء إدخال اسم المستخدم');
          return;
        }
        if (phone.isEmpty || !phone.startsWith('+')) {
          _showError('الرجاء إدخال رقم هاتف صحيح يبدأ بـ + (مثال: +9665...)');
          return;
        }
        if (!_agreedToTerms) {
          _showError('يجب الموافقة على شروط التطبيق.');
          return;
        }

        showCupertinoDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => const Center(child: CupertinoActivityIndicator(radius: 20)),
        );

        await FirebaseAuth.instance.verifyPhoneNumber(
          phoneNumber: phone,
          verificationCompleted: (PhoneAuthCredential credential) async {
            Navigator.pop(context);
            
            showCupertinoDialog(
              context: context,
              barrierDismissible: false,
              builder: (ctx) => const Center(child: CupertinoActivityIndicator(radius: 20)),
            );
            try {
              await _registerWithCredential(credential, email, password, username);
              if (mounted) {
                Navigator.pop(context); // إخفاء التحميل
                _showRegistrationSuccess();
              }
            } catch (e) {
              if (mounted) {
                Navigator.pop(context); // إخفاء التحميل
                _handleRegistrationError(e);
              }
            }
          },
          verificationFailed: (FirebaseAuthException e) {
            Navigator.pop(context); 
            _showError('فشل التحقق من الهاتف: ${e.message}');
          },
          codeSent: (String verificationId, int? resendToken) {
            Navigator.pop(context); 
            _verificationId = verificationId;
            _showOtpDialog(email, password, username);
          },
          codeAutoRetrievalTimeout: (String verificationId) {
            _verificationId = verificationId;
          },
        );
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found' || e.code == 'invalid-credential' || e.code == 'wrong-password') {
        _showError('البريد الإلكتروني أو الرقم السري غير صحيح.');
      } else if (e.code == 'email-already-in-use') {
        _showError('البريد الإلكتروني مستخدم مسبقاً.');
      } else if (e.code == 'operation-not-allowed') {
        _showError('تسجيل الدخول بالبريد غير مفعل في Firebase. يرجى تفعيله من لوحة التحكم (Authentication -> Sign-in method).');
      } else {
        _showError(e.message ?? 'حدث خطأ في المصادقة.');
      }
    } catch (e) {
      _showError('تأكد من إعداد Firebase بنجاح. خطأ: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: Text(_isLogin ? 'تسجيل الدخول' : 'إنشاء حساب'),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20.0),
          child: Column(
            children: [
              const SizedBox(height: 60),
              Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(35),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF5E5CE6).withOpacity(0.3),
                      blurRadius: 25,
                      offset: const Offset(0, 12),
                    )
                  ]
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(35),
                  child: Image.asset(
                    'assets/at.png',
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => Container(
                      color: const Color(0xFF5E5CE6),
                    child: const Icon(CupertinoIcons.person_fill, size: 60, color: CupertinoColors.white),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 30),
              Text(
                _isLogin ? 'هرجة ' : 'أهلاً بك في هرجة',
                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, letterSpacing: 1.2),
              ),
              const SizedBox(height: 40),
              if (!_isLogin) ...[
                CupertinoTextField(
                  controller: _nameController,
                  placeholder: 'اسم المستخدم',
                  prefix: const Padding(
                    padding: EdgeInsets.only(right: 12.0),
                    child: Icon(CupertinoIcons.person_solid, color: CupertinoColors.systemGrey),
                  ),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E1E),
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: CupertinoColors.systemGrey.withOpacity(0.2)),
                  ),
                ),
                const SizedBox(height: 15),
              CupertinoTextField(
                controller: _phoneController,
                placeholder: 'رقم الهاتف (مثال: +966...)',
                keyboardType: TextInputType.phone,
                prefix: const Padding(
                  padding: EdgeInsets.only(right: 12.0),
                  child: Icon(CupertinoIcons.phone_solid, color: CupertinoColors.systemGrey),
                ),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E1E1E),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: CupertinoColors.systemGrey.withOpacity(0.2)),
                ),
              ),
              const SizedBox(height: 15),
              ],
              CupertinoTextField(
                controller: _emailController,
                placeholder: 'البريد الإلكتروني',
                keyboardType: TextInputType.emailAddress,
                prefix: const Padding(
                  padding: EdgeInsets.only(right: 12.0),
                  child: Icon(CupertinoIcons.mail_solid, color: CupertinoColors.systemGrey),
                ),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E1E1E),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: CupertinoColors.systemGrey.withOpacity(0.2)),
                ),
              ),
              const SizedBox(height: 15),
              CupertinoTextField(
                controller: _passwordController,
                placeholder: 'الرقم السري',
                obscureText: true,
                prefix: const Padding(
                  padding: EdgeInsets.only(right: 12.0),
                  child: Icon(CupertinoIcons.lock_fill, color: CupertinoColors.systemGrey),
                ),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E1E1E),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: CupertinoColors.systemGrey.withOpacity(0.2)),
                ),
              ),
              const SizedBox(height: 20),
              if (!_isLogin)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: CupertinoColors.systemGrey6.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Row(
                    children: [
                      CupertinoSwitch(
                        value: _agreedToTerms,
                        activeColor: CupertinoColors.white,
                        trackColor: CupertinoColors.systemGrey,
                        onChanged: (value) {
                          setState(() {
                            _agreedToTerms = value;
                          });
                        },
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'أتعهد باحترام الجميع وعدم السب أو القذف، وأوافق على شروط التطبيق.',
                          style: TextStyle(fontSize: 12, color: CupertinoColors.systemGrey2),
                        ),
                      ),
                    ],
                  ),
                ),
              if (!_isLogin) const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: CupertinoButton(
                  color: CupertinoColors.white,
                  borderRadius: BorderRadius.circular(15),
                  onPressed: _processAuth,
                  child: Text(_isLogin ? 'تسجيل الدخول' : 'إنشاء حساب', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Color(0xFF121212))),
                ),
              ),
              const SizedBox(height: 15),
              CupertinoButton(
                onPressed: () {
                  setState(() {
                    _isLogin = !_isLogin;
                  });
                },
                child: Text(
                  _isLogin ? 'ليس لديك حساب؟ إنشاء حساب' : 'لديك حساب بالفعل؟ تسجيل الدخول',
                  style: const TextStyle(color: CupertinoColors.systemGrey2, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// الشاشة الرئيسية المجمعة
// ---------------------------------------------------------------------------
class MainAppScreen extends StatelessWidget {
  final bool isAdmin;
  final String currentUser;
  const MainAppScreen({super.key, this.isAdmin = false, required this.currentUser});

  @override
  Widget build(BuildContext context) {
    return CupertinoTabScaffold(
      tabBar: CupertinoTabBar(
        activeColor: CupertinoColors.white,
        inactiveColor: CupertinoColors.systemGrey,
        backgroundColor: const Color(0xFF1A1A1A),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.square_list),
            activeIcon: Icon(CupertinoIcons.square_list_fill),
            label: 'الكل',
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.person_2),
            activeIcon: Icon(CupertinoIcons.person_2_fill),
            label: 'أتابعهم', 
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.search),
            activeIcon: Icon(CupertinoIcons.search),
            label: 'بحث',
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.person),
            activeIcon: Icon(CupertinoIcons.person_fill),
            label: 'حسابي',
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.ellipsis_circle),
            activeIcon: Icon(CupertinoIcons.ellipsis_circle_fill),
            label: 'المزيد',
          ),
        ],
      ),
      tabBuilder: (context, index) {
        switch (index) {
          case 0:
            return FeedScreen(currentUser: currentUser, showOnlyFollowing: false);
          case 1:
            return FeedScreen(currentUser: currentUser, showOnlyFollowing: true);
          case 2:
            return UserSearchScreen(currentUser: currentUser);
          case 3:
            return ProfileScreen(username: currentUser, currentUser: currentUser);
          case 4:
          default:
            return MoreScreen(isAdmin: isAdmin, currentUser: currentUser);
        }
      },
    );
  }
}

// ---------------------------------------------------------------------------
// ويدجت لعرض المنشور
// ---------------------------------------------------------------------------
class PostWidget extends StatefulWidget {
  final PostData post;
  final String currentUser;
  final VoidCallback onTap;
  final bool isDetailView;
  final VoidCallback? onDelete;

  const PostWidget({super.key, required this.post, required this.currentUser, required this.onTap, this.isDetailView = false, this.onDelete});

  @override
  State<PostWidget> createState() => _PostWidgetState();
}

class _PostWidgetState extends State<PostWidget> {
  @override
  Widget build(BuildContext context) {
    final authorData = getUserData(widget.post.isRepost ? (widget.post.originalAuthor ?? '') : widget.post.username);

    return GestureDetector(
      onTap: widget.onTap,
      child: Container(
        margin: EdgeInsets.only(bottom: widget.isDetailView ? 0 : 16),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFF1E1E1E),
          borderRadius: widget.isDetailView ? BorderRadius.zero : BorderRadius.circular(20),
          border: widget.isDetailView ? null : Border.all(color: CupertinoColors.systemGrey.withOpacity(0.1)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.post.isRepost)
              Padding(
                padding: const EdgeInsets.only(bottom: 12.0),
                child: Row(
                  children: [
                    const Icon(CupertinoIcons.arrow_2_squarepath, color: CupertinoColors.systemGrey, size: 16),
                    const SizedBox(width: 8),
                    Text(
                      widget.post.username == widget.currentUser ? 'قمت بإعادة نشر هذا' : 'قام ${widget.post.username} بإعادة نشر هذا', 
                      style: const TextStyle(color: CupertinoColors.systemGrey, fontSize: 12, fontWeight: FontWeight.bold)
                    ),
                  ],
                ),
              ),
            Row(
              children: [
                GestureDetector(
                  onTap: () {
                    Navigator.of(context).push(CupertinoPageRoute(
                      builder: (context) => ProfileScreen(username: authorData.name, currentUser: widget.currentUser)
                    )).then((_) {
                      if (mounted) setState(() {});
                    });
                  },
                  child: Container(
                  width: 55,
                  height: 55,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [CupertinoColors.systemGrey, CupertinoColors.white]),
                      shape: BoxShape.circle,
                      image: authorData.profileImageBase64 != null
                          ? DecorationImage(image: MemoryImage(base64Decode(authorData.profileImageBase64!)), fit: BoxFit.cover)
                          : const DecorationImage(image: AssetImage('assets/avatar.png'), fit: BoxFit.cover),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                GestureDetector(
                  onTap: () {
                    Navigator.of(context).push(CupertinoPageRoute(
                      builder: (context) => ProfileScreen(username: authorData.name, currentUser: widget.currentUser)
                    )).then((_) {
                      if (mounted) setState(() {});
                    });
                  },
                  child: Row(
                    children: [
                      Text(authorData.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: CupertinoColors.white)),
                      if (authorData.isVerified) ...[
                        const SizedBox(width: 4),
                        const Icon(CupertinoIcons.checkmark_seal_fill, color: CupertinoColors.activeBlue, size: 16),
                      ]
                    ],
                  ),
                ),
                const Spacer(),
                Text(widget.post.time, style: const TextStyle(fontSize: 12, color: CupertinoColors.systemGrey)),
              ],
            ),
            const SizedBox(height: 16),
            Text(widget.post.content, style: const TextStyle(color: CupertinoColors.white, fontSize: 16, height: 1.4)),
            if (widget.post.imageBase64 != null) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: Image.memory(base64Decode(widget.post.imageBase64!), width: double.infinity, fit: BoxFit.cover),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minSize: 0,
                  child: Icon(
                    widget.post.isLiked ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
                    color: widget.post.isLiked ? CupertinoColors.systemRed : CupertinoColors.systemGrey,
                    size: 22,
                  ),
                  onPressed: () {
                    setState(() {
                      if (widget.post.isLiked) {
                        widget.post.likes--;
                        widget.post.isLiked = false;
                      } else {
                        widget.post.likes++;
                        widget.post.isLiked = true;
                      }
                    });
                    updatePostInFirebase(widget.post);
                  },
                ),
                const SizedBox(width: 6),
                Text('${widget.post.likes}', style: const TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.bold)),
                
                const SizedBox(width: 24),
                
                const Icon(CupertinoIcons.chat_bubble, color: CupertinoColors.systemGrey, size: 22),
                const SizedBox(width: 6),
                Text('${widget.post.repliesCount}', style: const TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.bold)),
                
                const SizedBox(width: 24),
                
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minSize: 0,
                  child: Icon(
                    CupertinoIcons.arrow_2_squarepath, 
                    color: widget.post.isRepostedByMe ? CupertinoColors.activeGreen : CupertinoColors.systemGrey, 
                    size: 22
                  ),
                  onPressed: () {
                    setState(() {
                      if (widget.post.isRepostedByMe) {
                        widget.post.repostsCount--;
                        widget.post.isRepostedByMe = false;
                        
                        // البحث عن المنشور المعاد للحصول على الـ ID الخاص به لحذفه من السيرفر
                        final repostsToRemove = globalPosts.where((p) => p.isRepost && p.originalAuthor == authorData.name && p.content == widget.post.content && p.username == widget.currentUser).toList();
                        for (var p in repostsToRemove) {
                          deletePostFromFirebase(p.id);
                        }
                        
                        globalPosts.removeWhere((p) => p.isRepost && p.originalAuthor == authorData.name && p.content == widget.post.content && p.username == widget.currentUser);
                      } else {
                      widget.post.repostsCount++;
                      widget.post.isRepostedByMe = true;
                      
                      // 1. تعريف المتغير أولاً وتخزين بيانات المنشور داخله
                      final repostedPost = PostData( 
                        id: DateTime.now().millisecondsSinceEpoch.toString(),
                        username: widget.currentUser,
                        content: widget.post.content,
                        time: 'الآن',
                        likes: 0,
                        imageBase64: widget.post.imageBase64,
                        isRepost: true,
                        originalAuthor: authorData.name,
                      );
                      
                      // 2. إضافته للقائمة المحلية في التطبيق
                      globalPosts.insert(0, repostedPost);
                      
                      // 3. رفعه لقاعدة بيانات فايربيز
                      updatePostInFirebase(repostedPost); 
                      }
                    });
                    
                    // تحديث المنشور الأصلي في فايربيز لحفظ حالة زر إعادة النشر (اللون الأخضر) والعدد
                    updatePostInFirebase(widget.post);
                  },
                ),
                const SizedBox(width: 6),
                Text('${widget.post.repostsCount}', style: const TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.bold)),

                const Spacer(),
                if (widget.onDelete != null) ...[
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minSize: 0,
                    child: const Icon(CupertinoIcons.trash, color: CupertinoColors.systemRed, size: 18),
                    onPressed: () {
                      showCupertinoDialog(
                        context: context,
                        builder: (context) => CupertinoAlertDialog(
                          title: const Text('حذف المنشور'),
                          content: const Text('هل أنت متأكد من حذف هذا المنشور؟'),
                          actions: [
                            CupertinoDialogAction(child: const Text('إلغاء'), onPressed: () => Navigator.pop(context)),
                            CupertinoDialogAction(
                              isDestructiveAction: true, 
                              onPressed: () {
                                Navigator.pop(context);
                                deletePostFromFirebase(widget.post.id); 
                                widget.onDelete!();
                              }, 
                              child: const Text('حذف')
                            ),
                          ],
                        )
                      );
                    },
                  ),
                  const SizedBox(width: 12),
                ],
                const Icon(CupertinoIcons.eye, color: CupertinoColors.systemGrey, size: 18),
                const SizedBox(width: 4),
                Text('${widget.post.views}', style: const TextStyle(color: CupertinoColors.systemGrey, fontSize: 12)),
              ],
            )
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// ---------------------------------------------------------------------------
// شاشة المنشورات
// ---------------------------------------------------------------------------
class FeedScreen extends StatefulWidget {
  final String currentUser;
  final bool showOnlyFollowing;
  const FeedScreen({super.key, required this.currentUser, this.showOnlyFollowing = false});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  Future<void> _fetchPostsData() async {
    try {
      final player = AudioPlayer();
      await player.play(AssetSource('penguin.mp3'));
    } catch (e) {
      print('خطأ في تشغيل الصوت: $e');
    }

    final snapshot = await FirebaseFirestore.instance.collection('posts').get();
    final fetchedPosts = snapshot.docs
        .map((doc) => PostData.fromJson(doc.data()))
        .where((post) => 
            post.username != 'مجهول' && 
            !post.username.contains('مستخدم عشوائي') &&
            post.content.trim().isNotEmpty) // التأكد من أن المنشور يحتوي على نص وليس فارغاً
        .toList();
    
    // ترتيب المنشورات من الأحدث للأقدم
    fetchedPosts.sort((a, b) => int.parse(b.id).compareTo(int.parse(a.id)));

    if (mounted) {
      setState(() {
        globalPosts = fetchedPosts;
      });
      saveAppData();
    }
  }

  Future<void> _onRefresh() async {
    try {
      await _fetchPostsData();
    } catch (e) {
      print('خطأ في جلب المنشورات: $e');
      if (mounted) {
        showCupertinoDialog(
          context: context,
          builder: (ctx) => CupertinoAlertDialog(
            title: const Text('خطأ في التحديث'),
            content: Text('تأكد من إعدادات قاعدة البيانات: $e'),
            actions: [
              CupertinoDialogAction(child: const Text('حسناً'), onPressed: () => Navigator.pop(ctx)),
            ],
          )
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = getUserData(widget.currentUser);
    
    List<PostData> displayPosts = globalPosts.where((post) {
      final author = getUserData(post.username);
      if (author.isBanned && !me.isAdmin) return false;
      return true;
    }).toList();

    if (widget.showOnlyFollowing) {
      displayPosts = globalPosts.where((post) => me.following.contains(post.username) || post.username == me.name).toList();
    }

    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        leading: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6.0),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.asset(
              'assets/at.png',
              width: 38,
              height: 38,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => const Icon(CupertinoIcons.person_fill, color: CupertinoColors.white, size: 24),
            ),
          ),
        ),
        middle: Text(widget.showOnlyFollowing ? 'أتابعهم' : 'هرجة', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CupertinoButton(
              padding: EdgeInsets.zero,
              child: const Icon(CupertinoIcons.refresh_thick, size: 24, color: CupertinoColors.white),
              onPressed: () async {
                showCupertinoDialog(
                  context: context,
                  barrierDismissible: false,
                  builder: (ctx) => const Center(child: CupertinoActivityIndicator(radius: 20)),
                );
                
                try {
                  await _fetchPostsData();
                  if (mounted) Navigator.pop(context); // إخفاء التحميل عند النجاح
                } catch (e) {
                  if (mounted) {
                    Navigator.pop(context); // إخفاء التحميل أولاً
                    showCupertinoDialog( // ثم إظهار رسالة الخطأ
                      context: context,
                      builder: (ctx) => CupertinoAlertDialog(
                        title: const Text('خطأ في التحديث'),
                        content: Text('تأكد من إعدادات قاعدة البيانات: $e'),
                        actions: [
                          CupertinoDialogAction(child: const Text('حسناً'), onPressed: () => Navigator.pop(ctx)),
                        ],
                      )
                    );
                  }
                }
              },
            ),
            const SizedBox(width: 12),
            CupertinoButton(
              padding: EdgeInsets.zero,
              child: const Icon(CupertinoIcons.add_circled_solid, size: 28, color: CupertinoColors.white),
              onPressed: () async {
                final result = await Navigator.of(context).push(
                  CupertinoPageRoute(builder: (context) => const NewPostScreen()),
                );
                if (result != null && result is Map<String, dynamic>) {
                  final newPost = PostData(
                    id: DateTime.now().millisecondsSinceEpoch.toString(),
                    username: widget.currentUser,
                    content: result['content'],
                    time: 'الآن',
                    likes: 0,
                    imageBase64: result['image'],
                  );
                  setState(() {
                    globalPosts.insert(0, newPost);
                  });
                  try {
                    FirebaseFirestore.instance.collection('posts').doc(newPost.id).set(newPost.toJson());
                  } catch (e) {
                    print('حدث خطأ أثناء الرفع إلى فايربيز: $e');
                  }
                }
              },
            ),
          ],
        ),
      ),
      child: SafeArea(
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          slivers: [
            CupertinoSliverRefreshControl(
              onRefresh: _onRefresh,
            ),
            if (displayPosts.isEmpty)
              SliverFillRemaining(
                child: Center(
                  child: Text(
                    widget.showOnlyFollowing ? 'لا توجد منشورات. ابدأ بمتابعة أشخاص!' : 'لا توجد منشورات بعد.',
                    style: const TextStyle(color: CupertinoColors.systemGrey),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final post = displayPosts[index];
                      return PostWidget(
                        post: post,
                        currentUser: widget.currentUser,
                        onDelete: me.isAdmin ? () {
                          setState(() {
                            globalPosts.removeWhere((p) => p.id == post.id);
                          });
                        } : null,
                        onTap: () {
                          post.views++;
                          Navigator.of(context).push(CupertinoPageRoute(
                            builder: (context) => PostDetailScreen(post: post, currentUser: widget.currentUser),
                          )).then((_) => setState((){}));
                        },
                      );
                    },
                    childCount: displayPosts.length,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}


// ---------------------------------------------------------------------------
// شاشة تفاصيل المنشور والتعليقات
// ---------------------------------------------------------------------------
class PostDetailScreen extends StatefulWidget {
  final PostData post;
  final String currentUser;
  const PostDetailScreen({super.key, required this.post, required this.currentUser});

  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  final TextEditingController _commentController = TextEditingController();

 void _addComment() {
    if (_commentController.text.trim().isEmpty) return;
    setState(() {
      widget.post.comments.add(CommentData(
        username: widget.currentUser,
        text: _commentController.text.trim(),
        time: 'الآن',
      ));
      _commentController.clear();
    });
    // --- الإضافة هنا ---
    updatePostInFirebase(widget.post); 
  }

  @override
  Widget build(BuildContext context) {
    final me = getUserData(widget.currentUser);
    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(
        middle: Text('المنشور'),
        previousPageTitle: 'رجوع',
      ),
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                children: [
                  PostWidget(
                    post: widget.post, 
                    currentUser: widget.currentUser, 
                    isDetailView: true, 
                    onDelete: me.isAdmin ? () {
                      globalPosts.removeWhere((p) => p.id == widget.post.id);
                      saveAppData();
                      Navigator.pop(context);
                    } : null,
                    onTap: () {},
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16.0, vertical: 8),
                    child: Text('التعليقات', style: TextStyle(color: CupertinoColors.systemGrey, fontWeight: FontWeight.bold, fontSize: 16)),
                  ),
                  ...widget.post.comments.map((comment) {
                    final commenter = getUserData(comment.username);
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: CupertinoColors.systemGrey.withOpacity(0.1))),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            onTap: () {
                              Navigator.of(context).push(CupertinoPageRoute(builder: (context) => ProfileScreen(username: comment.username, currentUser: widget.currentUser))).then((_) {
                                if (mounted) setState(() {});
                              });
                            },
                            child: Container(
                            width: 45,
                            height: 45,
                              decoration: BoxDecoration(
                                color: CupertinoColors.systemGrey4,
                                shape: BoxShape.circle,
                                image: commenter.profileImageBase64 != null
                                    ? DecorationImage(image: MemoryImage(base64Decode(commenter.profileImageBase64!)), fit: BoxFit.cover)
                                    : const DecorationImage(image: AssetImage('assets/avatar.png'), fit: BoxFit.cover),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(comment.username, style: const TextStyle(fontWeight: FontWeight.bold, color: CupertinoColors.white)),
                                    if (commenter.isVerified) ...[
                                      const SizedBox(width: 4),
                                      const Icon(CupertinoIcons.checkmark_seal_fill, color: CupertinoColors.activeBlue, size: 14),
                                    ],
                                    const SizedBox(width: 8),
                                    Text(comment.time, style: const TextStyle(fontSize: 10, color: CupertinoColors.systemGrey)),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(comment.text, style: const TextStyle(color: CupertinoColors.white, fontSize: 14)),
                              ],
                            ),
                          ),
                          if (me.isAdmin)
                            CupertinoButton(
                              padding: EdgeInsets.zero,
                              child: const Icon(CupertinoIcons.trash, color: CupertinoColors.systemRed, size: 18),
                              onPressed: () {
                                showCupertinoDialog(
                                  context: context,
                                  builder: (context) => CupertinoAlertDialog(
                                    title: const Text('حذف التعليق'),
                                    content: const Text('هل أنت متأكد من حذف هذا التعليق؟'),
                                    actions: [
                                      CupertinoDialogAction(child: const Text('إلغاء'), onPressed: () => Navigator.pop(context)),
                                      CupertinoDialogAction(
                                        isDestructiveAction: true,
                                        onPressed: () {
                                          setState(() => widget.post.comments.remove(comment));
                                          saveAppData();
                                          Navigator.pop(context);
                                        },
                                        child: const Text('حذف'),
                                      ),
                                    ],
                                  )
                                );
                              },
                            ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              color: const Color(0xFF1E1E1E),
              child: Row(
                children: [
                  Expanded(
                    child: CupertinoTextField(
                      controller: _commentController,
                      placeholder: 'أضف تعليقاً...',
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2C2C2C),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      style: const TextStyle(color: CupertinoColors.white),
                    ),
                  ),
                  CupertinoButton(
                    padding: const EdgeInsets.all(8),
                    onPressed: _addComment,
                    child: const Icon(CupertinoIcons.paperplane_fill, size: 28, color: CupertinoColors.white),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// شاشة حسابي
// ---------------------------------------------------------------------------
class ProfileScreen extends StatefulWidget {
  final String username;
  final String currentUser;
  const ProfileScreen({super.key, required this.username, required this.currentUser});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  Uint8List? _profileImage;
  int _selectedSegment = 0;

  @override
  void initState() {
    super.initState();
    _loadProfileImage();
  }

  Future<void> _loadProfileImage() async {
    // 1. جلب الصورة محلياً أولاً لسرعة الاستجابة وعرضها فوراً
    final prefs = await SharedPreferences.getInstance();
    final base64String = prefs.getString('profile_image_${widget.username}');
    if (base64String != null) {
      setState(() {
        _profileImage = base64Decode(base64String);
      });
    }

    // 2. المزامنة مع السيرفر لضمان جلب الصورة لو تم تغيير الجهاز
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.username)
          .get();
          
      if (doc.exists && doc.data()?['profileImageBase64'] != null) {
        final serverBase64 = doc.data()?['profileImageBase64'] as String;
        
        // إذا كانت صورة السيرفر مختلفة عن المحلية، قم بتحديثها
        if (serverBase64 != base64String) {
          final profileUser = getUserData(widget.username);
          profileUser.profileImageBase64 = serverBase64;
          await prefs.setString('profile_image_${widget.username}', serverBase64);
          
          if (mounted) {
            setState(() {
              _profileImage = base64Decode(serverBase64);
            });
          }
        }
      }
    } catch (e) {
      print('خطأ في جلب الأفاتار من السيرفر: $e');
    }
  }

  Future<void> _pickImage() async {
    if (widget.username != widget.currentUser) return; 
    final picker = ImagePicker();
    final XFile? image = await picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      final bytes = await image.readAsBytes();
      final base64String = base64Encode(bytes);
      final profileUser = getUserData(widget.username);
      
      setState(() {
        _profileImage = bytes;
        profileUser.profileImageBase64 = base64String;
      });
      
      // 1. الحفظ المحلي السريع (SharedPreferences)
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('profile_image_${widget.username}', base64String);

      // 2. الحفظ في السيرفر (Cloud Firestore)
      await saveUserToFirebase(profileUser); // يحفظ الأفاتار مع بقية المعلومات بشكل نظيف
      try {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(widget.username)
            .set({
              'profileImageBase64': base64String,
              'name': widget.username,
            }, SetOptions(merge: true)); // merge يحمي بيانات الحظر والإشراف من الحذف
        print('تم حفظ الأفاتار في السيرفر بنجاح');
      } catch (e) {
        print('خطأ في رفع الأفاتار إلى السيرفر: $e');
      }
    }
  }

  void _toggleFollow() {
    final me = getUserData(widget.currentUser);
    final profileUser = getUserData(widget.username);

    setState(() {
      if (me.following.contains(widget.username)) {
        me.following.remove(widget.username);
        profileUser.followers.remove(widget.currentUser);
      } else {
        me.following.add(widget.username);
        profileUser.followers.add(widget.currentUser);
      }
      saveUserToFirebase(me); 
    saveUserToFirebase(profileUser);
    });
  }

  @override
  Widget build(BuildContext context) {
    final profileUser = getUserData(widget.username);
    final me = getUserData(widget.currentUser);
    final isMe = widget.username == widget.currentUser;
    final isFollowing = me.following.contains(widget.username);

    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: Text(isMe ? 'حسابي' : widget.username),
        previousPageTitle: 'رجوع',
      ),
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 20),
            GestureDetector(
              onTap: _pickImage,
              child: Stack(
                alignment: Alignment.bottomRight,
                children: [
                  Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1E1E),
                      shape: BoxShape.circle,
                      border: Border.all(color: CupertinoColors.white, width: 2),
                      image: profileUser.profileImageBase64 != null
                          ? DecorationImage(image: MemoryImage(base64Decode(profileUser.profileImageBase64!)), fit: BoxFit.cover)
                          : const DecorationImage(image: AssetImage('assets/avatar.png'), fit: BoxFit.cover),
                    ),
                  ),
                  if (isMe)
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: const BoxDecoration(color: CupertinoColors.white, shape: BoxShape.circle),
                      child: const Icon(CupertinoIcons.camera_fill, size: 16, color: Color(0xFF121212)),
                    )
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  widget.username,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: CupertinoColors.white),
                ),
                if (profileUser.isVerified) ...[
                  const SizedBox(width: 4),
                  const Icon(CupertinoIcons.checkmark_seal_fill, color: CupertinoColors.activeBlue, size: 20),
                ]
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                Column(
                  children: [
                    StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance.collection('posts').where('username', isEqualTo: widget.username).snapshots(),
                      builder: (context, snapshot) {
                        final count = snapshot.hasData ? snapshot.data!.docs.length : 0;
                        return Text('$count', style: const TextStyle(color: CupertinoColors.white, fontSize: 18, fontWeight: FontWeight.bold));
                      }
                    ),
                    const Text('منشور', style: TextStyle(color: CupertinoColors.systemGrey, fontSize: 14)),
                  ],
                ),
                Column(
                  children: [
                    Text('${profileUser.followers.length}', style: const TextStyle(color: CupertinoColors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                    const Text('المتابِعون', style: TextStyle(color: CupertinoColors.systemGrey, fontSize: 14)),
                  ],
                ),
                Column(
                  children: [
                    Text('${profileUser.following.length}', style: const TextStyle(color: CupertinoColors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                    const Text('أتابع', style: TextStyle(color: CupertinoColors.systemGrey, fontSize: 14)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (!isMe)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 40.0),
                child: Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        color: isFollowing ? const Color(0xFF2C2C2C) : CupertinoColors.white,
                        borderRadius: BorderRadius.circular(20),
                        onPressed: _toggleFollow,
                        child: Text(
                          isFollowing ? 'إلغاء المتابعة' : 'متابعة',
                          style: TextStyle(fontWeight: FontWeight.bold, color: isFollowing ? CupertinoColors.white : const Color(0xFF121212)),
                        ),
                      ),
                    ),
                    // تم إصلاح كود القائمة المنسدلة الخاص بالحظر الذي كان متداخلاً
                    if (me.isAdmin) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: CupertinoButton(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          color: profileUser.isBanned ? CupertinoColors.activeGreen.withOpacity(0.2) : CupertinoColors.systemRed.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(20),
                          onPressed: () async {
                            if (profileUser.isBanned) {
                              setState(() {
                                profileUser.isBanned = false;
                                profileUser.banExpiration = null;
                              });
                              final prefs = await SharedPreferences.getInstance();
                              await prefs.remove('banned_until_${profileUser.name}');
                              await prefs.remove('device_banned');
                              saveAppData();
                            } else {
                              showCupertinoModalPopup(
                                context: context,
                                builder: (context) => CupertinoActionSheet(
                                  title: Text('حظر ${profileUser.name}'),
                                  message: const Text('اختر مدة الحظر المناسبة'),
                                  actions: [
                                    CupertinoActionSheetAction(
                                      child: const Text('ساعة واحدة'),
                                      onPressed: () async {
                                        setState(() {
                                          profileUser.isBanned = true;
                                          profileUser.banExpiration = DateTime.now().add(const Duration(hours: 1));
                                        });
                                        final prefs = await SharedPreferences.getInstance();
                                        await prefs.setString('banned_until_${profileUser.name}', profileUser.banExpiration!.toIso8601String());
                                        saveAppData();
                                        if (context.mounted) Navigator.pop(context);
                                      },
                                    ),
                                    CupertinoActionSheetAction(
                                      child: const Text('24 ساعة'),
                                      onPressed: () async {
                                        setState(() {
                                          profileUser.isBanned = true;
                                          profileUser.banExpiration = DateTime.now().add(const Duration(days: 1));
                                        });
                                        final prefs = await SharedPreferences.getInstance();
                                        await prefs.setString('banned_until_${profileUser.name}', profileUser.banExpiration!.toIso8601String());
                                        saveAppData();
                                        if (context.mounted) Navigator.pop(context);
                                      },
                                    ),
                                    CupertinoActionSheetAction(
                                      child: const Text('أسبوع'),
                                      onPressed: () async {
                                        setState(() {
                                          profileUser.isBanned = true;
                                          profileUser.banExpiration = DateTime.now().add(const Duration(days: 7));
                                        });
                                        final prefs = await SharedPreferences.getInstance();
                                        await prefs.setString('banned_until_${profileUser.name}', profileUser.banExpiration!.toIso8601String());
                                        saveAppData();
                                        if (context.mounted) Navigator.pop(context);
                                      },
                                    ),
                                    CupertinoActionSheetAction(
                                      child: const Text('شهر'),
                                      onPressed: () async {
                                        setState(() {
                                          profileUser.isBanned = true;
                                          profileUser.banExpiration = DateTime.now().add(const Duration(days: 30));
                                        });
                                        final prefs = await SharedPreferences.getInstance();
                                        await prefs.setString('banned_until_${profileUser.name}', profileUser.banExpiration!.toIso8601String());
                                        saveAppData();
                                        if (context.mounted) Navigator.pop(context);
                                      },
                                    ),
                                    CupertinoActionSheetAction(
                                      isDestructiveAction: true,
                                      child: const Text('حظر نهائي وحظر الجهاز'),
                                      onPressed: () async {
                                        setState(() {
                                          profileUser.isBanned = true;
                                          profileUser.banExpiration = null;
                                        });
                                        final prefs = await SharedPreferences.getInstance();
                                        await prefs.setString('banned_until_${profileUser.name}', 'permanent');
                                        await prefs.setBool('device_banned', true);
                                        saveAppData();
                                        if (context.mounted) Navigator.pop(context);
                                      },
                                    ),
                                  ],
                                  cancelButton: CupertinoActionSheetAction(
                                    child: const Text('إلغاء'),
                                    onPressed: () => Navigator.pop(context),
                                  ),
                                ),
                              );
                            }
                          },
                          child: Text(
                            profileUser.isBanned ? 'فك الحظر عن المستخدم' : 'حظر المستخدم',
                            style: TextStyle(fontWeight: FontWeight.bold, color: profileUser.isBanned ? CupertinoColors.activeGreen : CupertinoColors.systemRed),
                          ),
                        ),
                      ),
                    ],
                    if (me.isSuperAdmin) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: CupertinoButton(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          color: profileUser.isAdmin ? CupertinoColors.systemOrange.withOpacity(0.2) : CupertinoColors.activeBlue.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(20),
                          onPressed: () async {
                            setState(() {
                              profileUser.isAdmin = !profileUser.isAdmin;
                            });
                            final prefs = await SharedPreferences.getInstance();
                            await prefs.setBool('admin_${profileUser.name}', profileUser.isAdmin);
                            saveAppData();
                          },
                          child: Text(
                            profileUser.isAdmin ? 'سحب صلاحية الإشراف' : 'تعيين كمشرف',
                            style: TextStyle(fontWeight: FontWeight.bold, color: profileUser.isAdmin ? CupertinoColors.systemOrange : CupertinoColors.activeBlue),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 15),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: CupertinoSlidingSegmentedControl<int>(
                backgroundColor: const Color(0xFF1E1E1E),
                thumbColor: const Color(0xFF333333),
                groupValue: _selectedSegment,
                children: const {
                  0: Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Text('المنشورات', style: TextStyle(color: CupertinoColors.white))),
                  1: Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Text('الإعجابات', style: TextStyle(color: CupertinoColors.white))),
                },
                    
                onValueChanged: (value) {
                  if (value != null) {
                    setState(() {
                      _selectedSegment = value;
                    });
                  }
                },
              ),
            ),
            const SizedBox(height: 15),
            Expanded(
              child: _selectedSegment == 0
                  ? StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance.collection('posts').where('username', isEqualTo: widget.username).snapshots(),
                      builder: (context, snapshot) {
                        if (snapshot.connectionState == ConnectionState.waiting) {
                          return const Center(child: CupertinoActivityIndicator());
                        }
                        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                          return const Center(child: Text('لا توجد منشورات بعد', style: TextStyle(color: CupertinoColors.systemGrey)));
                        }
                        
                        final myCloudPosts = snapshot.data!.docs.map((doc) => PostData.fromJson(doc.data() as Map<String, dynamic>)).toList();
                        myCloudPosts.sort((a, b) => int.parse(b.id).compareTo(int.parse(a.id)));

                        return ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: myCloudPosts.length,
                          itemBuilder: (context, index) {
                            return PostWidget(
                              post: myCloudPosts[index], 
                              currentUser: widget.currentUser, 
                              onDelete: me.isAdmin || isMe ? () async {
                                await deletePostFromFirebase(myCloudPosts[index].id);
                              } : null,
                              onTap: () async {
                                myCloudPosts[index].views++;
                                await savePostToFirebase(myCloudPosts[index]);
                                Navigator.of(context).push(CupertinoPageRoute(
                                  builder: (context) => PostDetailScreen(post: myCloudPosts[index], currentUser: widget.currentUser),
                                ));
                              }
                            );
                          },
                        );
                      }
                    )
                  : const Center(
                      child: Text('لا توجد بيانات', style: TextStyle(color: CupertinoColors.systemGrey)),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// شاشة الاضافة والبحث والدردشة
// ---------------------------------------------------------------------------
class NewPostScreen extends StatefulWidget {
  const NewPostScreen({super.key});

  @override
  State<NewPostScreen> createState() => _NewPostScreenState();
}

class _NewPostScreenState extends State<NewPostScreen> {
  final TextEditingController _postController = TextEditingController();
  Uint8List? _selectedImage;

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: const Text('منشور جديد'),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          child: const Text('إلغاء', style: TextStyle(color: CupertinoColors.systemGrey)),
          onPressed: () => Navigator.pop(context),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          child: const CupertinoActivityIndicator(),
          onPressed: () {
            if (_postController.text.trim().isNotEmpty) {
              Navigator.pop(context, {
                'content': _postController.text.trim(),
                'image': _selectedImage != null ? base64Encode(_selectedImage!) : null,
              });
            }
          },
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            children: [
              Expanded(
                child: CupertinoTextField(
                  controller: _postController,
                  placeholder: 'وش تفكر فيه اليوم؟...',
                  maxLines: null,
                  expands: true,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E1E),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  style: const TextStyle(color: CupertinoColors.white, fontSize: 18),
                ),
              ),
              const SizedBox(height: 16),
              if (_selectedImage != null) ...[
                Stack(
                  alignment: Alignment.topRight,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(15),
                      child: Image.memory(_selectedImage!, height: 150, width: double.infinity, fit: BoxFit.cover),
                    ),
                    CupertinoButton(
                      padding: const EdgeInsets.all(8),
                      color: CupertinoColors.black.withOpacity(0.6),
                      borderRadius: BorderRadius.circular(30),
                      child: const Icon(CupertinoIcons.xmark, size: 16, color: CupertinoColors.white),
                      onPressed: () => setState(() => _selectedImage = null),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
              Row(
                children: [
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    child: const Icon(CupertinoIcons.camera_fill, size: 28, color: CupertinoColors.white),
                    onPressed: () async {
                      final picker = ImagePicker();
                      final xFile = await picker.pickImage(source: ImageSource.camera);
                      if (xFile != null) {
                        final bytes = await xFile.readAsBytes();
                        setState(() => _selectedImage = bytes);
                      }
                    },
                  ),
                  const SizedBox(width: 16),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    child: const Icon(CupertinoIcons.photo_fill, size: 28, color: CupertinoColors.white),
                    onPressed: () async {
                      final picker = ImagePicker();
                      final xFile = await picker.pickImage(source: ImageSource.gallery);
                      if (xFile != null) {
                        final bytes = await xFile.readAsBytes();
                        setState(() => _selectedImage = bytes);
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class UserSearchScreen extends StatefulWidget {
  final String currentUser;
  const UserSearchScreen({super.key, required this.currentUser});

  @override
  State<UserSearchScreen> createState() => _UserSearchScreenState();
}

class _UserSearchScreenState extends State<UserSearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<UserData> _searchResults = [];
  bool _isSearching = false; // متغير لإظهار دائرة التحميل أثناء البحث
  Future<void> _performSearch(String query) async {
    if (query.trim().isEmpty) {
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
      return;
    }
    final me = getUserData(widget.currentUser);
    
    final lowerQuery = query.toLowerCase().trim();

    setState(() {
      _searchResults = globalUsers.where((u) {
        if (u.isBanned && !me.isAdmin) return false;
        return u.name.toLowerCase().contains(lowerQuery);
      }).toList();
      _isSearching = true;
    });
    try {
      // جلب المستخدمين مباشرة من قاعدة بيانات فايربيز
      final snapshot = await FirebaseFirestore.instance.collection('users').get();
      final serverUsers = snapshot.docs.map((doc) => UserData.fromJson(doc.data())).toList();

      // تحديث القائمة المحلية لتسريع فتح حساباتهم لاحقاً
      for (var u in serverUsers) {
        final index = globalUsers.indexWhere((existing) => existing.name == u.name);
        if (index >= 0) {
          globalUsers[index] = u;
        } else {
          globalUsers.add(u);
        }
      }

      if (mounted) {
        setState(() {
          _searchResults = serverUsers.where((u) {
            if (u.isBanned && !me.isAdmin) return false;
            if (u.name == 'مجهول' || u.name.contains('مستخدم عشوائي')) return false;
            return u.name.toLowerCase().contains(lowerQuery);
          }).toList();
          _isSearching = false;
        });
      }
    } catch (e) {
      print('خطأ في البحث: $e');
      if (mounted) {
        setState(() {
          _isSearching = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(
        middle: Text('بحث عن مستخدم'),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: CupertinoSearchTextField(
                controller: _searchController,
                placeholder: 'ابحث عن اسم المستخدم...',
                onChanged: _performSearch,
                style: const TextStyle(color: CupertinoColors.white),
              ),
            ),
            Expanded(
              child: _isSearching
                  ? const Center(child: CupertinoActivityIndicator()) // دائرة التحميل أثناء البحث
                  : _searchResults.isEmpty && _searchController.text.trim().isNotEmpty
                      ? const Center(child: Text('لا يوجد مستخدم بهذا الاسم', style: TextStyle(color: CupertinoColors.systemGrey)))
                      : _searchResults.isEmpty
                          ? const Center(child: Text('اكتب اسم المستخدم للبحث', style: TextStyle(color: CupertinoColors.systemGrey)))
                          : ListView.builder(
                          itemCount: _searchResults.length,
                          itemBuilder: (context, index) {
                            final user = _searchResults[index];
                            return CupertinoListTile(
                              leading: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  image: user.profileImageBase64 != null
                                      ? DecorationImage(image: MemoryImage(base64Decode(user.profileImageBase64!)), fit: BoxFit.cover)
                                      : const DecorationImage(image: AssetImage('assets/avatar.png'), fit: BoxFit.cover),
                                ),
                              ),
                              title: Row(
                                children: [
                                  Text(user.name, style: const TextStyle(color: CupertinoColors.white)),
                                  if (user.isVerified) ...[
                                    const SizedBox(width: 4),
                                    const Icon(CupertinoIcons.checkmark_seal_fill, color: CupertinoColors.activeBlue, size: 16),
                                  ]
                                ],
                              ),
                              trailing: const CupertinoListTileChevron(),
                              onTap: () {
                                Navigator.of(context).push(CupertinoPageRoute(
                                  builder: (context) => ProfileScreen(username: user.name, currentUser: widget.currentUser),
                                ));
                              },
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// شاشة الاشعارات الخاصة بالمستخدم (للاطلاع على الردود)
// ---------------------------------------------------------------------------
class NotificationsScreen extends StatelessWidget {
  final String currentUser;
  const NotificationsScreen({super.key, required this.currentUser});

  @override
  Widget build(BuildContext context) {
    final mySuggestions = globalSuggestions.where((s) => s.username == currentUser).toList();

    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(
        middle: Text('الإشعارات والردود'),
        previousPageTitle: 'رجوع',
      ),
      child: SafeArea(
        child: mySuggestions.isEmpty
            ? const Center(child: Text('لا توجد لديك إشعارات أو اقتراحات سابقة', style: TextStyle(color: CupertinoColors.systemGrey)))
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: mySuggestions.length,
                itemBuilder: (context, index) {
                  final sug = mySuggestions[index];
                  return Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1E1E),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: CupertinoColors.systemGrey.withOpacity(0.2)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('اقتراحك: ${sug.text}', style: const TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Text(sug.time, style: const TextStyle(color: CupertinoColors.systemGrey, fontSize: 12)),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: sug.isApproved ? CupertinoColors.activeGreen.withOpacity(0.2) : CupertinoColors.systemYellow.withOpacity(0.2),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(sug.isApproved ? 'تمت الموافقة' : 'قيد المراجعة', style: TextStyle(color: sug.isApproved ? CupertinoColors.activeGreen : CupertinoColors.systemYellow, fontSize: 12)),
                            ),
                          ],
                        ),
                        if (sug.adminReply != null) ...[
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 8.0),
                            child: Divider(color: CupertinoColors.systemGrey),
                          ),
                          const Text('رد الإدارة:', style: TextStyle(color: CupertinoColors.activeBlue, fontWeight: FontWeight.bold, fontSize: 14)),
                          const SizedBox(height: 4),
                          Text(sug.adminReply!, style: const TextStyle(color: CupertinoColors.white, fontSize: 14)),
                        ]
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}


// ---------------------------------------------------------------------------
// شاشة "المزيد"
// ---------------------------------------------------------------------------
class MoreScreen extends StatelessWidget {
  final bool isAdmin;
  final String currentUser;
  const MoreScreen({super.key, this.isAdmin = false, required this.currentUser});

  @override
  Widget build(BuildContext context) {
    final me = getUserData(currentUser);
    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(
        middle: Text('المزيد'),
      ),
      child: SafeArea(
        child: ListView(
          children: [
            const SizedBox(height: 20),
            CupertinoListSection.insetGrouped(
              backgroundColor: Colors.transparent,
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E1E),
                borderRadius: BorderRadius.circular(15),
              ),
              children: [
                if (me.isAdmin)
                  CupertinoListTile(
                    leading: const Icon(CupertinoIcons.shield_fill, color: Color(0xFFB39DDB)),
                    title: const Text('لوحة تحكم المشرفين', style: TextStyle(color: CupertinoColors.white)),
                    trailing: const CupertinoListTileChevron(),
                    onTap: () {
                      Navigator.of(context).push(CupertinoPageRoute(builder: (context) => AdminScreen(currentUser: currentUser)));
                    },
                  ),
                CupertinoListTile(
                  leading: const Icon(CupertinoIcons.bell_solid, color: CupertinoColors.activeOrange),
                  title: const Text('الإشعارات والردود', style: TextStyle(color: CupertinoColors.white)),
                  trailing: const CupertinoListTileChevron(),
                  onTap: () {
                    Navigator.of(context).push(CupertinoPageRoute(builder: (context) => NotificationsScreen(currentUser: currentUser)));
                  },
                ),
                CupertinoListTile(
                  leading: const Icon(CupertinoIcons.lightbulb_fill, color: Color(0xFFFFCC80)),
                  title: const Text('اقتراح ميزة', style: TextStyle(color: CupertinoColors.white)),
                  trailing: const CupertinoListTileChevron(),
                  onTap: () {
                    final TextEditingController suggestionController = TextEditingController();
                    showCupertinoDialog(
                      context: context,
                      builder: (context) => CupertinoAlertDialog(
                        title: const Text('اقتراح ميزة'),
                        content: Column(
                          children: [
                            const Text('هل لديك فكرة لتطوير التطبيق؟ شاركنا إياها وسنقوم بالرد عليك!'),
                            const SizedBox(height: 15),
                            CupertinoTextField(
                              controller: suggestionController,
                              placeholder: 'اكتب اقتراحك هنا...',
                              maxLines: 4,
                              style: const TextStyle(color: CupertinoColors.white),
                              decoration: BoxDecoration(
                                color: const Color(0xFF2C2C2C),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              padding: const EdgeInsets.all(8),
                            ),
                          ],
                        ),
                        actions: [
                          CupertinoDialogAction(
                            child: const Text('إلغاء', style: TextStyle(color: CupertinoColors.systemRed)),
                            onPressed: () => Navigator.pop(context),
                          ),
                          CupertinoDialogAction(
                            child: const Text('إرسال', style: TextStyle(color: CupertinoColors.activeBlue)),
                            onPressed: () {
                              if (suggestionController.text.trim().isNotEmpty) {
                                final newSug = SuggestionData(
                                  id: DateTime.now().millisecondsSinceEpoch.toString(),
                                  username: currentUser,
                                  text: suggestionController.text.trim(),
                                  time: 'الآن',
                                );
                                globalSuggestions.add(newSug);
                                saveAppData();
                                saveSuggestionToFirebase(newSug);
                                Navigator.pop(context);
                                showCupertinoDialog(
                                  context: context,
                                  builder: (context) => CupertinoAlertDialog(
                                    title: const Text('تم الإرسال'),
                                    content: const Text('شكراً لك، تم إرسال اقتراحك للإدارة بنجاح. يمكنك متابعة الرد من شاشة الإشعارات.'),
                                    actions: [
                                      CupertinoDialogAction(
                                        child: const Text('حسناً'),
                                        onPressed: () => Navigator.pop(context),
                                      ),
                                    ],
                                  ),
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    );
                  },
                ),
                CupertinoListTile(
                  leading: const Icon(CupertinoIcons.person_alt_circle_fill, color: Color(0xFFA5D6A7)),
                  title: const Text('المطور: فهد العثيم', style: TextStyle(color: CupertinoColors.white)),
                  subtitle: const Text('اضغط هنا لزيارة حساب الإنستقرام', style: TextStyle(color: CupertinoColors.systemGrey)),
                  trailing: const CupertinoListTileChevron(),
                  onTap: () async {
                    final url = Uri.parse('https://instagram.com/ch.52p');
                    if (await canLaunchUrl(url)) {
                      await launchUrl(url);
                    }
                  },
                ),
                CupertinoListTile(
                  leading: const Icon(CupertinoIcons.square_arrow_right, color: Color(0xFFEF9A9A)),
                  title: const Text('تسجيل الخروج', style: TextStyle(color: Color(0xFFEF9A9A))),
                  onTap: () {
                    showCupertinoDialog(
                      context: context,
                      builder: (context) => CupertinoAlertDialog(
                        title: const Text('تسجيل الخروج'),
                        content: const Text('هل أنت متأكد أنك تريد تسجيل الخروج؟'),
                        actions: [
                          CupertinoDialogAction(
                            child: const Text('إلغاء'),
                            onPressed: () => Navigator.pop(context),
                          ),
                          CupertinoDialogAction(
                            isDestructiveAction: true,
                            onPressed: () async {
                              final prefs = await SharedPreferences.getInstance();
                              await prefs.remove('isLoggedIn');
                              await prefs.remove('isAdmin');
                              await prefs.remove('currentUser');
                              await FirebaseAuth.instance.signOut(); // تسجيل الخروج من فايربيز
                              if (!context.mounted) return;
                              Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
                                CupertinoPageRoute(builder: (context) => const LoginScreen()),
                                (route) => false, // تدمير جميع الشاشات السابقة لعدم التمكن من الرجوع
                              );
                            },
                            child: const Text('تسجيل الخروج'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// شاشة تحكم الإدارة (الأدمن) 
// ---------------------------------------------------------------------------
class AdminScreen extends StatefulWidget {
  final String currentUser;
  const AdminScreen({super.key, required this.currentUser});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  int _selectedSegment = 0;

  @override
  Widget build(BuildContext context) {
    final me = getUserData(widget.currentUser);
    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(
        middle: Text('لوحة تحكم الإدارة'),
        previousPageTitle: 'رجوع',
      ),
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: CupertinoSlidingSegmentedControl<int>(
                backgroundColor: const Color(0xFF1E1E1E),
                thumbColor: const Color(0xFF333333),
                groupValue: _selectedSegment,
                children: const {
                  0: Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Text('الاقتراحات', style: TextStyle(color: CupertinoColors.white))),
                  1: Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Text('المستخدمين', style: TextStyle(color: CupertinoColors.white))),
                },
                onValueChanged: (value) {
                  if (value != null) {
                    setState(() {
                      _selectedSegment = value;
                    });
                  }
                },
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _selectedSegment == 0 ? _buildSuggestions() : _buildUsers(me),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuggestions() {
    if (globalSuggestions.isEmpty) {
      return const Center(child: Text('لا توجد اقتراحات جديدة.', style: TextStyle(color: CupertinoColors.systemGrey)));
    }
    return ListView(
      children: [
        CupertinoListSection.insetGrouped(
          children: globalSuggestions.map((sug) {
            return CupertinoListTile(
              title: Text(sug.text, style: const TextStyle(color: CupertinoColors.white)),
              subtitle: Text('من: ${sug.username} - ${sug.time}', style: const TextStyle(color: CupertinoColors.systemGrey)),
              trailing: const CupertinoListTileChevron(),
              onTap: () {
                final TextEditingController replyController = TextEditingController();
                showCupertinoDialog(
                  context: context,
                  builder: (context) => CupertinoAlertDialog(
                    title: const Text('الرد على الاقتراح'),
                    content: Column(
                      children: [
                        Text('اقتراح من ${sug.username}: \n${sug.text}'),
                        const SizedBox(height: 15),
                        CupertinoTextField(
                          controller: replyController,
                          placeholder: 'اكتب ردك هنا...',
                          maxLines: 3,
                          style: const TextStyle(color: CupertinoColors.white),
                          decoration: BoxDecoration(
                            color: const Color(0xFF2C2C2C),
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ],
                    ),
                    actions: [
                      CupertinoDialogAction(
                        child: const Text('إلغاء', style: TextStyle(color: CupertinoColors.systemRed)),
                        onPressed: () => Navigator.pop(context),
                      ),
                      CupertinoDialogAction(
                        child: const Text('موافقة ورد', style: TextStyle(color: CupertinoColors.activeGreen)),
                        onPressed: () {
                          setState(() {
                            sug.adminReply = replyController.text.trim();
                            sug.isApproved = true;
                          });
                          saveAppData();
                        saveSuggestionToFirebase(sug); // حفظ رد الإدارة
                          Navigator.pop(context);
                        },
                      ),
                    ],
                  ),
                );
              },
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildUsers(UserData me) {
    final otherUsers = globalUsers.where((u) => u.name != widget.currentUser).toList();
    if (otherUsers.isEmpty) {
      return const Center(child: Text('لا يوجد مستخدمين آخرين.', style: TextStyle(color: CupertinoColors.systemGrey)));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: otherUsers.length,
      itemBuilder: (context, index) {
        final u = otherUsers[index];
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF1E1E1E),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Container(
                width: 45,
                height: 45,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  image: u.profileImageBase64 != null
                      ? DecorationImage(image: MemoryImage(base64Decode(u.profileImageBase64!)), fit: BoxFit.cover)
                      : const DecorationImage(image: AssetImage('assets/avatar.png'), fit: BoxFit.cover),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(u.name, style: const TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (u.isAdmin) const Text('مشرف', style: TextStyle(color: CupertinoColors.activeBlue, fontSize: 12, fontWeight: FontWeight.bold)),
                        if (u.isAdmin && u.isBanned) const SizedBox(width: 8),
                        if (u.isBanned) const Text('محظور', style: TextStyle(color: CupertinoColors.systemRed, fontSize: 12, fontWeight: FontWeight.bold)),
                      ],
                    )
                  ],
                ),
              ),
              if (me.isAdmin)
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  child: Icon(u.isBanned ? CupertinoIcons.lock_open_fill : CupertinoIcons.lock_fill, color: u.isBanned ? CupertinoColors.activeGreen : CupertinoColors.systemRed),
                  onPressed: () {
                    if (u.isBanned) {
                      showCupertinoDialog(
                        context: context,
                        builder: (context) => CupertinoAlertDialog(
                          title: const Text('فك الحظر'),
                          content: Text('هل أنت متأكد من فك الحظر عن ${u.name}؟'),
                          actions: [
                            CupertinoDialogAction(child: const Text('إلغاء'), onPressed: () => Navigator.pop(context)),
                            CupertinoDialogAction(
                              isDestructiveAction: false,
                              onPressed: () async {
                                setState(() { u.isBanned = false; u.banExpiration = null; });
                                final prefs = await SharedPreferences.getInstance();
                                await prefs.remove('banned_${u.name}');
                                await prefs.remove('banned_until_${u.name}');
                                await prefs.remove('device_banned');
                                saveAppData();
                                saveUserToFirebase(u); // تحديث السيرفر
                                if (context.mounted) Navigator.pop(context);
                              },
                              child: const Text('فك الحظر'),
                            ),
                          ],
                        )
                      );
                    } else {
                      showCupertinoModalPopup(
                        context: context,
                        builder: (context) => CupertinoActionSheet(
                          title: Text('حظر ${u.name}'),
                          message: const Text('اختر مدة الحظر المناسبة'),
                          actions: [
                            CupertinoActionSheetAction(
                              child: const Text('ساعة واحدة'),
                              onPressed: () async { setState(() { u.isBanned = true; u.banExpiration = DateTime.now().add(const Duration(hours: 1)); }); final prefs = await SharedPreferences.getInstance(); await prefs.setString('banned_until_${u.name}', u.banExpiration!.toIso8601String()); saveAppData(); saveUserToFirebase(u); if (context.mounted) Navigator.pop(context); },
                            ),
                            CupertinoActionSheetAction(
                              child: const Text('24 ساعة'),
                              onPressed: () async { setState(() { u.isBanned = true; u.banExpiration = DateTime.now().add(const Duration(days: 1)); }); final prefs = await SharedPreferences.getInstance(); await prefs.setString('banned_until_${u.name}', u.banExpiration!.toIso8601String()); saveAppData(); saveUserToFirebase(u); if (context.mounted) Navigator.pop(context); },
                            ),
                            CupertinoActionSheetAction(
                              child: const Text('أسبوع'),
                              onPressed: () async { setState(() { u.isBanned = true; u.banExpiration = DateTime.now().add(const Duration(days: 7)); }); final prefs = await SharedPreferences.getInstance(); await prefs.setString('banned_until_${u.name}', u.banExpiration!.toIso8601String()); saveAppData(); saveUserToFirebase(u); if (context.mounted) Navigator.pop(context); },
                            ),
                            CupertinoActionSheetAction(
                              child: const Text('شهر'),
                              onPressed: () async { setState(() { u.isBanned = true; u.banExpiration = DateTime.now().add(const Duration(days: 30)); }); final prefs = await SharedPreferences.getInstance(); await prefs.setString('banned_until_${u.name}', u.banExpiration!.toIso8601String()); saveAppData(); saveUserToFirebase(u); if (context.mounted) Navigator.pop(context); },
                            ),
                            CupertinoActionSheetAction(
                              isDestructiveAction: true,
                              child: const Text('حظر نهائي وحظر الجهاز'),
                              onPressed: () async { setState(() { u.isBanned = true; u.banExpiration = null; }); final prefs = await SharedPreferences.getInstance(); await prefs.setString('banned_until_${u.name}', 'permanent'); await prefs.setBool('device_banned', true); saveAppData(); saveUserToFirebase(u); if (context.mounted) Navigator.pop(context); },
                            ),
                          ],
                          cancelButton: CupertinoActionSheetAction(
                            child: const Text('إلغاء'),
                            onPressed: () => Navigator.pop(context),
                          ),
                        )
                      );
                    }
                  },
                ),
              const SizedBox(width: 8),
              if (me.isSuperAdmin)
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  child: Icon(u.isAdmin ? CupertinoIcons.person_badge_minus : CupertinoIcons.person_badge_plus, color: u.isAdmin ? CupertinoColors.systemOrange : CupertinoColors.activeBlue),
                  onPressed: () {
                    showCupertinoDialog(
                      context: context,
                      builder: (context) => CupertinoAlertDialog(
                        title: Text(u.isAdmin ? 'سحب الإشراف' : 'تعيين مشرف'),
                        content: Text(u.isAdmin ? 'هل تريد سحب صلاحيات الإشراف من ${u.name}؟' : 'هل تريد تعيين ${u.name} كمشرف؟'),
                        actions: [
                          CupertinoDialogAction(child: const Text('إلغاء'), onPressed: () => Navigator.pop(context)),
                          CupertinoDialogAction(
                            isDestructiveAction: u.isAdmin,
                            onPressed: () async {
                              setState(() => u.isAdmin = !u.isAdmin);
                              final prefs = await SharedPreferences.getInstance();
                              await prefs.setBool('admin_${u.name}', u.isAdmin);
                              saveAppData();
                              saveUserToFirebase(u); // تحديث السيرفر
                              if (context.mounted) Navigator.pop(context);
                            },
                            child: Text(u.isAdmin ? 'سحب الإشراف' : 'تعيين'),
                          ),
                        ],
                      )
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}