/// SQLite where it exists. The site shares this code but never opens a Scribe
/// Room, and a browser cannot compile the native bindings.
library;

export 'package:sqlite3/sqlite3.dart'
    if (dart.library.js_interop) 'sqlite_unavailable.dart';
