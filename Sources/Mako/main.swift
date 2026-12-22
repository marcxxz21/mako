import AppKit

let args = CommandLine.arguments
if args.count > 1, ["--check", "--eval", "--try", "--icon", "--eval-writing", "--summarize", "--login-status", "--eval-tone", "--eval-todos"].contains(args[1]) {
    switch args[1] {
    case "--check": exit(Checks.run() ? 0 : 1)
    case "--eval" where args.count > 2: exit(try await Checks.eval(args[2]) ? 0 : 1)
    case "--try" where args.count > 2: print(try await Assistant.handle(args[2], copied: { Source(text: "Stand-in text. Tests never read the real clipboard.", name: nil) }))
    case "--eval-writing" where args.count > 2: exit(try await Checks.evalWriting(args[2]) ? 0 : 1)
    case "--summarize" where args.count > 2: print(try await Writer.summarize(try Copied.text(of: URL(fileURLWithPath: args[2]))))
    case "--eval-tone" where args.count > 2: exit(try await Checks.evalPairs(args[2], tone: true) ? 0 : 1)
    case "--eval-todos" where args.count > 2: exit(try await Checks.evalPairs(args[2], tone: false) ? 0 : 1)
    case "--login-status": print("starts at login:", Login.on, "status:", Login.status)
    case "--icon" where args.count > 2: try AppIcon.write(to: args[2])   // used by build.sh
    default: print("Missing argument"); exit(2)
    }
} else {
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.setActivationPolicy(.accessory)
    if args.count > 2, args[1] == "--ui-check" { UICheck.start(delegate, savingTo: args[2]) }
    NSApplication.shared.run()
}
