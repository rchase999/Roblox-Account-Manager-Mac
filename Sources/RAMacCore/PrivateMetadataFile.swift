import Darwin
import Foundation

/// Account metadata and explicit exports share the same private, atomic writer.
/// User-selected export folders may be shared. Never change their permissions.
public enum PrivateMetadataFile {
    public static func export(_ data: Data, to url: URL) throws {
        try write(data, to: url, export: true)
    }

    static func createDirectory(_ directory: URL, using manager: FileManager) throws {
        if !manager.fileExists(atPath: directory.path) {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
        }
    }

    static func read(_ url: URL) throws -> Data {
        let directory = try openDirectory(url, export: false)
        defer { close(directory) }
        let fd = openat(directory, url.lastPathComponent, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, isPrivateFile(info) else {
            throw MetadataImportTransaction.ImportError.unsafeStorage
        }
        return try handle.readToEnd() ?? Data()
    }

    static func write(_ data: Data, to url: URL, export: Bool = false) throws {
        let directory = try openDirectory(url, export: export)
        defer { close(directory) }
        let name = url.lastPathComponent
        var info = stat()
        if fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0 {
            guard isPrivateFile(info) else { throw MetadataImportTransaction.ImportError.unsafeStorage }
        } else if errno != ENOENT {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        // Foundation's itemReplacementDirectory is on the destination volume.
        // Publish with renameat(2) only after both file protection and permissions
        // are in place. A chmod after writing the final name would expose a window.
        let scratch = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                  appropriateFor: url, create: true)
        defer { _ = rmdir(scratch.path) }
        let stage = open(scratch.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard stage >= 0 else { throw MetadataImportTransaction.ImportError.unsafeStorage }
        defer { close(stage) }
        try restrictAccess(stage, mode: 0o700)
        let temporary = scratch.appendingPathComponent("metadata")
        defer { _ = unlinkat(stage, "metadata", 0) }
        try data.write(to: temporary, options: [.withoutOverwriting, .completeFileProtection])
        let fd = openat(stage, "metadata", O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { throw MetadataImportTransaction.ImportError.unsafeStorage }
        defer { close(fd) }
        try restrictAccess(fd, mode: 0o600)
        guard renameat(stage, "metadata", directory, name) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private static func openDirectory(_ url: URL, export: Bool) throws -> Int32 {
        guard url.isFileURL else { throw MetadataImportTransaction.ImportError.unsafeStorage }
        let fd = open(url.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        var info = stat()
        guard fstat(fd, &info) == 0, export || info.st_uid == geteuid() else {
            close(fd)
            throw MetadataImportTransaction.ImportError.unsafeStorage
        }
        return fd
    }

    private static func isPrivateFile(_ info: stat) -> Bool {
        info.st_uid == geteuid() && info.st_mode & S_IFMT == S_IFREG && info.st_nlink == 1
    }

    private static func restrictAccess(_ fd: Int32, mode: mode_t) throws {
        // Darwin acl_set_fd_np(3). Remove inherited ACL grants only on newly
        // created staging objects, even when an export folder shares its files.
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), let empty = acl_init(0) else {
            throw MetadataImportTransaction.ImportError.unsafeStorage
        }
        defer { acl_free(UnsafeMutableRawPointer(empty)) }
        guard acl_set_fd_np(fd, empty, ACL_TYPE_EXTENDED) == 0,
              fchmod(fd, mode) == 0, fstat(fd, &info) == 0, info.st_mode & 0o777 == mode else {
            throw MetadataImportTransaction.ImportError.unsafeStorage
        }
    }
}
