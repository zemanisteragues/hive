import Foundation

extension HivePlayer.Failure: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unknownArtboard:
            "No artboard matched. Omit the artboard argument and check the names in player.artboardNames."
        case .unknownAnimation:
            "No timeline matched on this artboard. Omit the animation argument and check player.animationNames."
        }
    }
}

extension HivePlayer {
    /// A machine input exposed by the selected artboard, in editor terminology.
    public struct Input: Hashable, Sendable {
        public enum Kind: String, Sendable {
            case trigger = "Trigger"
            case boolean = "Boolean"
            case number = "Number"
        }

        public let name: String
        public let type: Kind
        /// Value after reset. Triggers start clear and Booleans use 0 or 1.
        public let initialValue: Double

        fileprivate init(_ source: MachineInput) {
            name = source.name
            type =
                switch source.type {
                case .trigger: .trigger
                case .boolean: .boolean
                case .number: .number
                }
            initialValue = source.type == .trigger ? 0 : source.initial
        }
    }

    /// The currently selected artboard.
    public var artboardName: String { board.name }

    /// Timeline names on this artboard in document order, suitable for the animation parameter.
    public var animationNames: [String] { board.clips.map(\.name) }

    /// Input definitions, independent of the current playback state.
    public var inputDescriptors: [Input] { board.machine.inputs.map(Input.init) }

    /// Errors specific to loading a bundled resource. Selection errors still use `Failure`.
    public enum ResourceError: LocalizedError {
        case invalidName(String)
        case notFound(name: String, bundle: String)
        case invalidDocument(String)

        public var errorDescription: String? {
            switch self {
            case .invalidName(let name):
                "Use a bundle-relative Hive resource name such as “Pip” or “Characters/Pip.hivepack” instead of “\(name)”."
            case .notFound(let name, let bundle):
                "Could not find “\(name)” in “\(bundle)”. Check the .hivepack or .hive filename, target membership and resource bundle."
            case .invalidDocument(let name):
                "Could not read “\(name)” as a Hive project. Export a fresh .hivepack or use an editable .hive file."
            }
        }
    }

    /// Load a project from an app or Swift package resource bundle.
    ///
    /// A bare name such as “Pip” prefers Pip.hivepack and falls back to Pip.hive only
    /// when the pack is missing. Supply a filename to choose one format explicitly.
    /// Use “Characters/Pip” for a subfolder preserved by a SwiftPM copy rule.
    public convenience init(
        resource name: String, bundle: Bundle = .main, artboard: String? = nil, animation: String? = nil
    ) throws {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false)
        guard let file = parts.last, !name.contains("\0"),
            parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." })
        else { throw ResourceError.invalidName(name) }
        let folder = parts.count > 1 ? parts.dropLast().joined(separator: "/") : nil
        func find(_ suffix: String?) -> URL? {
            bundle.url(forResource: String(file), withExtension: suffix, subdirectory: folder)
        }
        let filename = file.lowercased()
        let explicit = filename.hasSuffix(".hive") || filename.hasSuffix(".hivepack")
        let url = explicit ? find(nil) : find("hivepack") ?? find("hive")
        guard let url else {
            throw ResourceError.notFound(name: name, bundle: bundle.bundleURL.lastPathComponent)
        }
        let metadata = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard metadata.isRegularFile == true else { throw ResourceError.invalidDocument(name) }
        if let size = metadata.fileSize, size > ProjectArchive.maximumFileSize {
            throw ProjectArchive.Failure.tooLarge
        }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        do {
            try self.init(data: data, artboard: artboard, animation: animation)
        } catch is DecodingError {
            throw ResourceError.invalidDocument(name)
        }
    }
}
