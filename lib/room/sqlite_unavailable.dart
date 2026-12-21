/// Stands in for package:sqlite3 in the browser build. Scribe Room is a Windows
/// feature, so nothing here is ever reached there.
library;

typedef Row = Map<String, Object?>;

abstract interface class Database {
  void execute(String sql, [List<Object?> parameters]);
  List<Row> select(String sql, [List<Object?> parameters]);
  void close();
}

class UnavailableSqlite {
  const UnavailableSqlite();

  Database open(String path) =>
      throw UnsupportedError('Scribe Room is available on Windows only');
}

const sqlite3 = UnavailableSqlite();
