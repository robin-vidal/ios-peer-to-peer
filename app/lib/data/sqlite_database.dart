import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path_provider/path_provider.dart';

const dbVersion = 1;

class SqliteDatabase {
  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''CREATE TABLE Contact (
      id STRING PRIMARY KEY,
      name STRING,
      encodedCard STRING NOT NULL UNIQUE,
      blocked INTEGER NOT NULL,
      lastUpdatedAt INTEGER NOT NULL,
      createdAt INTEGER NOT NULL
);''');
    await db.execute('''CREATE TABLE ChatMessage (
  id STRING PRIMARY KEY,
  conversationId STRING NOT NULL,
  message STRING NOT NULL,
  byUser INTEGER NOT NULL,
  ack INTEGER NOT NULL,
  timestamp INTEGER NOT NULL
);''');
  }

  void _onUpgrade(Database db, int oldVersion, int newVersion) {}

  Future<Database> getDb() async {
    final dir = await getApplicationSupportDirectory();
    await databaseFactory.setDatabasesPath(join(dir.path, 'databases'));

    return await openDatabase(
      'ios_ptp.db',
      version: dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> closeDb() async {
    final db = await getDb();
    await db.close();
  }

  static Future<void> deleteDatabaseFile() async {
    await deleteDatabase(join(await getDatabasesPath(), 'ios_ptp.db'));
  }
}
