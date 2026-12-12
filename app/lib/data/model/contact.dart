import 'package:registry_client/registry_client.dart';

import '../sqlite_database.dart';

class Contact {
  static final SqliteDatabase _db = SqliteDatabase();

  final int id;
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

  static Future<Iterable<Contact>> getContacts() async {
    final database = await _db.getDb();
    final rows = await database.query('Contact');
    return rows.map(
      (row) => Contact(
        id: row['id'] as int,
        name: row['name'] as String?,
        createdAtEpoch: row['createdAt'] as int,
        blocked: row['blocked'] as bool,
        lastUpdatedAtEpoch: row['lastUpdatedAt'] as int,
        contactCard: ContactCard.decode(row['encodedCard'] as String),
      ),
    );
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
      'name': name,
      'encodedCard': card.encode(),
      'createdAt': epochTime,
      'lastUpdatedAt': epochTime,
      'blocked': false,
    });
  }

  static Future<void> delete(int id) async {
    final database = await _db.getDb();
    database.delete('Contact', where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> update(
    int id,
    String name,
    String encodedCard,
    bool blocked,
  ) async {
    final database = await _db.getDb();
    database.update(
      'Contact',
      {
        'name': name,
        'encodedCard': encodedCard,
        'lastUpdatedAt': DateTime.now().millisecondsSinceEpoch,
        'blocked': blocked,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}
