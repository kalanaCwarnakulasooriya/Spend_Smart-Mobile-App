import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/savings_goal_model.dart';
import '../viewmodels/expense_viewmodel.dart';

/// Savings Goals tab embedded in [HomeScreen] displaying overall savings
/// progress, individual Material 3 goal cards, quick `"+ Add Money"`
/// contributions, swipe/button delete with Undo, and a modal dialog for
/// creating new goals.
class SavingsGoalsTab extends StatelessWidget {
  /// Creates the [SavingsGoalsTab].
  const SavingsGoalsTab({super.key});

  /// Opens the modal dialog for creating a new savings goal and persists it
  /// via [ExpenseViewModel] (converting entered amounts to base LKR).
  static Future<void> showCreateGoalDialog(
    BuildContext context,
    ExpenseViewModel viewModel,
  ) async {
    final _CreateGoalResult? result = await showDialog<_CreateGoalResult>(
      context: context,
      builder: (BuildContext dialogContext) {
        return _CreateGoalDialog(
          currencySymbol: viewModel.currencySymbol,
          currencyCode: viewModel.currencyCode,
          rateSubtitle: viewModel.activeCurrency.rateSubtitle,
        );
      },
    );

    if (result == null || !context.mounted) {
      return;
    }

    final SavingsGoalModel newGoal = SavingsGoalModel(
      title: result.title,
      targetAmount: viewModel.convertToBase(result.targetAmountInActiveCurrency),
      savedAmount: viewModel.convertToBase(result.initialSavedInActiveCurrency),
      targetDate: result.targetDate,
    );

    await viewModel.addGoal(newGoal);
    if (!context.mounted) {
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Savings goal "${newGoal.title}" created.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  /// Opens the quick contribution dialog allowing the user to add funds
  /// directly toward [goal] in the currently selected currency.
  Future<void> _showAddMoneyDialog(
    BuildContext context,
    ExpenseViewModel viewModel,
    SavingsGoalModel goal,
  ) async {
    final int? goalId = goal.id;
    if (goalId == null) {
      return;
    }

    final double? amountInSelectedCurrency = await showDialog<double>(
      context: context,
      builder: (BuildContext dialogContext) {
        return _AddContributionDialog(
          goalTitle: goal.title,
          remainingDisplay: viewModel.formatAmount(goal.remainingAmount),
          currencySymbol: viewModel.currencySymbol,
          currencyCode: viewModel.currencyCode,
          presetAmountsInActiveCurrency: <double>[
            viewModel.convertFromBase(1000.0),
            viewModel.convertFromBase(5000.0),
            viewModel.convertFromBase(10000.0),
          ],
        );
      },
    );

    if (amountInSelectedCurrency == null || !context.mounted) {
      return;
    }

    await viewModel.addContribution(goalId, amountInSelectedCurrency);
    if (!context.mounted) {
      return;
    }

    final double addedLkr = viewModel.convertToBase(amountInSelectedCurrency);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Added ${viewModel.formatAmount(addedLkr)} to "${goal.title}".',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  /// Deletes [goal] from SQLite and shows a floating SnackBar with an UNDO
  /// action that restores it back into SQLite.
  Future<void> _deleteGoalWithUndo(
    BuildContext context,
    ExpenseViewModel viewModel,
    SavingsGoalModel goal,
  ) async {
    final int? goalId = goal.id;
    if (goalId == null) {
      return;
    }

    await viewModel.deleteGoal(goalId);
    if (!context.mounted) {
      return;
    }

    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Deleted goal "${goal.title}".'),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: 'UNDO',
          onPressed: () {
            viewModel.restoreGoal(goal);
          },
        ),
      ),
    );
  }

  /// Formats a human-readable countdown string relative to today for
  /// [targetDate] (e.g., `"45 days left"`, `"Due today"`, `"3 days overdue"`).
  String _formatCountdown(DateTime targetDate) {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime dueDay = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
    );
    final int daysDiff = dueDay.difference(today).inDays;

    if (daysDiff > 1) {
      return '$daysDiff days left';
    }
    if (daysDiff == 1) {
      return '1 day left';
    }
    if (daysDiff == 0) {
      return 'Due today';
    }
    final int overdue = daysDiff.abs();
    return '$overdue ${overdue == 1 ? 'day' : 'days'} overdue';
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseViewModel viewModel = context.watch<ExpenseViewModel>();
    final List<SavingsGoalModel> goals = viewModel.savingsGoals;

    return RefreshIndicator(
      onRefresh: viewModel.loadGoals,
      child: ListView(
        key: const PageStorageKey<String>('savings_goals_list'),
        physics: const AlwaysScrollableScrollPhysics(),
        // Generous bottom clearance ensures the "+ New Goal" FAB never covers
        // the last goal card.
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 104),
        children: <Widget>[
          if (goals.isNotEmpty) ...<Widget>[
            _buildGoalsSummaryCard(context, viewModel, goals.length),
            const SizedBox(height: 16),
          ],
          if (goals.isEmpty)
            _buildEmptyStateCard(context, viewModel)
          else
            ...goals.map(
              (SavingsGoalModel goal) =>
                  _buildGoalCard(context, viewModel, goal),
            ),
        ],
      ),
    );
  }

  /// Builds a gradient summary card showing total saved across all goals and
  /// overall completion progress.
  Widget _buildGoalsSummaryCard(
    BuildContext context,
    ExpenseViewModel viewModel,
    int totalCount,
  ) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    final double totalSaved = viewModel.totalGoalsSaved;
    final double totalTarget = viewModel.totalGoalsTarget;
    final double overallRatio = totalTarget > 0
        ? (totalSaved / totalTarget).clamp(0.0, 1.0)
        : 0.0;
    final int completedCount = viewModel.completedGoalsCount;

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
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Total Savings Progress',
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelLarge?.copyWith(
                    color: foreground.withValues(alpha: 0.85),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: foreground.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$completedCount/$totalCount achieved',
                  style: textTheme.labelSmall?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              viewModel.formatAmount(totalSaved),
              style: textTheme.headlineMedium?.copyWith(
                color: foreground,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'of ${viewModel.formatAmount(totalTarget)} target',
            style: textTheme.bodySmall?.copyWith(
              color: foreground.withValues(alpha: 0.82),
            ),
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: overallRatio,
              minHeight: 8,
              backgroundColor: foreground.withValues(alpha: 0.22),
              valueColor: AlwaysStoppedAnimation<Color>(foreground),
            ),
          ),
        ],
      ),
    );
  }

  /// Builds a sleek Material 3 card for an individual [SavingsGoalModel].
  Widget _buildGoalCard(
    BuildContext context,
    ExpenseViewModel viewModel,
    SavingsGoalModel goal,
  ) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isCompleted = goal.isCompleted;
    final Color progressColor = isCompleted
        ? Colors.green.shade600
        : colorScheme.primary;

    final String? countdownLabel = goal.targetDate != null
        ? _formatCountdown(goal.targetDate!)
        : null;
    final bool isOverdue =
        !isCompleted &&
        goal.targetDate != null &&
        DateTime(
          goal.targetDate!.year,
          goal.targetDate!.month,
          goal.targetDate!.day,
        ).isBefore(
          DateTime(
            DateTime.now().year,
            DateTime.now().month,
            DateTime.now().day,
          ),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Dismissible(
        key: ValueKey<String>('goal_${goal.id ?? goal.title}'),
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
        onDismissed: (_) => _deleteGoalWithUndo(context, viewModel, goal),
        child: Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: progressColor.withValues(alpha: 0.14),
                      child: Icon(
                        isCompleted
                            ? Icons.emoji_events_rounded
                            : Icons.flag_rounded,
                        color: progressColor,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            goal.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: <Widget>[
                              if (isCompleted)
                                _buildStatusBadge(
                                  context: context,
                                  label: 'Goal Reached!',
                                  color: Colors.green.shade600,
                                  icon: Icons.check_circle_outline_rounded,
                                )
                              else if (countdownLabel != null)
                                _buildStatusBadge(
                                  context: context,
                                  label: countdownLabel,
                                  color: isOverdue
                                      ? Colors.red.shade600
                                      : colorScheme.secondary,
                                  icon: Icons.schedule_rounded,
                                ),
                              if (goal.targetDate != null)
                                Text(
                                  'Target: ${viewModel.formatDate(goal.targetDate!)}',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Delete Goal',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        size: 20,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      onPressed: () =>
                          _deleteGoalWithUndo(context, viewModel, goal),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Saved vs Target & Percentage Complete
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: <InlineSpan>[
                            TextSpan(
                              text: viewModel.formatAmount(goal.savedAmount),
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: progressColor,
                              ),
                            ),
                            TextSpan(
                              text:
                                  ' / ${viewModel.formatAmount(goal.targetAmount)}',
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${goal.progressPercent.clamp(0.0, 999.0).toStringAsFixed(1)}%',
                      style: textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: progressColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: goal.progressRatio,
                    minHeight: 10,
                    backgroundColor: colorScheme.surfaceContainerHighest,
                    valueColor: AlwaysStoppedAnimation<Color>(progressColor),
                  ),
                ),
                const SizedBox(height: 14),

                // Remaining Amount + Quick "+ Add Money" Action
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        isCompleted
                            ? 'Target achieved!'
                            : '${viewModel.formatAmount(goal.remainingAmount)} left to save',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: isCompleted
                              ? Colors.green.shade600
                              : colorScheme.onSurfaceVariant,
                          fontWeight: isCompleted
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.tonalIcon(
                      onPressed: () =>
                          _showAddMoneyDialog(context, viewModel, goal),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add Money'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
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
    );
  }

  /// Helper pill badge for goal status or target-date countdown.
  Widget _buildStatusBadge({
    required BuildContext context,
    required String label,
    required Color color,
    required IconData icon,
  }) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  /// Empty state shown before the user creates their first savings goal.
  Widget _buildEmptyStateCard(
    BuildContext context,
    ExpenseViewModel viewModel,
  ) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            CircleAvatar(
              radius: 32,
              backgroundColor: colorScheme.primaryContainer,
              child: Icon(
                Icons.savings_outlined,
                size: 32,
                color: colorScheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'No Savings Goals Yet',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Set a target for your next milestone — like a new phone, '
              'vacation, or emergency fund — and track your progress.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => showCreateGoalDialog(context, viewModel),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Create First Goal'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Returned payload from [_CreateGoalDialog] in the active display currency.
class _CreateGoalResult {
  final String title;
  final double targetAmountInActiveCurrency;
  final double initialSavedInActiveCurrency;
  final DateTime? targetDate;

  const _CreateGoalResult({
    required this.title,
    required this.targetAmountInActiveCurrency,
    required this.initialSavedInActiveCurrency,
    this.targetDate,
  });
}

/// Self-contained stateful dialog for creating a new savings goal so all
/// controllers and form keys are disposed safely on unmount.
class _CreateGoalDialog extends StatefulWidget {
  final String currencySymbol;
  final String currencyCode;
  final String rateSubtitle;

  const _CreateGoalDialog({
    required this.currencySymbol,
    required this.currencyCode,
    required this.rateSubtitle,
  });

  @override
  State<_CreateGoalDialog> createState() => _CreateGoalDialogState();
}

class _CreateGoalDialogState extends State<_CreateGoalDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _targetController = TextEditingController();
  final TextEditingController _initialSavedController = TextEditingController();

  DateTime? _targetDate;

  @override
  void dispose() {
    _titleController.dispose();
    _targetController.dispose();
    _initialSavedController.dispose();
    super.dispose();
  }

  Future<void> _pickTargetDate() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final DateTime now = DateTime.now();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _targetDate ?? now.add(const Duration(days: 30)),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 20, 12, 31),
      helpText: 'Select Optional Target Date',
    );

    if (!mounted || picked == null) {
      return;
    }
    setState(() {
      _targetDate = picked;
    });
  }

  void _submit() {
    final FormState? formState = _formKey.currentState;
    if (formState == null || !formState.validate()) {
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    if (!mounted) {
      return;
    }

    final double target = double.parse(_targetController.text.trim());
    final String initialRaw = _initialSavedController.text.trim();
    final double initialSaved = initialRaw.isEmpty
        ? 0.0
        : double.parse(initialRaw);

    Navigator.of(context).pop<_CreateGoalResult>(
      _CreateGoalResult(
        title: _titleController.text.trim(),
        targetAmountInActiveCurrency: target,
        initialSavedInActiveCurrency: initialSaved,
        targetDate: _targetDate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String? formattedDate = _targetDate != null
        ? DateFormat('dd MMM yyyy').format(_targetDate!)
        : null;

    return AlertDialog(
      title: const Row(
        children: <Widget>[
          Icon(Icons.flag_rounded),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'New Savings Goal',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TextFormField(
                controller: _titleController,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Goal Title',
                  hintText: 'e.g., New Phone',
                  prefixIcon: Icon(Icons.edit_outlined),
                ),
                validator: (String? value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please enter a goal title.';
                  }
                  if (value.trim().length < 2) {
                    return 'Title must be at least 2 characters.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _targetController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                ],
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'Target Amount (${widget.currencyCode})',
                  prefixText: widget.currencySymbol,
                  hintText: '150000.00',
                  helperText: widget.currencyCode == 'LKR'
                      ? null
                      : widget.rateSubtitle,
                ),
                validator: (String? value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please enter a target amount.';
                  }
                  final double? parsed = double.tryParse(value.trim());
                  if (parsed == null || parsed <= 0) {
                    return 'Enter an amount greater than 0.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _initialSavedController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                ],
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: 'Already Saved (Optional)',
                  prefixText: widget.currencySymbol,
                  hintText: '0.00',
                ),
                validator: (String? value) {
                  if (value == null || value.trim().isEmpty) {
                    return null;
                  }
                  final double? parsed = double.tryParse(value.trim());
                  if (parsed == null || parsed < 0) {
                    return 'Enter 0 or a positive amount.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              InkWell(
                onTap: _pickTargetDate,
                borderRadius: BorderRadius.circular(14),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Target Date (Optional)',
                    prefixIcon: const Icon(Icons.calendar_today_rounded),
                    suffixIcon: _targetDate != null
                        ? IconButton(
                            tooltip: 'Clear date',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              setState(() {
                                _targetDate = null;
                              });
                            },
                          )
                        : const Icon(Icons.arrow_drop_down_rounded),
                  ),
                  child: Text(
                    formattedDate ?? 'No target date',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: formattedDate != null
                          ? Theme.of(context).colorScheme.onSurface
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          ),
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
          child: const Text('Create Goal'),
        ),
      ],
    );
  }
}

/// Self-contained stateful dialog for contributing money toward an existing
/// savings goal in the active display currency.
class _AddContributionDialog extends StatefulWidget {
  final String goalTitle;
  final String remainingDisplay;
  final String currencySymbol;
  final String currencyCode;
  final List<double> presetAmountsInActiveCurrency;

  const _AddContributionDialog({
    required this.goalTitle,
    required this.remainingDisplay,
    required this.currencySymbol,
    required this.currencyCode,
    required this.presetAmountsInActiveCurrency,
  });

  @override
  State<_AddContributionDialog> createState() => _AddContributionDialogState();
}

class _AddContributionDialogState extends State<_AddContributionDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _amountController = TextEditingController();

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  void _submit() {
    final FormState? formState = _formKey.currentState;
    if (formState == null || !formState.validate()) {
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    if (!mounted) {
      return;
    }
    Navigator.of(context).pop<double>(
      double.parse(_amountController.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme colorScheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: Row(
        children: <Widget>[
          const Icon(Icons.add_circle_outline_rounded),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Add to ${widget.goalTitle}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Remaining: ${widget.remainingDisplay}',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amountController,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                ],
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Contribution (${widget.currencyCode})',
                  prefixText: widget.currencySymbol,
                  hintText: '0.00',
                ),
                validator: (String? value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please enter a contribution amount.';
                  }
                  final double? parsed = double.tryParse(value.trim());
                  if (parsed == null || parsed <= 0) {
                    return 'Amount must be greater than 0.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: widget.presetAmountsInActiveCurrency.map((
                  double preset,
                ) {
                  final String formatted = preset >= 100
                      ? preset.toStringAsFixed(0)
                      : preset.toStringAsFixed(2);
                  return ActionChip(
                    label: Text('+${widget.currencySymbol}$formatted'),
                    onPressed: () {
                      _amountController.text = preset.toStringAsFixed(2);
                    },
                  );
                }).toList(),
              ),
            ],
          ),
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
          child: const Text('Add Money'),
        ),
      ],
    );
  }
}
