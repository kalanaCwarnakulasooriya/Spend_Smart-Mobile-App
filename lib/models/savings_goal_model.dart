/// Data model representing a personal savings goal stored in the SpendSmart
/// local SQLite database.
///
/// All monetary values ([targetAmount] and [savedAmount]) are stored strictly
/// in the canonical base currency (**LKR**) and converted on display.
class SavingsGoalModel {
  /// Auto-incremented primary key in SQLite (null prior to insertion).
  final int? id;

  /// Descriptive name of the savings goal (e.g., "New Phone", "Emergency Fund").
  final String title;

  /// Target monetary amount to reach, stored in base LKR.
  final double targetAmount;

  /// Amount currently saved toward this goal, stored in base LKR.
  final double savedAmount;

  /// Optional target completion date for countdown display.
  final DateTime? targetDate;

  /// Creates an immutable [SavingsGoalModel] instance.
  const SavingsGoalModel({
    this.id,
    required this.title,
    required this.targetAmount,
    this.savedAmount = 0.0,
    this.targetDate,
  });

  /// Clamped progress ratio between `0.0` and `1.0` for progress bars.
  double get progressRatio =>
      targetAmount > 0 ? (savedAmount / targetAmount).clamp(0.0, 1.0) : 0.0;

  /// Unclamped completion percentage (e.g., `65.0` for 65%).
  double get progressPercent =>
      targetAmount > 0 ? (savedAmount / targetAmount) * 100 : 0.0;

  /// Remaining base LKR amount needed to reach [targetAmount] (never negative).
  double get remainingAmount {
    final double diff = targetAmount - savedAmount;
    return diff > 0 ? diff : 0.0;
  }

  /// Returns `true` when [savedAmount] has met or exceeded [targetAmount].
  bool get isCompleted => targetAmount > 0 && savedAmount >= targetAmount;

  /// Creates a copy of this goal with selectively overridden fields.
  SavingsGoalModel copyWith({
    int? id,
    String? title,
    double? targetAmount,
    double? savedAmount,
    DateTime? targetDate,
    bool clearTargetDate = false,
  }) {
    return SavingsGoalModel(
      id: id ?? this.id,
      title: title ?? this.title,
      targetAmount: targetAmount ?? this.targetAmount,
      savedAmount: savedAmount ?? this.savedAmount,
      targetDate: clearTargetDate ? null : (targetDate ?? this.targetDate),
    );
  }

  /// Serializes this [SavingsGoalModel] into a SQLite-compatible [Map].
  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) 'id': id,
      'title': title,
      'targetAmount': targetAmount,
      'savedAmount': savedAmount,
      'targetDate': targetDate?.toIso8601String(),
    };
  }

  /// Deserializes a SQLite row [Map] into a [SavingsGoalModel] instance.
  factory SavingsGoalModel.fromMap(Map<String, dynamic> map) {
    final String? rawDate = map['targetDate'] as String?;
    return SavingsGoalModel(
      id: map['id'] as int?,
      title: map['title'] as String,
      targetAmount: (map['targetAmount'] as num).toDouble(),
      savedAmount: (map['savedAmount'] as num).toDouble(),
      targetDate: rawDate != null && rawDate.isNotEmpty
          ? DateTime.parse(rawDate)
          : null,
    );
  }

  @override
  String toString() {
    return 'SavingsGoalModel(id: $id, title: $title, '
        'targetAmount: $targetAmount, savedAmount: $savedAmount, '
        'targetDate: $targetDate)';
  }
}
