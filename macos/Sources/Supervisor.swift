import Darwin
import Foundation

/// Starts and stops the three things the app needs beside itself: PostgreSQL,
/// tradoor-server and tradoor-recorder. Everything is kept in
/// ~/Library/Application Support/tradoor, so a new build of the app keeps the
/// database, the data folder and the sessions.
final class Supervisor {
    enum Failure: LocalizedError {
        case message(String)

        var errorDescription: String? {
            if case let .message(text) = self { return text }
            return nil
        }
    }

    private let support: URL
    private let resources: URL
    private let dataDir: URL
    private let pgDir: URL
    private let logURL: URL
    private let webDir: URL
    private let serverExe: URL
    private let recorderExe: URL

    private var pgBin: URL!
    private var server: Process?
    private var recorder: Process?
    private var pg: Process?
    private var logHandle: FileHandle?
    private var pgPort = 5438
    private var serverPort = 8080

    private(set) var baseURL: URL?

    init() throws {
        guard let res = Bundle.main.resourceURL else {
            throw Failure.message("The app bundle is incomplete: no Resources folder.")
        }
        let fm = FileManager.default
        resources = res
        // MODIFIED by Clover Terminal: CLOVER_DATA_DIR points a test run at a throwaway data folder.
        if let override = ProcessInfo.processInfo.environment["CLOVER_DATA_DIR"], !override.isEmpty {
            support = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("tradoor", isDirectory: true)
        }
        dataDir = support.appendingPathComponent("data", isDirectory: true)
        pgDir = support.appendingPathComponent("postgres", isDirectory: true)
        logURL = support.appendingPathComponent("tradoor.log")
        webDir = res.appendingPathComponent("web", isDirectory: true)
        serverExe = res.appendingPathComponent("bin/tradoor-server")
        recorderExe = res.appendingPathComponent("bin/tradoor-recorder")
    }

    var logPath: String { logURL.path }

    // MARK: - Lifecycle

    /// Runs on a background queue; calls back on the main queue.
    func start(status: @escaping (String) -> Void, ready: @escaping (URL) -> Void, failed: @escaping (Error) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try self.prepare()
                status("Starting the database…")
                try self.startDatabase(status: status)
                status("Starting Clover Terminal…")
                try self.startServer()
                try self.waitForHealth()
                self.startRecorder()
                let url = URL(string: "http://127.0.0.1:\(self.serverPort)/")!
                self.baseURL = url
                DispatchQueue.main.async { ready(url) }
            } catch {
                self.log("startup failed: \(error.localizedDescription)")
                DispatchQueue.main.async { failed(error) }
            }
        }
    }

    func stop() {
        stopChild(&recorder)
        stopChild(&server)
        if let pgBin, FileManager.default.fileExists(atPath: pgDir.appendingPathComponent("PG_VERSION").path) {
            let pgctl = pgBin.appendingPathComponent("pg_ctl")
            let (code, out) = exec(pgctl, ["-D", pgDir.path, "stop", "-m", "fast", "-w"], quiet: true)
            log("pg_ctl stop: \(code) \(out.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        if let pg, pg.isRunning { pg.terminate() }
        try? logHandle?.close()
        logHandle = nil
    }

    private func stopChild(_ process: inout Process?) {
        guard let p = process, p.isRunning else { process = nil; return }
        p.terminate()
        for _ in 0..<50 where p.isRunning {
            Thread.sleep(forTimeInterval: 0.1)
        }
        if p.isRunning { kill(p.processIdentifier, SIGKILL) }
        process = nil
    }

    // MARK: - Steps

    private func prepare() throws {
        let fm = FileManager.default
        for dir in [support, dataDir, support.appendingPathComponent("logs", isDirectory: true)] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        if !fm.fileExists(atPath: logURL.path) {
            fm.createFile(atPath: logURL.path, contents: nil)
        }
        logHandle = try? FileHandle(forWritingTo: logURL)
        logHandle?.seekToEndOfFile()

        guard fm.fileExists(atPath: serverExe.path) else {
            throw Failure.message("The server is missing from the app. Build the app again with macos/build.sh.")
        }
        guard let pgBinURL = Supervisor.postgresBin(resources: resources) else {
            throw Failure.message(
                "PostgreSQL is missing from the app bundle.\n\nBuild the app again with:\n\n    ./macos/build.sh\n\n"
                    + "Or set TRADOOR_PG_BIN to a folder that holds postgres, initdb, psql and pg_ctl."
            )
        }
        pgBin = pgBinURL
        serverPort = Supervisor.freePort(preferring: 8080) ?? 8080
        pgPort = Supervisor.freePort(preferring: 5438) ?? Supervisor.freePort(preferring: 5433) ?? 5432
        // MODIFIED by Clover Terminal: never let the database take the server's port
        // when both preferred ports are busy (for example a second test instance).
        if pgPort == serverPort {
            pgPort = Supervisor.freePort(preferring: serverPort + 1) ?? (serverPort + 1)
        }
        log("server port \(serverPort), database port \(pgPort), \(webDir.path)")
    }

    private func startDatabase(status: (String) -> Void) throws {
        let fm = FileManager.default
        let initdb = pgBin.appendingPathComponent("initdb")
        let marker = pgDir.appendingPathComponent("PG_VERSION")
        if !fm.fileExists(atPath: marker.path) {
            status("Preparing the database for the first time…")
            if fm.fileExists(atPath: pgDir.path) {
                try? fm.removeItem(at: pgDir)
            }
            try fm.createDirectory(at: pgDir, withIntermediateDirectories: true)
            let (code, out) = exec(initdb, ["-D", pgDir.path, "-U", "tradoor", "-A", "trust", "-E", "UTF8", "--locale=C"], env: localeEnv())
            guard code == 0 else {
                throw Failure.message("initdb failed (\(code)).\n\n\(out.suffix(800))")
            }
        }

        // A force-quit leaves Postgres running; stop that one first or the port is taken.
        let pgctl = pgBin.appendingPathComponent("pg_ctl")
        let (running, _) = exec(pgctl, ["-D", pgDir.path, "status"], quiet: true)
        if running == 0 {
            exec(pgctl, ["-D", pgDir.path, "stop", "-m", "fast", "-w"], quiet: true)
            log("stopped a database left running by an earlier session")
        }

        let p = Process()
        p.executableURL = pgBin.appendingPathComponent("postgres")
        p.arguments = [
            "-D", pgDir.path,
            "-p", String(pgPort),
            "-k", support.path,
            "-c", "listen_addresses=127.0.0.1",
            "-c", "unix_socket_directories=\(support.path)",
            "-c", "logging_collector=off",
        ]
        p.environment = localeEnv()
        p.standardOutput = logHandle
        p.standardError = logHandle
        try p.run()
        pg = p

        let psql = pgBin.appendingPathComponent("psql")
        var up = false
        for _ in 0..<120 {
            let (code, _) = exec(psql, ["-h", "127.0.0.1", "-p", String(pgPort), "-U", "tradoor", "-d", "postgres", "-tAc", "select 1"], quiet: true)
            if code == 0 { up = true; break }
            if !p.isRunning { break }
            Thread.sleep(forTimeInterval: 0.5)
        }
        guard up else {
            throw Failure.message("PostgreSQL did not start. See \(logURL.path).")
        }

        let (check, out) = exec(psql, ["-h", "127.0.0.1", "-p", String(pgPort), "-U", "tradoor", "-d", "postgres", "-tAc", "select 1 from pg_database where datname = 'tradoor'"], quiet: true)
        if check != 0 || out.trimmingCharacters(in: .whitespacesAndNewlines) != "1" {
            let createdb = pgBin.appendingPathComponent("createdb")
            let (code, created) = exec(createdb, ["-h", "127.0.0.1", "-p", String(pgPort), "-U", "tradoor", "tradoor"])
            guard code == 0 else {
                throw Failure.message("Could not create the database.\n\n\(created.suffix(800))")
            }
        }
    }

    private func startServer() throws {
        var env = ProcessInfo.processInfo.environment
        env["DATABASE_URL"] = "postgres://tradoor@127.0.0.1:\(pgPort)/tradoor"
        env["TRADOOR_DATA_DIR"] = dataDir.path
        env["TRADOOR_WEB_DIR"] = webDir.path
        env["TRADOOR_BIND"] = "127.0.0.1:\(serverPort)"
        env["TRADOOR_LOCAL_MODE"] = "true"
        env["TRADOOR_CATALOG_URL"] = "http://127.0.0.1:\(serverPort)/api/catalog"
        // MODIFIED by Clover Terminal (feature 3): user-entered server secrets
        // come from the Keychain, passed only as environment variables at
        // launch. They are not written to disk, the log or the database.
        // A secret already in the launching environment (developer use) still
        // wins, so a shell can override without touching the Keychain.
        let migrated = KeychainStore.migrateFromEnvironmentIfNeeded()
        if !migrated.isEmpty {
            log("moved into the Keychain from the launching environment: \(migrated.joined(separator: ", "))")
        }
        for (name, value) in KeychainStore.serverEnvironment() where env[name]?.isEmpty ?? true {
            env[name] = value
        }
        // The app is one machine: no bot, no password unless the user set one
        // in the Keychain, the browser here is its owner.
        if env["TRADOOR_LOCAL_PASSWORD"] == nil {
            env["TRADOOR_LOCAL_PASSWORD"] = ""
        }
        env["RUST_BACKTRACE"] = "1"

        let p = Process()
        p.executableURL = serverExe
        p.arguments = []
        p.environment = env
        p.currentDirectoryURL = dataDir
        p.standardOutput = logHandle
        p.standardError = logHandle
        try p.run()
        server = p
    }

    private func waitForHealth() throws {
        let health = URL(string: "http://127.0.0.1:\(serverPort)/api/health")!
        for _ in 0..<300 {
            if let (code, body) = Supervisor.get(health), code == 200, String(decoding: body, as: UTF8.self).contains("\"ok\":true") {
                log("health: ok")
                return
            }
            if let server, !server.isRunning {
                throw Failure.message("The server stopped while starting.\n\n\(tail())")
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        throw Failure.message("The server did not answer on port \(serverPort).\n\n\(tail())")
    }

    private func startRecorder() {
        guard FileManager.default.fileExists(atPath: recorderExe.path) else { return }
        var env = ProcessInfo.processInfo.environment
        env["DATABASE_URL"] = "postgres://tradoor@127.0.0.1:\(pgPort)/tradoor"
        env["TRADOOR_DATA_DIR"] = dataDir.path
        env["TRADOOR_CATALOG_URL"] = "http://127.0.0.1:\(serverPort)/api/catalog"
        let p = Process()
        p.executableURL = recorderExe
        p.environment = env
        p.currentDirectoryURL = dataDir
        p.standardOutput = logHandle
        p.standardError = logHandle
        do {
            try p.run()
            recorder = p
        } catch {
            log("recorder did not start: \(error.localizedDescription)")
        }
    }

    // MARK: - Helpers

    private func log(_ text: String) {
        guard let handle = logHandle else { return }
        let stamp = ISO8601DateFormatter().string(from: Date())
        if let data = "[\(stamp)] \(text)\n".data(using: .utf8) {
            handle.write(data)
        }
    }

    /// PostgreSQL refuses to start when the locale it inherits is not one it
    /// knows ("postmaster became multithreaded during startup"): the cluster is
    /// made and run under the C locale, whatever the desktop's language.
    private func localeEnv() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "C"
        env["LANG"] = "C"
        env["LC_CTYPE"] = "C"
        return env
    }

    /// The last lines of the log, for an error the reader can act on.
    func tail(_ lines: Int = 25) -> String {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return "" }
        return text.split(separator: "\n").suffix(lines).joined(separator: "\n")
    }

    @discardableResult
    private func exec(_ exe: URL, _ args: [String], env: [String: String]? = nil, quiet: Bool = false) -> (Int32, String) {
        let p = Process()
        p.executableURL = exe
        p.arguments = args
        if let env { p.environment = env }
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do {
            try p.run()
        } catch {
            return (-1, "\(error)")
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let out = String(decoding: data, as: UTF8.self)
        if !quiet, !out.isEmpty {
            log("\(exe.lastPathComponent) \(args.joined(separator: " ")): \(out.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return (p.terminationStatus, out)
    }

    /// The folder with postgres, initdb and pg_ctl. The app carries its own copy
    /// in Resources/pgsql; TRADOOR_PG_BIN and a system install are fallbacks for
    /// development.
    static func postgresBin(resources: URL) -> URL? {
        let fm = FileManager.default
        func usable(_ dir: URL) -> Bool {
            fm.isExecutableFile(atPath: dir.appendingPathComponent("postgres").path)
                && fm.isExecutableFile(atPath: dir.appendingPathComponent("initdb").path)
                && fm.isExecutableFile(atPath: dir.appendingPathComponent("pg_ctl").path)
        }
        let bundled = resources.appendingPathComponent("pgsql/bin", isDirectory: true)
        if usable(bundled) { return bundled }
        if let bin = ProcessInfo.processInfo.environment["TRADOOR_PG_BIN"], !bin.isEmpty {
            let dir = URL(fileURLWithPath: bin)
            if usable(dir) { return dir }
        }
        if let postgres = find("postgres") {
            let dir = postgres.deletingLastPathComponent()
            if usable(dir) { return dir }
        }
        return nil
    }

    /// postgres, initdb, psql… from Homebrew, Postgres.app, MacPorts or a PATH the user set.
    static func find(_ name: String) -> URL? {
        let fm = FileManager.default
        var dirs: [String] = []
        if let bin = ProcessInfo.processInfo.environment["TRADOOR_PG_BIN"], !bin.isEmpty {
            dirs.append(bin)
        }
        dirs += [
            "/opt/homebrew/opt/postgresql@18/bin",
            "/opt/homebrew/opt/postgresql@17/bin",
            "/opt/homebrew/opt/postgresql@16/bin",
            "/opt/homebrew/bin",
            "/usr/local/opt/postgresql@18/bin",
            "/usr/local/bin",
            "/Applications/Postgres.app/Contents/Versions/latest/bin",
            "/usr/local/pgsql/bin",
            "/opt/local/bin",
            "/usr/bin",
        ]
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            dirs += path.split(separator: ":").map(String.init)
        }
        for dir in dirs {
            let candidate = dir + "/" + name
            if fm.isExecutableFile(atPath: candidate) {
                return URL(fileURLWithPath: candidate)
            }
        }
        return nil
    }

    /// A port nothing listens on, starting from the one tradoor uses by default.
    static func freePort(preferring preferred: Int) -> Int? {
        if isFree(preferred) { return preferred }
        for port in 8000..<8210 where isFree(port) { return port }
        return nil
    }

    private static func isFree(_ port: Int) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        if fd < 0 { return false }
        defer { close(fd) }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(port).bigEndian)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        return bound == 0
    }

    /// A plain GET, waited for: used before the window loads anything.
    static func get(_ url: URL) -> (Int, Data)? {
        var result: (Int, Data)?
        let semaphore = DispatchSemaphore(value: 0)
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            if let http = response as? HTTPURLResponse {
                result = (http.statusCode, data ?? Data())
            }
            semaphore.signal()
        }
        task.resume()
        _ = semaphore.wait(timeout: .now() + 6)
        return result
    }
}
