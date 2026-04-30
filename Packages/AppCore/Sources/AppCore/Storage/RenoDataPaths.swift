import Foundation

public enum RenoDataPaths {
    public static let rootFolderName = "RenoScannerProData"
    public static let leadsFileName = "leads.json"
    public static let roomPlanModelsFolderName = "RoomPlanModels"
    public static let photoScanImagesFolderName = "PhotoScanImages"

    public static func dataRootURL(fileManager: FileManager = .default) throws -> URL {
        let base = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let root = base.appendingPathComponent(rootFolderName, isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    public static func leadsFileURL(fileManager: FileManager = .default) throws -> URL {
        try dataRootURL(fileManager: fileManager).appendingPathComponent(leadsFileName, isDirectory: false)
    }

    public static func roomPlanModelsDirectoryURL(fileManager: FileManager = .default) throws -> URL {
        let directory = try dataRootURL(fileManager: fileManager)
            .appendingPathComponent(roomPlanModelsFolderName, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    public static func photoScanImagesDirectoryURL(fileManager: FileManager = .default) throws -> URL {
        let directory = try dataRootURL(fileManager: fileManager)
            .appendingPathComponent(photoScanImagesFolderName, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
