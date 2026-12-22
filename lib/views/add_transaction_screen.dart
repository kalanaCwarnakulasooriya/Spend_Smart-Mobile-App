import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/transaction_model.dart';
import '../viewmodels/expense_viewmodel.dart';

/// Shared visual styling helpers mapping each transaction category to a
/// consistent Material icon and accent color across all SpendSmart screens.
class CategoryStyles {
  const CategoryStyles._();

  /// Returns a semantic Material [IconData] for the given [category].
  static IconData iconFor(String category) {
    switch (category) {
      case 'Food':
        return Icons.restaurant_rounded;
      case 'Transport':
        return Icons.directions_car_rounded;
      case 'Bills':
        return Icons.receipt_long_rounded;
      case 'Shopping':
        return Icons.shopping_bag_rounded;
      case 'Health':
        return Icons.favorite_rounded;
      case 'Entertainment':
        return Icons.movie_rounded;
      case 'Salary':
        return Icons.payments_rounded;
      case 'Other':
      default:
        return Icons.category_rounded;
    }
  }

  /// Returns a distinct, accessible chart and badge [Color] for [category].
  static Color colorFor(String category) {
    switch (category) {
      case 'Food':
        return const Color(0xFFEF6C00);
      case 'Transport':
        return const Color(0xFF1E88E5);
      case 'Bills':
        return const Color(0xFF8E24AA);
      case 'Shopping':
        return const Color(0xFFD81B60);
      case 'Health':
        return const Color(0xFFE53935);
      case 'Entertainment':
        return const Color(0xFF00ACC1);
      case 'Salary':
        return const Color(0xFF2E7D32);
      case 'Other':
      default:
        return const Color(0xFF546E7A);
    }
  }
}

/// Immutable preset representing a common recurring monthly transaction for
/// one-tap auto-fill in [AddTransactionScreen]. Amounts are defined in base LKR
/// and converted automatically into the active display currency.
class _QuickTemplate {
  final String shortName;
  final String title;
  final double amountInLkr;
  final String type;
  final String category;

  const _QuickTemplate({
    required this.shortName,
    required this.title,
    required this.amountInLkr,
    required this.type,
    required this.category,
  });
}

/// Form screen supporting both creating a new transaction (with Quick Fill
/// recurring templates) and editing an existing [TransactionModel].
///
/// Returns an optional status message (`String`) via `Navigator.pop` so the
/// parent screen can display feedback on its own stable [ScaffoldMessenger].
class AddTransactionScreen extends StatefulWidget {
  /// Optional existing record; when non-null, the screen operates in edit mode.
  final TransactionModel? existingTransaction;

  /// Creates an [AddTransactionScreen].
  const AddTransactionScreen({super.key, this.existingTransaction});

  @override
  State<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  /// Curated recurring monthly templates (amounts in base LKR) displayed as
  /// Quick Fill chips.
  static const List<_QuickTemplate> _quickTemplates = <_QuickTemplate>[
    _QuickTemplate(
      shortName: 'Rent',
      title: 'Monthly Rent',
      amountInLkr: 15000.0,
      type: TransactionModel.typeExpense,
      category: 'Bills',
    ),
    _QuickTemplate(
      shortName: 'Internet',
      title: 'Internet Bill',
      amountInLkr: 2500.0,
      type: TransactionModel.typeExpense,
      category: 'Bills',
    ),
    _QuickTemplate(
      shortName: 'Phone Bill',
      title: 'Phone Bill',
      amountInLkr: 1500.0,
      type: TransactionModel.typeExpense,
      category: 'Bills',
    ),
    _QuickTemplate(
      shortName: 'Groceries',
      title: 'Monthly Groceries',
      amountInLkr: 5000.0,
      type: TransactionModel.typeExpense,
      category: 'Food',
    ),
    _QuickTemplate(
      shortName: 'Transport',
      title: 'Monthly Commute',
      amountInLkr: 2000.0,
      type: TransactionModel.typeExpense,
      category: 'Transport',
    ),
    _QuickTemplate(
      shortName: 'Salary',
      title: 'Monthly Salary',
      amountInLkr: 85000.0,
      type: TransactionModel.typeIncome,
      category: 'Salary',
    ),
  ];

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();

  late String _selectedType;
  late String _selectedCategory;
  late DateTime _selectedDate;
  bool _isSaving = false;

  bool get _isEditMode => widget.existingTransaction != null;

  @override
  void initState() {
    super.initState();
    final TransactionModel? existing = widget.existingTransaction;

    if (existing != null) {
      final ExpenseViewModel viewModel = context.read<ExpenseViewModel>();
      final double displayAmount = viewModel.convertFromBase(existing.amount);

      _titleController.text = existing.title;
      _amountController.text = displayAmount.toStringAsFixed(2);
      _selectedType = existing.type;
      _selectedCategory =
          TransactionModel.categories.contains(existing.category)
          ? existing.category
          : TransactionModel.categories.last;
      _selectedDate = existing.date;
    } else {
      _selectedType = TransactionModel.typeExpense;
      _selectedCategory = TransactionModel.categories.first;
      _selectedDate = DateTime.now();
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  /// Auto-fills form fields from a selected Quick Fill recurring [template],
  /// converting the preset LKR amount into the active display currency.
  void _applyQuickTemplate(
    _QuickTemplate template,
    ExpenseViewModel viewModel,
  ) {
    FocusManager.instance.primaryFocus?.unfocus();
    final double convertedAmount = viewModel.convertFromBase(
      template.amountInLkr,
    );
    setState(() {
      _titleController.text = template.title;
      _amountController.text = convertedAmount.toStringAsFixed(2);
      _selectedType = template.type;
      _selectedCategory = template.category;
    });
  }

  /// Opens a Material date picker allowing the user to select the transaction date.
  Future<void> _pickDate() async {
    FocusManager.instance.primaryFocus?.unfocus();

    final DateTime now = DateTime.now();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 5, 12, 31),
      helpText: 'Select Transaction Date',
    );

    if (!mounted || picked == null) {
      return;
    }

    setState(() {
      _selectedDate = picked;
    });
  }

  /// Validates the form fields and persists the transaction via [ExpenseViewModel].
  Future<void> _saveTransaction() async {
    final FormState? formState = _formKey.currentState;
    if (formState == null || !formState.validate() || _isSaving) {
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();

    setState(() {
      _isSaving = true;
    });

    final ExpenseViewModel viewModel = context.read<ExpenseViewModel>();
    final String trimmedTitle = _titleController.text.trim();
    final double enteredAmount = double.parse(_amountController.text.trim());
    // Convert entered amount from the active currency back to canonical base LKR
    // prior to persisting in SQLite.
    final double amountInBaseLkr = viewModel.convertToBase(enteredAmount);

    final TransactionModel transaction = TransactionModel(
      id: widget.existingTransaction?.id,
      title: trimmedTitle,
      amount: amountInBaseLkr,
      type: _selectedType,
      category: _selectedCategory,
      date: _selectedDate,
    );

    try {
      if (_isEditMode) {
        await viewModel.updateTransaction(transaction);
      } else {
        await viewModel.addTransaction(transaction);
      }

      if (!mounted) {
        return;
      }

      // Return the confirmation message to HomeScreen instead of displaying a
      // SnackBar on this popping route's ScaffoldMessenger.
      Navigator.of(context).pop<String>(
        _isEditMode
            ? 'Transaction updated successfully.'
            : 'Transaction added successfully.',
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isSaving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save transaction: $error'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// Prompts the user before deleting an existing transaction from edit mode.
  Future<void> _confirmDelete() async {
    final int? id = widget.existingTransaction?.id;
    if (id == null || _isSaving) {
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        final ColorScheme dialogColors = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('Delete Transaction'),
          content: Text(
            'Are you sure you want to delete '
            '"${widget.existingTransaction!.title}"?',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: dialogColors.error,
                foregroundColor: dialogColors.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      return;
    }

    setState(() {
      _isSaving = true;
    });

    await context.read<ExpenseViewModel>().deleteTransaction(id);

    if (!mounted) {
      return;
    }

    Navigator.of(context).pop<String>('Transaction deleted.');
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ExpenseViewModel viewModel = context.watch<ExpenseViewModel>();
    final String currencySymbol = viewModel.currencySymbol;
    final String currencyCode = viewModel.currencyCode;
    final String formattedDate = DateFormat(
      'EEE, dd MMM yyyy',
    ).format(_selectedDate);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditMode ? 'Edit Transaction' : 'Add Transaction'),
        actions: <Widget>[
          if (_isEditMode)
            IconButton(
              tooltip: 'Delete Transaction',
              icon: Icon(Icons.delete_outline_rounded, color: colorScheme.error),
              onPressed: _isSaving ? null : _confirmDelete,
            ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // Horizontally scrollable Quick Fill recurring template chips
                if (!_isEditMode) ...<Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        Icons.bolt_rounded,
                        size: 18,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Quick Fill Templates',
                        style: textTheme.labelLarge?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _quickTemplates.map((_QuickTemplate template) {
                        final Color chipColor = CategoryStyles.colorFor(
                          template.category,
                        );
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ActionChip(
                            avatar: Icon(
                              CategoryStyles.iconFor(template.category),
                              size: 18,
                              color: chipColor,
                            ),
                            label: Text(
                              '${template.shortName} - '
                              '${viewModel.formatAmount(template.amountInLkr)}',
                            ),
                            onPressed: () =>
                                _applyQuickTemplate(template, viewModel),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],

                // Transaction Type Segmented Toggle (Expense / Income)
                Text(
                  'Transaction Type',
                  style: textTheme.labelLarge?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const <ButtonSegment<String>>[
                    ButtonSegment<String>(
                      value: TransactionModel.typeExpense,
                      label: Text('Expense'),
                      icon: Icon(Icons.arrow_upward_rounded),
                    ),
                    ButtonSegment<String>(
                      value: TransactionModel.typeIncome,
                      label: Text('Income'),
                      icon: Icon(Icons.arrow_downward_rounded),
                    ),
                  ],
                  selected: <String>{_selectedType},
                  onSelectionChanged: (Set<String> selection) {
                    setState(() {
                      _selectedType = selection.first;
                      // Provide a helpful default category switch for new entries.
                      if (!_isEditMode) {
                        if (_selectedType == TransactionModel.typeIncome &&
                            _selectedCategory == 'Food') {
                          _selectedCategory = 'Salary';
                        } else if (_selectedType ==
                                TransactionModel.typeExpense &&
                            _selectedCategory == 'Salary') {
                          _selectedCategory = 'Food';
                        }
                      }
                    });
                  },
                ),
                const SizedBox(height: 20),

                // Title Field
                TextFormField(
                  controller: _titleController,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Title',
                    hintText: 'e.g., Supermarket Groceries',
                    prefixIcon: Icon(Icons.edit_note_rounded),
                  ),
                  validator: (String? value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter a transaction title.';
                    }
                    if (value.trim().length < 2) {
                      return 'Title must be at least 2 characters long.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),

                // Amount Field
                TextFormField(
                  controller: _amountController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                  ],
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: 'Amount ($currencyCode)',
                    hintText: '0.00',
                    prefixText: currencySymbol,
                    helperText: currencyCode == 'LKR'
                        ? null
                        : '${viewModel.activeCurrency.rateSubtitle} • Stored in base LKR',
                    prefixIcon: const Icon(
                      Icons.account_balance_wallet_outlined,
                    ),
                  ),
                  validator: (String? value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter an amount.';
                    }
                    final double? parsed = double.tryParse(value.trim());
                    if (parsed == null) {
                      return 'Please enter a valid number.';
                    }
                    if (parsed <= 0) {
                      return 'Amount must be greater than 0.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),

                // Controlled Category Dropdown (stable widget identity with no
                // ValueKey churn inside the Form).
                InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Category',
                    prefixIcon: Icon(Icons.label_outline_rounded),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _selectedCategory,
                      isExpanded: true,
                      borderRadius: BorderRadius.circular(14),
                      items: TransactionModel.categories.map((String category) {
                        return DropdownMenuItem<String>(
                          value: category,
                          child: Row(
                            children: <Widget>[
                              Icon(
                                CategoryStyles.iconFor(category),
                                size: 20,
                                color: CategoryStyles.colorFor(category),
                              ),
                              const SizedBox(width: 12),
                              Text(category),
                            ],
                          ),
                        );
                      }).toList(),
                      onChanged: (String? value) {
                        if (value != null) {
                          setState(() {
                            _selectedCategory = value;
                          });
                        }
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Date Picker Card
                InkWell(
                  onTap: _pickDate,
                  borderRadius: BorderRadius.circular(14),
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Date',
                      prefixIcon: Icon(Icons.calendar_today_rounded),
                      suffixIcon: Icon(Icons.arrow_drop_down_rounded),
                    ),
                    child: Text(
                      formattedDate,
                      style: textTheme.bodyLarge,
                    ),
                  ),
                ),
                const SizedBox(height: 32),

                // Submit Action Button
                FilledButton.icon(
                  onPressed: _isSaving ? null : _saveTransaction,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          _isEditMode
                              ? Icons.check_circle_outline_rounded
                              : Icons.save_rounded,
                        ),
                  label: Text(
                    _isEditMode ? 'Update Transaction' : 'Save Transaction',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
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
