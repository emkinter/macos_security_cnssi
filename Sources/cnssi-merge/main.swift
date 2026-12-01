import Foundation
import CNSSICommands

do {
    try await LegacyCommandLine.merge(Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data("Error: \(error.localizedDescription)\n".utf8))
    exit(1)
}
