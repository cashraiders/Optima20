import Foundation

enum KeelPhraseJoin {
    static func keelReveal(head: [UInt8], tail: [UInt8], bits: [UInt8], salt: UInt8) -> String {
        let mixed = head + tail
        var bytes: [UInt8] = []
        bytes.reserveCapacity(mixed.count)
        for (index, raw) in mixed.enumerated() {
            var value = raw
            if KeelBitLoom.keelBitFlag(bits, at: index) {
                value = KeelBitLoom.keelSwapNibbles(value)
            }
            let mask = UInt8(((Int(salt) + index * 17) ^ 0xA5) & 0xFF)
            bytes.append(value ^ mask)
        }
        return String(bytes: bytes, encoding: .utf8) ?? ""
    }
}
