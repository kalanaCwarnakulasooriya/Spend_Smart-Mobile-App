/// Data model representing a single financial transaction (expense or income)
/// stored in the SpendSmart local SQLite database.
class TransactionModel {
  /// Constant type identifier for expense transactions.
  static const String typeExpense = 'expense';

  /// Constant type identifier for income transactions.
  static const String typeIncome = 'income';

  /// Supported transaction categories across the application.
  static const List<String> categories = <String>[
    'Food',
    'Transport',
    'Bills',
    'Shopping',
    'Health',
    'Entertainment',
    'Salary',
    'Other',
  ];

  /// Auto-incremented primary key in SQLite (null prior to insertion).
  final int? id;

  /// Descriptive label for the transaction (e.g., "Grocery Shopping").
  final String title;

  /// Positive monetary amount for the transaction.
  final double amount;

  /// Transaction classification: either [typeExpense] or [typeIncome].
  final String type;

  /// Category name from [categories] (e.g., "Food", "Salary").
  final String category;

  /// Timestamp indicating when the transaction occurred.
  final DateTime date;

  /// Creates a new immutable [TransactionModel] instance.
  const TransactionModel({
    this.id,
    required this.title,
    required this.amount,
    required this.type,
    required this.category,
    required this.date,
  });

  /// Returns `true` when this transaction is an expense.
  bool get isExpense => type == typeExpense;

  /// Returns `true` when this transaction is an income.
  bool get isIncome => type == typeIncome;

  /// Creates a copy of this transaction with selectively overridden fields.
  TransactionModel copyWith({
    int? id,
    String? title,
    double? amount,
    String? type,
    String? category,
    DateTime? date,
  }) {
    return TransactionModel(
      id: id ?? this.id,
      title: title ?? this.title,
      amount: amount ?? this.amount,
      type: type ?? this.type,
      category: category ?? this.category,
      date: date ?? this.date,
    );
  }

  /// Serializes this [TransactionModel] into a key-value [Map] compatible with
  /// SQLite storage via `sqflite`.
  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) 'id': id,
      'title': title,
      'amount': amount,
      'type': type,
      'category': category,
      'date': date.toIso8601String(),
    };
  }

  /// Deserializes a SQLite row [Map] into a [TransactionModel] instance.
  factory TransactionModel.fromMap(Map<String, dynamic> map) {
    return TransactionModel(
      id: map['id'] as int?,
      title: map['title'] as String,
      amount: (map['amount'] as num).toDouble(),
      type: map['type'] as String,
      category: map['category'] as String,
      date: DateTime.parse(map['date'] as String),
    );
  }

  @override
  String toString() {
    return 'TransactionModel(id: $id, title: $title, amount: $amount, '
        'type: $type, category: $category, date: $date)';
  }
}
