import Foundation

final class CheckFailure: Error, CustomStringConvertible {
    let message: String
    init(_ message: String) { self.message = message }
    var description: String { message }
}

final class TestReporter {
    private(set) var passed = 0
    private(set) var failed = 0
    private(set) var checks = 0
    private var failures: [(String, String)] = []

    func run(_ name: String, _ body: () throws -> Void) {
        print("RUN  \(name)")
        do {
            try body()
            passed += 1
            print("PASS \(name)")
        } catch let failure as CheckFailure {
            failed += 1
            failures.append((name, failure.message))
            print("FAIL \(name): \(failure.message)")
        } catch {
            failed += 1
            failures.append((name, "\(error)"))
            print("FAIL \(name): \(error)")
        }
    }

    func check(_ condition: Bool, _ message: @autoclosure () -> String) throws {
        checks += 1
        if !condition { throw CheckFailure(message()) }
    }

    /// Records one independently named behavior case and keeps going, so a
    /// ported regression sequence reports every result in a single run.
    func verify(_ name: String, _ condition: Bool, _ got: @autoclosure () -> String) {
        checks += 1
        if condition {
            passed += 1
            print("PASS \(name)")
        } else {
            failed += 1
            let value = got()
            failures.append((name, value))
            print("FAIL \(name) got \(value)")
        }
    }

    func equal<T: Equatable>(_ lhs: T, _ rhs: T, _ message: @autoclosure () -> String) throws {
        checks += 1
        if lhs != rhs { throw CheckFailure("\(message()) — expected \(rhs), got \(lhs)") }
    }

    func close(
        _ lhs: Double,
        _ rhs: Double,
        accuracy: Double,
        _ message: @autoclosure () -> String
    ) throws {
        checks += 1
        if abs(lhs - rhs) > accuracy {
            throw CheckFailure("\(message()) — expected \(rhs) ± \(accuracy), got \(lhs)")
        }
    }

    func greater(_ lhs: Double, _ rhs: Double, _ message: @autoclosure () -> String) throws {
        checks += 1
        if !(lhs > rhs) { throw CheckFailure("\(message()) — expected \(lhs) > \(rhs)") }
    }

    func finish() -> Int32 {
        print("")
        print("\(passed) passed, \(failed) failed, \(checks) assertions")
        if failed > 0 {
            for (name, message) in failures {
                print("  FAILED \(name): \(message)")
            }
            return 1
        }
        return 0
    }
}
