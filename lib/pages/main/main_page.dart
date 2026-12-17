import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';
import 'package:permission_handler/permission_handler.dart';
import '../bookshelf/bookshelf_page.dart';
import '../discovery/discovery_page.dart';
import '../miniprogram/miniprogram_page.dart';
import '../profile/profile_page.dart';
import '../../providers/bookshelf_provider.dart';
import '../../providers/discovery_provider.dart';
import '../../providers/app_provider.dart';
import '../../utils/design_tokens.dart';
import '../../routes/app_routes.dart';
import '../../services/share_service.dart';
import '../../widgets/main_bottom_inset.dart';

// 液态玻璃底栏尺寸（liquid_glass_widgets GlassTabBar）：条高 + 上下内边距 + 底部安全区
const double _liquidBarHeight = 54.0;
const double _liquidBarVerticalPadding = 6.0;
const double _liquidBarTotalHeight =
    _liquidBarHeight + _liquidBarVerticalPadding * 2;

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  int _currentIndex = 0;
  bool _isLoading = true;
    String? _error;
  late final List<Widget> _pages;

  // 侧边栏状态
  bool _sidebarOpen = false;

  // [修复 Bug #1] 主页返回键拦截：再按一次退出
  // 之前根路由无 PopScope，系统返回键直接触发 SystemNavigator.pop 退到桌面
  DateTime? _lastBackPressed;
  static const Duration _exitConfirmDuration = Duration(seconds: 2);

  @override
  void initState() {
    super.initState();
    _pages = [
      BookshelfPage(onSwipeToNext: _navigateToDiscovery),
      const DiscoveryPage(),
      const MiniprogramPage(),
      const ProfilePage(),
    ];
    _loadData();
    _requestPermissions();
    _checkSharedText();
  }

  /// 检查其他App分享来的文本，跳转到导入页面
  Future<void> _checkSharedText() async {
    final sharedText = await ShareService.instance.getSharedText();
    if (sharedText != null && sharedText.isNotEmpty && mounted) {
      Navigator.pushNamed(
        context,
        AppRoutes.bookSourceImport,
        arguments: sharedText,
      );
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  void _navigateToDiscovery() {
    setState(() {
      _currentIndex = 1;
    });
  }

  Future<void> _requestPermissions() async {
    if (kIsWeb || !Platform.isAndroid) return;

    try {
      await [Permission.notification].request();
    } catch (e) {
      debugPrint('⚠️ 权限请求异常: $e');
    }
  }

  Future<void> _loadData() async {
    try {
      await context.read<BookshelfProvider>().loadBooks();
      await context.read<DiscoveryProvider>().loadBookSources();
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = e.toString();
      });
    }
  }

  void _closeSidebar() {
    if (_sidebarOpen) {
      setState(() {
        _sidebarOpen = false;
      });
    }
  }

  void _openSidebar() {
    if (!_sidebarOpen) {
      setState(() {
        _sidebarOpen = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // 从 AppProvider 获取底栏配置
    final appProvider = Provider.of<AppProvider>(context);
    final layoutMode = appProvider.navBarLayoutMode;
    final sidebarGravity = appProvider.navBarSidebarGravity;

    // [修复 Bug #1] 主页根路由拦截返回键，避免直接退到桌面
    // canPop=false → 系统返回键不会 pop 路由，而是触发 onPopInvokedWithResult
    // 在回调中实现「再按一次退出」：2 秒内再按才真正退出，否则提示 Toast
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final now = DateTime.now();
        if (_lastBackPressed == null ||
            now.difference(_lastBackPressed!) > _exitConfirmDuration) {
          _lastBackPressed = now;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('再按一次返回键退出应用'),
              duration: Duration(seconds: 2),
            ),
          );
        } else {
          // 二次返回 → 真正退出应用（移到后台，不杀进程）
          await SystemNavigator.pop();
        }
      },
      child: _buildContent(appProvider, layoutMode, sidebarGravity),
    );
  }

  Widget _buildContent(
      AppProvider appProvider, String layoutMode, String sidebarGravity) {
    if (_isLoading) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: DesignTokens.spacingLg),
              const Text('正在加载...'),
            ],
          ),
        ),
      );
    }

    if (_error != null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, size: 48, color: Theme.of(context).colorScheme.error),
              const SizedBox(height: DesignTokens.spacingLg),
              Text('加载失败: $_error'),
              const SizedBox(height: DesignTokens.spacingLg),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    _isLoading = true;
                    _error = null;
                  });
                  _loadData();
                },
                child: const Text('重新加载'),
              ),
            ],
          ),
        ),
      );
    }

    // 侧边栏模式
    if (layoutMode == 'sidebar') {
      return _buildSidebarLayout(sidebarGravity);
    }

    // 标准模式
    if (layoutMode == 'standard') {
      return _buildStandardLayout(appProvider);
    }

    // 悬浮模式（默认）
    return _buildFloatingLayout(appProvider);
  }

  /// 悬浮模式布局 - 玻璃效果 + 悬浮导航栏
  Widget _buildFloatingLayout(AppProvider appProvider) {
    final bottomSafeArea = MediaQuery.paddingOf(context).bottom;
    const bottomBarHeight = DesignTokens.bottomBarHeight;
    const bottomBarGap = 10.0;
    final isLiquid = appProvider.navBarEffectMode == 'liquid';
    final contentBottomInset = isLiquid
        ? _liquidBarTotalHeight + bottomSafeArea + 8.0
        : bottomBarHeight + bottomBarGap + bottomSafeArea;

    if (isLiquid) {
      // 液态玻璃：内容铺满全屏并从底栏后面滚过，glass shader 实时采样背后内容做
      // 折射 / 透镜扭曲；底部滚不动的问题由 MainBottomInset 给各列表加 padding。
      return Scaffold(
        // 用主题页面底色（设置壁纸时为透明，由外层 ThemedBackground 透出壁纸）：
        // 「我的」等使用透明 Scaffold 的页面才不会露出黑色窗口底色，日/夜配色与其他页一致
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: MainBottomInset(
                  inset: contentBottomInset,
                  child: IndexedStack(
                    index: _currentIndex,
                    children: _pages,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _buildLiquidNavBar(appProvider),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: Stack(
        children: [
          // 主内容 - 使用 IndexedStack 避免切换时页面重建闪现
          Positioned.fill(
            bottom: contentBottomInset,
            child: RepaintBoundary(
              child: IndexedStack(
                index: _currentIndex,
                children: _pages,
              ),
            ),
          ),
          // 底部导航栏
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _buildFloatingNavBar(appProvider),
          ),
          // 浮动搜索按钮 (legado: main_search_button_size=48dp, icon_size=22dp, elevation=14dp)
          Positioned(
            right: DesignTokens.spacingXl,
            bottom: contentBottomInset + DesignTokens.bottomBarGap,
            child: GestureDetector(
              onTap: () {
                Navigator.pushNamed(context, AppRoutes.search);
              },
              child: Material(
                color: Colors.transparent,
                elevation: 14,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: Container(
                  width: DesignTokens.searchButtonSize,
                  height: DesignTokens.searchButtonSize,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.search,
                    size: 22.0,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? Colors.black
                        : Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingNavBar(AppProvider appProvider) {
    // 参考 legado-main 的精确尺寸
    // main_bottom_bar_height: 48dp
    // main_bottom_bar_corner_radius: 24dp
    // main_bottom_controls_horizontal_padding: 20dp
    // main_bottom_controls_bottom_padding: 10dp
    // main_bottom_nav_icon_size: 23dp
    // main_bottom_bar_gap: 10dp
    // main_bottom_bar_elevation: 12dp

    const bottomBarHeight = DesignTokens.bottomBarHeight;
    final cornerRadius = DesignTokens.capsuleRadius(DesignTokens.bottomBarHeight);
    const horizontalPadding = DesignTokens.spacingXl;
    const bottomPadding = 10.0;
    final bottomSafeArea = MediaQuery.paddingOf(context).bottom;
    const iconSize = 23.0;

    final navBarColor = appProvider.currentNavBarColor;
    final navBarIsDark =
        ThemeData.estimateBrightnessForColor(navBarColor) == Brightness.dark;

    // 从配置获取不透明度
    final opacity = appProvider.navBarOpacity / 100.0;
    final effectMode = appProvider.navBarEffectMode;
    if (effectMode == 'liquid') {
      return _buildLiquidNavBar(appProvider);
    }
    final borderColor = appProvider.navBarBorderColor != null
        ? Color(
            appProvider.navBarBorderColor!,
          ).withValues(alpha:appProvider.navBarBorderAlpha / 100.0)
        : null;

    // 根据材质模式设置背景色
    Color bgColor;
    if (effectMode == 'solid') {
      bgColor = navBarColor.withValues(alpha:opacity);
    } else if (effectMode == 'frosted') {
      bgColor = navBarColor.withValues(alpha:(navBarIsDark ? 0.7 : 0.85) * opacity);
    } else {
      // glass
      bgColor = navBarColor.withValues(alpha:(navBarIsDark ? 0.85 : 0.9) * opacity);
    }

    return Padding(
      padding: EdgeInsets.only(
        left: horizontalPadding,
        right: horizontalPadding,
        bottom: bottomPadding + bottomSafeArea,
      ),
      child: Material(
        elevation: 12,
        borderRadius: BorderRadius.circular(cornerRadius),
        color: Colors.transparent,
        child: RepaintBoundary(
          child: ClipRRect(
          borderRadius: BorderRadius.circular(cornerRadius),
          child: BackdropFilter(
            filter: ImageFilter.blur(
              sigmaX: effectMode == 'frosted' ? 8 : 6,
              sigmaY: effectMode == 'frosted' ? 8 : 6,
            ),
            child: Container(
              height: bottomBarHeight,
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(cornerRadius),
                border: borderColor != null
                    ? Border.all(color: borderColor, width: 1)
                    : Border.all(
                        color: navBarIsDark
                            ? Colors.white.withValues(alpha:0.08)
                            : Colors.black.withValues(alpha:0.04),
                        width: 1,
                      ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildNavItem(
                    0,
                    Icons.menu_book_outlined,
                    Icons.menu_book,
                    iconSize,
                    '书架',
                  ),
                  _buildNavItem(
                    1,
                    Icons.explore_outlined,
                    Icons.explore,
                    iconSize,
                    '发现',
                  ),
                  _buildNavItem(
                    2,
                    Icons.rss_feed_outlined,
                    Icons.rss_feed,
                    iconSize,
                    '订阅',
                  ),
                  _buildNavItem(
                    3,
                    Icons.person_outline,
                    Icons.person,
                    iconSize,
                    '我的',
                  ),
                ],
              ),
            ),
          ),
          ),
        ),
      ),
    );
  }

  /// 苹果 Liquid Glass 底栏：liquid_glass_widgets 的 GlassTabBar（iOS 27 预设），
  /// 带实时折射、透镜指示器与果冻物理，右侧附玻璃搜索圆钮。
  Widget _buildLiquidNavBar(AppProvider appProvider) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // 选中态沿用 MR 主题的 accent（日/夜各自配色），夜间不再用近黑的 primary
    final accentColor = colorScheme.secondary;
    final unselectedColor = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : Colors.black.withValues(alpha: 0.62);

    return SafeArea(
      top: false,
      child: GlassTabBar.minimizable(
        selectedIndex: _currentIndex,
        onTabSelected: (index) {
          if (_currentIndex != index) {
            setState(() => _currentIndex = index);
          }
        },
        tabs: [
          const GlassTab(
            icon: Icon(Icons.menu_book_outlined),
            activeIcon: Icon(Icons.menu_book),
            label: '书架',
            semanticLabel: '书架',
          ),
          const GlassTab(
            icon: Icon(Icons.explore_outlined),
            activeIcon: Icon(Icons.explore),
            label: '发现',
            semanticLabel: '发现',
          ),
          const GlassTab(
            icon: Icon(Icons.rss_feed_outlined),
            activeIcon: Icon(Icons.rss_feed),
            label: '订阅',
            semanticLabel: '订阅',
          ),
          const GlassTab(
            icon: Icon(Icons.person_outline),
            activeIcon: Icon(Icons.person),
            label: '我的',
            semanticLabel: '我的',
          ),
        ],
        trailingButton: GlassTabBarTrailingButton(
          icon: const Icon(Icons.search),
          label: '搜索',
          onTap: () => Navigator.pushNamed(context, AppRoutes.search),
        ),
        barHeight: _liquidBarHeight,
        minimizedBarHeight: 46,
        verticalPadding: _liquidBarVerticalPadding,
        horizontalPadding: 18,
        barBorderRadius: 27,
        iconSize: 24,
        labelFontSize: 10.5,
        iconLabelSpacing: 2,
        settings: LiquidGlassSettings.ios27(context),
        // 夜间默认 indicatorColor(白 10%) 会走 iOS27 colorBurn 静止药丸，在深色底上被压成
        // 不透明纯黑；给一个略不同的透明白色绕开该分支，保持玻璃选中态通透
        indicatorColor:
            isDark ? Colors.white.withValues(alpha: 0.12) : null,
        indicatorJelly: IndicatorJellyPhysics.native,
        indicatorLens: IndicatorLensOptics.native,
        indicatorExpansion: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 6,
        ),
        selectedIconColor: accentColor,
        unselectedIconColor: unselectedColor,
        selectedLabelColor: accentColor,
        unselectedLabelColor: unselectedColor,
        selectedLabelStyle: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _buildNavItem(
    int index,
    IconData icon,
    IconData activeIcon,
    double iconSize,
    String label,
  ) {
    final isSelected = _currentIndex == index;
    final colorScheme = Theme.of(context).colorScheme;
    final navBarColor = context.read<AppProvider>().currentNavBarColor;

    return Expanded(
      child: Tooltip(
        message: label,
        child: GestureDetector(
          onTap: () {
            if (_currentIndex != index) {
              setState(() {
                _currentIndex = index;
              });
            }
          },
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            height: DesignTokens.bottomBarHeight,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  width: isSelected ? DesignTokens.bottomIndicatorWidth : 0,
                  height: isSelected ? DesignTokens.bottomIndicatorHeight : 0,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? colorScheme.primary.withValues(alpha: 0.15)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(
                      DesignTokens.bottomIndicatorCornerRadius,
                    ),
                  ),
                ),
                Icon(
                  isSelected ? activeIcon : icon,
                  size: iconSize,
                  color: isSelected
                      ? colorScheme.secondary
                      : _navBarContentColor(navBarColor),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 标准模式布局 - 传统底部导航栏
  Widget _buildStandardLayout(AppProvider appProvider) {
    final navBarColor = appProvider.currentNavBarColor;
    final opacity = appProvider.navBarOpacity / 100.0;
    final borderColor = appProvider.navBarBorderColor != null
        ? Color(
            appProvider.navBarBorderColor!,
          ).withValues(alpha:appProvider.navBarBorderAlpha / 100.0)
        : null;

    return Scaffold(
      body: RepaintBoundary(
        child: IndexedStack(
          index: _currentIndex,
          children: _pages,
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () =>
            Navigator.pushNamed(context, AppRoutes.search),
        child: const Icon(Icons.search),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: RepaintBoundary(
          child: Container(
          height: DesignTokens.bottomStandardHeight,
          decoration: BoxDecoration(
            color: navBarColor.withValues(alpha:opacity),
            border: borderColor != null
                ? Border(top: BorderSide(color: borderColor, width: 1))
                : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: _buildStandardNavItem(
                  0,
                  Icons.menu_book_outlined,
                  Icons.menu_book,
                  '书架',
                ),
              ),
              Expanded(
                child: _buildStandardNavItem(
                  1,
                  Icons.explore_outlined,
                  Icons.explore,
                  '发现',
                ),
              ),
              Expanded(
                child: _buildStandardNavItem(
                  2,
                  Icons.rss_feed_outlined,
                  Icons.rss_feed,
                  '订阅',
                ),
              ),
              Expanded(
                child: _buildStandardNavItem(
                  3,
                  Icons.person_outline,
                  Icons.person,
                  '我的',
                ),
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }

  Widget _buildStandardNavItem(
    int index,
    IconData icon,
    IconData activeIcon,
    String label,
  ) {
    final isSelected = _currentIndex == index;
    final colorScheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: label,
      child: GestureDetector(
        onTap: () {
          if (_currentIndex != index) {
            setState(() {
              _currentIndex = index;
            });
          }
        },
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: DesignTokens.spacingSm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                    width: isSelected ? DesignTokens.bottomIndicatorWidth : 0,
                    height: isSelected ? DesignTokens.bottomIndicatorHeight : 0,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? colorScheme.primary.withValues(alpha: 0.15)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(
                        DesignTokens.bottomIndicatorCornerRadius,
                      ),
                    ),
                  ),
                  Icon(
                    isSelected ? activeIcon : icon,
                    size: 24,
                    color: isSelected
                        ? colorScheme.secondary
                        : _navBarContentColor(
                            context.read<AppProvider>().currentNavBarColor,
                          ),
                  ),
                ],
              ),
              const SizedBox(height: DesignTokens.spacingXs),
              Text(
                label,
                style: TextStyle(
                  fontSize: DesignTokens.fontCaption,
                  color: isSelected
                      ? colorScheme.secondary
                      : _navBarContentColor(
                          context.read<AppProvider>().currentNavBarColor,
                        ),
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 侧边栏模式布局
  Widget _buildSidebarLayout(String sidebarGravity) {
    final sidebarIsEnd = sidebarGravity == 'end';
    return Scaffold(
      body: Stack(
        children: [
          // 主内容 - 使用 IndexedStack 避免切换时页面重建闪现
          RepaintBoundary(
            child: IndexedStack(
              index: _currentIndex,
              children: _pages,
            ),
          ),
          // 侧边栏开启按钮
          Positioned(
            top: MediaQuery.paddingOf(context).top + 4,
            left: sidebarIsEnd ? null : 8,
            right: sidebarIsEnd ? 8 : null,
            child: Material(
              color: Colors.transparent,
              child: IconButton(
                icon: Icon(
                  Icons.menu,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                onPressed: _openSidebar,
                tooltip: '打开菜单',
              ),
            ),
          ),
          // 侧边栏遮罩
          if (_sidebarOpen)
            GestureDetector(
              onTap: _closeSidebar,
              child: Container(
                color: Colors.black.withValues(alpha:0.5),
                width: double.infinity,
                height: double.infinity,
              ),
            ),
          // 侧边栏
          AnimatedPositioned(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            left: sidebarGravity == 'start' ? (_sidebarOpen ? 0 : -280) : null,
            right: sidebarGravity == 'end' ? (_sidebarOpen ? 0 : -280) : null,
            top: 0,
            bottom: 0,
            child: _buildSidebar(),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar() {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;

    return Container(
      width: 280,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha:0.2),
            blurRadius: 20,
            spreadRadius: 5,
          ),
        ],
      ),
      child: SafeArea(
        child: Column(
          children: [
            // 头部
            Container(
              padding: const EdgeInsets.all(DesignTokens.spacingXl),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer.withValues(alpha:0.3),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: colorScheme.primary,
                    child: Icon(Icons.person, color: colorScheme.onPrimary),
                  ),
                  const SizedBox(width: DesignTokens.spacingLg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '用户名',
                          style: TextStyle(
                            fontSize: DesignTokens.fontTitle,
                            fontWeight: FontWeight.bold,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          '今日阅读: 30分钟',
                          style: TextStyle(
                            fontSize: DesignTokens.fontBody,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // 导航项
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: DesignTokens.spacingSm),
                children: [
                  _buildSidebarItem(0, Icons.menu_book, '书架'),
                  _buildSidebarItem(1, Icons.explore, '发现'),
                  _buildSidebarItem(2, Icons.rss_feed, '订阅'),
                  _buildSidebarItem(3, Icons.person, '我的'),
                  const Divider(),
                  _buildSidebarItem(4, Icons.settings, '我的设置'),
                  _buildSidebarItem(5, Icons.info, '关于'),
                ],
              ),
            ),
            // 底部搜索
            Container(
              padding: const EdgeInsets.all(DesignTokens.spacingLg),
              child: GestureDetector(
                onTap: () {
                  _closeSidebar();
                  Navigator.pushNamed(context, AppRoutes.search);
                },
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DesignTokens.spacingLg,
                    vertical: DesignTokens.spacingMd,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha:0.1)
                        : Colors.black.withValues(alpha:0.05),
                    borderRadius: BorderRadius.circular(DesignTokens.panelRadius),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.search, color: colorScheme.onSurfaceVariant),
                      const SizedBox(width: DesignTokens.spacingMd),
                      Text(
                        '搜索',
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _navBarContentColor(Color background) {
    return ThemeData.estimateBrightnessForColor(background) == Brightness.dark
        ? Colors.white70
        : Colors.black54;
  }

  Widget _buildSidebarItem(int index, IconData icon, String label) {
    final isSelected = _currentIndex == index && index < 4;
    final colorScheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: label,
      child: ListTile(
        leading: Icon(
          icon,
          color: isSelected
              ? colorScheme.secondary
              : colorScheme.onSurfaceVariant,
        ),
        title: Text(
          label,
          style: TextStyle(
            color: isSelected ? colorScheme.secondary : colorScheme.onSurface,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
        selected: isSelected,
        selectedTileColor: colorScheme.secondary.withValues(alpha:0.12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DesignTokens.panelRadius)),
        onTap: () {
          if (index < 4) {
            setState(() {
              _currentIndex = index;
            });
            _closeSidebar();
          } else if (index == 4) {
            setState(() {
              _currentIndex = 3;
            });
            _closeSidebar();
          } else if (index == 5) {
            _closeSidebar();
            showAboutDialog(
              context: context,
              applicationName: '蛋的神器',
              applicationVersion: '1.0.0',
            );
          }
        },
      ),
    );
  }
}
