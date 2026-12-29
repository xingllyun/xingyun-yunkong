import Foundation

enum InjectionError: LocalizedError {
    case notMachO
    case unsupportedArchitecture
    case encrypted
    case alreadyInjected
    case missingExecutable
    case missingDylib
    case invalidIPA(String)
    case zipError(String)
    case ioError(String)

    var errorDescription: String? {
        switch self {
        case .notMachO:
            return "不是有效的 Mach-O 可执行文件"
        case .unsupportedArchitecture:
            return "仅支持 arm64 架构的 IPA"
        case .encrypted:
            return "该 IPA 已加密（cryptid = 1），请先脱壳后再注入"
        case .alreadyInjected:
            return "该 IPA 已注入 CloudInject.dylib，无需重复注入"
        case .missingExecutable:
            return "IPA 中未找到主程序可执行文件"
        case .missingDylib:
            return "未找到内置的 CloudInject.dylib 资源，请先构建注入模块"
        case .invalidIPA(let reason):
            return "IPA 无效：\(reason)"
        case .zipError(let reason):
            return "ZIP 处理失败：\(reason)"
        case .ioError(let reason):
            return "文件读写失败：\(reason)"
        }
    }
}

struct MachOInfo {
    let isArm64: Bool
    let isEncrypted: Bool
    let hasInjectedDylib: Bool
    let architectures: [String]
}

/// Mach-O 解析与强加载注入（LC_LOAD_DYLIB）
///
/// 注入流程：
/// 1. 仅处理 arm64；FAT 包取出 arm64 切片；
/// 2. 检测 LC_ENCRYPTION_INFO_64（cryptid == 1 时拒绝）；
/// 3. 检查是否已存在同路径的 LC_LOAD_DYLIB；
/// 4. 在 load commands 末尾写入 LC_LOAD_DYLIB；空隙不足时插入对齐后的字节并修正所有文件偏移；
/// 5. 更新 ncmds / sizeofcmds。
enum MachOInjector {
    static let installName = "@executable_path/Frameworks/CloudInject.dylib"

    private static let mhMagic64: UInt32 = 0xFEEDFACF
    private static let fatMagic: UInt32 = 0xCAFEBABE
    private static let fatMagic64: UInt32 = 0xCAFEBABF
    private static let cpuTypeArm64: UInt32 = 0x0100000C
    private static let lcLoadDylib: UInt32 = 0xC
    private static let dylibCommands: Set<UInt32> = [0xC, 0x80000018, 0x8000001F, 0x20, 0x80000023]

    // MARK: - 字节读写（小端）

    private static func readU32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        let base = data.startIndex + offset
        return UInt32(data[base])
            | (UInt32(data[base + 1]) << 8)
            | (UInt32(data[base + 2]) << 16)
            | (UInt32(data[base + 3]) << 24)
    }

    private static func readU32BE(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        let base = data.startIndex + offset
        return (UInt32(data[base]) << 24)
            | (UInt32(data[base + 1]) << 16)
            | (UInt32(data[base + 2]) << 8)
            | UInt32(data[base + 3])
    }

    private static func readU64(_ data: Data, _ offset: Int) -> UInt64 {
        UInt64(readU32(data, offset)) | (UInt64(readU32(data, offset + 4)) << 32)
    }

    private static func writeU32(_ data: inout Data, _ offset: Int, _ value: UInt32) {
        guard offset >= 0, offset + 4 <= data.count else { return }
        let base = data.startIndex + offset
        data[base] = UInt8(value & 0xFF)
        data[base + 1] = UInt8((value >> 8) & 0xFF)
        data[base + 2] = UInt8((value >> 16) & 0xFF)
        data[base + 3] = UInt8((value >> 24) & 0xFF)
    }

    private static func writeU64(_ data: inout Data, _ offset: Int, _ value: UInt64) {
        writeU32(&data, offset, UInt32(value & 0xFFFF_FFFF))
        writeU32(&data, offset + 4, UInt32(value >> 32))
    }

    private static func align8(_ value: Int) -> Int {
        (value + 7) & ~7
    }

    // MARK: - 切片

    /// 返回 thin arm64 可执行文件数据
    static func extractArm64Slice(from data: Data) throws -> Data {
        guard data.count >= 8 else { throw InjectionError.notMachO }
        let magicBE = readU32BE(data, 0)
        if magicBE == fatMagic || magicBE == fatMagic64 {
            let isFat64 = magicBE == fatMagic64
            let count = Int(readU32BE(data, 4))
            let entrySize = isFat64 ? 32 : 20
            for index in 0..<count {
                let entry = 8 + index * entrySize
                guard entry + entrySize <= data.count else { break }
                let cpuType = readU32BE(data, entry)
                guard cpuType == cpuTypeArm64 else { continue }
                let offset: UInt64
                let size: UInt64
                if isFat64 {
                    offset = (UInt64(readU32BE(data, entry + 8)) << 32) | UInt64(readU32BE(data, entry + 12))
                    size = (UInt64(readU32BE(data, entry + 16)) << 32) | UInt64(readU32BE(data, entry + 20))
                } else {
                    offset = UInt64(readU32BE(data, entry + 8))
                    size = UInt64(readU32BE(data, entry + 12))
                }
                guard offset + size <= UInt64(data.count) else {
                    throw InjectionError.invalidIPA("FAT 切片越界")
                }
                let start = data.startIndex + Int(offset)
                return Data(data[start..<(start + Int(size))])
            }
            throw InjectionError.unsupportedArchitecture
        }
        let magicLE = readU32(data, 0)
        if magicLE == mhMagic64 {
            return Data(data)
        }
        if magicLE == 0xFEEDFACE {
            throw InjectionError.unsupportedArchitecture
        }
        throw InjectionError.notMachO
    }

    // MARK: - 检查

    static func inspect(executable raw: Data, dylibPath: String = installName) throws -> MachOInfo {
        let data = try extractArm64Slice(from: raw)
        guard data.count >= 32, readU32(data, 0) == mhMagic64 else {
            throw InjectionError.notMachO
        }
        let ncmds = Int(readU32(data, 16))
        let sizeofcmds = Int(readU32(data, 20))
        let commandsEnd = 32 + sizeofcmds
        guard commandsEnd <= data.count else { throw InjectionError.notMachO }

        var encrypted = false
        var hasDylib = false
        var cursor = 32
        for _ in 0..<ncmds {
            guard cursor + 8 <= commandsEnd else { break }
            let cmd = readU32(data, cursor)
            let cmdsize = Int(readU32(data, cursor + 4))
            guard cmdsize >= 8, cursor + cmdsize <= commandsEnd else { break }
            if cmd == 0x2C && readU32(data, cursor + 16) != 0 {
                encrypted = true
            }
            if dylibCommands.contains(cmd) {
                let nameOffset = Int(readU32(data, cursor + 8))
                if nameOffset >= 8, nameOffset < cmdsize {
                    let start = data.startIndex + cursor + nameOffset
                    let end = data.startIndex + cursor + cmdsize
                    let name = String(decoding: data[start..<end], as: UTF8.self)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                    if name == dylibPath {
                        hasDylib = true
                    }
                }
            }
            cursor += cmdsize
        }
        return MachOInfo(isArm64: true, isEncrypted: encrypted, hasInjectedDylib: hasDylib, architectures: ["arm64"])
    }

    /// 是否包含 LC_CODE_SIGNATURE
    static func hasCodeSignature(_ raw: Data) -> Bool {
        guard let data = try? extractArm64Slice(from: raw), data.count >= 32, readU32(data, 0) == mhMagic64 else { return false }
        let ncmds = Int(readU32(data, 16))
        let sizeofcmds = Int(readU32(data, 20))
        var cursor = 32
        let limit = 32 + sizeofcmds
        guard limit <= data.count else { return false }
        for _ in 0..<ncmds {
            guard cursor + 8 <= limit else { break }
            let cmd = readU32(data, cursor)
            let cmdsize = Int(readU32(data, cursor + 4))
            guard cmdsize >= 8 else { break }
            if cmd == 0x1D { return true }
            cursor += cmdsize
        }
        return false
    }

    // MARK: - 注入

    static func inject(executable raw: Data, dylibPath: String = installName) throws -> Data {
        var data = try extractArm64Slice(from: raw)
        guard data.count >= 32, readU32(data, 0) == mhMagic64 else {
            throw InjectionError.notMachO
        }
        let ncmds = Int(readU32(data, 16))
        let sizeofcmds = Int(readU32(data, 20))
        let commandsStart = 32
        let commandsEnd = commandsStart + sizeofcmds
        guard commandsEnd <= data.count else { throw InjectionError.notMachO }

        var firstSectionOffset = data.count
        var cursor = commandsStart
        for _ in 0..<ncmds {
            guard cursor + 8 <= commandsEnd else { throw InjectionError.notMachO }
            let cmd = readU32(data, cursor)
            let cmdsize = Int(readU32(data, cursor + 4))
            guard cmdsize >= 8, cursor + cmdsize <= commandsEnd else { throw InjectionError.notMachO }
            if cmd == 0x2C && readU32(data, cursor + 16) != 0 {
                throw InjectionError.encrypted
            }
            if dylibCommands.contains(cmd) {
                let nameOffset = Int(readU32(data, cursor + 8))
                if nameOffset >= 8, nameOffset < cmdsize {
                    let start = data.startIndex + cursor + nameOffset
                    let end = data.startIndex + cursor + cmdsize
                    let name = String(decoding: data[start..<end], as: UTF8.self)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                    if name == dylibPath {
                        throw InjectionError.alreadyInjected
                    }
                }
            }
            if cmd == 0x19 { // LC_SEGMENT_64
                let nsects = Int(readU32(data, cursor + 64))
                for sectionIndex in 0..<nsects {
                    let section = cursor + 72 + sectionIndex * 80
                    guard section + 80 <= cursor + cmdsize else { break }
                    let fileOffset = Int(readU32(data, section + 48))
                    if fileOffset > 0 && fileOffset < firstSectionOffset {
                        firstSectionOffset = fileOffset
                    }
                }
            }
            cursor += cmdsize
        }

        let pathBytes = Array(dylibPath.utf8) + [0]
        let commandSize = align8(24 + pathBytes.count)
        let available = max(0, firstSectionOffset - commandsEnd)

        if available < commandSize {
            // load commands 后空隙不足：插入对齐字节，并修正所有指向插入点之后的文件偏移
            let delta = align8(commandSize - available)
            let insertAt = commandsEnd
            data.insert(contentsOf: [UInt8](repeating: 0, count: delta), at: data.startIndex + insertAt)
            fixOffsets(&data, ncmds: ncmds, sizeofcmds: sizeofcmds, insertAt: insertAt, delta: delta)
        }

        var command = Data(count: commandSize)
        writeU32(&command, 0, lcLoadDylib)
        writeU32(&command, 4, UInt32(commandSize))
        writeU32(&command, 8, 24)           // dylib.name.offset
        writeU32(&command, 12, 2)           // timestamp
        writeU32(&command, 16, 0x10000)     // current_version 1.0.0
        writeU32(&command, 20, 0x10000)     // compatibility_version 1.0.0
        for (index, byte) in pathBytes.enumerated() {
            command[24 + index] = byte
        }
        let writeStart = data.startIndex + commandsEnd
        data.replaceSubrange(writeStart..<(writeStart + commandSize), with: command)

        writeU32(&data, 16, UInt32(ncmds + 1))
        writeU32(&data, 20, UInt32(sizeofcmds + commandSize))
        return data
    }

    // MARK: - 偏移修正

    private static func fixU32(_ data: inout Data, _ offset: Int, insertAt: Int, delta: Int) {
        let value = readU32(data, offset)
        if value > 0 && UInt64(value) >= UInt64(insertAt) {
            writeU32(&data, offset, value + UInt32(delta))
        }
    }

    private static func fixU64(_ data: inout Data, _ offset: Int, insertAt: Int, delta: Int) {
        let value = readU64(data, offset)
        if value >= UInt64(insertAt) {
            writeU64(&data, offset, value + UInt64(delta))
        }
    }

    private static func fixOffsets(_ data: inout Data, ncmds: Int, sizeofcmds: Int, insertAt: Int, delta: Int) {
        var cursor = 32
        let limit = 32 + sizeofcmds
        for _ in 0..<ncmds {
            guard cursor + 8 <= limit else { break }
            let cmd = readU32(data, cursor)
            let cmdsize = Int(readU32(data, cursor + 4))
            guard cmdsize >= 8, cursor + cmdsize <= limit else { break }
            switch cmd {
            case 0x19: // LC_SEGMENT_64
                fixU64(&data, cursor + 40, insertAt: insertAt, delta: delta) // fileoff
                let nsects = Int(readU32(data, cursor + 64))
                for sectionIndex in 0..<nsects {
                    let section = cursor + 72 + sectionIndex * 80
                    guard section + 80 <= cursor + cmdsize else { break }
                    fixU32(&data, section + 48, insertAt: insertAt, delta: delta) // offset
                    fixU32(&data, section + 56, insertAt: insertAt, delta: delta) // reloff
                }
            case 0x2: // LC_SYMTAB
                fixU32(&data, cursor + 8, insertAt: insertAt, delta: delta)
                fixU32(&data, cursor + 12, insertAt: insertAt, delta: delta)
            case 0xB: // LC_DYSYMTAB
                for field in [32, 40, 48, 56, 64, 72] {
                    fixU32(&data, cursor + field, insertAt: insertAt, delta: delta)
                }
            case 0x22, 0x80000022: // LC_DYLD_INFO / LC_DYLD_INFO_ONLY
                for field in [8, 16, 24, 32, 40] {
                    fixU32(&data, cursor + field, insertAt: insertAt, delta: delta)
                }
            case 0x1D, 0x26, 0x29, 0x2B, 0x2E, 0x80000033, 0x80000034:
                // LC_CODE_SIGNATURE / LC_FUNCTION_STARTS / LC_DATA_IN_CODE /
                // LC_DYLIB_CODE_SIGN_DRS / LC_LINKER_OPTIMIZATION_HINT /
                // LC_DYLD_EXPORTS_TRIE / LC_DYLD_CHAINED_FIXUPS
                fixU32(&data, cursor + 8, insertAt: insertAt, delta: delta)
            case 0x16: // LC_TWOLEVEL_HINTS
                fixU32(&data, cursor + 8, insertAt: insertAt, delta: delta)
            case 0x21: // LC_ENCRYPTION_INFO
                fixU32(&data, cursor + 8, insertAt: insertAt, delta: delta)
            case 0x80000028: // LC_MAIN
                fixU64(&data, cursor + 8, insertAt: insertAt, delta: delta)
            case 0x31: // LC_NOTE
                fixU64(&data, cursor + 24, insertAt: insertAt, delta: delta)
            case 0x80000035: // LC_FILESET_ENTRY
                fixU64(&data, cursor + 16, insertAt: insertAt, delta: delta)
            default:
                break
            }
            cursor += cmdsize
        }
    }
}
