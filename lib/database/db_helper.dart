import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../models/savings_goal_model.dart';
import '../models/transaction_model.dart';

/// Singleton SQLite database helper managing persistent local storage for
/// SpendSmart transactions and savings goals in `spendsmart.db`.
class DatabaseHelper {
  /// Global singleton instance.
  static final DatabaseHelper instance = DatabaseHelper._init();

  /// Cached database connection instance.
  static Database? _database;

  /// Database filename on device storage.
  static const String _databaseName = 'spendsmart.db';

  /// Schema version (`v2` adds the `savings_goals` table safely via `onUpgrade`).
  static const int _databaseVersion = 2;

  /// Table storing all income and expense transaction records.
  static const String _tableTransactions = 'transactions';

  /// Table storing user savings goals (all amounts in base LKR).
  static const String _tableSavingsGoals = 'savings_goals';

  DatabaseHelper._init();

  /// Lazily opens and returns the active SQLite [Database] connection.
  Future<Database> get database async {
    if (_database != null) {
      return _database!;
    }
    _database = await _initDB(_databaseName);
    return _database!;
  }

  /// Resolves the platform database path and opens (or creates/upgrades)
  /// `spendsmart.db`.
  Future<Database> _initDB(String filePath) async {
    final String dbPath = await getDatabasesPath();
    final String fullPath = path.join(dbPath, filePath);

    return openDatabase(
      fullPath,
      version: _databaseVersion,
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
    );
  }

  /// Executes initial schema creation when the database is created for the
  /// first time.
  Future<void> _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $_tableTransactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        amount REAL NOT NULL,
        type TEXT NOT NULL,
        category TEXT NOT NULL,
        date TEXT NOT NULL
      )
    ''');

    await _createSavingsGoalsTable(db);
  }

  /// Safely migrates existing databases from earlier versions without losing
  /// any stored transaction data.
  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _createSavingsGoalsTable(db);
    }
  }

  /// Creates the `savings_goals` table if it does not already exist.
  Future<void> _createSavingsGoalsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $_tableSavingsGoals (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        targetAmount REAL NOT NULL,
        savedAmount REAL NOT NULL DEFAULT 0,
        targetDate TEXT
      )
    ''');
  }

  // ---------------------------------------------------------------------------
  // Transactions CRUD
  // ---------------------------------------------------------------------------

  /// Inserts a new [TransactionModel] into SQLite and returns the generated row ID.
  Future<int> insertTransaction(TransactionModel transaction) async {
    final Database db = await database;
    return db.insert(
      _tableTransactions,
      transaction.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Retrieves all transactions sorted from newest to oldest (`date DESC`).
  Future<List<TransactionModel>> getAllTransactions() async {
    final Database db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      _tableTransactions,
      orderBy: 'date DESC, id DESC',
    );

    return maps
        .map((Map<String, dynamic> map) => TransactionModel.fromMap(map))
        .toList();
  }

  /// Updates an existing transaction record matching [TransactionModel.id].
  /// Returns the number of rows affected.
  Future<int> updateTransaction(TransactionModel transaction) async {
    if (transaction.id == null) {
      throw ArgumentError('Cannot update a transaction without an id.');
    }

    final Database db = await database;
    return db.update(
      _tableTransactions,
      transaction.toMap(),
      where: 'id = ?',
      whereArgs: <Object?>[transaction.id],
    );
  }

  /// Permanently removes the transaction with the given [id] from SQLite.
  /// Returns the number of rows deleted.
  Future<int> deleteTransaction(int id) async {
    final Database db = await database;
    return db.delete(
      _tableTransactions,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  // ---------------------------------------------------------------------------
  // Savings Goals CRUD
  // ---------------------------------------------------------------------------

  /// Inserts a new [SavingsGoalModel] into SQLite and returns the generated row ID.
  Future<int> insertGoal(SavingsGoalModel goal) async {
    final Database db = await database;
    return db.insert(
      _tableSavingsGoals,
      goal.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Retrieves all savings goals ordered from newest to oldest (`id DESC`).
  Future<List<SavingsGoalModel>> getAllGoals() async {
    final Database db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      _tableSavingsGoals,
      orderBy: 'id DESC',
    );

    return maps
        .map((Map<String, dynamic> map) => SavingsGoalModel.fromMap(map))
        .toList();
  }

  /// Updates an existing savings goal matching [SavingsGoalModel.id].
  /// Returns the number of rows affected.
  Future<int> updateGoal(SavingsGoalModel goal) async {
    if (goal.id == null) {
      throw ArgumentError('Cannot update a savings goal without an id.');
    }

    final Database db = await database;
    return db.update(
      _tableSavingsGoals,
      goal.toMap(),
      where: 'id = ?',
      whereArgs: <Object?>[goal.id],
    );
  }

  /// Permanently deletes the savings goal with the specified [id] from SQLite.
  /// Returns the number of rows deleted.
  Future<int> deleteGoal(int id) async {
    final Database db = await database;
    return db.delete(
      _tableSavingsGoals,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  /// Closes the underlying SQLite connection if it is currently open.
  Future<void> close() async {
    final Database? db = _database;
    if (db != null) {
      await db.close();
      _database = null;
    }
  }
}
