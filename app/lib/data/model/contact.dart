import 'package:registry_client/registry_client.dart';

import '../sqlite_database.dart';

class Contact {
  static final SqliteDatabase _db = SqliteDatabase();

  final String id;
  final String? name;
  final bool blocked;
  final int createdAtEpoch;
  final int lastUpdatedAtEpoch;
  final ContactCard contactCard;

  new({
    required this.id,
    required this.name,
    required this.contactCard,
    required this.createdAtEpoch,
    required this.lastUpdatedAtEpoch,
    required this.blocked,
  });

  static Contact _dbToEntity(Map<String, Object?> row) {
    return Contact(
      id: row['id'] as String,
      name: row['name'] as String?,
      createdAtEpoch: row['createdAt'] as int,
      blocked: (row['blocked'] as int) != 0,
      lastUpdatedAtEpoch: row['lastUpdatedAt'] as int,
      contactCard: ContactCard.decode(row['encodedCard'] as String),
    );
  }

  static Future<Iterable<Contact>> getContacts() async {
    final database = await _db.getDb();
    final rows = await database.query('Contact');
    return rows.map((row) => _dbToEntity(row));
  }

  static Future<Contact?> getContactById(String id) async {
    final database = await _db.getDb();
    final rows = await database.query(
      'Contact',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    final row = rows.firstOrNull;

    return row != null ? _dbToEntity(row) : null;
  }

  static Future<bool> hasFingerprint(String fingerprint) async {
    final database = await _db.getDb();
    final rows = await database.query(
      'Contact',
      where: 'encodedCard = ?',
      whereArgs: [fingerprint],
      limit: 1,
    );

    return rows.isNotEmpty;
  }

  static Future<void> insert(ContactCard card, String name) async {
    final database = await _db.getDb();
    final epochTime = DateTime.now().millisecondsSinceEpoch;

    await database.insert('Contact', {
      'id': card.id,
      'name': name,
      'encodedCard': card.encode(),
      'createdAt': epochTime,
      'lastUpdatedAt': epochTime,
      'blocked': 0,
    });
  }

  static Future<void> delete(String id) async {
    final database = await _db.getDb();
    await database.delete('Contact', where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> update(
    String id,
    String name,
    String encodedCard,
    bool blocked,
  ) async {
    final database = await _db.getDb();
    await database.update(
      'Contact',
      {
        'name': name,
        'encodedCard': encodedCard,
        'lastUpdatedAt': DateTime.now().millisecondsSinceEpoch,
        'blocked': blocked ? 1 : 0,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}
