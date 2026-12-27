import Foundation

func url(_ string: String) -> URL {
    return URL(string: string)!
}

func temporaryFile(_ name: String = "store.json") -> URL {
    return FileManager.default.temporaryDirectory
        .appendingPathComponent("foldcore-" + UUID().uuidString)
        .appendingPathComponent(name)
}

func write(_ text: String, to file: URL) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file)
}

func siblings(of file: URL) throws -> [String] {
    return try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)
}
