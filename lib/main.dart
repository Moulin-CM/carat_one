import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:invoice_generator/constants/app_translations.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, kIsWeb, defaultTargetPlatform, TargetPlatform,
         FlutterError, FlutterErrorDetails;
import 'package:firebase_core/firebase_core.dart';
import 'package:invoice_generator/viewmodels/sell_view_model.dart';
import 'package:provider/provider.dart';
import 'firebase_options.dart';
import 'views/auth/auth_wrapper.dart';
import 'views/splash/splash_view.dart';
import 'services/notification_service.dart';
import 'services/ads_service.dart';
import 'services/analytics_service.dart';
import 'services/subscription_service.dart';
import 'viewmodels/subscription_viewmodel.dart';
import 'services/localization_service.dart';


Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Firebase with a timeout. On web the Firebase JS SDK is
  // pulled from gstatic.com; if that's blocked (ad blockers, restrictive
  // networks) the future never resolves and the spinner spins forever.
  // The timeout guarantees we reach runApp() so the UI is at least
  // visible — downstream auth/database calls will surface the failure
  // contextually rather than hanging the whole bootstrap.
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    ).timeout(const Duration(seconds: 10));
  } catch (e) {
    debugPrint('Firebase init failed or timed out: $e');
  }

  // Localization needs to run before runApp so the first frame uses the
  // right language. SharedPreferences on web is just localStorage so this
  // is fast — but we still guard with a timeout for safety.
  final locService = LocalizationService();
  try {
    await locService.initialize().timeout(const Duration(seconds: 5));
  } catch (e) {
    debugPrint('Localization init failed or timed out: $e');
  }

  // Subscription init only wires up listeners (no awaitable network call),
  // so it can run in the background without blocking the first frame.
  // ignore: unawaited_futures
  Future(() async {
    try {
      await SubscriptionService().initialize();
    } catch (e) {
      debugPrint('Subscription init failed: $e');
    }
  });

  // Set preferred orientations only on mobile platforms (not web). This
  // runs before runApp so the first frame is laid out correctly.
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }

  // Kick the UI off immediately. Anything below runs in parallel with the
  // splash animation so the user never sees a stalled main thread.
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => SubscriptionViewModel()),
        ChangeNotifierProvider.value(value: locService),
        ChangeNotifierProvider(
          create: (_) => ShellViewModel(),
        ),
      ],
      child: const InvoiceApp(),
    ),
  );

  // Notification setup hits platform channels (timezone, exact-alarm
  // permission, channel creation) — fire-and-forget so it doesn't block
  // the first frame.
  // ignore: unawaited_futures
  Future(() async {
    try {
      await NotificationService.initialize();
    } catch (e) {
      // Notification initialization failed, but app can still run.
      debugPrint('Failed to initialize notifications: $e');
    }
  });

  // Initialize AdMob in the background — never block app startup on ads.
  // The service is a no-op on web/desktop so this is safe everywhere.
  // ignore: unawaited_futures
  AdsService.instance.initialize();

  // Product analytics — installs, sessions, feature use, crashes. Fire-and-
  // forget so a network hiccup never delays the first frame. Feeds the
  // /analytics/ RTDB path that the admin panel aggregates for the weekly
  // performance report.
  // ignore: unawaited_futures
  AnalyticsService.instance.initialize();

  // Ship uncaught Flutter errors as analytics crashes so the admin panel
  // can surface the crash-free-rate signal without needing Crashlytics.
  final previousOnError = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    previousOnError?.call(details);
    // ignore: unawaited_futures
    AnalyticsService.instance.logCrash(
      details.exceptionAsString(),
      stack: details.stack?.toString(),
    );
  };
}

class InvoiceApp extends StatefulWidget {
  const InvoiceApp({super.key});

  @override
  State<InvoiceApp> createState() => _InvoiceAppState();
}

class _InvoiceAppState extends State<InvoiceApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Log session end whenever the app is backgrounded or detached so
    // the admin panel can compute avg-session-length. New sessions are
    // stamped at cold start by AnalyticsService.initialize().
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      // ignore: unawaited_futures
      AnalyticsService.instance.logSessionEnd();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<LocalizationService>(
      builder: (context, localization, child) {
        return MaterialApp(
          key: ValueKey(localization.currentLanguage),
          title: 'CaratOne'.tr,
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4F8AF4)),
            useMaterial3: true,
            scaffoldBackgroundColor: const Color(0xFFF5F7FB),
            appBarTheme: const AppBarTheme(
              centerTitle: false,
              titleSpacing: 0,
              iconTheme: IconThemeData(color: Colors.black87),
              titleTextStyle: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.black87),
            ),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: const Color(0xFFF5F7FB),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
              ),
            ),
            cardTheme: CardThemeData(
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
          home: const SplashView(),
          routes: {
            '/home': (context) => const AuthWrapper(),
          },
        );
      },
    );
  }
}
