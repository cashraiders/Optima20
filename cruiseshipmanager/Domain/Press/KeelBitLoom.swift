import Foundation

enum KeelBitLoom {
    static let bootstrapBits: [UInt8] = [0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0x02]
    static let jsonEncryptedBits: [UInt8] = [0x55, 0x55, 0x01]
    static let jsonTokenBits: [UInt8] = [0x0A]
    static let jsonTrustBits: [UInt8] = [0x55, 0x01]
    static let jsonURLBits: [UInt8] = [0x02]
    static let vaultURLBits: [UInt8] = [0x55, 0x55, 0x05]
    static let vaultLaunchBits: [UInt8] = [0xAA, 0xAA, 0x02]
    static let queuePathBits: [UInt8] = [0x55, 0x55, 0x15]
    static let queueWireBits: [UInt8] = [0xAA, 0xAA, 0xAA, 0x02]
    static let http10Bits: [UInt8] = [0x55]
    static let http11Bits: [UInt8] = [0xAA]
    static let httpGetBits: [UInt8] = [0x05]
    static let hdrHostBits: [UInt8] = [0x0A]
    static let hdrUABits: [UInt8] = [0x55, 0x01]
    static let hdrAcceptBits: [UInt8] = [0x2A]
    static let hdrAEBits: [UInt8] = [0x55, 0x55]
    static let hdrConnBits: [UInt8] = [0xAA, 0x02]
    static let uaValueBits: [UInt8] = [0x55, 0x55, 0x05]
    static let acceptAllBits: [UInt8] = [0x02]
    static let aeValueBits: [UInt8] = [0x55, 0x15]
    static let connCloseBits: [UInt8] = [0x0A]
    static let schemeHTTPBits: [UInt8] = [0x05]
    static let schemeHTTPSBits: [UInt8] = [0x0A]
    static let alpnBits: [UInt8] = [0x55]
    static let locBits: [UInt8] = [0xAA]
    static let cencBits: [UInt8] = [0x55, 0x55]
    static let tencBits: [UInt8] = [0xAA, 0xAA, 0x00]
    static let clenBits: [UInt8] = [0x55, 0x15]
    static let chunkedBits: [UInt8] = [0x2A]
    static let identityBits: [UInt8] = [0x55]
    static let gzipBits: [UInt8] = [0x0A]
    static let xgzipBits: [UInt8] = [0x15]
    static let deflateBits: [UInt8] = [0x2A]
    static let testRunBits: [UInt8] = [0x55, 0x15]
    static let telBits: [UInt8] = [0x02]
    static let mailtoBits: [UInt8] = [0x15]
    static let tgBits: [UInt8] = [0x02]
    static let phonepeBits: [UInt8] = [0x55]
    static let paytmmpBits: [UInt8] = [0x2A]
    static let uaHeadBits: [UInt8] = [0x55, 0x15]
    static let uaMidBits: [UInt8] = [0x2A]
    static let uaOSBits: [UInt8] = [0x05]
    static let uaLikeBits: [UInt8] = [0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0x00]
    static let uaTailBits: [UInt8] = [0x55, 0x55, 0x55, 0x05]
    static let dotBits: [UInt8] = [0x00]
    static let underBits: [UInt8] = [0x01]
    static let tlsALPNBits: [UInt8] = [0xAA]

    static func keelBitFlag(_ bits: [UInt8], at index: Int) -> Bool {
        guard index / 8 < bits.count else { return false }
        return ((bits[index / 8] >> (index % 8)) & 1) == 1
    }

    static func keelSwapNibbles(_ value: UInt8) -> UInt8 {
        ((value & 0x0F) << 4) | ((value & 0xF0) >> 4)
    }
}
