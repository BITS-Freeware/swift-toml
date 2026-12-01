import Foundation
import TOML

// toml-test encoder harness: reads tagged JSON on stdin; on success prints
// TOML on stdout and exits 0; on failure prints the error on stderr and
// exits 1.

let data = FileHandle.standardInput.readDataToEndOfFile()

do {
    let value = try TOML.value(fromTaggedJSON: data)
    let toml = try TOML.encode(value)
    FileHandle.standardOutput.write(toml)
    exit(0)
} catch {
    if let error = error as? TOMLError {
        FileHandle.standardError.write(Data(error.message.utf8))
    } else {
        FileHandle.standardError.write(Data("\(error)\n".utf8))
    }
    exit(1)
}
