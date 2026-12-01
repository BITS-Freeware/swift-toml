import Foundation
import TOML

// toml-test decoder harness: reads TOML on stdin; on success prints the
// tagged JSON encoding on stdout and exits 0; on failure prints the error
// on stderr and exits 1.

let data = FileHandle.standardInput.readDataToEndOfFile()

do {
    let value = try TOML.parse(data)
    let json = try TOML.taggedJSON(value)
    FileHandle.standardOutput.write(json.data(using: .utf8) ?? Data())
    exit(0)
} catch {
    if let error = error as? TOMLError {
        var message = error.message
        if let line = error.line, let column = error.column {
            message += " (line \(line), column \(column))"
        }
        FileHandle.standardError.write(Data(message.utf8))
    } else {
        FileHandle.standardError.write(Data("\(error)\n".utf8))
    }
    exit(1)
}
