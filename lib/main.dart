import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'database/biometric_service.dart';
import 'database/notification_service.dart';
import 'viewmodels/expense_viewmodel.dart';
import 'views/home_screen.dart';

/// Application entry point.
///
/// Ensures Flutter bindings and Android local notifications are initialized
/// prior to launching the SpendSmart widget tree.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.instance.init();

  runApp(const SpendSmartApp());
}

/// Root widget configuring dependency injection via [MultiProvider],
/// Material Design 3 Light & Dark themes, and the optional Biometric App Lock.
class SpendSmartApp extends StatelessWidget {
  /// Primary brand seed color used to derive cohesive Material 3 palettes.
  static const Color _brandSeedColor = Color(0xFF0F766E);

  /// Cached Material 3 Light theme to avoid rebuilding [ThemeData] unnecessarily.
  static final ThemeData _lightTheme = _buildTheme(Brightness.light);

  /// Cached Material 3 Dark theme to avoid rebuilding [ThemeData] unnecessarily.
  static final ThemeData _darkTheme = _buildTheme(Brightness.dark);

  /// Creates the root [SpendSmartApp].
  const SpendSmartApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: <ChangeNotifierProvider<ExpenseViewModel>>[
        ChangeNotifierProvider<ExpenseViewModel>(
          create: (_) => ExpenseViewModel()..initialize(),
        ),
      ],
      // Use Selector so MaterialApp only rebuilds when dark mode toggles,
      // not on every transaction update while child routes are popping.
      child: Selector<ExpenseViewModel, bool>(
        selector: (_, ExpenseViewModel vm) => vm.isDarkMode,
        builder: (BuildContext context, bool isDarkMode, Widget? child) {
          return MaterialApp(
            title: 'SpendSmart',
            debugShowCheckedModeBanner: false,
            themeMode: isDarkMode ? ThemeMode.dark : ThemeMode.light,
            theme: _lightTheme,
            darkTheme: _darkTheme,
            home: child,
          );
        },
        child: const _AppLockGate(child: HomeScreen()),
      ),
    );
  }

  /// Constructs a cohesive Material Design 3 [ThemeData] for the given [brightness].
  static ThemeData _buildTheme(Brightness brightness) {
    final ColorScheme colorScheme = ColorScheme.fromSeed(
      seedColor: _brandSeedColor,
      brightness: brightness,
    );

    final bool isDark = brightness == Brightness.dark;

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: isDark
          ? colorScheme.surface
          : colorScheme.surfaceContainerLowest,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 2,
        backgroundColor: isDark
            ? colorScheme.surface
            : colorScheme.surfaceContainerLowest,
        foregroundColor: colorScheme.onSurface,
      ),
      cardTheme: CardThemeData(
        elevation: isDark ? 1 : 0.5,
        color: isDark ? colorScheme.surfaceContainerLow : colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colorScheme.primary, width: 2),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        elevation: 3,
        indicatorColor: colorScheme.primaryContainer,
      ),
    );
  }
}

/// Lifecycle-aware security gate that prompts for biometric or device PIN
/// authentication on app startup and resume whenever App Lock is enabled.
///
/// Gracefully falls back (unlocks automatically) if the device has no
/// biometrics or screen lock credentials configured.
class _AppLockGate extends StatefulWidget {
  final Widget child;

  const _AppLockGate({required this.child});

  @override
  State<_AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<_AppLockGate>
    with WidgetsBindingObserver {
  bool _hasEvaluatedInitialLock = false;
  bool _isLocked = false;
  bool _isAuthenticating = false;
  bool _wasBackgrounded = false;
  String? _statusMessage;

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
    if (!mounted) {
      return;
    }

    final ExpenseViewModel viewModel = context.read<ExpenseViewModel>();
    if (!viewModel.isAppLockEnabled) {
      _wasBackgrounded = false;
      return;
    }

    // Track full backgrounding (`paused`) while ignoring transient `inactive`
    // transitions caused by the system biometric dialog itself.
    if (state == AppLifecycleState.paused && !_isAuthenticating) {
      _wasBackgrounded = true;
      setState(() {
        _isLocked = true;
        _statusMessage = null;
      });
    } else if (state == AppLifecycleState.resumed &&
        _wasBackgrounded &&
        !_isAuthenticating) {
      _wasBackgrounded = false;
      _triggerAuthentication();
    }
  }

  /// Evaluates initial lock state once [ExpenseViewModel] finishes loading
  /// saved preferences from `SharedPreferences`.
  void _evaluateInitialLockIfNeeded(ExpenseViewModel viewModel) {
    if (_hasEvaluatedInitialLock || viewModel.isLoading) {
      return;
    }
    _hasEvaluatedInitialLock = true;

    if (viewModel.isAppLockEnabled) {
      _isLocked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _triggerAuthentication();
        }
      });
    }
  }

  /// Invokes [BiometricService] to unlock the application, with graceful
  /// fallback if the device lacks biometric or PIN configuration.
  Future<void> _triggerAuthentication() async {
    if (_isAuthenticating || !mounted) {
      return;
    }

    setState(() {
      _isAuthenticating = true;
      _statusMessage = null;
    });

    final BiometricAuthResult result = await BiometricService.instance
        .authenticate(
          reason: 'Authenticate with Fingerprint or Device PIN to unlock SpendSmart',
        );

    if (!mounted) {
      return;
    }

    setState(() {
      _isAuthenticating = false;
      if (result == BiometricAuthResult.authenticated ||
          result == BiometricAuthResult.unavailable) {
        // Gracefully unlock on success or when device has no auth configured.
        _isLocked = false;
        _statusMessage = null;
      } else {
        _isLocked = true;
        _statusMessage = 'Authentication required to unlock SpendSmart.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseViewModel viewModel = context.watch<ExpenseViewModel>();
    _evaluateInitialLockIfNeeded(viewModel);

    if (!_isLocked || !viewModel.isAppLockEnabled) {
      return widget.child;
    }

    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                CircleAvatar(
                  radius: 40,
                  backgroundColor: colorScheme.primaryContainer,
                  child: Icon(
                    Icons.fingerprint_rounded,
                    size: 44,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'SpendSmart is Locked',
                  style: textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  _statusMessage ??
                      'Verify your fingerprint or device PIN to view your finances.',
                  textAlign: TextAlign.center,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 28),
                FilledButton.icon(
                  onPressed: _isAuthenticating ? null : _triggerAuthentication,
                  icon: _isAuthenticating
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.lock_open_rounded),
                  label: Text(
                    _isAuthenticating ? 'Authenticating...' : 'Unlock',
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 14,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
