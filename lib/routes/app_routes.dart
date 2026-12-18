import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'dart:io' show Platform;
import '../models/book.dart';
import '../models/book_source.dart';
import '../pages/main/main_page.dart';
import '../pages/bookshelf/bookshelf_page.dart';
import '../pages/discovery/discovery_page.dart';
import '../pages/miniprogram/miniprogram_page.dart';
import '../pages/profile/profile_page.dart';
import '../pages/profile/book_source_manage_page.dart';
import '../pages/profile/book_source_edit_page.dart';
import '../pages/profile/book_source_import_page.dart';
import '../pages/profile/read_record_page.dart';
import '../pages/profile/bookmark_page.dart';
import '../pages/profile/storage_manage_page.dart';
import '../pages/profile/backup_restore_page.dart';
import '../pages/profile/replace_rule_page.dart';
import '../pages/profile/dict_rule_page.dart';
import '../pages/profile/txt_toc_rule_page.dart';
import '../pages/search/search_page.dart';
import '../pages/detail/detail_page.dart';
import '../pages/reader/novel_reader_page.dart';
import '../pages/reader/comic_reader_page.dart';
import '../pages/player/video_player_page.dart';
import '../pages/player/audio_player_page.dart';
import '../pages/explore/explore_show_page.dart';
import '../pages/debug/book_source_debug_page.dart';
import '../pages/debug/crash_log_panel.dart';
import '../pages/detail/chapter_list_page.dart';
import '../pages/web/internal_browser_page.dart';
import '../widgets/miuix_predictive_back.dart';

class AppPageRoute<T> extends PageRouteBuilder<T>
    implements MiuixPredictiveBackRoute {
  AppPageRoute({
    required WidgetBuilder builder,
    RouteSettings? settings,
    bool maintainState = true,
    bool fullscreenDialog = false,
  }) : super(
          settings: settings,
          maintainState: maintainState,
          fullscreenDialog: fullscreenDialog,
          allowSnapshotting: false,
          transitionDuration: const Duration(milliseconds: 250),
          reverseTransitionDuration: const Duration(milliseconds: 250),
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
        );

  int _predictiveBackId = 0;
  final ValueNotifier<int> _predictiveRevision = ValueNotifier<int>(0);
  MiuixPredictiveBackPhase _predictivePhase = MiuixPredictiveBackPhase.idle;
  double _predictiveCommitFromValue = 1.0;
  bool _predictiveFromLeft = true;

  @override
  MiuixPredictiveBackPhase get predictivePhase => _predictivePhase;

  @override
  set predictivePhase(MiuixPredictiveBackPhase value) {
    _predictivePhase = value;
  }

  @override
  double get predictiveCommitFromValue => _predictiveCommitFromValue;

  @override
  set predictiveCommitFromValue(double value) {
    _predictiveCommitFromValue = value;
  }

  @override
  bool get predictiveFromLeft => _predictiveFromLeft;

  @override
  set predictiveFromLeft(bool value) {
    if (_predictiveFromLeft == value) return;
    _predictiveFromLeft = value;
    _bumpPredictive();
  }

  @override
  ValueListenable<int> get predictiveRevision => _predictiveRevision;

  void _bumpPredictive() {
    _predictiveRevision.value++;
  }

  @override
  void dispose() {
    _predictiveRevision.dispose();
    super.dispose();
  }

  /// 接管 Android 预测返回（线性跟手）：
  /// - 手势进行中把进度写进 route 动画（页面按手指线性平移/缩小/加圆角，不透明）；
  /// - 松手提交：按剩余距离线性滑出屏幕，再真正 pop；
  /// - 取消：按剩余距离线性回到 100%。
  @override
  void handleStartBackGesture({double progress = 0.0}) {
    final c = controller;
    if (c == null) return;
    _predictiveBackId++;
    c.stop();
    final value = progress.clamp(0.0, 1.0).toDouble();
    c.value = value;
    _predictiveCommitFromValue = value;
    _predictivePhase = MiuixPredictiveBackPhase.gesture;
    _bumpPredictive();
  }

  @override
  void handleUpdateBackGestureProgress({required double progress}) {
    if (!isCurrent || _predictivePhase != MiuixPredictiveBackPhase.gesture) {
      return;
    }
    final c = controller;
    if (c == null) return;
    c.value = progress.clamp(0.0, 1.0).toDouble();
  }

  @override
  void handleCancelBackGesture() {
    if (_predictivePhase != MiuixPredictiveBackPhase.gesture) return;
    final c = controller;
    final id = ++_predictiveBackId;
    if (c == null) {
      _predictivePhase = MiuixPredictiveBackPhase.idle;
      _bumpPredictive();
      return;
    }
    _predictivePhase = MiuixPredictiveBackPhase.cancel;
    _bumpPredictive();
    final remaining = (1.0 - c.value).clamp(0.0, 1.0);
    final duration = Duration(
      milliseconds: (80 + remaining * 220).round().clamp(100, 300),
    );
    unawaited(
      c
          .animateTo(1.0, duration: duration, curve: Curves.linear)
          .orCancel
          .then(
            (_) {
              if (id != _predictiveBackId) return;
              c.value = 1.0;
              _predictivePhase = MiuixPredictiveBackPhase.idle;
              _bumpPredictive();
            },
            onError: (Object _) {},
          ),
    );
  }

  @override
  void handleCommitBackGesture() {
    if (_predictivePhase != MiuixPredictiveBackPhase.gesture) return;
    final c = controller;
    final id = ++_predictiveBackId;
    if (c == null) {
      _predictivePhase = MiuixPredictiveBackPhase.idle;
      _bumpPredictive();
      navigator?.pop();
      return;
    }
    _predictiveCommitFromValue = c.value;
    _predictivePhase = MiuixPredictiveBackPhase.commit;
    _bumpPredictive();
    final remaining = c.value.clamp(0.0, 1.0);
    final duration = Duration(
      milliseconds: (80 + remaining * 220).round().clamp(100, 300),
    );
    unawaited(
      c
          .animateTo(0.0, duration: duration, curve: Curves.linear)
          .orCancel
          .then(
            (_) {
              if (id != _predictiveBackId) return;
              _predictivePhase = MiuixPredictiveBackPhase.idle;
              _bumpPredictive();
              if (isCurrent) navigator?.pop();
            },
            onError: (Object _) {},
          ),
    );
  }

  /// Android 用 MIUIX 预测返回转场（跟手缩小 + 圆角 + 遮罩），
  /// 其余平台保留原有的淡入上滑转场。
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final isAndroid = !kIsWeb && Platform.isAndroid;
    if (isAndroid) {
      return MiuixPredictiveBackDetector(
        route: this,
        child: MiuixPredictiveBackTransition(
          animation: animation,
          route: this,
          child: child,
        ),
      );
    }
    final curve = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.0, 0.08),
          end: Offset.zero,
        ).animate(curve),
        child: child,
      ),
    );
  }

  /// [修复 Bug #2] 启用 iOS 侧滑返回手势
  /// PageRouteBuilder 默认 popGestureEnabled 返回 false，导致 iOS 边缘侧滑失效
  /// iOS / macOS 直接允许；Android 走基类校验（首路由 / PopScope 拦截 /
  /// 动画进行中不接管），以便 14+ 的系统预测返回手势能真正驱动转场。
  @override
  bool get popGestureEnabled {
    if (kIsWeb) return false;
    if (Platform.isIOS || Platform.isMacOS) return true;
    return super.popGestureEnabled;
  }
}

class AppRoutes {
  static const String main = '/';
  static const String bookshelf = '/bookshelf';
  static const String discovery = '/discovery';
  static const String miniprogram = '/miniprogram';
  static const String profile = '/profile';
  static const String bookSourceManage = '/book-source-manage';
  static const String bookSourceEdit = '/book-source-edit';
  static const String bookSourceImport = '/book-source-import';
  static const String readRecord = '/read-record';
  static const String bookmark = '/bookmark';
  static const String storageManage = '/storage-manage';
  static const String backupRestore = '/backup-restore';
  static const String replaceRule = '/replace-rule';
  static const String dictRule = '/dict-rule';
  static const String txtTocRule = '/txt-toc-rule';
  static const String search = '/search';
  static const String detail = '/detail';
  static const String novelReader = '/novel-reader';
  static const String comicReader = '/comic-reader';
  static const String videoPlayer = '/video-player';
  static const String audioPlayer = '/audio-player';
  static const String exploreShow = '/explore-show';
  static const String bookSourceDebug = '/book-source-debug';
  static const String crashLogs = '/crash-logs';
  static const String chapterList = '/chapter-list';
  static const String internalBrowser = '/internal-browser';

  static Route<dynamic> generateRoute(RouteSettings settings) {
    switch (settings.name) {
      case main:
        return AppPageRoute(builder: (_) => const MainPage());
      case bookshelf:
        return AppPageRoute(builder: (_) => const BookshelfPage());
      case discovery:
        return AppPageRoute(builder: (_) => const DiscoveryPage());
      case miniprogram:
        return AppPageRoute(builder: (_) => const MiniprogramPage());
      case profile:
        return AppPageRoute(builder: (_) => const ProfilePage());
      case bookSourceManage:
        return AppPageRoute(builder: (_) => const BookSourceManagePage());
      case bookSourceEdit:
        final args = settings.arguments as Map<String, dynamic>?;
        return AppPageRoute(
          builder: (_) => BookSourceEditPage(sourceUrl: args?['sourceUrl']),
        );
      case readRecord:
        final args = settings.arguments as Map<String, dynamic>?;
        return AppPageRoute(
          builder: (_) => ReadRecordPage(bookUrl: args?['bookUrl']),
        );
      case bookmark:
        return AppPageRoute(builder: (_) => const BookmarkPage());
      case storageManage:
        return AppPageRoute(builder: (_) => const StorageManagePage());
      case backupRestore:
        return AppPageRoute(builder: (_) => const BackupRestorePage());
      case replaceRule:
        return AppPageRoute(builder: (_) => const ReplaceRulePage());
      case dictRule:
        return AppPageRoute(builder: (_) => const DictRulePage());
      case txtTocRule:
        return AppPageRoute(builder: (_) => const TxtTocRulePage());
      case search:
        final args = settings.arguments as Map<String, dynamic>?;
        return AppPageRoute(
          builder: (_) => SearchPage(
            initialKeyword: args?['keyword'],
            sourceUrl: args?['sourceUrl'],
          ),
        );
      case detail:
        final args = settings.arguments;
        Map<String, dynamic>? argsMap;
        if (args is Map<String, dynamic>) {
          argsMap = args;
        } else if (args is Map) {
          argsMap = Map<String, dynamic>.from(args);
        }
        final bookData = argsMap?['bookData'];
        Book? initialBook;
        if (bookData is Book) {
          initialBook = bookData;
        } else if (bookData is Map) {
          try {
            initialBook = Book.fromJson(Map<String, dynamic>.from(bookData));
          } catch (e) {
            debugPrint('Book.fromJson error: $e');
          }
        }
        return AppPageRoute(
          builder: (_) => DetailPage(
            bookUrl: argsMap?['bookUrl'] ?? argsMap?['bookId'] ?? '',
            initialBook: initialBook,
          ),
        );
      case novelReader:
        final args = settings.arguments;
        Map<String, dynamic>? argsMap;
        if (args is Map<String, dynamic>) {
          argsMap = args;
        } else if (args is Map) {
          argsMap = Map<String, dynamic>.from(args);
        }
        final bookData = argsMap?['bookData'];
        Book? initialBook;
        if (bookData is Book) {
          initialBook = bookData;
        } else if (bookData is Map) {
          try {
            initialBook = Book.fromJson(Map<String, dynamic>.from(bookData));
          } catch (e) {
            debugPrint('Book.fromJson error: $e');
          }
        }
        return AppPageRoute(
          builder: (_) => NovelReaderPage(
            bookUrl: argsMap?['bookUrl'] ?? argsMap?['bookId'] ?? '',
            chapterIndex: argsMap?['chapterIndex'] ?? 0,
            resumeProgress:
                argsMap?['resumeProgress'] == true ||
                !(argsMap?.containsKey('chapterIndex') ?? false),
            initialBook: initialBook,
          ),
        );
      case comicReader:
        final args = settings.arguments;
        Map<String, dynamic>? argsMap;
        if (args is Map<String, dynamic>) {
          argsMap = args;
        } else if (args is Map) {
          argsMap = Map<String, dynamic>.from(args);
        }
        final bookData = argsMap?['bookData'];
        Book? initialBook;
        if (bookData is Book) {
          initialBook = bookData;
        } else if (bookData is Map) {
          try {
            initialBook = Book.fromJson(Map<String, dynamic>.from(bookData));
          } catch (e) {
            debugPrint('Book.fromJson error: $e');
          }
        }
        return AppPageRoute(
          builder: (_) => ComicReaderPage(
            bookUrl: argsMap?['bookUrl'] ?? argsMap?['bookId'] ?? '',
            chapterIndex: argsMap?['chapterIndex'] ?? 0,
            resumeProgress:
                argsMap?['resumeProgress'] == true ||
                !(argsMap?.containsKey('chapterIndex') ?? false),
            initialBook: initialBook,
          ),
        );
      case videoPlayer:
        final args = settings.arguments as Map<String, dynamic>?;
        return AppPageRoute(
          builder: (_) => VideoPlayerPage(
            bookId: args?['bookId'] ?? '',
            episodeId: args?['episodeId'] ?? '',
          ),
        );
      case audioPlayer:
        final args = settings.arguments as Map<String, dynamic>?;
        return AppPageRoute(
          builder: (_) => AudioPlayerPage(
            bookId: args?['bookId'] ?? '',
            trackId: args?['trackId'] ?? '',
          ),
        );
      case exploreShow:
        final args = settings.arguments as Map<String, dynamic>?;
        return AppPageRoute(
          builder: (_) => ExploreShowPage(
            sourceUrl: args?['sourceUrl'] ?? '',
            sourceName: args?['sourceName'] ?? '',
            exploreName: args?['exploreName'] ?? '',
            exploreUrl: args?['exploreUrl'] ?? '',
          ),
        );
      case bookSourceDebug:
        final debugArgs = settings.arguments as Map<String, dynamic>?;
        final sourceObj = debugArgs?['source'];
        return AppPageRoute(
          builder: (_) => BookSourceDebugPage(
            sourceUrl: debugArgs?['sourceUrl'],
            source: sourceObj is BookSource ? sourceObj : null,
          ),
        );
      case crashLogs:
        return AppPageRoute(builder: (_) => const CrashLogPanel());
      case chapterList:
        final args = settings.arguments;
        Map<String, dynamic>? argsMap;
        if (args is Map<String, dynamic>) {
          argsMap = args;
        } else if (args is Map) {
          argsMap = Map<String, dynamic>.from(args);
        }
        final bookData = argsMap?['bookData'];
        Book? initialBook;
        if (bookData is Book) {
          initialBook = bookData;
        } else if (bookData is Map) {
          try {
            initialBook = Book.fromJson(Map<String, dynamic>.from(bookData));
          } catch (e) {
            debugPrint('Book.fromJson error: $e');
          }
        }
        return AppPageRoute(
          builder: (_) => ChapterListPage(
            bookUrl: argsMap?['bookUrl'] ?? '',
            currentChapterIndex: argsMap?['currentChapterIndex'] ?? 0,
            initialBook: initialBook,
          ),
        );
      case bookSourceImport:
        final args = settings.arguments;
        String? initialText;
        if (args is String) {
          initialText = args;
        } else if (args is Map) {
          initialText = args['text']?.toString();
        }
        return AppPageRoute(
          builder: (_) => BookSourceImportPage(initialText: initialText),
        );
      case internalBrowser:
        final args = settings.arguments as Map<String, dynamic>?;
        final rawHeaders = args?['headers'];
        return AppPageRoute(
          builder: (_) => InternalBrowserPage(
            url: args?['url'] ?? '',
            title: args?['title'] ?? '',
            sourceUrl: args?['sourceUrl'] ?? '',
            sourceName: args?['sourceName'] ?? '',
            headers: rawHeaders is Map
                ? rawHeaders.map(
                    (key, value) => MapEntry(key.toString(), value.toString()),
                  )
                : const {},
          ),
        );
      default:
        return AppPageRoute(
          builder: (_) =>
              Scaffold(body: Center(child: Text('未找到路由: ${settings.name}'))),
        );
    }
  }
}
