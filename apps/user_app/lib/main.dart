import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'auth_screen.dart';
import 'draft_review_screen.dart';
import 'live_sync_review_room_screen.dart';
import 'my_orders_screen.dart';
import 'online_editors_screen.dart';
import 'order_timeline_screen.dart';
import 'rapid_studio_screen.dart';
import 'user_profile_screen.dart';
import 'config/api_config.dart';
import 'navigation/app_navigation.dart';
import 'services/auth_http.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
  ));
  runApp(const EditGoApp());
}

class EditGoApp extends StatefulWidget {
  const EditGoApp({super.key});

  @override
  State<EditGoApp> createState() => _EditGoAppState();
}

class _EditGoAppState extends State<EditGoApp> {
  @override
  void initState() {
    super.initState();
    AuthHttp.onUnauthorized = _handleSessionExpired;
  }

  Future<void> _handleSessionExpired() async {
    const storage = FlutterSecureStorage();
    try {
      await storage.deleteAll();
    } catch (_) {}
    final nav = AppNavigation.navigatorKey.currentState;
    if (nav == null) return;
    nav.pushAndRemoveUntil(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/auth'),
        builder: (_) => const AuthScreen(),
      ),
      (_) => false,
    );
    final ctx = AppNavigation.navigatorKey.currentContext;
    if (ctx != null && ctx.mounted) {
      ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF991B1B),
          content: Text('Session expired. Please sign in again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EditGo Studio',
      navigatorKey: AppNavigation.navigatorKey,
      navigatorObservers: [AppNavigation.routeObserver],
      builder: (_, child) => _OfflineStatusOverlay(
        isOffline: AuthHttp.isOffline,
        child: child ?? const SizedBox.shrink(),
      ),
      theme: ThemeData(
        brightness: Brightness.light,
        scaffoldBackgroundColor: const Color(0xFFF6F2EA),
        pageTransitionsTheme: AppNavigation.pageTransitionsTheme,
        appBarTheme: const AppBarTheme(
          systemOverlayStyle: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
          ),
        ),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFE11D48),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const AuthCheckScreen(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class _OfflineStatusOverlay extends StatelessWidget {
  final Widget child;
  final ValueNotifier<bool> isOffline;

  const _OfflineStatusOverlay({required this.child, required this.isOffline});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: isOffline,
      builder: (_, offline, c) {
        if (!offline) return c!;
        return Stack(
          children: [
            c!,
            Positioned(
              left: 16,
              right: 16,
              top: 0,
              child: SafeArea(
                bottom: false,
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF991B1B),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 3))],
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.wifi_off_rounded, color: Colors.white, size: 15),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'No internet connection • Waiting to reconnect',
                            style: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      child: child,
    );
  }
}

class AuthCheckScreen extends StatefulWidget {
  const AuthCheckScreen({super.key});

  @override
  State<AuthCheckScreen> createState() => _AuthCheckScreenState();
}

class _AuthCheckScreenState extends State<AuthCheckScreen> {
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  @override
  void initState() {
    super.initState();
    _checkToken();
  }

  Future<void> _checkToken() async {
    final token = await _storage.read(key: 'jwt_token');
    if (token == null || token.isEmpty) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const AuthScreen()),
      );
      return;
    }

    try {
      final res = await AuthHttp.get(
        Uri.parse('${ApiConfig.baseUrl}/api/auth/me'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 90));

      if (!mounted) return;
      if (res.statusCode == 200) {
        final me = jsonDecode(res.body);
        final role = (me['role'] ?? 'ROLE_USER').toString();
        if (role == 'ROLE_EDITOR') {
          await _storage.deleteAll();
          if (!mounted) return;
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const AuthScreen()),
          );
          return;
        }
        await _storage.write(key: 'user_name', value: (me['name'] ?? '').toString());
        await _storage.write(key: 'user_email', value: (me['email'] ?? '').toString());
        await _storage.write(key: 'user_role', value: role);
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomePage()),
        );
      } else {
        await _storage.deleteAll();
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const AuthScreen()),
        );
      }
    } catch (_) {
      final email = await _storage.read(key: 'user_email');
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => (email != null && email.isNotEmpty) ? const HomePage() : const AuthScreen(),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xFFFF9800),
      body: Center(
        child: CircularProgressIndicator(color: Colors.white),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  static const _canvasBg = Color(0xFFF6F2EA);
  static const _cardBg = Colors.white;
  static const _innerBg = Color(0xFFEFE9DC);
  static const _border = Color(0xFFE7E0D3);
  static const _ink = Color(0xFF141414);
  static const _muted = Color(0xFF646058);
  static const _accent = Color(0xFFE11D48);
  static const _gold = Color(0xFFF59E0B);

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  String _userName = '';
  String _userEmail = '';
  final String _searchQuery = '';
  List<dynamic> _myOrders = [];
  List<dynamic> _allCompletedOrders = [];
  List<dynamic> _deals = [];
  List<dynamic> _trending = [];
  List<dynamic> _editors = [];
  List<dynamic> _promos = [];
  List<Map<String, dynamic>> _services = [];
  Map<String, dynamic>? _activeOrderLiveRoom;
  bool _isLoadingData = true;
  String? _backendError;
  int _navIndex = 0;
  int _tabRefreshTick = 0;
  final TabHistoryController _tabHistory = TabHistoryController(homeTab: 0);

  void _switchTab(int index) {
    if (!mounted) return;
    setState(() {
      if (index == 2 || index == 4) _tabRefreshTick++;
      _tabHistory.pushTab(index);
      _navIndex = index;
    });
    if (index == 0) _loadAllHomeData();
    if (index == 1) _fetchServices();
  }

  void _handleHomeBack() {
    AppNavigation.handleRootBack(
      context,
      appTitle: 'EditGo',
      tryPopNested: () {
        if (_tabHistory.canPop) {
          final prevTab = _tabHistory.pop();
          setState(() => _navIndex = prevTab);
          return true;
        }
        return false;
      },
    );
  }

  IconData _serviceIcon(String? name) {
    switch (name) {
      case 'phone_iphone': return Icons.phone_iphone_rounded;
      case 'play_arrow': return Icons.play_circle_fill_rounded;
      case 'movie_creation': return Icons.movie_creation_rounded;
      case 'favorite': return Icons.favorite_rounded;
      case 'mic': return Icons.mic_rounded;
      case 'slow_motion': return Icons.slow_motion_video_rounded;
      case 'image': return Icons.photo_library_rounded;
      case 'campaign': return Icons.campaign_rounded;
      case 'shopping_bag': return Icons.shopping_bag_rounded;
      case 'video_camera_back': return Icons.videocam_rounded;
      case 'card_giftcard': return Icons.card_giftcard_rounded;
      case 'auto_awesome': return Icons.auto_awesome_rounded;
      default: return Icons.movie_filter_rounded;
    }
  }

  Color _parseHexColor(String? hex, Color fallback) {
    if (hex == null || hex.isEmpty) return fallback;
    final clean = hex.replaceFirst('0x', '').replaceFirst('#', '');
    final val = int.tryParse(clean, radix: 16);
    return val != null ? Color(val) : fallback;
  }

  Timer? _livePollTimer;

  void _startLivePoll() {
    _livePollTimer?.cancel();
    _livePollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) {
        _fetchServices();
        _fetchEditors();
        _fetchOrders();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAllHomeData();
    _startLivePoll();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _livePollTimer?.cancel();
    } else if (state == AppLifecycleState.resumed) {
      _startLivePoll();
      _loadAllHomeData();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _livePollTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadAllHomeData() async {
    if (mounted) {
      setState(() {
        _isLoadingData = true;
        _backendError = null;
      });
    }
    _userName = await _storage.read(key: 'user_name') ?? '';
    _userEmail = await _storage.read(key: 'user_email') ?? '';
    final token = await _storage.read(key: 'jwt_token');
    if (token != null && token.isNotEmpty) {
      try {
        final meRes = await AuthHttp.get(
          Uri.parse('${ApiConfig.baseUrl}/api/auth/me'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 30));
        if (meRes.statusCode == 200) {
          final me = jsonDecode(meRes.body);
          _userName = (me['name'] ?? _userName).toString();
          _userEmail = (me['email'] ?? _userEmail).toString();
          await _storage.write(key: 'user_name', value: _userName);
          await _storage.write(key: 'user_email', value: _userEmail);
        }
      } catch (_) {}
    }

    await Future.wait([
      _fetchServices(),
      _fetchProducts(),
      _fetchEditors(),
      _fetchPromos(),
      _fetchOrders(),
    ]);
    if (mounted) {
      setState(() => _isLoadingData = false);
    }
  }

  Future<void> _fetchServices() async {
    try {
      final res = await AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/services')).timeout(const Duration(seconds: 30));
      if (res.statusCode == 200 && mounted) {
        final List<dynamic> data = json.decode(res.body);
        setState(() {
          _services = data.map((e) => Map<String, dynamic>.from(e)).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _fetchProducts() async {
    try {
      final dealsRes = await AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/products/deals')).timeout(const Duration(seconds: 30));
      final trendingRes = await AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/products/trending')).timeout(const Duration(seconds: 30));
      if (dealsRes.statusCode == 200 && trendingRes.statusCode == 200 && mounted) {
        setState(() {
          _deals = json.decode(dealsRes.body);
          _trending = json.decode(trendingRes.body);
        });
      }
    } catch (_) {
      if (mounted) setState(() => _backendError = 'Cannot connect to backend (${ApiConfig.baseUrl})');
    }
  }

  Future<void> _fetchEditors() async {
    try {
      final res = await AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/editors')).timeout(const Duration(seconds: 30));
      if (res.statusCode == 200 && mounted) {
        final List<dynamic> list = json.decode(res.body);
        list.sort((a, b) {
          int rank(dynamic e) {
            if (e['isOnline'] == false) return 2;
            final s = (e['status'] ?? 'ONLINE').toString().toUpperCase();
            if (s == 'OFFLINE') return 2;
            if (s == 'BUSY') return 1;
            return 0;
          }
          final c = rank(a).compareTo(rank(b));
          if (c != 0) return c;
          return ((b['rating'] ?? 0) as num).compareTo((a['rating'] ?? 0) as num);
        });
        setState(() => _editors = list);
      }
    } catch (_) {
      if (mounted) setState(() => _backendError = 'Cannot connect to backend (${ApiConfig.baseUrl})');
    }
  }

  Future<void> _fetchPromos() async {
    try {
      final res = await AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/promos')).timeout(const Duration(seconds: 30));
      if (res.statusCode == 200 && mounted) {
        setState(() => _promos = json.decode(res.body));
      }
    } catch (_) {}
  }

  Future<void> _fetchOrders() async {
    try {
      if (_userEmail.isNotEmpty) {
        final myRes = await AuthHttp
            .get(Uri.parse('${ApiConfig.baseUrl}/api/orders/customer/${Uri.encodeComponent(_userEmail)}'))
            .timeout(const Duration(seconds: 30));
        if (myRes.statusCode == 200 && mounted) {
          final List<dynamic> mine = json.decode(myRes.body);
          Map<String, dynamic>? activeRoom;
          final ongoing = mine.where((o) => o['status'] != 'COMPLETED' && o['status'] != 'CANCELLED').toList();
          if (ongoing.isNotEmpty) {
            final ordNum = (ongoing.first['orderNumber'] ?? '').toString();
            if (ordNum.isNotEmpty) {
              try {
                final rRes = await AuthHttp
                    .get(Uri.parse('${ApiConfig.baseUrl}/api/orders/$ordNum/sync-room'))
                    .timeout(const Duration(seconds: 30));
                if (rRes.statusCode == 200) {
                  activeRoom = Map<String, dynamic>.from(json.decode(rRes.body));
                }
              } catch (_) {}
            }
          }
          if (mounted) {
            setState(() {
              _myOrders = mine;
              _activeOrderLiveRoom = activeRoom;
            });
          }
        }
      }
      final allRes = await AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/orders')).timeout(const Duration(seconds: 30));
      if (allRes.statusCode == 200 && mounted) {
        final List<dynamic> all = json.decode(allRes.body);
        setState(() {
          _allCompletedOrders = all
              .where((o) =>
                  o['status'] == 'COMPLETED' ||
                  (o['reviewFeedback'] != null && o['reviewFeedback'].toString().trim().isNotEmpty))
              .toList();
        });
      }
    } catch (_) {}
  }

  void _openRapidStudio({
    String category = 'Insta Reels',
    int price = 25,
    int? minPrice,
    int? maxPrice,
    int? maxDurationSeconds,
    Map<String, dynamic>? editor,
    String? promoCode,
  }) {
    Map<String, dynamic>? matchedSvc;
    for (final s in _services) {
      if ((s['title'] ?? '').toString().toLowerCase() == category.toLowerCase()) {
        matchedSvc = s;
        break;
      }
    }
    final resolvedMin = minPrice ?? ((matchedSvc?['minPrice'] ?? matchedSvc?['basePrice'] ?? price) as num).toInt();
    final resolvedMax = maxPrice ?? ((matchedSvc?['maxPrice'] ?? (resolvedMin + 40)) as num).toInt();
    final resolvedMaxSec = maxDurationSeconds ?? ((matchedSvc?['maxDurationSeconds'] ?? 180) as num).toInt();

    AppNavigation.pushUnique(
      context,
      routeName: 'rapid-studio/$category',
      builder: (_) => RapidStudioScreen(
        categoryName: category,
        basePrice: resolvedMin,
        minPrice: resolvedMin,
        maxPrice: resolvedMax,
        maxDurationSeconds: resolvedMaxSec,
        initialEditor: editor,
        initialPromoCode: promoCode,
      ),
    ).then((_) => _loadAllHomeData());
  }

  void _openEditorsDirectory([String category = 'Insta Reels']) {
    AppNavigation.pushUnique(
      context,
      routeName: 'editors-dir/$category',
      builder: (_) => OnlineEditorsScreen(
        categoryName: category,
        onSelectEditor: (e) {
          _openRapidStudio(category: category, price: 79, editor: e);
        },
      ),
    ).then((_) => _loadAllHomeData());
  }

  @override
  Widget build(BuildContext context) {
    final onlineEditorsCount = _editors.where((e) => e['isOnline'] != false && (e['status'] ?? 'ONLINE').toString().toUpperCase() != 'OFFLINE').length;
    final activeOrders = _myOrders.where((o) => o['status'] != 'COMPLETED' && o['status'] != 'CANCELLED').toList();

    final q = _searchQuery.trim().toLowerCase();
    final filteredServices = q.isEmpty
        ? _services
        : _services.where((s) => s['title'].toString().toLowerCase().contains(q)).toList();
    final filteredEditors = q.isEmpty
        ? _editors
        : _editors.where((e) {
            final text = '${e['name']} ${e['specialty']} ${e['software']} ${e['languages']}'.toLowerCase();
            return text.contains(q);
          }).toList();

    final initials = _userName.trim().isNotEmpty
        ? _userName.trim().split(' ').map((e) => e.isNotEmpty ? e[0].toUpperCase() : '').take(2).join()
        : 'U';

    final stackIndex = _navIndex.clamp(0, 4);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleHomeBack();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
      backgroundColor: _canvasBg,
      appBar: _navIndex == 0
          ? PreferredSize(
        preferredSize: const Size.fromHeight(68),
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0D0D0D), Color(0xFF171717)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: const Border(bottom: BorderSide(color: Color(0xFF262626), width: 1)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A1A1A),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _gold.withValues(alpha: 0.45), width: 1.1),
                    ),
                    child: const Icon(Icons.movie_creation_rounded, color: _gold, size: 19),
                  ),
                  const SizedBox(width: 10),
                  const Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'EditGo',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.2,
                          height: 1.1,
                        ),
                      ),
                      SizedBox(height: 1),
                      Text(
                        'INSTANT VIDEO STUDIO',
                        style: TextStyle(
                          color: _gold,
                          fontSize: 8.8,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.9,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: () => _switchTab(4),
                    child: Container(
                      padding: const EdgeInsets.all(1.5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: _gold.withValues(alpha: 0.75), width: 1.4),
                      ),
                      child: CircleAvatar(
                        radius: 16,
                        backgroundColor: const Color(0xFF1F1F1F),
                        child: Text(
                          initials,
                          style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 12.5),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      )
          : null,
      body: EdgeSwipeBackScope(
        enabled: true,
        onSwipeBack: _handleHomeBack,
        child: IndexedStack(
        index: stackIndex,
        children: [
          RefreshIndicator(
        color: _accent,
        onRefresh: _loadAllHomeData,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_backendError != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFCA5A5)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.cloud_off_rounded, color: Color(0xFFB91C1C), size: 18),
                          const SizedBox(width: 8),
                          Expanded(child: Text(_backendError!, style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12, fontWeight: FontWeight.w600))),
                          TextButton(onPressed: _loadAllHomeData, child: const Text('Retry')),
                        ],
                      ),
                    ),

                  // 1. ZOMATO-STYLE LIVE ACTIVE ORDER TRACKER (When user has an ongoing order)
                  if (activeOrders.isNotEmpty) ...[
                    _buildLiveOrderTracker(Map<String, dynamic>.from(activeOrders.first)),
                    if (_activeOrderLiveRoom != null &&
                        ((_activeOrderLiveRoom!['liveStreamStatus'] == 'REQUESTED' &&
                                _activeOrderLiveRoom!['requestedByRole'] == 'EDITOR') ||
                            _activeOrderLiveRoom!['liveStreamStatus'] == 'LIVE')) ...[
                      const SizedBox(height: 10),
                      _buildIncomingLiveInviteBanner(
                        Map<String, dynamic>.from(activeOrders.first),
                        _activeOrderLiveRoom!,
                      ),
                    ],
                    const SizedBox(height: 16),
                  ],

                  // 2. RAPID STUDIO HERO CTA (If no active order, invite instant upload)
                  if (activeOrders.isEmpty && q.isEmpty) ...[
                    _buildHeroQuickStartCard(onlineEditorsCount),
                    const SizedBox(height: 16),
                  ],

                  // 3. CLICKABLE PROMOS FROM DB (/api/promos) -> Auto-apply in Rapid Studio!
                  if (_promos.isNotEmpty && q.isEmpty) ...[
                    const Text('Instant Studio Offers', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 118,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemCount: _promos.length,
                        itemBuilder: (_, idx) {
                          final promo = Map<String, dynamic>.from(_promos[idx]);
                          final code = (promo['code'] ?? 'EDITGO50').toString();
                          final disc = (promo['discountAmount'] is num) ? (promo['discountAmount'] as num).toInt() : 50;
                          final minAmt = (promo['minOrderAmount'] is num) ? (promo['minOrderAmount'] as num).toInt() : 150;
                          final colors = [const Color(0xFFE11D48), const Color(0xFF0D9488), const Color(0xFF18181B)];
                          return _buildClickablePromoCard(code, disc, minAmt, colors[idx % colors.length]);
                        },
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],

                  // 4. EDIT BY CATEGORY (Direct to Rapid Studio — Top 9 in 3x3 + View All)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Pick Your Edit Style', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
                      TextButton(
                        onPressed: () => _switchTab(1),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          _services.length > 9 ? 'View All (${_services.length}) →' : 'View All →',
                          style: const TextStyle(color: _accent, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (filteredServices.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: _border)),
                      child: const Text('No edit styles match your search.', style: TextStyle(color: _muted, fontSize: 12.5)),
                    )
                  else
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cols = constraints.maxWidth >= 720 ? 6 : 3;
                        final homeList = q.isEmpty ? filteredServices.take(9).toList() : filteredServices;
                        return GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: homeList.length,
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: cols,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            childAspectRatio: cols == 6 ? 0.78 : 0.71,
                          ),
                          itemBuilder: (_, idx) {
                            final item = homeList[idx];
                            final minP = (item['minPrice'] ?? item['basePrice'] ?? 25) as num;
                            final maxP = (item['maxPrice'] ?? (minP + 40)) as num;
                            final maxSec = (item['maxDurationSeconds'] ?? 180) as num;
                            return _buildServiceTile(
                              (item['title'] ?? 'Video Edit').toString(),
                              minP.toInt(),
                              maxP.toInt(),
                              maxSec.toInt(),
                              '${item['etaMinutes'] ?? 20}m',
                              _serviceIcon(item['iconName']?.toString()),
                              _parseHexColor(item['bgColorHex']?.toString(), const Color(0xFFFFE4E6)),
                              _parseHexColor(item['fgColorHex']?.toString(), const Color(0xFFBE123C)),
                              imageUrl: item['imageUrl']?.toString(),
                            );
                          },
                        );
                      },
                    ),

                  const SizedBox(height: 20),

                  // 4. ASTRO-STYLE LIVE VERIFIED EDITORS (100% from /api/editors)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Verified Editors Live', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
                      TextButton(
                        onPressed: () => _switchTab(3),
                        child: const Text('View All →', style: TextStyle(color: _accent, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 204,
                    child: _isLoadingData && filteredEditors.isEmpty
                        ? const Center(child: CircularProgressIndicator(color: _accent))
                        : filteredEditors.isEmpty
                            ? Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(14), border: Border.all(color: _border)),
                                alignment: Alignment.center,
                                child: Text(
                                  q.isNotEmpty
                                      ? 'No editors match "$q".'
                                      : 'No live editors online right now. Log in via Editor App to appear live.',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: _muted, fontSize: 12.5),
                                ),
                              )
                            : LayoutBuilder(
                                builder: (_, box) {
                                  final singleCardW = (box.maxWidth).clamp(260.0, 380.0);
                                  return ListView.builder(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: filteredEditors.length,
                                    itemBuilder: (_, idx) => _buildLiveEditorCard(
                                      Map<String, dynamic>.from(filteredEditors[idx]),
                                      cardWidth: filteredEditors.length == 1 ? singleCardW : 272.0,
                                    ),
                                  );
                                },
                              ),
                  ),

                  const SizedBox(height: 20),

                  // 6. POPEYES-STYLE "MUST TRY" STORY BANNER FOR REAL DB PACKAGES (/api/products/deals & trending)
                  if ((_deals.isNotEmpty || _trending.isNotEmpty) && q.isEmpty) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Popular Edit Packages', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
                        Text(
                          'Limited Studio Deals',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _accent),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _MustTryPackageStoryBanner(
                      packages: _mergedUniquePackages(),
                      onSelectPackage: (cat, priceInt) => _openRapidStudio(category: cat, price: priceInt),
                    ),
                    const SizedBox(height: 20),
                  ],

                  // 7. HOW IT WORKS (3 Glossy 3D Colorful Studio Cards)
                  if (q.isEmpty) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('How EditGo Works', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
                        Text(
                          '3 Simple Steps',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _accent),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LayoutBuilder(
                      builder: (_, box) {
                        final w = box.maxWidth;
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _stepItem(
                                    stepNo: '01',
                                    icon: Icons.cloud_upload_rounded,
                                    title: 'Upload Clip',
                                    sub: 'Pick style & clip',
                                    gradColors: const [Color(0xFFFDE047), Color(0xFFF59E0B)],
                                    titleColor: const Color(0xFF5D1049),
                                    subColor: const Color(0xFF78350F),
                                    badgeBg: Colors.white,
                                    iconColor: const Color(0xFFD97706),
                                    onTap: _openRapidStudio,
                                  ),
                                  const SizedBox(width: 6),
                                  _stepItem(
                                    stepNo: '02',
                                    icon: Icons.content_cut_rounded,
                                    title: 'Pro Edits Live',
                                    sub: 'Watch party & chat',
                                    gradColors: const [Color(0xFFFB7185), Color(0xFFE11D48)],
                                    titleColor: Colors.white,
                                    subColor: const Color(0xFFFFE4E6),
                                    badgeBg: Colors.white,
                                    iconColor: const Color(0xFFE11D48),
                                    onTap: () => _switchTab(2),
                                  ),
                                  const SizedBox(width: 6),
                                  _stepItem(
                                    stepNo: '03',
                                    icon: Icons.verified_rounded,
                                    title: '4K Delivery',
                                    sub: 'Approve in ~20m',
                                    gradColors: const [Color(0xFF34D399), Color(0xFF059669)],
                                    titleColor: Colors.white,
                                    subColor: const Color(0xFFD1FAE5),
                                    badgeBg: Colors.white,
                                    iconColor: const Color(0xFF059669),
                                    onTap: () => _switchTab(2),
                                  ),
                                ],
                              ),
                            ),
                            Positioned(
                              left: (w / 3) - 14,
                              top: 40,
                              child: IgnorePointer(child: _stepArrowOrb(const Color(0xFFE11D48))),
                            ),
                            Positioned(
                              left: (w * 2 / 3) - 12,
                              top: 40,
                              child: IgnorePointer(child: _stepArrowOrb(const Color(0xFF059669))),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 20),
                  ],

                  // 8. VERIFIED CLIENT REVIEWS (From Completed DB Orders)
                  Builder(
                    builder: (_) {
                      final totalReviews = _allCompletedOrders.length;
                      double avgRating = 5.0;
                      if (totalReviews > 0) {
                        final sum = _allCompletedOrders.fold<double>(
                          0.0,
                          (acc, o) => acc + ((o['rating'] is num) ? (o['rating'] as num).toDouble() : 5.0),
                        );
                        avgRating = sum / totalReviews;
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Verified Client Reviews', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
                              if (totalReviews > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.star_rounded, color: Color(0xFFD97706), size: 14),
                                      const SizedBox(width: 3),
                                      Text(
                                        '${avgRating.toStringAsFixed(1)} • $totalReviews ${totalReviews == 1 ? 'Review' : 'Reviews'}',
                                        style: const TextStyle(color: Color(0xFF92400E), fontSize: 11, fontWeight: FontWeight.w800),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (_allCompletedOrders.isEmpty)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(14), border: Border.all(color: _border)),
                              child: const Text('Completed client reviews will appear here after order approval.', style: TextStyle(color: _muted, fontSize: 12.5)),
                            )
                          else if (totalReviews == 1)
                            _buildReviewCard(Map<String, dynamic>.from(_allCompletedOrders.first), isSingleFullWidth: true)
                          else
                            SizedBox(
                              height: 152,
                              child: ListView.builder(
                                scrollDirection: Axis.horizontal,
                                itemCount: _allCompletedOrders.length,
                                itemBuilder: (_, idx) => _buildReviewCard(
                                  Map<String, dynamic>.from(_allCompletedOrders[idx]),
                                  isSingleFullWidth: false,
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
          _AllEditStylesPage(
            styles: _services,
            embeddedInTab: true,
            buildTile: (item, onBeforeSelect) => _buildStyleCardFromMap(item, onBeforeSelect),
          ),
          MyOrdersScreen(
            key: ValueKey('orders-$_tabRefreshTick'),
            embeddedInTab: true,
          ),
          OnlineEditorsScreen(
            embeddedInTab: true,
            categoryName: 'Insta Reels',
            onSelectEditor: (e) => _openRapidStudio(category: 'Insta Reels', price: 79, editor: e),
          ),
          UserProfileScreen(
            key: ValueKey('profile-$_tabRefreshTick'),
            embeddedInTab: true,
            onSwitchTab: _switchTab,
          ),
        ],
      ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF0D0D0D),
          border: Border(top: BorderSide(color: Color(0xFF262626))),
        ),
        child: BottomNavigationBar(
          currentIndex: _navIndex,
          backgroundColor: const Color(0xFF0D0D0D),
          elevation: 0,
          selectedItemColor: _gold,
          unselectedItemColor: const Color(0xFF9CA3AF),
          showUnselectedLabels: true,
          type: BottomNavigationBarType.fixed,
          selectedFontSize: 11,
          unselectedFontSize: 10.5,
          selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w800),
          onTap: _switchTab,
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.home_rounded), label: 'Home'),
            BottomNavigationBarItem(icon: Icon(Icons.grid_view_rounded), label: 'Categories'),
            BottomNavigationBarItem(icon: Icon(Icons.receipt_long_rounded), label: 'My Orders'),
            BottomNavigationBarItem(icon: Icon(Icons.people_alt_rounded), label: 'Editors'),
            BottomNavigationBarItem(icon: Icon(Icons.person_outline_rounded), label: 'Profile'),
          ],
        ),
      ),
    ),
    ),
    );
  }

  Widget _buildIncomingLiveInviteBanner(Map<String, dynamic> ord, Map<String, dynamic> room) {
    final ordNum = (ord['orderNumber'] ?? '').toString();
    final isLive = room['liveStreamStatus'] == 'LIVE';
    final inviter = (room['requestedByName'] ?? ord['assignedEditorName'] ?? 'Editor').toString();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isLive ? const Color(0xFFECFDF5) : const Color(0xFFFFE4E6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isLive ? const Color(0xFF15803D) : const Color(0xFFBE123C),
          width: 1.5,
        ),
      ),
      child: Row(
        children: [
          Icon(
            isLive ? Icons.sensors_rounded : Icons.podcasts_rounded,
            color: isLive ? const Color(0xFF15803D) : const Color(0xFFBE123C),
            size: 24,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isLive
                      ? '🟢 Live Stream Active • #$ordNum'
                      : '🔴 $inviter invited you to Live Stream!',
                  style: const TextStyle(color: _ink, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 2),
                Text(
                  isLive ? 'Tap Join Live to watch & chat together' : 'Tap Accept & Join to start live session',
                  style: const TextStyle(color: _muted, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: () async {
              if (!isLive) {
                try {
                  await AuthHttp.post(
                    Uri.parse('${ApiConfig.baseUrl}/api/orders/$ordNum/sync-room/accept-live'),
                    headers: {'Content-Type': 'application/json'},
                    body: jsonEncode({
                      'role': 'CLIENT',
                      'name': _userName.isNotEmpty ? _userName : 'Client',
                      'controllerRole': 'CLIENT',
                    }),
                  );
                } catch (_) {}
              }
              if (!mounted) return;
              AppNavigation.pushUnique(
                context,
                routeName: 'watch-party/$ordNum',
                builder: (_) => LiveSyncReviewRoomScreen(
                  order: ord,
                  currentRole: 'CLIENT',
                  currentUserName: _userName.isNotEmpty ? _userName : 'Client',
                ),
              ).then((_) => _loadAllHomeData());
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF15803D),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              elevation: 0,
            ),
            child: Text(isLive ? 'Join Live' : 'Accept & Join', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildLiveOrderTracker(Map<String, dynamic> ord) {
    final ordNum = (ord['orderNumber'] ?? '').toString();
    final status = (ord['status'] ?? 'IN_PROGRESS').toString();
    final editor = (ord['assignedEditorName'] ?? 'Matching Editor').toString();
    final cat = (ord['categoryName'] ?? 'Reel').toString();
    final isDraftReady = status == 'DRAFT_SUBMITTED' || status == 'CUSTOMER_REVIEW';

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () {
        if (isDraftReady) {
          AppNavigation.pushUnique(
            context,
            routeName: 'draft-review/$ordNum',
            builder: (_) => DraftReviewScreen(orderData: ord),
          ).then((_) => _loadAllHomeData());
        } else {
          AppNavigation.pushUnique(
            context,
            routeName: 'order-timeline/$ordNum',
            builder: (_) => OrderTimelineScreen(orderData: ord),
          ).then((_) => _loadAllHomeData());
        }
      },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isDraftReady
                ? [const Color(0xFF15803D), const Color(0xFF166534)]
                : [const Color(0xFF0F172A), const Color(0xFFE11D48)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(color: const Color(0xFF3E2A1E).withValues(alpha: 0.14), blurRadius: 14, offset: const Offset(0, 5)),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(12)),
              child: Icon(isDraftReady ? Icons.rate_review_rounded : Icons.sensors_rounded, color: _cardBg, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isDraftReady
                        ? 'DRAFT READY FOR REVIEW • #$ordNum'
                        : (status == 'ASSIGNED'
                            ? 'WAITING EDITOR ACCEPT • #$ordNum'
                            : (status == 'MATCHING' || status == 'CREATED' || status == 'PENDING_MATCH'
                                ? 'FINDING LIVE EDITOR • #$ordNum'
                                : 'LIVE EDIT IN PROGRESS • #$ordNum')),
                    style: const TextStyle(color: _cardBg, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.6),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '$cat with $editor',
                    style: const TextStyle(color: _cardBg, fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(10)),
              child: Text(
                isDraftReady ? 'Review →' : 'Track →',
                style: TextStyle(color: isDraftReady ? const Color(0xFF15803D) : _accent, fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroQuickStartCard(int onlineCount) {
    final hasOnline = onlineCount > 0;
    return LayoutBuilder(
      builder: (_, box) {
        final isWide = box.maxWidth >= 540;
        final artWidth = isWide ? 225.0 : 172.0;
        final rightContentPad = isWide ? 220.0 : 132.0;

        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF090F26).withValues(alpha: 0.34),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
              BoxShadow(
                color: const Color(0xFFE11D48).withValues(alpha: 0.22),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Container(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFF18181B),
                    Color(0xFF2C1309),
                    Color(0xFF140D0B),
                  ],
                  stops: [0.0, 0.52, 1.0],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.16),
                  width: 1.2,
                ),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Stack(
                children: [
                  // Cool electric-blue studio backlight behind 3D objects
                  Positioned(
                    right: -24,
                    top: -24,
                    child: Container(
                      width: 210,
                      height: 210,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            const Color(0xFFF43F5E).withValues(alpha: 0.30),
                            const Color(0xFFE11D48).withValues(alpha: 0.08),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                  // 3D Glossy Studio Illustration blended seamlessly on right
                  Positioned(
                    right: isWide ? 8 : -6,
                    top: 0,
                    bottom: 0,
                    width: artWidth,
                    child: ShaderMask(
                      shaderCallback: (bounds) => const LinearGradient(
                        colors: [
                          Colors.transparent,
                          Colors.white,
                          Colors.white,
                        ],
                        stops: [0.0, 0.30, 1.0],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ).createShader(bounds),
                      blendMode: BlendMode.dstIn,
                      child: Image.asset(
                        'assets/images/hero_studio_3d.jpg',
                        fit: BoxFit.cover,
                        alignment: Alignment.center,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                  // Left scrim for razor-sharp readability over artwork edge
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            const Color(0xFF2C1309).withValues(alpha: 0.92),
                            const Color(0xFF2C1309).withValues(alpha: 0.58),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 0.52, 0.85],
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                        ),
                      ),
                    ),
                  ),
                  // Top gloss bevel highlight
                  Positioned(
                    top: 0,
                    left: 20,
                    right: 20,
                    height: 1.2,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.transparent,
                            Colors.white.withValues(alpha: 0.30),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Foreground studio copy & 3D tactile CTA
                  Padding(
                    padding: EdgeInsets.fromLTRB(18, 18, rightContentPad, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFFF43F5E), Color(0xFFE11D48)],
                            ),
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF0F172A).withValues(alpha: 0.40),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.bolt_rounded, color: Colors.white, size: 12),
                              SizedBox(width: 3),
                              Text(
                                'EXPRESS 20-MIN STUDIO',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.8,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Get your Reel edited live in ~20 mins',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17.5,
                            fontWeight: FontWeight.w900,
                            height: 1.2,
                            letterSpacing: -0.2,
                            shadows: [
                              Shadow(color: Color(0x88000000), blurRadius: 6, offset: Offset(0, 2)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: hasOnline ? const Color(0xFF22C55E) : const Color(0xFFFDA4AF),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: (hasOnline ? const Color(0xFF22C55E) : const Color(0xFFFDA4AF))
                                        .withValues(alpha: 0.65),
                                    blurRadius: 6,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                '$onlineCount verified editors ready right now.',
                                style: const TextStyle(
                                  color: Color(0xFFFECDD3),
                                  fontSize: 11.8,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () => _openRapidStudio(),
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [Color(0xFFF43F5E), Color(0xFFE11D48)],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.24),
                                  width: 1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF0F172A).withValues(alpha: 0.45),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.cloud_upload_rounded, size: 17, color: Colors.white),
                                  SizedBox(width: 8),
                                  Text(
                                    'Upload & Start Edit',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  ({String? asset, Color cardBg, Color titleColor, Color pillBg, Color pillText}) _studioCardTheme(
    String title,
    Color fallbackBg,
    Color fallbackFg,
  ) {
    final t = title.toLowerCase();
    if (t.contains('reel')) {
      return (
        asset: 'assets/images/cat_reels.jpg',
        cardBg: const Color(0xFFF9C80E),
        titleColor: const Color(0xFF5D1049),
        pillBg: Colors.white.withValues(alpha: 0.78),
        pillText: const Color(0xFF5D1049),
      );
    }
    if (t.contains('short')) {
      return (
        asset: 'assets/images/cat_shorts.jpg',
        cardBg: const Color(0xFFFCE2BE),
        titleColor: const Color(0xFF00897B),
        pillBg: Colors.white.withValues(alpha: 0.82),
        pillText: const Color(0xFFB91C1C),
      );
    }
    if (t.contains('cinema')) {
      return (
        asset: 'assets/images/cat_cinematic.jpg',
        cardBg: const Color(0xFF00ACA6),
        titleColor: Colors.white,
        pillBg: Colors.black.withValues(alpha: 0.22),
        pillText: Colors.white,
      );
    }
    if (t.contains('wedding')) {
      return (
        asset: 'assets/images/cat_wedding.jpg',
        cardBg: const Color(0xFFF4B4CE),
        titleColor: Colors.white,
        pillBg: Colors.black.withValues(alpha: 0.18),
        pillText: Colors.white,
      );
    }
    if (t.contains('podcast')) {
      return (
        asset: 'assets/images/cat_podcasts.jpg',
        cardBg: const Color(0xFF2CB5E8),
        titleColor: Colors.white,
        pillBg: Colors.black.withValues(alpha: 0.20),
        pillText: Colors.white,
      );
    }
    if (t.contains('slow')) {
      return (
        asset: 'assets/images/cat_slowmo.jpg',
        cardBg: const Color(0xFFF39C12),
        titleColor: Colors.white,
        pillBg: Colors.black.withValues(alpha: 0.20),
        pillText: Colors.white,
      );
    }
    if (t.contains('thumb')) {
      return (
        asset: 'assets/images/cat_thumbnails.jpg',
        cardBg: const Color(0xFF6326DC),
        titleColor: Colors.white,
        pillBg: Colors.black.withValues(alpha: 0.24),
        pillText: Colors.white,
      );
    }
    if (t.contains('poster')) {
      return (
        asset: 'assets/images/cat_posters.png',
        cardBg: const Color(0xFFF43F5E),
        titleColor: Colors.white,
        pillBg: Colors.black.withValues(alpha: 0.22),
        pillText: Colors.white,
      );
    }
    if (t.contains('product')) {
      return (
        asset: 'assets/images/cat_product_ads.jpg',
        cardBg: const Color(0xFF0CAF72),
        titleColor: Colors.white,
        pillBg: Colors.black.withValues(alpha: 0.22),
        pillText: Colors.white,
      );
    }
    if (t.contains('vlog')) {
      return (
        asset: 'assets/images/cat_vlogs.png',
        cardBg: const Color(0xFFE11D48),
        titleColor: Colors.white,
        pillBg: Colors.black.withValues(alpha: 0.22),
        pillText: Colors.white,
      );
    }
    if (t.contains('invite')) {
      return (
        asset: 'assets/images/cat_invites.png',
        cardBg: const Color(0xFFC4B5FD),
        titleColor: const Color(0xFF4C1D95),
        pillBg: Colors.white.withValues(alpha: 0.78),
        pillText: const Color(0xFF4C1D95),
      );
    }
    if (t.contains('logo') || t.contains('intro')) {
      return (
        asset: 'assets/images/cat_logo_intro.png',
        cardBg: const Color(0xFF99F6E4),
        titleColor: const Color(0xFF0F5132),
        pillBg: Colors.white.withValues(alpha: 0.78),
        pillText: const Color(0xFF0F5132),
      );
    }
    return (
      asset: null,
      cardBg: Color.lerp(fallbackBg, Colors.white, 0.22) ?? fallbackBg,
      titleColor: fallbackFg,
      pillBg: Colors.white.withValues(alpha: 0.75),
      pillText: fallbackFg,
    );
  }

  Widget _buildStyleCardFromMap(Map<String, dynamic> item, VoidCallback onBeforeSelect) {
    final minP = (item['minPrice'] ?? item['basePrice'] ?? 25) as num;
    final maxP = (item['maxPrice'] ?? (minP + 40)) as num;
    final maxSec = (item['maxDurationSeconds'] ?? 180) as num;
    return _buildServiceTile(
      (item['title'] ?? 'Video Edit').toString(),
      minP.toInt(),
      maxP.toInt(),
      maxSec.toInt(),
      '${item['etaMinutes'] ?? 20}m',
      _serviceIcon(item['iconName']?.toString()),
      _parseHexColor(item['bgColorHex']?.toString(), const Color(0xFFFFE4E6)),
      _parseHexColor(item['fgColorHex']?.toString(), const Color(0xFFBE123C)),
      imageUrl: item['imageUrl']?.toString(),
      onBeforeSelect: onBeforeSelect,
    );
  }

  Widget _build3DFallbackArt(String title, IconData fallbackIcon, Color titleColor) {
    final t = title.toLowerCase();
    if (t.contains('poster')) {
      return Center(
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Transform.rotate(
              angle: -0.14,
              child: Container(
                width: 58,
                height: 68,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFFFFE4E6), Color(0xFFFDA4AF)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.22), blurRadius: 10, offset: const Offset(-2, 5))],
                ),
              ),
            ),
            Transform.rotate(
              angle: 0.08,
              child: Container(
                width: 60,
                height: 70,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFFFFFFFF), Color(0xFFFFF1F2)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                  borderRadius: BorderRadius.circular(13),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.26), blurRadius: 12, offset: const Offset(0, 6))],
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: Container(
                        width: double.infinity,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [Color(0xFFFB7185), Color(0xFFF59E0B)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.campaign_rounded, color: Colors.white, size: 22),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Container(height: 5, width: 38, decoration: BoxDecoration(color: const Color(0xFFE11D48), borderRadius: BorderRadius.circular(4))),
                    const SizedBox(height: 3),
                    Container(height: 4, width: 26, decoration: BoxDecoration(color: const Color(0xFFFDA4AF), borderRadius: BorderRadius.circular(4))),
                  ],
                ),
              ),
            ),
            Positioned(
              right: -10,
              top: -4,
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFF22C55E), Color(0xFF15803D)]),
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 6, offset: const Offset(0, 3))],
                ),
                child: const Icon(Icons.chat_bubble_rounded, color: Colors.white, size: 11),
              ),
            ),
            Positioned(
              left: -10,
              bottom: 2,
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFFEC4899), Color(0xFF9333EA)]),
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 6, offset: const Offset(0, 3))],
                ),
                child: const Icon(Icons.favorite_rounded, color: Colors.white, size: 11),
              ),
            ),
          ],
        ),
      );
    }
    if (t.contains('vlog')) {
      return Center(
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 68,
              height: 50,
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF334155), Color(0xFF0F172A)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                borderRadius: BorderRadius.circular(14),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.34), blurRadius: 12, offset: const Offset(0, 7))],
              ),
              child: Center(
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(colors: [Color(0xFF60A5FA), Color(0xFF0F172A), Color(0xFF0F172A)]),
                    border: Border.all(color: const Color(0xFFCBD5E1), width: 2.5),
                  ),
                ),
              ),
            ),
            Positioned(
              top: -12,
              child: Container(
                width: 28,
                height: 15,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFFF1F5F9), Color(0xFF94A3B8)]),
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 5, offset: const Offset(0, 3))],
                ),
              ),
            ),
            Positioned(
              right: -10,
              top: -8,
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFFEF4444), Color(0xFFB91C1C)]),
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: 6, offset: const Offset(0, 3))],
                ),
                child: const Icon(Icons.location_on_rounded, color: Colors.white, size: 13),
              ),
            ),
          ],
        ),
      );
    }
    if (t.contains('invite')) {
      return Center(
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Transform.rotate(
              angle: -0.06,
              child: Container(
                width: 66,
                height: 50,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFFFFFDF7), Color(0xFFF3E8FF)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.20), blurRadius: 10, offset: const Offset(0, 6))],
                ),
                child: const Center(
                  child: Icon(Icons.play_circle_fill_rounded, color: Color(0xFF7C3AED), size: 22),
                ),
              ),
            ),
            Positioned(
              top: -10,
              right: -6,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFFFBBF24), Color(0xFFD97706)]),
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.22), blurRadius: 6, offset: const Offset(0, 3))],
                ),
                child: const Icon(Icons.workspace_premium_rounded, color: Colors.white, size: 13),
              ),
            ),
          ],
        ),
      );
    }
    if (t.contains('logo') || t.contains('intro')) {
      return Center(
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(colors: [Color(0xFF14B8A6), Color(0xFF0F766E)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                boxShadow: [BoxShadow(color: const Color(0xFF0F766E).withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 6))],
              ),
              child: Center(
                child: Transform.rotate(
                  angle: 0.785,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [Color(0xFFFDE68A), Color(0xFFF59E0B)]),
                      borderRadius: BorderRadius.circular(7),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.22), blurRadius: 6)],
                    ),
                    child: Transform.rotate(
                      angle: -0.785,
                      child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFF064E3B), size: 16),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Center(child: Icon(fallbackIcon, size: 42, color: titleColor));
  }

  Widget _buildServiceTile(String title, int minPrice, int maxPrice, int maxDurationSeconds, String eta, IconData icon, Color bg, Color fg, {String? imageUrl, VoidCallback? onBeforeSelect}) {
    final theme = _studioCardTheme(title, bg, fg);
    final rawImg = (imageUrl ?? '').trim();
    final hasCustomUpload = rawImg.isNotEmpty && !rawImg.contains('/cat_');
    final cardBg = hasCustomUpload ? bg : theme.cardBg;
    final titleColor = hasCustomUpload
        ? (cardBg.computeLuminance() > 0.55 ? const Color(0xFF0F172A) : Colors.white)
        : theme.titleColor;
    final pillBg = hasCustomUpload ? Colors.black.withValues(alpha: 0.28) : theme.pillBg;
    final pillText = hasCustomUpload ? Colors.white : theme.pillText;
    final networkImgUrl = rawImg.isNotEmpty
        ? (rawImg.startsWith('http') ? rawImg : '${ApiConfig.baseUrl}$rawImg')
        : '';

    final tLower = title.toLowerCase();
    final isDesignType = tLower.contains('thumb') || tLower.contains('poster') || tLower.contains('invite') || tLower.contains('logo');
    final maxMins = (maxDurationSeconds / 60).clamp(1, 120);
    final maxLimitLabel = maxMins % 1 == 0 ? '${maxMins.toInt()}m' : '${maxMins.toStringAsFixed(1)}m';
    final priceLabel = isDesignType
        ? (maxPrice > minPrice ? '₹$minPrice–$maxPrice • $eta' : '₹$minPrice • $eta')
        : (maxPrice > minPrice ? '₹$minPrice–$maxPrice • $maxLimitLabel' : '₹$minPrice • $eta');
    return InkWell(
      onTap: () {
        onBeforeSelect?.call();
        _openRapidStudio(
          category: title,
          price: minPrice,
          minPrice: minPrice,
          maxPrice: maxPrice,
          maxDurationSeconds: maxDurationSeconds,
        );
      },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: cardBg.withValues(alpha: 0.32), blurRadius: 10, offset: const Offset(0, 4)),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (hasCustomUpload)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 22,
                  top: 6,
                  child: Transform.scale(
                    scale: 1.08,
                    alignment: Alignment.bottomCenter,
                    child: Image.network(
                      networkImgUrl,
                      fit: BoxFit.cover,
                      alignment: Alignment.bottomCenter,
                      errorBuilder: (_, _, _) => _build3DFallbackArt(title, icon, titleColor),
                    ),
                  ),
                )
              else if (theme.asset != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 22,
                  top: 6,
                  child: Transform.scale(
                    scale: 1.12,
                    alignment: Alignment.bottomCenter,
                    child: Image.asset(
                      theme.asset!,
                      fit: BoxFit.cover,
                      alignment: Alignment.bottomCenter,
                      errorBuilder: (_, _, _) => Center(
                        child: Icon(icon, size: 40, color: titleColor),
                      ),
                    ),
                  ),
                )
              else if (networkImgUrl.isNotEmpty)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 22,
                  top: 6,
                  child: Image.network(
                    networkImgUrl,
                    fit: BoxFit.cover,
                    alignment: Alignment.bottomCenter,
                    errorBuilder: (_, _, _) => _build3DFallbackArt(title, icon, titleColor),
                  ),
                )
              else
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 26,
                  top: 28,
                  child: _build3DFallbackArt(title, icon, titleColor),
                ),
              // Top soft blend behind bold title
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 42,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        cardBg,
                        cardBg.withValues(alpha: 0.85),
                        cardBg.withValues(alpha: 0.0),
                      ],
                      stops: const [0.0, 0.55, 1.0],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
              ),
              // Bottom soft blend behind amount pill
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                height: 42,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        cardBg.withValues(alpha: 0.0),
                        cardBg.withValues(alpha: 0.90),
                        cardBg,
                      ],
                      stops: const [0.0, 0.45, 1.0],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
              ),
              // Title anchored cleanly at top
              Positioned(
                top: 10,
                left: 6,
                right: 6,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 14.2,
                    color: titleColor,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              // Amount & duration badge anchored cleanly at bottom
              Positioned(
                bottom: 8,
                left: 6,
                right: 6,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: pillBg,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      priceLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: pillText,
                        fontSize: 9.8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLiveEditorCard(Map<String, dynamic> ed, {double cardWidth = 272}) {
    final name = (ed['name'] ?? 'Editor').toString().trim();
    final spec = (ed['specialty'] ?? 'Reels & Shorts').toString().trim();
    final rating = (ed['rating'] ?? 5.0).toString();
    final completed = (ed['completedOrders'] ?? 0).toString();
    final exp = (ed['experience'] ?? 'Pro Editor').toString().trim();
    final badge = (ed['badge'] ?? 'VERIFIED PRO').toString().trim();
    final speed = (ed['speed'] ?? '20-25m delivery').toString().trim();
    final langs = (ed['languages'] ?? '').toString().trim();
    final swRaw = (ed['software'] ?? '').toString();
    final swTags = swRaw
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .take(3)
        .toList();
    final status = ed['isOnline'] == false ? 'OFFLINE' : (ed['status'] ?? 'ONLINE').toString().toUpperCase();
    final isBusy = status == 'BUSY';
    final isOff = status == 'OFFLINE';
    final dotColor = isOff ? const Color(0xFF94A3B8) : (isBusy ? const Color(0xFFD97706) : const Color(0xFF16A34A));
    final initials = name.split(' ').where((e) => e.isNotEmpty).map((e) => e[0].toUpperCase()).take(2).join();
    final displayName = name.isEmpty ? 'Editor' : '${name[0].toUpperCase()}${name.substring(1)}';
    final rawPhoto = (ed['profilePhotoUrl'] ?? ed['avatar'] ?? '').toString().trim();
    final photoUrl = rawPhoto.isEmpty ? null : (rawPhoto.startsWith('http') ? rawPhoto : '${ApiConfig.baseUrl}$rawPhoto');
    final isCertified = ed['isCertified'] == true;

    final headerColors = isOff
        ? [const Color(0xFF334155), const Color(0xFF475569)]
        : [const Color(0xFF0F172A), const Color(0xFF1E293B)];

    return InkWell(
      onTap: isOff ? () => _openEditorsDirectory('Insta Reels') : () => _openRapidStudio(editor: ed),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        width: cardWidth,
        margin: const EdgeInsets.only(right: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: (isOff ? const Color(0xFF0F172A) : const Color(0xFF0F172A)).withValues(alpha: isOff ? 0.10 : 0.18),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Container(
            decoration: BoxDecoration(
              color: _cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: const Color(0xFFE2E8F0),
                width: 1.2,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 3D Glossy Studio Top Strip with Avatar, Name, Certified & Rating
                Container(
                  padding: const EdgeInsets.fromLTRB(13, 12, 13, 11),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: headerColors,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Row(
                    children: [
                      Stack(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(2.2),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: isOff
                                    ? [const Color(0xFF94A3B8), const Color(0xFFCBD5E1)]
                                    : (isBusy
                                        ? [const Color(0xFFF59E0B), const Color(0xFFD97706)]
                                        : [const Color(0xFF16A34A), const Color(0xFF34D399)]),
                              ),
                              boxShadow: [
                                BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: 8, offset: const Offset(0, 3)),
                              ],
                            ),
                            child: CircleAvatar(
                              radius: 21,
                              backgroundColor: const Color(0xFFF1F5F9),
                              backgroundImage: photoUrl != null ? NetworkImage(photoUrl) : null,
                              child: photoUrl == null
                                  ? Text(
                                      initials.isEmpty ? 'E' : initials,
                                      style: const TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.w900, fontSize: 14),
                                    )
                                  : null,
                            ),
                          ),
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: dotColor,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 2),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5, color: Colors.white),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(Icons.verified_rounded, color: Color(0xFF60A5FA), size: 15),
                                if (isCertified) ...[
                                  const SizedBox(width: 3),
                                  const Tooltip(
                                    message: 'Certified Editor',
                                    child: Icon(Icons.workspace_premium_rounded, color: Color(0xFFFACC15), size: 15),
                                  ),
                                ],
                                const Spacer(),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.94),
                                    borderRadius: BorderRadius.circular(9),
                                    boxShadow: [
                                      BoxShadow(color: Colors.black.withValues(alpha: 0.14), blurRadius: 4, offset: const Offset(0, 2)),
                                    ],
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.star_rounded, color: Color(0xFFD97706), size: 13),
                                      const SizedBox(width: 2),
                                      Text(rating, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF92400E))),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '$badge • $exp • $completed edits',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10.5, color: Colors.white.withValues(alpha: 0.85), fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(13, 10, 13, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Icon(Icons.movie_filter_rounded, size: 12, color: Color(0xFF0F172A)),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              langs.isNotEmpty ? '$spec • $langs' : spec,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11.8, color: _ink, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      if (swTags.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 23,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: swTags.length,
                            separatorBuilder: (_, _) => const SizedBox(width: 6),
                            itemBuilder: (_, idx) => Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                              ),
                              child: Text(
                                swTags[idx],
                                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFF1E293B)),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.fromLTRB(13, 8, 13, 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    border: Border(top: BorderSide(color: _border.withValues(alpha: 0.7))),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 7, height: 7, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                isOff ? 'Offline • View Profile' : (isBusy ? 'Live Editing' : speed),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: dotColor),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: isOff
                                ? [const Color(0xFF334155), const Color(0xFF1E293B)]
                                : (isBusy
                                    ? [const Color(0xFFF59E0B), const Color(0xFFD97706)]
                                    : [const Color(0xFFF43F5E), const Color(0xFFE11D48)]),
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: isOff ? 0.14 : 0.22),
                            width: 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: (isOff ? const Color(0xFF1E293B) : const Color(0xFF0F172A)).withValues(alpha: 0.28),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Text(
                          isOff ? 'View' : (isBusy ? 'Join Queue' : 'Book Now'),
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildClickablePromoCard(String code, int discount, int minOrder, Color color) {
    return InkWell(
      onTap: () => _openRapidStudio(promoCode: code),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 245,
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('CODE: $code', style: const TextStyle(color: _cardBg, fontWeight: FontWeight.w800, fontSize: 14)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(6)),
                  child: const Text('TAP TO APPLY', style: TextStyle(color: _cardBg, fontSize: 9, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text('Flat ₹$discount OFF', style: const TextStyle(color: _cardBg, fontSize: 18, fontWeight: FontWeight.bold)),
            const Spacer(),
            Text('Valid on orders above ₹$minOrder', style: TextStyle(color: _cardBg.withValues(alpha: 0.9), fontSize: 11.5)),
          ],
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _mergedUniquePackages() {
    final seen = <String>{};
    final out = <Map<String, dynamic>>[];
    for (final raw in [..._deals, ..._trending]) {
      final m = Map<String, dynamic>.from(raw);
      final key = (m['title'] ?? m['id'] ?? '').toString().trim().toLowerCase();
      if (key.isNotEmpty && seen.add(key)) {
        out.add(m);
      }
    }
    return out;
  }

  Widget _stepArrowOrb(Color arrowColor) {
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: _canvasBg, width: 2),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.16), blurRadius: 6, offset: const Offset(0, 2)),
        ],
      ),
      child: Icon(Icons.arrow_forward_rounded, size: 14, color: arrowColor),
    );
  }

  Widget _stepItem({
    required String stepNo,
    required IconData icon,
    required String title,
    required String sub,
    required List<Color> gradColors,
    required Color titleColor,
    required Color subColor,
    required Color badgeBg,
    required Color iconColor,
    VoidCallback? onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(9, 10, 9, 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: gradColors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: gradColors.last.withValues(alpha: 0.28),
                blurRadius: 10,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                top: 0,
                left: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    stepNo,
                    style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [badgeBg, badgeBg.withValues(alpha: 0.88)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.18),
                          blurRadius: 8,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Icon(icon, color: iconColor, size: 22),
                  ),
                  const SizedBox(height: 9),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11.8, color: titleColor),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 9.8, fontWeight: FontWeight.w700, color: subColor),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReviewCard(Map<String, dynamic> ord, {required bool isSingleFullWidth}) {
    final clientRaw = (ord['customerName'] ?? 'Client').toString().trim();
    final clientName = clientRaw.isEmpty ? 'Client' : '${clientRaw[0].toUpperCase()}${clientRaw.substring(1)}';
    final editorRaw = (ord['assignedEditorName'] ?? 'Editor').toString().trim();
    final editorName = editorRaw.isEmpty ? 'Editor' : '${editorRaw[0].toUpperCase()}${editorRaw.substring(1)}';
    final cat = (ord['categoryName'] ?? 'Edit').toString().trim();
    final orderNum = (ord['orderNumber'] ?? '').toString().trim();
    final fb = (ord['reviewFeedback'] ?? 'Approved $cat (#$orderNum)').toString().trim();
    final ratingNum = (ord['rating'] is num) ? (ord['rating'] as num).toInt().clamp(1, 5) : 5;

    return Container(
      width: isSingleFullWidth ? double.infinity : 284,
      margin: EdgeInsets.only(right: isSingleFullWidth ? 0 : 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Colors.white, Color(0xFFFFFCF5)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFFDE68A), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFD97706).withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -2,
            top: -6,
            child: Icon(
              Icons.format_quote_rounded,
              size: 46,
              color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: const Color(0xFFFFE4E6),
                    child: Text(
                      clientName[0].toUpperCase(),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Color(0xFFBE123C)),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                clientName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5, color: _ink),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.verified_rounded, color: Color(0xFF16A34A), size: 14),
                          ],
                        ),
                        Row(
                          children: List.generate(
                            5,
                            (i) => Icon(
                              Icons.star_rounded,
                              size: 13.5,
                              color: i < ratingNum ? const Color(0xFFF59E0B) : const Color(0xFFE2E8F0),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '"$fb"',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: _ink, fontSize: 13, fontWeight: FontWeight.w600, height: 1.3),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFE4E6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      cat,
                      style: const TextStyle(color: Color(0xFFBE123C), fontSize: 10, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Edited by $editorName${orderNum.isNotEmpty ? ' • $orderNum' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _muted, fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AllEditStylesPage extends StatefulWidget {
  final List<Map<String, dynamic>> styles;
  final bool embeddedInTab;
  final Widget Function(Map<String, dynamic> item, VoidCallback onBeforeSelect) buildTile;

  const _AllEditStylesPage({
    required this.styles,
    this.embeddedInTab = false,
    required this.buildTile,
  });

  @override
  State<_AllEditStylesPage> createState() => _AllEditStylesPageState();
}

class _AllEditStylesPageState extends State<_AllEditStylesPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  String _filter = 'ALL'; // ALL, VIDEO, DESIGN

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _isDesignCategory(String title) {
    final t = title.toLowerCase();
    return t.contains('thumb') || t.contains('poster') || t.contains('invite') || t.contains('logo');
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.styles.where((item) {
      final title = (item['title'] ?? '').toString();
      if (_filter == 'VIDEO' && _isDesignCategory(title)) return false;
      if (_filter == 'DESIGN' && !_isDesignCategory(title)) return false;
      if (_query.isNotEmpty && !title.toLowerCase().contains(_query.toLowerCase())) return false;
      return true;
    }).toList();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
      backgroundColor: _HomePageState._canvasBg,
      body: Column(
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0D0D0D), Color(0xFF171717)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: const Border(bottom: BorderSide(color: Color(0xFF262626), width: 1)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        if (!widget.embeddedInTab) ...[
                          IconButton(
                            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () => Navigator.pop(context),
                          ),
                          const SizedBox(width: 10),
                        ],
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'All Edit Styles & Designs',
                                style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: -0.2),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'TAP ANY STYLE TO LAUNCH RAPID STUDIO',
                                style: TextStyle(fontSize: 9.5, color: Color(0xFFF59E0B), fontWeight: FontWeight.w800, letterSpacing: 0.6),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            '${filtered.length} Styles',
                            style: const TextStyle(color: Color(0xFF0D0D0D), fontSize: 11, fontWeight: FontWeight.w900),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() => _query = v.trim()),
                        style: const TextStyle(fontSize: 13, color: _HomePageState._ink),
                        decoration: InputDecoration(
                          hintText: 'Search Reels, Posters, Vlogs, Thumbnails...',
                          hintStyle: const TextStyle(fontSize: 12.5, color: _HomePageState._muted),
                          prefixIcon: const Icon(Icons.search_rounded, size: 19, color: Color(0xFF141414)),
                          suffixIcon: _query.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded, size: 17, color: _HomePageState._muted),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() => _query = '');
                                  },
                                )
                              : null,
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip('ALL', 'All (${widget.styles.length})'),
                  const SizedBox(width: 8),
                  _buildFilterChip('VIDEO', 'Video Edits'),
                  const SizedBox(width: 8),
                  _buildFilterChip('DESIGN', 'Posters & Designs'),
                ],
              ),
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Text('No edit styles match your filter.', style: TextStyle(color: _HomePageState._muted, fontSize: 13.5)),
                  )
                : LayoutBuilder(
                    builder: (_, constraints) {
                      final cols = constraints.maxWidth >= 720 ? 5 : 3;
                      return GridView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
                        itemCount: filtered.length,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: cols >= 5 ? 0.78 : 0.71,
                        ),
                        itemBuilder: (_, idx) => widget.buildTile(
                          filtered[idx],
                          widget.embeddedInTab ? () {} : () => Navigator.pop(context),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildFilterChip(String code, String label) {
    final selected = _filter == code;
    return InkWell(
      onTap: () => setState(() => _filter = code),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF0D0D0D) : _HomePageState._innerBg,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? _HomePageState._gold : _HomePageState._ink,
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _MustTryPackageStoryBanner extends StatefulWidget {
  final List<Map<String, dynamic>> packages;
  final void Function(String category, int priceInt) onSelectPackage;

  const _MustTryPackageStoryBanner({
    required this.packages,
    required this.onSelectPackage,
  });

  @override
  State<_MustTryPackageStoryBanner> createState() => _MustTryPackageStoryBannerState();
}

class _MustTryPackageStoryBannerState extends State<_MustTryPackageStoryBanner> with SingleTickerProviderStateMixin {
  late final PageController _pageCtrl;
  late final AnimationController _storyCtrl;
  int _currentIdx = 0;

  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController();
    _storyCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4500),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted && widget.packages.length > 1) {
          final next = (_currentIdx + 1) % widget.packages.length;
          _pageCtrl.animateToPage(
            next,
            duration: const Duration(milliseconds: 360),
            curve: Curves.easeOutCubic,
          );
        } else if (status == AnimationStatus.completed && mounted) {
          _storyCtrl.forward(from: 0);
        }
      });
    _storyCtrl.forward();
  }

  @override
  void didUpdateWidget(covariant _MustTryPackageStoryBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_currentIdx >= widget.packages.length && widget.packages.isNotEmpty) {
      _currentIdx = 0;
    }
  }

  @override
  void dispose() {
    _storyCtrl.dispose();
    _pageCtrl.dispose();
    super.dispose();
  }

  ({String asset, Color studioBg, Color accentTint, List<String> perks}) _storyVisual(String title, String category, int idx) {
    final s = '${title.toLowerCase()} ${category.toLowerCase()}';
    if (s.contains('wedding')) {
      return (
        asset: 'assets/images/cat_wedding.jpg',
        studioBg: const Color(0xFFF4B4CE),
        accentTint: const Color(0xFF9F1239),
        perks: const ['Cinematic Color Grade', 'Music & Beat Sync'],
      );
    }
    if (s.contains('short')) {
      return (
        asset: 'assets/images/cat_shorts.jpg',
        studioBg: const Color(0xFFFCE2BE),
        accentTint: const Color(0xFFBE123C),
        perks: const ['Viral Hook Captions', '20m Fast Turnaround'],
      );
    }
    if (s.contains('reel')) {
      return (
        asset: 'assets/images/cat_reels.jpg',
        studioBg: const Color(0xFFF9C80E),
        accentTint: const Color(0xFF78350F),
        perks: const ['Beat-Sync Transitions', 'Dynamic Captions & SFX'],
      );
    }
    if (s.contains('podcast')) {
      return (
        asset: 'assets/images/cat_podcasts.jpg',
        studioBg: const Color(0xFF2CB5E8),
        accentTint: const Color(0xFF075985),
        perks: const ['Multi-Cam + Audio Clean', 'Highlight Clips Included'],
      );
    }
    if (s.contains('cinema') || s.contains('gaming')) {
      return (
        asset: 'assets/images/cat_cinematic.jpg',
        studioBg: const Color(0xFF00ACA6),
        accentTint: const Color(0xFF115E59),
        perks: const ['Pro Film LUTs & SFX', '4K Master Export'],
      );
    }
    return (
      asset: 'assets/images/cat_product_ads.jpg',
      studioBg: const Color(0xFF0CAF72),
      accentTint: const Color(0xFF065F46),
      perks: const ['High-CTR Ad Hooks', 'Motion Callouts Included'],
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.packages;
    if (list.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: 210,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              controller: _pageCtrl,
              itemCount: list.length,
              onPageChanged: (idx) {
                setState(() => _currentIdx = idx);
                _storyCtrl.forward(from: 0);
              },
              itemBuilder: (_, idx) {
                final pkg = list[idx];
                final title = (pkg['title'] ?? 'Video Edit Pack').toString();
                final category = (pkg['category'] ?? 'Insta Reels').toString();
                final priceInt = int.tryParse((pkg['price'] ?? '99').toString()) ?? 99;
                final oldPrice = (pkg['oldPrice'] ?? '').toString();
                final offer = (pkg['offer'] ?? '').toString();
                final vis = _storyVisual(title, category, idx);

                return InkWell(
                  onTap: () => widget.onSelectPackage(category, priceInt),
                  child: Container(
                    color: vis.studioBg,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Subtle left studio warm glow so left content area blends seamlessly
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  vis.accentTint.withValues(alpha: 0.42),
                                  vis.studioBg.withValues(alpha: 0.15),
                                  Colors.transparent,
                                ],
                                stops: const [0.0, 0.45, 0.85],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                            ),
                          ),
                        ),
                        // Seamless Full-Blend 3D Studio Visual on Right-Center (feathered left & top edge!)
                        Positioned(
                          right: -6,
                          top: 22,
                          bottom: 0,
                          width: 215,
                          child: ShaderMask(
                            shaderCallback: (bounds) => const LinearGradient(
                              colors: [Colors.transparent, Colors.white, Colors.white],
                              stops: [0.0, 0.25, 1.0],
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                            ).createShader(bounds),
                            blendMode: BlendMode.dstIn,
                            child: Image.asset(
                              vis.asset,
                              fit: BoxFit.contain,
                              alignment: Alignment.bottomRight,
                              errorBuilder: (_, _, _) => const SizedBox.shrink(),
                            ),
                          ),
                        ),
                        // Soft top scrim for "Must Try" + Story Progress Bars contrast
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: 68,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Colors.black.withValues(alpha: 0.48),
                                  Colors.black.withValues(alpha: 0.18),
                                  Colors.transparent,
                                ],
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                              ),
                            ),
                          ),
                        ),
                        // Soft bottom dark scrim so bold white title & pricing pop cleanly
                        Positioned(
                          bottom: 0,
                          left: 0,
                          right: 0,
                          height: 112,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.48),
                                  Colors.black.withValues(alpha: 0.82),
                                ],
                                stops: const [0.0, 0.45, 1.0],
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                              ),
                            ),
                          ),
                        ),
                        // Left Middle Value Highlights (eliminates empty space under Must Try bar!)
                        Positioned(
                          left: 16,
                          top: 52,
                          width: 190,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.46),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.local_fire_department_rounded, color: Color(0xFFFBBF24), size: 13),
                                    const SizedBox(width: 4),
                                    Text(
                                      offer.isNotEmpty ? offer.toUpperCase() : 'STUDIO PACK',
                                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 0.4),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              ...vis.perks.map(
                                (perk) => Padding(
                                  padding: const EdgeInsets.only(bottom: 3),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.check_circle_rounded, color: Colors.white, size: 13),
                                      const SizedBox(width: 5),
                                      Expanded(
                                        child: Text(
                                          perk,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            shadows: [
                                              Shadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 4),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Bottom Content + White '>' CTA Button
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: 14,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w900,
                                        height: 1.15,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        Text(
                                          '₹$priceInt',
                                          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900),
                                        ),
                                        if (oldPrice.isNotEmpty) ...[
                                          const SizedBox(width: 7),
                                          Text(
                                            '₹$oldPrice',
                                            style: TextStyle(
                                              color: Colors.white.withValues(alpha: 0.72),
                                              fontSize: 12,
                                              decoration: TextDecoration.lineThrough,
                                              decorationColor: Colors.white.withValues(alpha: 0.72),
                                            ),
                                          ),
                                        ],
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: Text(
                                            '• $category',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(color: Colors.white.withValues(alpha: 0.90), fontSize: 12, fontWeight: FontWeight.w700),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: [
                                    BoxShadow(color: Colors.black.withValues(alpha: 0.24), blurRadius: 8, offset: const Offset(0, 3)),
                                  ],
                                ),
                                child: const Icon(Icons.chevron_right_rounded, color: Color(0xFFBE123C), size: 28),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            // Top "Must Try" Label + Animated Multi-Segment Story Progress Bar
            Positioned(
              top: 12,
              left: 16,
              right: 16,
              child: IgnorePointer(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Must Try',
                          style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          '${_currentIdx + 1}/${list.length}',
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    AnimatedBuilder(
                      animation: _storyCtrl,
                      builder: (_, _) {
                        return Row(
                          children: List.generate(list.length, (i) {
                            final double fill = i < _currentIdx ? 1.0 : (i == _currentIdx ? _storyCtrl.value : 0.0);
                            return Expanded(
                              child: Container(
                                height: 3,
                                margin: EdgeInsets.only(right: i == list.length - 1 ? 0 : 6),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.35),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: fill.clamp(0.0, 1.0),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
