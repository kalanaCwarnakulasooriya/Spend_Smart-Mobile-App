import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/db_helper.dart';
import '../database/notification_service.dart';
import '../models/savings_goal_model.dart';
import '../models/transaction_model.dart';

/// Represents a supported display currency option in SpendSmart, including its
/// exchange rate relative to the base storage currency (**LKR**).
class CurrencyOption {
  /// ISO 4217 currency code stored in `SharedPreferences` (e.g., `'LKR'`).
  final String code;

  /// Symbol prefix formatted before numeric amounts (e.g., `'Rs. '`, `'£'`, `'\$'`).
  final String symbol;

  /// Human-readable display label shown in the Currency picker dialog.
  final String name;

  /// Multiplier converting a base LKR amount into this currency
  /// (e.g., `1 / 300.0` for USD where 1 USD = 300 LKR).
  final double rateFromLkr;

  /// Short subtitle describing the exchange rate relative to LKR.
  final String rateSubtitle;

  /// Creates an immutable [CurrencyOption].
  const CurrencyOption({
    required this.code,
    required this.symbol,
    required this.name,
    required this.rateFromLkr,
    required this.rateSubtitle,
  });
}

/// Represents a single day's total expenses (in base LKR) for the 7-day
/// Weekly Bar Chart.
class DailySpendingPoint {
  /// Calendar date for this bar.
  final DateTime date;

  /// Short weekday abbreviation (e.g., `'Mon'`, `'Tue'`).
  final String dayLabel;

  /// Sum of all expenses recorded on [date] stored in base LKR.
  final double amount;

  /// Creates an immutable [DailySpendingPoint].
  const DailySpendingPoint({
    required this.date,
    required this.dayLabel,
    required this.amount,
  });
}

/// MVVM ViewModel managing SpendSmart's application state, SQLite CRUD
/// synchronization, month-based browsing, real-time search & filtering,
/// real currency conversion (base LKR -> LKR/USD/GBP), financial insights,
/// user preferences (`SharedPreferences`), automated budget alert
/// notifications, CSV export, and report sharing.
class ExpenseViewModel extends ChangeNotifier {
  /// SharedPreferences key for storing the user's monthly spending limit (in LKR).
  static const String _budgetPrefKey = 'monthly_budget';

  /// SharedPreferences key for storing the Dark Mode theme preference.
  static const String _darkModePrefKey = 'is_dark_mode';

  /// SharedPreferences key for storing the Biometric App Lock preference.
  static const String _appLockPrefKey = 'is_app_lock_enabled';

  /// SharedPreferences key for storing the selected currency ISO code.
  static const String _currencyPrefKey = 'currency_code';

  /// Supported global currencies with exchange rates relative to base LKR.
  ///
  /// - `LKR` (`Rs.`): `1.0` (base currency stored in SQLite & SharedPreferences)
  /// - `USD` (`$`): `1 / 300.0` (1 USD = 300 LKR)
  /// - `GBP` (`£`): `1 / 380.0` (1 GBP = 380 LKR)
  static const List<CurrencyOption> supportedCurrencies = <CurrencyOption>[
    CurrencyOption(
      code: 'LKR',
      symbol: 'Rs. ',
      name: 'Sri Lankan Rupee (Rs.)',
      rateFromLkr: 1.0,
      rateSubtitle: 'LKR • Base currency',
    ),
    CurrencyOption(
      code: 'GBP',
      symbol: '£',
      name: 'British Pound (£)',
      rateFromLkr: 1 / 380.0,
      rateSubtitle: 'GBP • 1 GBP = 380 LKR',
    ),
    CurrencyOption(
      code: 'USD',
      symbol: '\$',
      name: 'US Dollar (\$)',
      rateFromLkr: 1 / 300.0,
      rateSubtitle: 'USD • 1 USD = 300 LKR',
    ),
  ];

  /// Filter constant representing all transaction types.
  static const String filterAll = 'all';

  /// Filter constant representing income transactions only.
  static const String filterIncome = TransactionModel.typeIncome;

  /// Filter constant representing expense transactions only.
  static const String filterExpense = TransactionModel.typeExpense;

  /// Default monthly budget in base LKR applied before the user customizes it.
  static const double defaultMonthlyBudget = 50000.0;

  /// Warning threshold percentage (80%) for triggering local budget alerts.
  static const double _warningThreshold = 0.80;

  /// Exceeded threshold percentage (100%) for critical budget alerts.
  static const double _exceededThreshold = 1.00;

  /// Shared date formatter for transaction list display.
  final DateFormat _dateFormatter = DateFormat('dd MMM yyyy');

  /// ISO-like date formatter for CSV rows.
  final DateFormat _csvDateFormatter = DateFormat('yyyy-MM-dd');

  /// Month header formatter for the dashboard month switcher.
  final DateFormat _monthFormatter = DateFormat('MMMM yyyy');

  /// Weekday label formatter for the 7-day weekly bar chart.
  final DateFormat _weekdayFormatter = DateFormat('E');

  List<TransactionModel> _transactions = <TransactionModel>[];
  List<SavingsGoalModel> _savingsGoals = <SavingsGoalModel>[];
  double _monthlyBudget = defaultMonthlyBudget;
  bool _isDarkMode = false;
  bool _isAppLockEnabled = false;
  bool _isLoading = false;
  String _currencyCode = 'LKR';

  /// Currently selected year & month (normalized to the 1st of that month).
  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month);

  // Real-time search and filter state for the Transactions tab.
  String _searchQuery = '';
  String _typeFilter = filterAll;
  String? _categoryFilter;

  /// Read-only view of all persisted transactions (amounts stored in base LKR),
  /// ordered from newest to oldest.
  UnmodifiableListView<TransactionModel> get transactions =>
      UnmodifiableListView<TransactionModel>(_transactions);

  /// Read-only view of all persisted savings goals (amounts stored in base LKR).
  UnmodifiableListView<SavingsGoalModel> get savingsGoals =>
      UnmodifiableListView<SavingsGoalModel>(_savingsGoals);

  /// Total amount saved across all savings goals (in base LKR).
  double get totalGoalsSaved => savingsGoals.fold<double>(
    0.0,
    (double sum, SavingsGoalModel goal) => sum + goal.savedAmount,
  );

  /// Combined target amount across all savings goals (in base LKR).
  double get totalGoalsTarget => savingsGoals.fold<double>(
    0.0,
    (double sum, SavingsGoalModel goal) => sum + goal.targetAmount,
  );

  /// Count of savings goals that have reached or exceeded their target amount.
  int get completedGoalsCount =>
      savingsGoals.where((SavingsGoalModel goal) => goal.isCompleted).length;

  /// Active month selected via the dashboard month switcher.
  DateTime get selectedMonth => _selectedMonth;

  /// Human-readable label for [selectedMonth] (e.g., `"December 2026"`).
  String get selectedMonthLabel => _monthFormatter.format(_selectedMonth);

  /// Returns `true` when [selectedMonth] matches the current calendar month.
  bool get isCurrentMonth {
    final DateTime now = DateTime.now();
    return _selectedMonth.year == now.year && _selectedMonth.month == now.month;
  }

  /// Transactions belonging to [selectedMonth], ordered newest first.
  UnmodifiableListView<TransactionModel> get monthlyTransactions {
    final List<TransactionModel> inMonth = transactions
        .where(
          (TransactionModel tx) =>
              tx.date.year == _selectedMonth.year &&
              tx.date.month == _selectedMonth.month,
        )
        .toList();
    return UnmodifiableListView<TransactionModel>(inMonth);
  }

  /// Read-only view of transactions in [selectedMonth] matching the active
  /// [searchQuery], [typeFilter], and optional [categoryFilter].
  UnmodifiableListView<TransactionModel> get filteredTransactions {
    final String normalizedQuery = _searchQuery.trim().toLowerCase();

    final List<TransactionModel> results = monthlyTransactions.where((
      TransactionModel tx,
    ) {
      // 1. Type filter (All / Income / Expense)
      if (_typeFilter == filterIncome && !tx.isIncome) {
        return false;
      }
      if (_typeFilter == filterExpense && !tx.isExpense) {
        return false;
      }

      // 2. Optional category filter
      if (_categoryFilter != null && tx.category != _categoryFilter) {
        return false;
      }

      // 3. Real-time text search on title or category
      if (normalizedQuery.isNotEmpty) {
        final bool matchesTitle = tx.title.toLowerCase().contains(
          normalizedQuery,
        );
        final bool matchesCategory = tx.category.toLowerCase().contains(
          normalizedQuery,
        );
        if (!matchesTitle && !matchesCategory) {
          return false;
        }
      }

      return true;
    }).toList();

    return UnmodifiableListView<TransactionModel>(results);
  }

  /// Active search text applied to transaction titles and categories.
  String get searchQuery => _searchQuery;

  /// Active type filter: [filterAll], [filterIncome], or [filterExpense].
  String get typeFilter => _typeFilter;

  /// Optional active category filter (`null` means all categories).
  String? get categoryFilter => _categoryFilter;

  /// Returns `true` when any search query, type filter, or category filter is active.
  bool get hasActiveFilters =>
      _searchQuery.trim().isNotEmpty ||
      _typeFilter != filterAll ||
      _categoryFilter != null;

  /// Active ISO currency code (`'LKR'`, `'GBP'`, or `'USD'`).
  String get currencyCode => _currencyCode;

  /// Active [CurrencyOption] metadata corresponding to [currencyCode].
  CurrencyOption get activeCurrency => supportedCurrencies.firstWhere(
    (CurrencyOption option) => option.code == currencyCode,
    orElse: () => supportedCurrencies.first,
  );

  /// Active currency symbol prefix (e.g., `'Rs. '`, `'£'`, `'\$'`).
  String get currencySymbol => activeCurrency.symbol;

  /// User-configured monthly budget limit stored in base LKR (defaults to 50,000.00).
  double get monthlyBudget => _monthlyBudget;

  /// Whether the app is currently using Dark Mode.
  bool get isDarkMode => _isDarkMode;

  /// Whether Biometric / Device PIN App Lock is enabled.
  bool get isAppLockEnabled => _isAppLockEnabled;

  /// Whether the initial data load is currently in progress.
  bool get isLoading => _isLoading;

  /// Sum of income transactions in [selectedMonth] (in base LKR).
  double get totalIncome => monthlyTransactions
      .where((TransactionModel tx) => tx.isIncome)
      .fold<double>(0.0, (double sum, TransactionModel tx) => sum + tx.amount);

  /// Sum of expense transactions in [selectedMonth] (in base LKR).
  double get totalExpenses => monthlyTransactions
      .where((TransactionModel tx) => tx.isExpense)
      .fold<double>(0.0, (double sum, TransactionModel tx) => sum + tx.amount);

  /// Net financial balance (`totalIncome - totalExpenses`) for [selectedMonth]
  /// in base LKR.
  double get balance => totalIncome - totalExpenses;

  /// Ratio of [selectedMonth] expenses against the configured [monthlyBudget].
  /// Currency-invariant because both values are stored in base LKR.
  double get budgetUsageRatio =>
      monthlyBudget > 0 ? totalExpenses / monthlyBudget : 0.0;

  /// Aggregated expense totals for [selectedMonth] (in base LKR) grouped by
  /// category and sorted descending for chart and legend visualization.
  Map<String, double> get expensesByCategory {
    final Map<String, double> totals = <String, double>{};

    for (final TransactionModel tx in monthlyTransactions) {
      if (tx.isExpense) {
        totals[tx.category] = (totals[tx.category] ?? 0.0) + tx.amount;
      }
    }

    final List<MapEntry<String, double>> sortedEntries = totals.entries.toList()
      ..sort(
        (MapEntry<String, double> a, MapEntry<String, double> b) =>
            b.value.compareTo(a.value),
      );

    return Map<String, double>.fromEntries(sortedEntries);
  }

  /// Total number of calendar days in [selectedMonth].
  int get daysInSelectedMonth =>
      DateTime(_selectedMonth.year, _selectedMonth.month + 1, 0).day;

  /// Number of elapsed days used as the denominator for [dailyAverageSpending].
  int get elapsedDaysInSelectedMonth {
    final DateTime now = DateTime.now();
    final DateTime currentMonthStart = DateTime(now.year, now.month);
    if (_selectedMonth.isAfter(currentMonthStart)) {
      return daysInSelectedMonth;
    }
    if (isCurrentMonth) {
      return now.day.clamp(1, daysInSelectedMonth);
    }
    return daysInSelectedMonth;
  }

  /// Number of remaining days (inclusive of today) in [selectedMonth].
  /// Returns `0` for completed past months.
  int get remainingDaysInSelectedMonth {
    final DateTime now = DateTime.now();
    final DateTime currentMonthStart = DateTime(now.year, now.month);
    if (_selectedMonth.isBefore(currentMonthStart)) {
      return 0;
    }
    if (isCurrentMonth) {
      return (daysInSelectedMonth - now.day + 1).clamp(1, daysInSelectedMonth);
    }
    return daysInSelectedMonth;
  }

  /// Average daily spending for [selectedMonth] (in base LKR).
  double get dailyAverageSpending {
    final int days = elapsedDaysInSelectedMonth;
    return days > 0 ? totalExpenses / days : 0.0;
  }

  /// Maximum recommended daily spending (in base LKR) for the remaining days
  /// in [selectedMonth] to stay within [monthlyBudget].
  double get safeToSpendPerDay {
    final double remainingBudget = monthlyBudget - totalExpenses;
    final int remainingDays = remainingDaysInSelectedMonth;
    if (remainingBudget <= 0 || remainingDays <= 0) {
      return 0.0;
    }
    return remainingBudget / remainingDays;
  }

  /// Highest spending expense category in [selectedMonth] (amount in base LKR),
  /// or `null` if none.
  MapEntry<String, double>? get highestSpendingCategory {
    final Map<String, double> breakdown = expensesByCategory;
    if (breakdown.isEmpty) {
      return null;
    }
    return breakdown.entries.first;
  }

  /// Returns a 7-day rolling expense breakdown (amounts in base LKR) for the
  /// Weekly Bar Chart.
  ///
  /// Anchors to today when viewing the current month, or to the last day of
  /// [selectedMonth] when viewing past/future months.
  List<DailySpendingPoint> get weeklySpending {
    final DateTime now = DateTime.now();
    final DateTime anchorDay = isCurrentMonth
        ? DateTime(now.year, now.month, now.day)
        : DateTime(
            _selectedMonth.year,
            _selectedMonth.month,
            daysInSelectedMonth,
          );

    final List<DailySpendingPoint> points = <DailySpendingPoint>[];
    for (int offset = 6; offset >= 0; offset--) {
      final DateTime day = anchorDay.subtract(Duration(days: offset));
      final double dayTotal = transactions
          .where(
            (TransactionModel tx) =>
                tx.isExpense &&
                tx.date.year == day.year &&
                tx.date.month == day.month &&
                tx.date.day == day.day,
          )
          .fold<double>(
            0.0,
            (double sum, TransactionModel tx) => sum + tx.amount,
          );

      points.add(
        DailySpendingPoint(
          date: day,
          dayLabel: _weekdayFormatter.format(day),
          amount: dayTotal,
        ),
      );
    }

    return points;
  }

  /// Converts an amount stored in base **LKR** into the currently selected
  /// display currency (`LKR`, `USD`, or `GBP`).
  double convertFromBase(double amountInLkr) {
    return amountInLkr * activeCurrency.rateFromLkr;
  }

  /// Converts a user-entered amount in the currently selected currency back
  /// into the canonical base **LKR** value for SQLite / `SharedPreferences`
  /// storage.
  double convertToBase(double amountInSelectedCurrency) {
    final double rate = activeCurrency.rateFromLkr;
    if (rate <= 0) {
      return amountInSelectedCurrency;
    }
    return amountInSelectedCurrency / rate;
  }

  /// Converts [amountInLkr] into the active currency and formats it with the
  /// matching symbol and 2 decimal places using `intl`.
  String formatAmount(double amountInLkr) {
    final double converted = convertFromBase(amountInLkr);
    final NumberFormat formatter = NumberFormat.currency(
      locale: 'en_US',
      symbol: currencySymbol,
      decimalDigits: 2,
    );
    return formatter.format(converted);
  }

  /// Alias for [formatAmount] preserving backwards compatibility with callers.
  String formatCurrency(double amountInLkr) => formatAmount(amountInLkr);

  /// Converts [amountInLkr] into the active currency and formats a compact
  /// label (e.g., `Rs. 15k`, `$50`, `£39`) suitable for chart Y-axis ticks.
  String formatCompactAmount(double amountInLkr) {
    final double converted = convertFromBase(amountInLkr);
    final int decimals = converted.abs() > 0 && converted.abs() < 10 ? 1 : 0;
    final NumberFormat compact = NumberFormat.compactCurrency(
      locale: 'en_US',
      symbol: currencySymbol,
      decimalDigits: decimals,
    );
    return compact.format(converted);
  }

  /// Alias for [formatCompactAmount].
  String formatCompactCurrency(double amountInLkr) =>
      formatCompactAmount(amountInLkr);

  /// Formats a [DateTime] for display in lists and summaries.
  String formatDate(DateTime date) => _dateFormatter.format(date);

  /// Moves [selectedMonth] back by one calendar month.
  void previousMonth() {
    _selectedMonth = DateTime(_selectedMonth.year, _selectedMonth.month - 1);
    notifyListeners();
  }

  /// Advances [selectedMonth] forward by one calendar month.
  void nextMonth() {
    _selectedMonth = DateTime(_selectedMonth.year, _selectedMonth.month + 1);
    notifyListeners();
  }

  /// Resets [selectedMonth] back to the current calendar month.
  void resetToCurrentMonth() {
    final DateTime now = DateTime.now();
    final DateTime current = DateTime(now.year, now.month);
    if (_selectedMonth == current) {
      return;
    }
    _selectedMonth = current;
    notifyListeners();
  }

  /// Updates the real-time search query and refreshes listeners.
  void setSearchQuery(String query) {
    if (_searchQuery == query) {
      return;
    }
    _searchQuery = query;
    notifyListeners();
  }

  /// Sets the transaction type filter ([filterAll], [filterIncome], or [filterExpense]).
  void setTypeFilter(String filter) {
    if (_typeFilter == filter) {
      return;
    }
    _typeFilter = filter;
    notifyListeners();
  }

  /// Sets or clears the optional category filter. Passing the currently active
  /// category toggles it off.
  void setCategoryFilter(String? category) {
    final String? nextCategory = _categoryFilter == category ? null : category;
    if (_categoryFilter == nextCategory) {
      return;
    }
    _categoryFilter = nextCategory;
    notifyListeners();
  }

  /// Resets all active search and filter criteria to their default states.
  void clearFilters() {
    if (!hasActiveFilters) {
      return;
    }
    _searchQuery = '';
    _typeFilter = filterAll;
    _categoryFilter = null;
    notifyListeners();
  }

  /// Initializes user preferences from `SharedPreferences` and loads all
  /// persisted transactions from SQLite.
  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    try {
      await _loadPreferences();
      await _loadTransactionsInternal();
      await _loadGoalsInternal();
    } catch (error) {
      debugPrint('Error initializing ExpenseViewModel: $error');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Reloads all persisted transactions from SQLite and notifies listeners.
  Future<void> loadTransactions() async {
    try {
      await _loadTransactionsInternal();
      notifyListeners();
    } catch (error) {
      debugPrint('Error loading transactions: $error');
    }
  }

  /// Inserts a new [transaction] (with `amount` in base LKR) into SQLite,
  /// focuses [selectedMonth] on the transaction's month so it appears
  /// immediately, and evaluates budget alert thresholds for expenses.
  Future<void> addTransaction(TransactionModel transaction) async {
    await DatabaseHelper.instance.insertTransaction(transaction);
    await _loadTransactionsInternal();
    _selectedMonth = DateTime(transaction.date.year, transaction.date.month);
    notifyListeners();

    if (transaction.isExpense) {
      await _checkAndNotifyBudgetThreshold();
    }
  }

  /// Restores a previously deleted [transaction] (already stored in base LKR)
  /// back into SQLite (used by the SnackBar UNDO action).
  Future<void> restoreTransaction(TransactionModel transaction) async {
    final TransactionModel copyWithoutId = TransactionModel(
      title: transaction.title,
      amount: transaction.amount,
      type: transaction.type,
      category: transaction.category,
      date: transaction.date,
    );
    await DatabaseHelper.instance.insertTransaction(copyWithoutId);
    await _loadTransactionsInternal();
    notifyListeners();
  }

  /// Updates an existing [transaction] (with `amount` in base LKR) in SQLite,
  /// refreshes local state, and evaluates budget alert thresholds for expenses.
  Future<void> updateTransaction(TransactionModel transaction) async {
    await DatabaseHelper.instance.updateTransaction(transaction);
    await _loadTransactionsInternal();
    _selectedMonth = DateTime(transaction.date.year, transaction.date.month);
    notifyListeners();

    if (transaction.isExpense) {
      await _checkAndNotifyBudgetThreshold();
    }
  }

  /// Deletes the transaction with the specified [id] from SQLite and refreshes
  /// the reactive list.
  Future<void> deleteTransaction(int id) async {
    await DatabaseHelper.instance.deleteTransaction(id);
    await _loadTransactionsInternal();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Savings Goals Management
  // ---------------------------------------------------------------------------

  /// Reloads all persisted savings goals from SQLite and notifies listeners.
  Future<void> loadGoals() async {
    try {
      await _loadGoalsInternal();
      notifyListeners();
    } catch (error) {
      debugPrint('Error loading savings goals: $error');
    }
  }

  /// Inserts a new [goal] (with amounts already converted to base LKR) into
  /// SQLite and refreshes [savingsGoals].
  Future<void> addGoal(SavingsGoalModel goal) async {
    await DatabaseHelper.instance.insertGoal(goal);
    await _loadGoalsInternal();
    notifyListeners();
  }

  /// Adds a monetary contribution (entered in the currently selected currency)
  /// toward the goal matching [goalId], converting it to base LKR via
  /// [convertToBase] prior to persisting in SQLite.
  Future<void> addContribution(
    int goalId,
    double amountInSelectedCurrency,
  ) async {
    if (amountInSelectedCurrency <= 0) {
      return;
    }

    final int index = _savingsGoals.indexWhere(
      (SavingsGoalModel goal) => goal.id == goalId,
    );
    if (index == -1) {
      return;
    }

    final double contributionInLkr = convertToBase(amountInSelectedCurrency);
    final SavingsGoalModel currentGoal = _savingsGoals[index];
    final SavingsGoalModel updatedGoal = currentGoal.copyWith(
      savedAmount: currentGoal.savedAmount + contributionInLkr,
    );

    await DatabaseHelper.instance.updateGoal(updatedGoal);
    await _loadGoalsInternal();
    notifyListeners();
  }

  /// Deletes the savings goal with the given [id] from SQLite and refreshes
  /// [savingsGoals].
  Future<void> deleteGoal(int id) async {
    await DatabaseHelper.instance.deleteGoal(id);
    await _loadGoalsInternal();
    notifyListeners();
  }

  /// Restores a previously deleted [goal] (amounts already stored in base LKR)
  /// back into SQLite (used by the SnackBar UNDO action).
  Future<void> restoreGoal(SavingsGoalModel goal) async {
    final SavingsGoalModel copyWithoutId = SavingsGoalModel(
      title: goal.title,
      targetAmount: goal.targetAmount,
      savedAmount: goal.savedAmount,
      targetDate: goal.targetDate,
    );
    await DatabaseHelper.instance.insertGoal(copyWithoutId);
    await _loadGoalsInternal();
    notifyListeners();
  }

  /// Updates the monthly budget limit (stored strictly in base LKR) in memory
  /// and persists it to `SharedPreferences`.
  Future<void> updateMonthlyBudget(double newBudgetInLkr) async {
    if (newBudgetInLkr <= 0) {
      return;
    }

    _monthlyBudget = newBudgetInLkr;
    notifyListeners();

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_budgetPrefKey, newBudgetInLkr);
  }

  /// Toggles between Light Mode and Dark Mode and persists the selection to
  /// `SharedPreferences`.
  Future<void> toggleDarkMode() async {
    _isDarkMode = !_isDarkMode;
    notifyListeners();

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_darkModePrefKey, _isDarkMode);
  }

  /// Enables or disables Biometric / PIN App Lock and persists the preference
  /// in `SharedPreferences`.
  Future<void> setAppLockEnabled(bool enabled) async {
    if (_isAppLockEnabled == enabled) {
      return;
    }

    _isAppLockEnabled = enabled;
    notifyListeners();

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_appLockPrefKey, enabled);
  }

  /// Updates the active display currency (`'LKR'`, `'GBP'`, or `'USD'`) and
  /// persists it in `SharedPreferences`.
  Future<void> setCurrency(String code) async {
    final bool isSupported = supportedCurrencies.any(
      (CurrencyOption option) => option.code == code,
    );
    if (!isSupported || _currencyCode == code) {
      return;
    }

    _currencyCode = code;
    notifyListeners();

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_currencyPrefKey, code);
  }

  /// Builds a standards-compliant RFC-4180 CSV representation of all stored
  /// transactions with amounts converted into the active currency (`Date,Title,Type,Category,Amount`).
  String buildTransactionsCsv() {
    final StringBuffer buffer = StringBuffer()
      ..writeln('Date,Title,Type,Category,Amount ($currencyCode)');

    for (final TransactionModel tx in transactions) {
      final String dateStr = _csvDateFormatter.format(tx.date);
      final String escapedTitle = _escapeCsvField(tx.title);
      final String escapedType = _escapeCsvField(tx.type);
      final String escapedCategory = _escapeCsvField(tx.category);
      final String amountStr = convertFromBase(tx.amount).toStringAsFixed(2);

      buffer.writeln(
        '$dateStr,$escapedTitle,$escapedType,$escapedCategory,$amountStr',
      );
    }

    return buffer.toString();
  }

  /// Exports all transactions (converted to the active currency) to a
  /// temporary `.csv` file via `path_provider` and invokes the native share
  /// sheet using `share_plus`.
  ///
  /// Returns `false` if there are no transactions to export. Falls back to
  /// sharing CSV text directly if temporary file creation is unavailable.
  Future<bool> exportTransactionsToCSV() async {
    if (transactions.isEmpty) {
      return false;
    }

    final String csvContent = buildTransactionsCsv();
    final String fileStamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    final String fileName =
        'spendsmart_transactions_${currencyCode.toLowerCase()}_$fileStamp.csv';

    if (!kIsWeb) {
      try {
        final Directory tempDir = await getTemporaryDirectory();
        final String filePath = path.join(tempDir.path, fileName);
        final File csvFile = File(filePath);
        await csvFile.writeAsString(csvContent);

        await SharePlus.instance.share(
          ShareParams(
            files: <XFile>[XFile(csvFile.path, mimeType: 'text/csv')],
            text: 'SpendSmart Transactions Export ($fileName)',
            subject: 'SpendSmart CSV Export ($currencyCode)',
          ),
        );
        return true;
      } catch (error) {
        debugPrint(
          'Temp CSV file export failed; falling back to text share: $error',
        );
      }
    }

    await SharePlus.instance.share(
      ShareParams(
        text: csvContent,
        subject: 'SpendSmart CSV Export ($currencyCode)',
      ),
    );
    return true;
  }

  /// Formats a human-readable monthly financial summary for [selectedMonth]
  /// in the active currency and opens the native platform share sheet.
  Future<void> shareMonthlyReport() async {
    final String monthLabel = selectedMonthLabel;
    final double usagePercent = budgetUsageRatio * 100;
    final double remainingBudget = monthlyBudget - totalExpenses;
    final Map<String, double> categoryBreakdown = expensesByCategory;

    final StringBuffer buffer = StringBuffer()
      ..writeln('SpendSmart Financial Report ($monthLabel)')
      ..writeln('Currency        : ${activeCurrency.name} (${activeCurrency.code})')
      ..writeln('========================================')
      ..writeln('Total Income    : ${formatAmount(totalIncome)}')
      ..writeln('Total Expenses  : ${formatAmount(totalExpenses)}')
      ..writeln('Net Balance     : ${formatAmount(balance)}')
      ..writeln('----------------------------------------')
      ..writeln('Monthly Budget  : ${formatAmount(monthlyBudget)}')
      ..writeln('Budget Used     : ${usagePercent.toStringAsFixed(1)}%')
      ..writeln(
        remainingBudget >= 0
            ? 'Budget Remaining: ${formatAmount(remainingBudget)}'
            : 'Over Budget By  : ${formatAmount(remainingBudget.abs())}',
      )
      ..writeln('Daily Average   : ${formatAmount(dailyAverageSpending)}');

    if (categoryBreakdown.isNotEmpty) {
      buffer
        ..writeln('----------------------------------------')
        ..writeln('Top Expense Categories:');

      final List<MapEntry<String, double>> topCategories =
          categoryBreakdown.entries.take(5).toList();

      for (int i = 0; i < topCategories.length; i++) {
        final MapEntry<String, double> entry = topCategories[i];
        final double sharePct = totalExpenses > 0
            ? (entry.value / totalExpenses) * 100
            : 0.0;
        buffer.writeln(
          '${i + 1}. ${entry.key}: ${formatAmount(entry.value)} '
          '(${sharePct.toStringAsFixed(1)}%)',
        );
      }
    } else {
      buffer
        ..writeln('----------------------------------------')
        ..writeln('No expenses recorded for $monthLabel.');
    }

    buffer
      ..writeln('========================================')
      ..writeln('Generated by SpendSmart');

    await SharePlus.instance.share(
      ShareParams(
        text: buffer.toString(),
        subject: 'SpendSmart Financial Report - $monthLabel',
      ),
    );
  }

  /// Escapes a CSV cell value according to RFC 4180 when it contains commas,
  /// double quotes, or line breaks.
  String _escapeCsvField(String value) {
    final bool requiresQuotes =
        value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r');
    if (!requiresQuotes) {
      return value;
    }
    final String escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  /// Loads persisted theme, budget (in LKR), currency, and app lock settings
  /// from `SharedPreferences`.
  Future<void> _loadPreferences() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    _monthlyBudget = prefs.getDouble(_budgetPrefKey) ?? defaultMonthlyBudget;
    _isDarkMode = prefs.getBool(_darkModePrefKey) ?? false;
    _isAppLockEnabled = prefs.getBool(_appLockPrefKey) ?? false;
    _currencyCode = prefs.getString(_currencyPrefKey) ?? 'LKR';
  }

  /// Fetches the latest ordered transaction list from SQLite.
  Future<void> _loadTransactionsInternal() async {
    _transactions = await DatabaseHelper.instance.getAllTransactions();
  }

  /// Fetches the latest savings goals list from SQLite.
  Future<void> _loadGoalsInternal() async {
    _savingsGoals = await DatabaseHelper.instance.getAllGoals();
  }

  /// Evaluates current spending in [selectedMonth] against [monthlyBudget]
  /// (both stored in base LKR) and dispatches a high-priority local
  /// notification formatted in the active currency when spending reaches
  /// >= 80% or > 100%.
  Future<void> _checkAndNotifyBudgetThreshold() async {
    if (monthlyBudget <= 0) {
      return;
    }

    final double ratio = budgetUsageRatio;
    final String percentText = (ratio * 100).toStringAsFixed(1);

    if (ratio > _exceededThreshold) {
      final double exceededBy = totalExpenses - monthlyBudget;
      await NotificationService.instance.showBudgetAlert(
        'Budget Limit Exceeded!',
        'Your spending for $selectedMonthLabel reached '
            '${formatAmount(totalExpenses)} ($percentText% of '
            '${formatAmount(monthlyBudget)}). Over budget by '
            '${formatAmount(exceededBy)}.',
      );
    } else if (ratio >= _warningThreshold) {
      final double remaining = monthlyBudget - totalExpenses;
      await NotificationService.instance.showBudgetAlert(
        'Budget Alert: $percentText% Used',
        'You have spent ${formatAmount(totalExpenses)} of your '
            '${formatAmount(monthlyBudget)} budget for $selectedMonthLabel. '
            'Remaining: ${formatAmount(remaining)}.',
      );
    }
  }
}
