import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../database/biometric_service.dart';
import '../models/transaction_model.dart';
import '../viewmodels/expense_viewmodel.dart';
import 'add_transaction_screen.dart';
import 'savings_goals_screen.dart';

/// Primary dashboard screen for SpendSmart featuring month-based navigation,
/// financial summary cards, monthly budget tracking, real-time search &
/// filtering, CSV export, global currency selection, biometric lock settings,
/// interactive Pie & 7-day Weekly Bar charts, and Smart Financial Insights.
class HomeScreen extends StatefulWidget {
  /// Creates the [HomeScreen].
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// Active bottom navigation index (`0`: Transactions, `1`: Analytics, `2`: Goals).
  int _selectedTabIndex = 0;

  /// Currently touched pie chart slice index (`-1` means none selected).
  int _touchedChartIndex = -1;

  /// Controller driving the real-time Transactions search bar.
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Displays a floating [SnackBar] safely after verifying [mounted].
  void _showSnackBar(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  /// Navigates to [AddTransactionScreen] in either Add or Edit mode and displays
  /// any returned confirmation message on this screen's [ScaffoldMessenger].
  Future<void> _openTransactionForm({TransactionModel? transaction}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    final String? resultMessage = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (BuildContext context) =>
            AddTransactionScreen(existingTransaction: transaction),
      ),
    );

    if (!mounted || resultMessage == null) {
      return;
    }

    _showSnackBar(resultMessage);
  }

  /// Exports all stored transactions to a CSV file and opens the share sheet.
  Future<void> _handleExportCsv(ExpenseViewModel viewModel) async {
    try {
      final bool exported = await viewModel.exportTransactionsToCSV();
      if (!mounted) {
        return;
      }
      if (!exported) {
        _showSnackBar('No transactions available to export.');
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      _showSnackBar('Failed to export CSV: $error');
    }
  }

  /// Opens a Material 3 Currency Picker dialog allowing the user to switch
  /// globally between LKR (`Rs.`), GBP (`£`), and USD (`$`).
  Future<void> _showCurrencyDialog(ExpenseViewModel viewModel) async {
    final String? selectedCode = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Row(
            children: <Widget>[
              Icon(Icons.currency_exchange_rounded),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Select Currency',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: ExpenseViewModel.supportedCurrencies.map((
              CurrencyOption option,
            ) {
              final bool isSelected = viewModel.currencyCode == option.code;
              return ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: CircleAvatar(
                  backgroundColor: isSelected
                      ? Theme.of(dialogContext).colorScheme.primaryContainer
                      : Theme.of(
                          dialogContext,
                        ).colorScheme.surfaceContainerHighest,
                  child: Text(
                    option.symbol.trim(),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: isSelected
                          ? Theme.of(
                              dialogContext,
                            ).colorScheme.onPrimaryContainer
                          : Theme.of(dialogContext).colorScheme.onSurface,
                    ),
                  ),
                ),
                title: Text(option.name),
                subtitle: Text(option.rateSubtitle),
                trailing: isSelected
                    ? Icon(
                        Icons.check_circle_rounded,
                        color: Theme.of(dialogContext).colorScheme.primary,
                      )
                    : null,
                onTap: () => Navigator.of(dialogContext).pop<String>(option.code),
              );
            }).toList(),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );

    if (selectedCode == null || !mounted) {
      return;
    }

    await viewModel.setCurrency(selectedCode);
    if (!mounted) {
      return;
    }
    _showSnackBar('Currency changed to ${viewModel.activeCurrency.name}.');
  }

  /// Opens the Security & Appearance settings dialog (including the Biometric
  /// / Device PIN App Lock toggle).
  Future<void> _showSettingsDialog(ExpenseViewModel viewModel) async {
    final bool biometricsSupported =
        await BiometricService.instance.isAuthenticationAvailable();

    if (!mounted) {
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return _SettingsDialog(
          biometricsSupported: biometricsSupported,
          onMessage: _showSnackBar,
        );
      },
    );
  }

  /// Displays a self-contained dialog allowing the user to update their monthly
  /// budget limit in the active currency, converting back to base LKR before
  /// saving to `SharedPreferences`.
  Future<void> _showEditBudgetDialog(ExpenseViewModel viewModel) async {
    final double convertedCurrentBudget = viewModel.convertFromBase(
      viewModel.monthlyBudget,
    );

    final double? enteredBudgetInActiveCurrency = await showDialog<double>(
      context: context,
      builder: (BuildContext dialogContext) {
        return _EditBudgetDialog(
          initialBudget: convertedCurrentBudget,
          currencySymbol: viewModel.currencySymbol,
          currencyCode: viewModel.currencyCode,
        );
      },
    );

    if (enteredBudgetInActiveCurrency == null || !mounted) {
      return;
    }

    // Convert user input from active display currency back to canonical base LKR.
    final double updatedBudgetInLkr = viewModel.convertToBase(
      enteredBudgetInActiveCurrency,
    );
    await viewModel.updateMonthlyBudget(updatedBudgetInLkr);

    if (!mounted) {
      return;
    }

    _showSnackBar(
      'Monthly budget updated to ${viewModel.formatAmount(updatedBudgetInLkr)}.',
    );
  }

  /// Deletes a transaction from SQLite and shows a floating SnackBar with an
  /// "UNDO" action that restores the deleted record back into SQLite.
  Future<void> _deleteWithUndo(
    ExpenseViewModel viewModel,
    TransactionModel transaction,
  ) async {
    final int? id = transaction.id;
    if (id == null) {
      return;
    }

    await viewModel.deleteTransaction(id);
    if (!mounted) {
      return;
    }

    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Deleted "${transaction.title}".'),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: 'UNDO',
          onPressed: () {
            viewModel.restoreTransaction(transaction);
          },
        ),
      ),
    );
  }

  /// Resets both the search input text controller and ViewModel filter state.
  void _resetAllFilters(ExpenseViewModel viewModel) {
    _searchController.clear();
    viewModel.clearFilters();
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseViewModel viewModel = context.watch<ExpenseViewModel>();

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.account_balance_wallet_rounded),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'SpendSmart',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Share Monthly Report',
            icon: const Icon(Icons.share_rounded),
            onPressed: () => viewModel.shareMonthlyReport(),
          ),
          IconButton(
            tooltip: viewModel.isDarkMode
                ? 'Switch to Light Mode'
                : 'Switch to Dark Mode',
            icon: Icon(
              viewModel.isDarkMode
                  ? Icons.light_mode_rounded
                  : Icons.dark_mode_rounded,
            ),
            onPressed: () => viewModel.toggleDarkMode(),
          ),
          PopupMenuButton<String>(
            tooltip: 'More Options',
            onSelected: (String value) {
              if (value == 'currency') {
                _showCurrencyDialog(viewModel);
              } else if (value == 'export_csv') {
                _handleExportCsv(viewModel);
              } else if (value == 'settings') {
                _showSettingsDialog(viewModel);
              }
            },
            itemBuilder: (BuildContext menuContext) =>
                <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(
                    value: 'currency',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.currency_exchange_rounded),
                      title: Text(
                        'Currency (${viewModel.currencySymbol.trim()})',
                      ),
                    ),
                  ),
                  const PopupMenuItem<String>(
                    value: 'export_csv',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.file_download_outlined),
                      title: Text('Export CSV'),
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'settings',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        viewModel.isAppLockEnabled
                            ? Icons.lock_rounded
                            : Icons.lock_open_rounded,
                      ),
                      title: const Text('App Lock & Settings'),
                    ),
                  ),
                ],
          ),
        ],
      ),
      body: viewModel.isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: <Widget>[
                // Sleek Month Selector pinned above Transactions & Analytics
                // (hidden on Goals tab since savings goals span multiple months).
                if (_selectedTabIndex != 2)
                  _buildMonthSelectorBar(context, viewModel),
                Expanded(
                  // IndexedStack preserves all tab subtrees cleanly when
                  // switching tabs, preventing premature disposal of active
                  // scrollables or charts.
                  child: IndexedStack(
                    index: _selectedTabIndex,
                    children: <Widget>[
                      _buildTransactionsTab(context, viewModel),
                      _buildAnalyticsTab(context, viewModel),
                      const SavingsGoalsTab(),
                    ],
                  ),
                ),
              ],
            ),
      floatingActionButton: _selectedTabIndex == 2
          ? FloatingActionButton.extended(
              onPressed: () =>
                  SavingsGoalsTab.showCreateGoalDialog(context, viewModel),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New Goal'),
            )
          : FloatingActionButton.extended(
              onPressed: () => _openTransactionForm(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add'),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedTabIndex,
        onDestinationSelected: (int index) {
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() {
            _selectedTabIndex = index;
            _touchedChartIndex = -1;
          });
        },
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long_rounded),
            label: 'Transactions',
          ),
          NavigationDestination(
            icon: Icon(Icons.pie_chart_outline_rounded),
            selectedIcon: Icon(Icons.pie_chart_rounded),
            label: 'Analytics',
          ),
          NavigationDestination(
            icon: Icon(Icons.flag_outlined),
            selectedIcon: Icon(Icons.flag_rounded),
            label: 'Goals',
          ),
        ],
      ),
    );
  }

  /// Builds the sleek `< December 2026 >` month selector bar allowing users to
  /// browse transactions, balances, insights, and charts month-by-month.
  Widget _buildMonthSelectorBar(
    BuildContext context,
    ExpenseViewModel viewModel,
  ) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Container(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Row(
          children: <Widget>[
            IconButton(
              tooltip: 'Previous Month',
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: () {
                setState(() {
                  _touchedChartIndex = -1;
                });
                viewModel.previousMonth();
              },
            ),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: viewModel.isCurrentMonth
                    ? null
                    : () {
                        setState(() {
                          _touchedChartIndex = -1;
                        });
                        viewModel.resetToCurrentMonth();
                      },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.calendar_month_rounded,
                            size: 16,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              viewModel.selectedMonthLabel,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (!viewModel.isCurrentMonth)
                        Text(
                          'Tap to jump to current month',
                          style: textTheme.labelSmall?.copyWith(
                            color: colorScheme.primary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next Month',
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: () {
                setState(() {
                  _touchedChartIndex = -1;
                });
                viewModel.nextMonth();
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Builds the primary Transactions tab containing the Balance Summary card,
  /// Monthly Budget progress card, Search & Filter controls, and transaction list.
  Widget _buildTransactionsTab(
    BuildContext context,
    ExpenseViewModel viewModel,
  ) {
    final List<TransactionModel> monthTransactions =
        viewModel.monthlyTransactions;
    final List<TransactionModel> visibleTransactions =
        viewModel.filteredTransactions;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme colorScheme = Theme.of(context).colorScheme;

    return RefreshIndicator(
      onRefresh: viewModel.loadTransactions,
      child: ListView(
        key: const PageStorageKey<String>('transactions_list'),
        physics: const AlwaysScrollableScrollPhysics(),
        // Extra bottom padding (104px > 88px) guarantees the "+ Add" FAB never
        // overlaps the last transaction's amount or delete button.
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
        children: <Widget>[
          _buildSummaryCard(context, viewModel),
          const SizedBox(height: 16),
          _buildBudgetCard(context, viewModel),
          const SizedBox(height: 20),

          // Real-time Search & Filter Controls
          _buildSearchAndFilterSection(context, viewModel),
          const SizedBox(height: 16),

          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Recent Transactions',
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                viewModel.hasActiveFilters
                    ? '${visibleTransactions.length}/${monthTransactions.length}'
                    : '${monthTransactions.length} '
                          '${monthTransactions.length == 1 ? 'entry' : 'entries'}',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              if (viewModel.hasActiveFilters) ...<Widget>[
                const SizedBox(width: 4),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () => _resetAllFilters(viewModel),
                  child: const Text('Clear'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          if (monthTransactions.isEmpty)
            _buildEmptyStateCard(
              context,
              icon: Icons.receipt_long_outlined,
              title: 'No transactions in ${viewModel.selectedMonthLabel}',
              subtitle:
                  'Tap the "+ Add" button below to record an income or expense, or switch months above.',
            )
          else if (visibleTransactions.isEmpty)
            _buildEmptyStateCard(
              context,
              icon: Icons.search_off_rounded,
              title: 'No matching transactions',
              subtitle:
                  'Try adjusting your search query or selected filter chips.',
              actionLabel: 'Reset Filters',
              onAction: () => _resetAllFilters(viewModel),
            )
          else
            ...visibleTransactions.map(
              (TransactionModel tx) =>
                  _buildTransactionTile(context, viewModel, tx),
            ),
        ],
      ),
    );
  }

  /// Builds the real-time SearchBar and horizontally scrollable Type & Category
  /// Filter Chips above the transactions list.
  Widget _buildSearchAndFilterSection(
    BuildContext context,
    ExpenseViewModel viewModel,
  ) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        TextField(
          controller: _searchController,
          onChanged: viewModel.setSearchQuery,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search by title or category...',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: viewModel.searchQuery.isNotEmpty
                ? IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      _searchController.clear();
                      viewModel.setSearchQuery('');
                    },
                  )
                : null,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: BorderSide(color: colorScheme.outlineVariant),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: BorderSide(color: colorScheme.primary, width: 1.8),
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Horizontal Filter Chips: Type (All / Income / Expense) + Categories
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              FilterChip(
                label: const Text('All'),
                selected:
                    viewModel.typeFilter == ExpenseViewModel.filterAll &&
                    viewModel.categoryFilter == null,
                onSelected: (_) {
                  viewModel.setTypeFilter(ExpenseViewModel.filterAll);
                  if (viewModel.categoryFilter != null) {
                    viewModel.setCategoryFilter(null);
                  }
                },
              ),
              const SizedBox(width: 8),
              FilterChip(
                avatar: Icon(
                  Icons.arrow_downward_rounded,
                  size: 16,
                  color: Colors.green.shade600,
                ),
                label: const Text('Income'),
                selected: viewModel.typeFilter == ExpenseViewModel.filterIncome,
                onSelected: (bool selected) {
                  viewModel.setTypeFilter(
                    selected
                        ? ExpenseViewModel.filterIncome
                        : ExpenseViewModel.filterAll,
                  );
                },
              ),
              const SizedBox(width: 8),
              FilterChip(
                avatar: Icon(
                  Icons.arrow_upward_rounded,
                  size: 16,
                  color: Colors.red.shade600,
                ),
                label: const Text('Expense'),
                selected:
                    viewModel.typeFilter == ExpenseViewModel.filterExpense,
                onSelected: (bool selected) {
                  viewModel.setTypeFilter(
                    selected
                        ? ExpenseViewModel.filterExpense
                        : ExpenseViewModel.filterAll,
                  );
                },
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: SizedBox(
                  height: 22,
                  child: VerticalDivider(
                    width: 1,
                    color: colorScheme.outlineVariant,
                  ),
                ),
              ),
              ...TransactionModel.categories.map((String category) {
                final bool isSelected = viewModel.categoryFilter == category;
                final Color catColor = CategoryStyles.colorFor(category);

                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    avatar: Icon(
                      CategoryStyles.iconFor(category),
                      size: 16,
                      color: catColor,
                    ),
                    label: Text(category),
                    selected: isSelected,
                    onSelected: (_) => viewModel.setCategoryFilter(category),
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  /// Builds the gradient hero summary card showing Total Balance, Income,
  /// and Expenses for the selected month.
  Widget _buildSummaryCard(BuildContext context, ExpenseViewModel viewModel) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    final Color gradientStart = isDark
        ? colorScheme.primaryContainer
        : colorScheme.primary;
    final Color gradientEnd = isDark
        ? colorScheme.secondaryContainer
        : colorScheme.tertiary;
    final Color foreground = isDark
        ? colorScheme.onPrimaryContainer
        : colorScheme.onPrimary;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[gradientStart, gradientEnd],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: colorScheme.primary.withValues(alpha: isDark ? 0.18 : 0.25),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Monthly Balance',
            style: textTheme.labelLarge?.copyWith(
              color: foreground.withValues(alpha: 0.85),
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              viewModel.formatAmount(viewModel.balance),
              style: textTheme.headlineLarge?.copyWith(
                color: foreground,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: <Widget>[
              Expanded(
                child: _buildSummaryMetricPill(
                  context: context,
                  label: 'Income',
                  amount: viewModel.formatAmount(viewModel.totalIncome),
                  icon: Icons.arrow_downward_rounded,
                  iconBackground: Colors.green.shade400.withValues(alpha: 0.28),
                  iconColor: Colors.greenAccent.shade100,
                  foreground: foreground,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildSummaryMetricPill(
                  context: context,
                  label: 'Expenses',
                  amount: viewModel.formatAmount(viewModel.totalExpenses),
                  icon: Icons.arrow_upward_rounded,
                  iconBackground: Colors.red.shade400.withValues(alpha: 0.28),
                  iconColor: Colors.redAccent.shade100,
                  foreground: foreground,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Helper widget rendering an Income or Expense breakdown pill inside the
  /// summary hero card.
  Widget _buildSummaryMetricPill({
    required BuildContext context,
    required String label,
    required String amount,
    required IconData icon,
    required Color iconBackground,
    required Color iconColor,
    required Color foreground,
  }) {
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: foreground.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: <Widget>[
          CircleAvatar(
            radius: 16,
            backgroundColor: iconBackground,
            child: Icon(icon, size: 18, color: iconColor),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: textTheme.labelSmall?.copyWith(
                    color: foreground.withValues(alpha: 0.8),
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    amount,
                    style: textTheme.titleSmall?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Builds the Monthly Budget card with a threshold-colored progress bar
  /// (green < 80%, orange 80-100%, red > 100%) and Edit Budget action.
  Widget _buildBudgetCard(BuildContext context, ExpenseViewModel viewModel) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    final double ratio = viewModel.budgetUsageRatio;
    final double clampedProgress = ratio.clamp(0.0, 1.0);
    final double percentUsed = ratio * 100;
    final double remaining = viewModel.monthlyBudget - viewModel.totalExpenses;

    final Color statusColor;
    final String statusLabel;

    if (ratio > 1.0) {
      statusColor = Colors.red.shade600;
      statusLabel = 'Over Budget';
    } else if (ratio >= 0.8) {
      statusColor = Colors.orange.shade700;
      statusLabel = 'Approaching Limit';
    } else {
      statusColor = Colors.green.shade600;
      statusLabel = 'On Track';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Monthly Budget',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Limit: ${viewModel.formatAmount(viewModel.monthlyBudget)}',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    statusLabel,
                    style: textTheme.labelSmall?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Edit Monthly Budget',
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  onPressed: () => _showEditBudgetDialog(viewModel),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: clampedProgress,
                minHeight: 10,
                backgroundColor: colorScheme.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(statusColor),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  '${percentUsed.toStringAsFixed(1)}% used',
                  style: textTheme.labelMedium?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Flexible(
                  child: Text(
                    remaining >= 0
                        ? '${viewModel.formatAmount(remaining)} remaining'
                        : '${viewModel.formatAmount(remaining.abs())} over limit',
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: remaining >= 0
                          ? colorScheme.onSurfaceVariant
                          : statusColor,
                      fontWeight: remaining >= 0
                          ? FontWeight.normal
                          : FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Builds a swipe-to-delete and tap-to-edit transaction list item.
  Widget _buildTransactionTile(
    BuildContext context,
    ExpenseViewModel viewModel,
    TransactionModel transaction,
  ) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color categoryColor = CategoryStyles.colorFor(transaction.category);
    final Color amountColor = transaction.isIncome
        ? Colors.green.shade600
        : Colors.red.shade600;
    final String signedAmount =
        '${transaction.isIncome ? '+' : '-'}${viewModel.formatAmount(transaction.amount)}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Dismissible(
        key: ValueKey<String>(
          'tx_${transaction.id ?? transaction.date.microsecondsSinceEpoch}',
        ),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: colorScheme.errorContainer,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'Delete',
                style: textTheme.labelLarge?.copyWith(
                  color: colorScheme.onErrorContainer,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.delete_outline_rounded,
                color: colorScheme.onErrorContainer,
              ),
            ],
          ),
        ),
        onDismissed: (_) => _deleteWithUndo(viewModel, transaction),
        child: Card(
          margin: EdgeInsets.zero,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => _openTransactionForm(transaction: transaction),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: <Widget>[
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: categoryColor.withValues(alpha: 0.14),
                    child: Icon(
                      CategoryStyles.iconFor(transaction.category),
                      color: categoryColor,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          transaction.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text.rich(
                          TextSpan(
                            children: <InlineSpan>[
                              TextSpan(
                                text: transaction.category,
                                style: textTheme.bodySmall?.copyWith(
                                  color: categoryColor,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              TextSpan(
                                text:
                                    ' • ${viewModel.formatDate(transaction.date)}',
                                style: textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      Text(
                        signedAmount,
                        style: textTheme.titleSmall?.copyWith(
                          color: amountColor,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _deleteWithUndo(viewModel, transaction),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Builds the Analytics tab featuring the interactive `PieChart`, Smart
  /// Financial Insights card, 7-day Weekly Spending `BarChart`, and category
  /// breakdown legend.
  Widget _buildAnalyticsTab(BuildContext context, ExpenseViewModel viewModel) {
    final Map<String, double> breakdown = viewModel.expensesByCategory;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final List<MapEntry<String, double>> entries = breakdown.entries.toList();
    final double totalExpenses = viewModel.totalExpenses;

    // Determine center label based on touched slice (if any).
    final bool hasTouchedSlice =
        _touchedChartIndex >= 0 && _touchedChartIndex < entries.length;
    final String centerTitle = hasTouchedSlice
        ? entries[_touchedChartIndex].key
        : 'Total Expenses';
    final double centerAmount = hasTouchedSlice
        ? entries[_touchedChartIndex].value
        : totalExpenses;

    return ListView(
      key: const PageStorageKey<String>('analytics_list'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
      children: <Widget>[
        // 1. Category Pie Chart Card
        if (breakdown.isEmpty)
          _buildEmptyStateCard(
            context,
            icon: Icons.pie_chart_outline_rounded,
            title: 'No expenses in ${viewModel.selectedMonthLabel}',
            subtitle:
                'Add an expense transaction to visualize your spending breakdown by category.',
          )
        else
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Spending by Category',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tap any slice to inspect ${viewModel.selectedMonthLabel} spending.',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 250,
                    child: Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        PieChart(
                          PieChartData(
                            sectionsSpace: 3,
                            centerSpaceRadius: 62,
                            pieTouchData: PieTouchData(
                              touchCallback:
                                  (
                                    FlTouchEvent event,
                                    PieTouchResponse? pieTouchResponse,
                                  ) {
                                    if (!mounted) {
                                      return;
                                    }
                                    setState(() {
                                      if (!event.isInterestedForInteractions ||
                                          pieTouchResponse == null ||
                                          pieTouchResponse.touchedSection ==
                                              null) {
                                        _touchedChartIndex = -1;
                                        return;
                                      }
                                      _touchedChartIndex = pieTouchResponse
                                          .touchedSection!
                                          .touchedSectionIndex;
                                    });
                                  },
                            ),
                            sections: List<PieChartSectionData>.generate(
                              entries.length,
                              (int index) {
                                final MapEntry<String, double> entry =
                                    entries[index];
                                final bool isTouched =
                                    index == _touchedChartIndex;
                                final double percentage = totalExpenses > 0
                                    ? (entry.value / totalExpenses) * 100
                                    : 0.0;

                                return PieChartSectionData(
                                  color: CategoryStyles.colorFor(entry.key),
                                  value: viewModel.convertFromBase(entry.value),
                                  title: percentage >= 6
                                      ? '${percentage.toStringAsFixed(0)}%'
                                      : '',
                                  radius: isTouched ? 64 : 54,
                                  titleStyle: TextStyle(
                                    fontSize: isTouched ? 14 : 12,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        // Center donut summary text
                        SizedBox(
                          width: 112,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                centerTitle,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.labelMedium?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  viewModel.formatAmount(centerAmount),
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 16),

        // 2. Smart Financial Insights Card
        _buildSmartInsightsCard(context, viewModel),
        const SizedBox(height: 16),

        // 3. 7-Day Weekly Spending Bar Chart Card
        _buildWeeklyBarChartCard(context, viewModel),

        // 4. Detailed Category Breakdown Legend Card
        if (entries.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Category Breakdown',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 14),
                  ...List<Widget>.generate(entries.length, (int index) {
                    final MapEntry<String, double> entry = entries[index];
                    final Color catColor = CategoryStyles.colorFor(entry.key);
                    final double ratio = totalExpenses > 0
                        ? entry.value / totalExpenses
                        : 0.0;
                    final double percent = ratio * 100;
                    final bool isHighlighted = index == _touchedChartIndex;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isHighlighted
                            ? catColor.withValues(alpha: 0.12)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: catColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Icon(
                                CategoryStyles.iconFor(entry.key),
                                size: 18,
                                color: catColor,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  entry.key,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                viewModel.formatAmount(entry.value),
                                style: textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 48,
                                child: Text(
                                  '${percent.toStringAsFixed(1)}%',
                                  textAlign: TextAlign.end,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: ratio.clamp(0.0, 1.0),
                              minHeight: 6,
                              backgroundColor:
                                  colorScheme.surfaceContainerHighest,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                catColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// Builds the Smart Insights card summarizing Daily Average Spending,
  /// Safe-to-Spend per day for remaining days in the month, and Highest
  /// Spending Category.
  Widget _buildSmartInsightsCard(
    BuildContext context,
    ExpenseViewModel viewModel,
  ) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    final int elapsedDays = viewModel.elapsedDaysInSelectedMonth;
    final int remainingDays = viewModel.remainingDaysInSelectedMonth;
    final double remainingBudget =
        viewModel.monthlyBudget - viewModel.totalExpenses;
    final MapEntry<String, double>? topCategory =
        viewModel.highestSpendingCategory;

    final String safeToSpendSubtitle;
    final Color safeToSpendColor;
    if (remainingDays <= 0) {
      safeToSpendSubtitle = 'Selected month has ended';
      safeToSpendColor = colorScheme.onSurfaceVariant;
    } else if (remainingBudget <= 0) {
      safeToSpendSubtitle = 'Monthly budget limit exceeded';
      safeToSpendColor = Colors.red.shade600;
    } else {
      safeToSpendSubtitle =
          'For $remainingDays remaining ${remainingDays == 1 ? 'day' : 'days'}';
      safeToSpendColor = Colors.green.shade600;
    }

    final String topCategoryValue = topCategory != null
        ? topCategory.key
        : 'None yet';
    final String topCategorySubtitle =
        topCategory != null && viewModel.totalExpenses > 0
        ? '${viewModel.formatAmount(topCategory.value)} '
              '(${((topCategory.value / viewModel.totalExpenses) * 100).toStringAsFixed(1)}% of spend)'
        : 'Record an expense to see insights';
    final Color topCategoryColor = topCategory != null
        ? CategoryStyles.colorFor(topCategory.key)
        : colorScheme.onSurfaceVariant;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  Icons.auto_awesome_rounded,
                  size: 20,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Smart Insights',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _buildInsightRow(
              context: context,
              icon: Icons.speed_rounded,
              iconColor: colorScheme.primary,
              title: 'Daily Average Spending',
              subtitle:
                  'Across $elapsedDays ${elapsedDays == 1 ? 'day' : 'days'} in ${viewModel.selectedMonthLabel}',
              value: viewModel.formatAmount(viewModel.dailyAverageSpending),
            ),
            const Divider(height: 22),
            _buildInsightRow(
              context: context,
              icon: Icons.savings_outlined,
              iconColor: safeToSpendColor,
              title: 'Safe-to-Spend / Day',
              subtitle: safeToSpendSubtitle,
              value: remainingDays <= 0
                  ? '—'
                  : viewModel.formatAmount(viewModel.safeToSpendPerDay),
              valueColor: safeToSpendColor,
            ),
            const Divider(height: 22),
            _buildInsightRow(
              context: context,
              icon: topCategory != null
                  ? CategoryStyles.iconFor(topCategory.key)
                  : Icons.local_fire_department_rounded,
              iconColor: topCategoryColor,
              title: 'Highest Spending Category',
              subtitle: topCategorySubtitle,
              value: topCategoryValue,
              valueColor: topCategoryColor,
            ),
          ],
        ),
      ),
    );
  }

  /// Helper row rendering a single financial insight metric cleanly.
  Widget _buildInsightRow({
    required BuildContext context,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required String value,
    Color? valueColor,
  }) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Row(
      children: <Widget>[
        CircleAvatar(
          radius: 20,
          backgroundColor: iconColor.withValues(alpha: 0.14),
          child: Icon(icon, size: 20, color: iconColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: valueColor ?? colorScheme.onSurface,
          ),
        ),
      ],
    );
  }

  /// Builds the 7-day Weekly Spending Bar Chart card powered by `fl_chart`.
  Widget _buildWeeklyBarChartCard(
    BuildContext context,
    ExpenseViewModel viewModel,
  ) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final List<DailySpendingPoint> points = viewModel.weeklySpending;

    final double highestDay = points.fold<double>(
      0.0,
      (double maxVal, DailySpendingPoint p) => math.max(maxVal, p.amount),
    );
    // Keep chart scaling in base LKR while formatting axis ticks & tooltips
    // into the active display currency to guarantee consistent proportions.
    final double chartMaxY = highestDay > 0 ? highestDay * 1.25 : 3000.0;
    final double weeklyTotal = points.fold<double>(
      0.0,
      (double sum, DailySpendingPoint p) => sum + p.amount,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Weekly Spending (7 Days)',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '7-day total: ${viewModel.formatAmount(weeklyTotal)}',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.bar_chart_rounded,
                  color: colorScheme.primary,
                ),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 210,
              child: BarChart(
                BarChartData(
                  maxY: chartMaxY,
                  minY: 0,
                  alignment: BarChartAlignment.spaceAround,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: chartMaxY / 4,
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                      strokeWidth: 1,
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  barTouchData: BarTouchData(
                    enabled: true,
                    touchTooltipData: BarTouchTooltipData(
                      fitInsideHorizontally: true,
                      fitInsideVertically: true,
                      tooltipBorderRadius: BorderRadius.circular(10),
                      getTooltipColor: (_) => colorScheme.inverseSurface,
                      getTooltipItem:
                          (
                            BarChartGroupData group,
                            int groupIndex,
                            BarChartRodData rod,
                            int rodIndex,
                          ) {
                            final DailySpendingPoint pt = points[group.x];
                            final String dateText = DateFormat(
                              'dd MMM',
                            ).format(pt.date);
                            return BarTooltipItem(
                              '$dateText\n${viewModel.formatAmount(pt.amount)}',
                              TextStyle(
                                color: colorScheme.onInverseSurface,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            );
                          },
                    ),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 52,
                        interval: chartMaxY / 2,
                        getTitlesWidget: (double value, TitleMeta meta) {
                          if (value > chartMaxY * 0.99) {
                            return const SizedBox.shrink();
                          }
                          return SideTitleWidget(
                            meta: meta,
                            child: Text(
                              viewModel.formatCompactAmount(value),
                              style: textTheme.labelSmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                fontSize: 10,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        getTitlesWidget: (double value, TitleMeta meta) {
                          final int index = value.toInt();
                          if (index < 0 || index >= points.length) {
                            return const SizedBox.shrink();
                          }
                          return SideTitleWidget(
                            meta: meta,
                            space: 6,
                            child: Text(
                              points[index].dayLabel,
                              style: textTheme.labelSmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: List<BarChartGroupData>.generate(points.length, (
                    int index,
                  ) {
                    final DailySpendingPoint pt = points[index];
                    return BarChartGroupData(
                      x: index,
                      barRods: <BarChartRodData>[
                        BarChartRodData(
                          toY: pt.amount,
                          width: 18,
                          color: colorScheme.primary,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6),
                          ),
                          backDrawRodData: BackgroundBarChartRodData(
                            show: true,
                            toY: chartMaxY,
                            color: colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.55),
                          ),
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Reusable empty state card shown when no transactions or filtered matches exist.
  Widget _buildEmptyStateCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            CircleAvatar(
              radius: 30,
              backgroundColor: colorScheme.primaryContainer,
              child: Icon(icon, size: 30, color: colorScheme.onPrimaryContainer),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            if (actionLabel != null && onAction != null) ...<Widget>[
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: onAction,
                child: Text(actionLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Self-contained stateful dialog for configuring App Lock (Fingerprint/PIN)
/// and Dark Mode preferences cleanly.
class _SettingsDialog extends StatefulWidget {
  final bool biometricsSupported;
  final void Function(String message) onMessage;

  const _SettingsDialog({
    required this.biometricsSupported,
    required this.onMessage,
  });

  @override
  State<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<_SettingsDialog> {
  bool _isVerifying = false;

  Future<void> _handleAppLockToggle(
    ExpenseViewModel viewModel,
    bool enable,
  ) async {
    if (_isVerifying) {
      return;
    }

    if (!enable) {
      await viewModel.setAppLockEnabled(false);
      widget.onMessage('App Lock disabled.');
      return;
    }

    if (!widget.biometricsSupported) {
      widget.onMessage(
        'No biometrics or screen lock configured on this device.',
      );
      return;
    }

    setState(() {
      _isVerifying = true;
    });

    final BiometricAuthResult result = await BiometricService.instance
        .authenticate(
          reason: 'Verify your identity to enable SpendSmart App Lock',
        );

    if (!mounted) {
      return;
    }

    setState(() {
      _isVerifying = false;
    });

    if (result == BiometricAuthResult.authenticated) {
      await viewModel.setAppLockEnabled(true);
      widget.onMessage('App Lock enabled (Fingerprint / PIN).');
    } else if (result == BiometricAuthResult.unavailable) {
      widget.onMessage(
        'Biometrics or device PIN unavailable. Please configure a device screen lock.',
      );
    } else {
      widget.onMessage('Authentication canceled. App Lock remains off.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseViewModel viewModel = context.watch<ExpenseViewModel>();

    return AlertDialog(
      title: const Row(
        children: <Widget>[
          Icon(Icons.security_rounded),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Settings',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.fingerprint_rounded),
            title: const Text('App Lock (Fingerprint / PIN)'),
            subtitle: Text(
              widget.biometricsSupported
                  ? 'Require authentication when opening or resuming SpendSmart.'
                  : 'No biometric or device PIN configured on this device.',
            ),
            value: viewModel.isAppLockEnabled,
            onChanged: _isVerifying
                ? null
                : (bool value) => _handleAppLockToggle(viewModel, value),
          ),
          const Divider(),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: Icon(
              viewModel.isDarkMode
                  ? Icons.dark_mode_rounded
                  : Icons.light_mode_rounded,
            ),
            title: const Text('Dark Mode'),
            subtitle: const Text('Switch between Light and Dark theme.'),
            value: viewModel.isDarkMode,
            onChanged: (_) => viewModel.toggleDarkMode(),
          ),
        ],
      ),
      actions: <Widget>[
        FilledButton(
          onPressed: () {
            if (!mounted) {
              return;
            }
            Navigator.of(context).pop();
          },
          child: const Text('Done'),
        ),
      ],
    );
  }
}

/// Self-contained stateful dialog for editing the monthly budget so that its
/// [TextEditingController] and [GlobalKey] are disposed only after the dialog
/// route finishes unmounting.
class _EditBudgetDialog extends StatefulWidget {
  final double initialBudget;
  final String currencySymbol;
  final String currencyCode;

  const _EditBudgetDialog({
    required this.initialBudget,
    required this.currencySymbol,
    required this.currencyCode,
  });

  @override
  State<_EditBudgetDialog> createState() => _EditBudgetDialogState();
}

class _EditBudgetDialogState extends State<_EditBudgetDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _budgetController;

  @override
  void initState() {
    super.initState();
    _budgetController = TextEditingController(
      text: widget.initialBudget.toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _budgetController.dispose();
    super.dispose();
  }

  void _submit() {
    final FormState? formState = _formKey.currentState;
    if (formState != null && formState.validate()) {
      FocusManager.instance.primaryFocus?.unfocus();
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop<double>(
        double.parse(_budgetController.text.trim()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit Monthly Budget'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _budgetController,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
          ],
          onFieldSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: 'Monthly Limit (${widget.currencyCode})',
            prefixText: widget.currencySymbol,
            hintText: '0.00',
          ),
          validator: (String? value) {
            if (value == null || value.trim().isEmpty) {
              return 'Please enter a budget amount.';
            }
            final double? parsed = double.tryParse(value.trim());
            if (parsed == null || parsed <= 0) {
              return 'Enter a valid amount greater than 0.';
            }
            return null;
          },
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () {
            FocusManager.instance.primaryFocus?.unfocus();
            if (!mounted) {
              return;
            }
            Navigator.of(context).pop();
          },
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
