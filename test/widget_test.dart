import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:spend_smart/models/savings_goal_model.dart';
import 'package:spend_smart/models/transaction_model.dart';
import 'package:spend_smart/viewmodels/expense_viewmodel.dart';
import 'package:spend_smart/views/home_screen.dart';

/// In-memory test double for [ExpenseViewModel] avoiding platform SQLite and
/// SharedPreferences channels during widget tests.
class _FakeExpenseViewModel extends ExpenseViewModel {
  final List<TransactionModel> _items = <TransactionModel>[];
  final List<SavingsGoalModel> _goals = <SavingsGoalModel>[];
  double _budget = ExpenseViewModel.defaultMonthlyBudget;
  bool _dark = false;
  bool _appLock = false;
  String _currency = 'LKR';
  int _nextId = 1;
  int _nextGoalId = 1;

  @override
  UnmodifiableListView<TransactionModel> get transactions =>
      UnmodifiableListView<TransactionModel>(_items);

  @override
  UnmodifiableListView<SavingsGoalModel> get savingsGoals =>
      UnmodifiableListView<SavingsGoalModel>(_goals);

  @override
  double get monthlyBudget => _budget;

  @override
  bool get isDarkMode => _dark;

  @override
  bool get isAppLockEnabled => _appLock;

  @override
  String get currencyCode => _currency;

  @override
  bool get isLoading => false;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> loadTransactions() async {
    notifyListeners();
  }

  @override
  Future<void> addTransaction(TransactionModel transaction) async {
    _items.insert(0, transaction.copyWith(id: _nextId++));
    notifyListeners();
  }

  @override
  Future<void> restoreTransaction(TransactionModel transaction) async {
    _items.insert(0, transaction.copyWith(id: _nextId++));
    notifyListeners();
  }

  @override
  Future<void> updateTransaction(TransactionModel transaction) async {
    final int idx = _items.indexWhere(
      (TransactionModel tx) => tx.id == transaction.id,
    );
    if (idx >= 0) {
      _items[idx] = transaction;
      notifyListeners();
    }
  }

  @override
  Future<void> deleteTransaction(int id) async {
    _items.removeWhere((TransactionModel tx) => tx.id == id);
    notifyListeners();
  }

  @override
  Future<void> updateMonthlyBudget(double newBudgetInLkr) async {
    _budget = newBudgetInLkr;
    notifyListeners();
  }

  @override
  Future<void> toggleDarkMode() async {
    _dark = !_dark;
    notifyListeners();
  }

  @override
  Future<void> setAppLockEnabled(bool enabled) async {
    _appLock = enabled;
    notifyListeners();
  }

  @override
  Future<void> setCurrency(String code) async {
    _currency = code;
    notifyListeners();
  }

  @override
  Future<void> loadGoals() async {
    notifyListeners();
  }

  @override
  Future<void> addGoal(SavingsGoalModel goal) async {
    _goals.insert(0, goal.copyWith(id: _nextGoalId++));
    notifyListeners();
  }

  @override
  Future<void> addContribution(
    int goalId,
    double amountInSelectedCurrency,
  ) async {
    final int idx = _goals.indexWhere((SavingsGoalModel g) => g.id == goalId);
    if (idx < 0) {
      return;
    }
    final double contributionLkr = convertToBase(amountInSelectedCurrency);
    _goals[idx] = _goals[idx].copyWith(
      savedAmount: _goals[idx].savedAmount + contributionLkr,
    );
    notifyListeners();
  }

  @override
  Future<void> deleteGoal(int id) async {
    _goals.removeWhere((SavingsGoalModel g) => g.id == id);
    notifyListeners();
  }

  @override
  Future<void> restoreGoal(SavingsGoalModel goal) async {
    _goals.insert(0, goal.copyWith(id: _nextGoalId++));
    notifyListeners();
  }
}

void main() {
  test('TransactionModel serializes and deserializes cleanly', () {
    final DateTime timestamp = DateTime(2026, 12, 22, 10, 30);
    final TransactionModel original = TransactionModel(
      id: 42,
      title: 'Weekly Groceries',
      amount: 4250.50,
      type: TransactionModel.typeExpense,
      category: 'Food',
      date: timestamp,
    );

    final Map<String, dynamic> map = original.toMap();
    final TransactionModel restored = TransactionModel.fromMap(map);

    expect(restored.id, original.id);
    expect(restored.title, original.title);
    expect(restored.amount, original.amount);
    expect(restored.type, original.type);
    expect(restored.category, original.category);
    expect(restored.date, original.date);
    expect(restored.isExpense, isTrue);
    expect(restored.isIncome, isFalse);
  });

  test('Currency conversion helpers convert accurately between LKR, USD, and GBP', () async {
    final _FakeExpenseViewModel fakeVm = _FakeExpenseViewModel();

    // Base LKR (1.0)
    expect(fakeVm.convertFromBase(30000.0), closeTo(30000.0, 0.001));
    expect(fakeVm.convertToBase(30000.0), closeTo(30000.0, 0.001));
    expect(fakeVm.formatAmount(15000.0), 'Rs. 15,000.00');

    // USD (1 USD = 300 LKR)
    await fakeVm.setCurrency('USD');
    expect(fakeVm.convertFromBase(15000.0), closeTo(50.0, 0.001));
    expect(fakeVm.convertToBase(50.0), closeTo(15000.0, 0.001));
    expect(fakeVm.formatAmount(15000.0), '\$50.00');

    // GBP (1 GBP = 380 LKR)
    await fakeVm.setCurrency('GBP');
    expect(fakeVm.convertFromBase(38000.0), closeTo(100.0, 0.001));
    expect(fakeVm.convertToBase(100.0), closeTo(38000.0, 0.001));
    expect(fakeVm.formatAmount(38000.0), '£100.00');
  });

  test(
    'CSV export converts base LKR amounts into the active currency with RFC-4180 escaping',
    () async {
      final _FakeExpenseViewModel fakeVm = _FakeExpenseViewModel();
      await fakeVm.addTransaction(
        TransactionModel(
          title: 'Rent, Apartment "A"',
          amount: 15000.0, // stored in base LKR
          type: TransactionModel.typeExpense,
          category: 'Bills',
          date: DateTime(2026, 12, 1),
        ),
      );

      await fakeVm.setCurrency('USD');
      final String csv = fakeVm.buildTransactionsCsv();
      final List<String> lines = csv.trim().split('\n');

      expect(lines.first.trim(), 'Date,Title,Type,Category,Amount (USD)');
      expect(
        lines[1].trim(),
        '2026-12-01,"Rent, Apartment ""A""",expense,Bills,50.00',
      );
    },
  );

  testWidgets(
    'Real currency conversion updates UI, inputs, budget dialog, charts, and saves base LKR cleanly',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _FakeExpenseViewModel fakeVm = _FakeExpenseViewModel();

      await tester.pumpWidget(
        ChangeNotifierProvider<ExpenseViewModel>.value(
          value: fakeVm,
          child: Selector<ExpenseViewModel, bool>(
            selector: (_, ExpenseViewModel vm) => vm.isDarkMode,
            builder: (_, bool isDark, Widget? child) {
              return MaterialApp(
                themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
                theme: ThemeData(useMaterial3: true),
                darkTheme: ThemeData(
                  useMaterial3: true,
                  brightness: Brightness.dark,
                ),
                home: child,
              );
            },
            child: const HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Add 15,000 LKR expense via Quick Fill template.
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Rent - Rs. 15,000.00'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save Transaction'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Transaction'));
      await tester.pumpAndSettle();

      expect(fakeVm.transactions.first.amount, closeTo(15000.0, 0.01));

      // 2. Switch currency to USD ($): 15,000 LKR should display as $50.00.
      await tester.tap(find.byTooltip('More Options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Currency (Rs.)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('US Dollar (\$)'));
      await tester.pumpAndSettle();

      expect(fakeVm.currencyCode, 'USD');
      // Both the Monthly Balance card and the Rent transaction tile show -$50.00.
      expect(find.text('-\$50.00'), findsNWidgets(2));

      // 3. Add a $10.00 expense while in USD mode -> must persist as 3,000 LKR.
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Title'),
        'Coffee',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Amount (USD)'),
        '10',
      );
      await tester.ensureVisible(find.text('Save Transaction'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Transaction'));
      await tester.pumpAndSettle();

      expect(fakeVm.transactions.first.title, 'Coffee');
      expect(fakeVm.transactions.first.amount, closeTo(3000.0, 0.01));

      // 4. Edit Monthly Budget in USD ($200.00) -> must persist as 60,000 LKR.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('Edit Monthly Budget'));
      await tester.tap(find.byTooltip('Edit Monthly Budget'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '200');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(fakeVm.monthlyBudget, closeTo(60000.0, 0.01));
      expect(find.text('Limit: \$200.00'), findsOneWidget);

      // 5. Verify Analytics tab renders converted Pie Chart, Smart Insights, and Bar Chart.
      await tester.tap(find.text('Analytics'));
      await tester.pumpAndSettle();
      expect(find.text('Spending by Category'), findsOneWidget);
      expect(find.text('Smart Insights'), findsOneWidget);
      expect(find.text('\$60.00'), findsWidgets); // $50 Rent + $10 Coffee

      await tester.scrollUntilVisible(
        find.text('Weekly Spending (7 Days)'),
        250,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Weekly Spending (7 Days)'), findsOneWidget);
    },
  );

  test('SavingsGoalModel serializes and computes progress accurately', () {
    final DateTime targetDate = DateTime(2027, 6, 15);
    final SavingsGoalModel goal = SavingsGoalModel(
      id: 7,
      title: 'New Phone',
      targetAmount: 150000.0,
      savedAmount: 37500.0,
      targetDate: targetDate,
    );

    final SavingsGoalModel restored = SavingsGoalModel.fromMap(goal.toMap());
    expect(restored.id, 7);
    expect(restored.title, 'New Phone');
    expect(restored.targetAmount, 150000.0);
    expect(restored.savedAmount, 37500.0);
    expect(restored.targetDate, targetDate);
    expect(restored.progressRatio, closeTo(0.25, 0.001));
    expect(restored.progressPercent, closeTo(25.0, 0.001));
    expect(restored.remainingAmount, closeTo(112500.0, 0.001));
    expect(restored.isCompleted, isFalse);
  });

  testWidgets(
    'Savings Goals tab supports creating goals, USD contributions converted to LKR, and Undo on Delete',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _FakeExpenseViewModel fakeVm = _FakeExpenseViewModel();

      await tester.pumpWidget(
        ChangeNotifierProvider<ExpenseViewModel>.value(
          value: fakeVm,
          child: MaterialApp(
            theme: ThemeData(useMaterial3: true),
            home: const HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Navigate to Goals tab.
      await tester.tap(find.text('Goals'));
      await tester.pumpAndSettle();
      expect(find.text('No Savings Goals Yet'), findsOneWidget);

      // 2. Create a goal ("New Phone - Rs. 150,000") via "+ New Goal" FAB.
      await tester.tap(find.text('New Goal'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Goal Title'),
        'New Phone',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Target Amount (LKR)'),
        '150000',
      );
      await tester.tap(find.text('Create Goal'));
      await tester.pumpAndSettle();

      expect(find.text('New Phone'), findsOneWidget);
      expect(fakeVm.savingsGoals.first.targetAmount, closeTo(150000.0, 0.01));

      // 3. Switch currency to USD -> 150,000 LKR displays as $500.00.
      await tester.tap(find.byTooltip('More Options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Currency (Rs.)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('US Dollar (\$)'));
      await tester.pumpAndSettle();

      expect(find.textContaining('\$500.00'), findsWidgets);

      // 4. Add $100 contribution -> persists as 30,000 LKR (20.0%).
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Money'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Contribution (USD)'),
        '100',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add Money'));
      await tester.pumpAndSettle();

      expect(fakeVm.savingsGoals.first.savedAmount, closeTo(30000.0, 0.01));
      expect(find.text('20.0%'), findsOneWidget);

      // 5. Delete goal and undo restoration.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Delete Goal'));
      await tester.pumpAndSettle();
      expect(find.text('New Phone'), findsNothing);
      expect(find.text('UNDO'), findsOneWidget);

      await tester.tap(find.text('UNDO'));
      await tester.pumpAndSettle();
      expect(find.text('New Phone'), findsOneWidget);
    },
  );
}
