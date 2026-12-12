import Foundation

/// Minimal protobuf writer – enough for the Android TV Remote v2 protocol.
struct PB {
    var data = Data()

    mutating func varint(_ value: UInt64) {
        var v = value
        while v >= 0x80 {
            data.append(UInt8(v & 0x7F) | 0x80)
            v >>= 7
        }
        data.append(UInt8(v))
    }

    mutating func key(_ field: Int, _ wireType: Int) {
        varint(UInt64(field << 3 | wireType))
    }

    mutating func int(_ field: Int, _ value: Int) {
        key(field, 0)
        varint(UInt64(bitPattern: Int64(value)))
    }

    mutating func bool(_ field: Int, _ value: Bool) {
        int(field, value ? 1 : 0)
    }

    mutating func bytes(_ field: Int, _ d: Data) {
        key(field, 2)
        varint(UInt64(d.count))
        data.append(d)
    }

    mutating func string(_ field: Int, _ s: String) {
        bytes(field, Data(s.utf8))
    }

    mutating func msg(_ field: Int, _ build: (inout PB) -> Void) {
        var m = PB()
        build(&m)
        bytes(field, m.data)
    }

    static func make(_ build: (inout PB) -> Void) -> Data {
        var m = PB()
        build(&m)
        return m.data
    }
}

/// Minimal protobuf reader.
struct PBMessage {
    private(set) var varints: [Int: [UInt64]] = [:]
    private(set) var blobs: [Int: [Data]] = [:]

    init?(_ data: Data) {
        let b = [UInt8](data)
        var i = 0

        func readVarint() -> UInt64? {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while i < b.count {
                let byte = b[i]
                i += 1
                result |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return result }
                shift += 7
                if shift > 63 { return nil }
            }
            return nil
        }

        while i < b.count {
            guard let k = readVarint() else { return nil }
            let field = Int(k >> 3)
            let wt = Int(k & 7)
            switch wt {
            case 0:
                guard let v = readVarint() else { return nil }
                varints[field, default: []].append(v)
            case 1:
                guard i + 8 <= b.count else { return nil }
                i += 8
            case 2:
                guard let l = readVarint(), i + Int(l) <= b.count else { return nil }
                blobs[field, default: []].append(Data(b[i..<(i + Int(l))]))
                i += Int(l)
            case 5:
                guard i + 4 <= b.count else { return nil }
                i += 4
            default:
                return nil
            }
        }
    }

    func has(_ f: Int) -> Bool { varints[f] != nil || blobs[f] != nil }
    func int(_ f: Int) -> Int? { varints[f]?.first.map { Int(truncatingIfNeeded: $0) } }
    func msg(_ f: Int) -> PBMessage? { blobs[f]?.first.flatMap { PBMessage($0) } }
    func data(_ f: Int) -> Data? { blobs[f]?.first }
    func string(_ f: Int) -> String? { blobs[f]?.first.flatMap { String(data: $0, encoding: .utf8) } }
}
