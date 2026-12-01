import ArgumentParser
import ComplianceKitCore

/// `cnssi` — CNSSI-1253 baselines for mSCP, powered by ComplianceKit.
public struct CNSSICommand: AsyncParsableCommand {
    public static let configuration = CommandConfiguration(
        commandName: "cnssi",
        abstract: "Plan, install and contribute CNSSI-1253 baselines for the macOS Security Compliance Project.",
        discussion: """
        Every command previews by default. Add --write, --apply or --output to change files.
        The upstream mSCP checkout is changed only by `contribute … --apply` and `install --apply`.
        """,
        subcommands: [PlanCommand.self, InstallCommand.self, GuidanceCommand.self, ContributeCommand.self,
                      HistoryCommand.self, MigrateCommand.self, DataCommand.self])

    public init() {}
}

extension CNSSICommand {
    /// Runs the command tree with the async entry point (the synchronous `main()` cannot run async subcommands).
    public static func start() async {
        await launch(Self.self)
    }

    private static func launch<Command: AsyncParsableCommand>(_ command: Command.Type) async {
        await command.main()
    }
}
