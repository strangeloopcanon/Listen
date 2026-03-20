import Foundation
import SQLite3

public final class SessionStore: @unchecked Sendable {
  private let encoder: JSONEncoder
  private let decoder: JSONDecoder
  private let dateFormatter: ISO8601DateFormatter
  private let filenameDateFormatter: DateFormatter
  private let baseDirectory: URL
  private let sessionsDirectory: URL
  private let databaseURL: URL
  private var database: OpaquePointer?

  public init(baseDirectory: URL = ListenConfiguration.applicationSupportDirectory) throws {
    self.baseDirectory = baseDirectory
    self.sessionsDirectory = baseDirectory.appendingPathComponent("sessions", isDirectory: true)
    self.databaseURL = baseDirectory.appendingPathComponent("sessions.sqlite")
    self.encoder = JSONEncoder()
    self.decoder = JSONDecoder()
    self.dateFormatter = ISO8601DateFormatter()
    self.filenameDateFormatter = DateFormatter()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    encoder.dateEncodingStrategy = .iso8601
    decoder.dateDecodingStrategy = .iso8601
    filenameDateFormatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
    filenameDateFormatter.locale = Locale(identifier: "en_US_POSIX")
    filenameDateFormatter.timeZone = .current

    try FileManager.default.createDirectory(at: sessionsDirectory, withIntermediateDirectories: true)
    try openDatabase()
    try migrate()
  }

  deinit {
    if let database {
      sqlite3_close(database)
    }
  }

  public func sessionDirectory(id: String) -> URL {
    sessionsDirectory.appendingPathComponent(id, isDirectory: true)
  }

  public func sessionFileURL(id: String, filename: String) -> URL {
    sessionDirectory(id: id).appendingPathComponent(filename)
  }

  public func preferredTranscriptMarkdownURL(for session: ListenSession) -> URL {
    let preferred = sessionDirectory(id: session.id).appendingPathComponent("\(transcriptBaseFilename(for: session)).md")
    if FileManager.default.fileExists(atPath: preferred.path) {
      return preferred
    }
    let stable = sessionFileURL(id: session.id, filename: "transcript.md")
    if FileManager.default.fileExists(atPath: stable.path) {
      return stable
    }
    return sessionFileURL(id: session.id, filename: "transcript.txt")
  }

  public func save(session: ListenSession) throws {
    let directory = sessionDirectory(id: session.id)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try writeExports(for: session, in: directory)

    let payloadPath = sessionFileURL(id: session.id, filename: "session.json")
    let payloadData = try encoder.encode(storagePayload(for: session))
    try payloadData.write(to: payloadPath, options: .atomic)

    let preview = transcriptPreview(for: session)
    let qualityFlags = try encodedQualityFlags(session.qualityFlags ?? [])

    let sql = """
      INSERT INTO sessions (id, started_at, ended_at, transcript_preview, session_path, quality_flags)
      VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        started_at = excluded.started_at,
        ended_at = excluded.ended_at,
        transcript_preview = excluded.transcript_preview,
        session_path = excluded.session_path,
        quality_flags = excluded.quality_flags;
      """

    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
      throw SessionStoreError.prepare(String(cString: sqlite3_errmsg(database)))
    }
    defer { sqlite3_finalize(statement) }

    sqlite3_bind_text(statement, 1, session.id, -1, SQLITE_TRANSIENT)
    sqlite3_bind_text(statement, 2, iso8601(session.startedAt), -1, SQLITE_TRANSIENT)
    sqlite3_bind_text(statement, 3, session.endedAt.map(iso8601), -1, SQLITE_TRANSIENT)
    sqlite3_bind_text(statement, 4, String(preview), -1, SQLITE_TRANSIENT)
    sqlite3_bind_text(statement, 5, directory.path, -1, SQLITE_TRANSIENT)
    sqlite3_bind_text(statement, 6, qualityFlags, -1, SQLITE_TRANSIENT)

    guard sqlite3_step(statement) == SQLITE_DONE else {
      throw SessionStoreError.write(String(cString: sqlite3_errmsg(database)))
    }
  }

  public func loadSessionSummaries() throws -> [StoredSessionSummary] {
    let sql = """
      SELECT id, started_at, ended_at, transcript_preview, session_path, quality_flags
      FROM sessions
      ORDER BY started_at DESC;
      """

    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
      throw SessionStoreError.prepare(String(cString: sqlite3_errmsg(database)))
    }
    defer { sqlite3_finalize(statement) }

    var summaries: [StoredSessionSummary] = []
    while sqlite3_step(statement) == SQLITE_ROW {
      let id = readColumn(statement, index: 0)
      let startedAt = parseDate(readColumn(statement, index: 1)) ?? .distantPast
      let endedAt = parseDate(readOptionalColumn(statement, index: 2))
      let preview = readColumn(statement, index: 3)
      let rawPath = URL(fileURLWithPath: readColumn(statement, index: 4))
      let path = rawPath.lastPathComponent == "session.json" ? rawPath.deletingLastPathComponent() : rawPath
      let flagsJSON = readColumn(statement, index: 5)
      let flags = (try? JSONDecoder().decode([QualityFlag].self, from: Data(flagsJSON.utf8))) ?? []

      summaries.append(
        StoredSessionSummary(
          id: id,
          startedAt: startedAt,
          endedAt: endedAt,
          transcriptPreview: preview,
          sessionPath: path,
          qualityFlags: flags
        )
      )
    }
    return summaries
  }

  public func loadSession(id: String) throws -> ListenSession {
    let path = sessionFileURL(id: id, filename: "session.json")
    let data = try Data(contentsOf: path)
    return try decoder.decode(ListenSession.self, from: data)
  }

  private func openDatabase() throws {
    if sqlite3_open(databaseURL.path, &database) != SQLITE_OK {
      throw SessionStoreError.open(String(cString: sqlite3_errmsg(database)))
    }
  }

  private func migrate() throws {
    let sql = """
      CREATE TABLE IF NOT EXISTS sessions (
        id TEXT PRIMARY KEY,
        started_at TEXT NOT NULL,
        ended_at TEXT,
        transcript_preview TEXT NOT NULL,
        session_path TEXT NOT NULL,
        quality_flags TEXT NOT NULL DEFAULT '[]'
      );
      """
    guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
      throw SessionStoreError.write(String(cString: sqlite3_errmsg(database)))
    }
  }

  private func iso8601(_ date: Date) -> String {
    dateFormatter.string(from: date)
  }

  private func parseDate(_ value: String?) -> Date? {
    guard let value else { return nil }
    return dateFormatter.date(from: value)
  }

  private func writeExports(for session: ListenSession, in directory: URL) throws {
    let baseFilename = transcriptBaseFilename(for: session)
    try write(session.exports.txt, to: directory.appendingPathComponent("transcript.txt"))
    try write(session.exports.json, to: directory.appendingPathComponent("transcript.json"))
    try write(session.exports.srt, to: directory.appendingPathComponent("transcript.srt"))
    try write(session.exports.vtt, to: directory.appendingPathComponent("transcript.vtt"))
    try write(session.exports.md, to: directory.appendingPathComponent("\(baseFilename).md"))
    try write(session.exports.md, to: directory.appendingPathComponent("transcript.md"))
  }

  private func write(_ contents: String?, to destination: URL) throws {
    if let contents, !contents.isEmpty {
      try Data(contents.utf8).write(to: destination, options: .atomic)
    } else if FileManager.default.fileExists(atPath: destination.path) {
      try FileManager.default.removeItem(at: destination)
    }
  }

  private func readColumn(_ statement: OpaquePointer?, index: Int32) -> String {
    String(cString: sqlite3_column_text(statement, index))
  }

  private func readOptionalColumn(_ statement: OpaquePointer?, index: Int32) -> String? {
    guard let pointer = sqlite3_column_text(statement, index) else {
      return nil
    }
    return String(cString: pointer)
  }

  private func transcriptPreview(for session: ListenSession) -> String {
    String((session.exports.txt ?? flattenTranscript(session.segments)).prefix(240))
  }

  private func transcriptBaseFilename(for session: ListenSession) -> String {
    "listen-\(filenameDateFormatter.string(from: session.startedAt))"
  }

  private func encodedQualityFlags(_ flags: [QualityFlag]) throws -> String {
    let payload = try JSONEncoder().encode(flags)
    return String(data: payload, encoding: .utf8) ?? "[]"
  }

  private func storagePayload(for session: ListenSession) -> ListenSession {
    var payload = session
    payload.exports = .init()
    return payload
  }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum SessionStoreError: Error {
  case open(String)
  case prepare(String)
  case write(String)
}
