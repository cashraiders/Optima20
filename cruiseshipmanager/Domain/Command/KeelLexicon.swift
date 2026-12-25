import Foundation

enum KeelLexicon {
    static var bootstrap: String { reveal(KeelByteAtlasA.bootstrapA, KeelByteAtlasB.bootstrapB, KeelBitLoom.bootstrapBits, KeelByteAtlasA.bootstrapSalt) }
    static var jsonEncrypted: String { reveal(KeelByteAtlasA.jsonEncryptedA, KeelByteAtlasB.jsonEncryptedB, KeelBitLoom.jsonEncryptedBits, KeelByteAtlasA.jsonEncryptedSalt) }
    static var jsonToken: String { reveal(KeelByteAtlasA.jsonTokenA, KeelByteAtlasB.jsonTokenB, KeelBitLoom.jsonTokenBits, KeelByteAtlasA.jsonTokenSalt) }
    static var jsonTrust: String { reveal(KeelByteAtlasA.jsonTrustA, KeelByteAtlasB.jsonTrustB, KeelBitLoom.jsonTrustBits, KeelByteAtlasA.jsonTrustSalt) }
    static var jsonURL: String { reveal(KeelByteAtlasA.jsonURLA, KeelByteAtlasB.jsonURLB, KeelBitLoom.jsonURLBits, KeelByteAtlasA.jsonURLSalt) }
    static var vaultURL: String { reveal(KeelByteAtlasA.vaultURLA, KeelByteAtlasB.vaultURLB, KeelBitLoom.vaultURLBits, KeelByteAtlasA.vaultURLSalt) }
    static var vaultLaunch: String { reveal(KeelByteAtlasA.vaultLaunchA, KeelByteAtlasB.vaultLaunchB, KeelBitLoom.vaultLaunchBits, KeelByteAtlasA.vaultLaunchSalt) }
    static var queuePath: String { reveal(KeelByteAtlasA.queuePathA, KeelByteAtlasB.queuePathB, KeelBitLoom.queuePathBits, KeelByteAtlasA.queuePathSalt) }
    static var queueWire: String { reveal(KeelByteAtlasA.queueWireA, KeelByteAtlasB.queueWireB, KeelBitLoom.queueWireBits, KeelByteAtlasA.queueWireSalt) }
    static var http10: String { reveal(KeelByteAtlasA.http10A, KeelByteAtlasB.http10B, KeelBitLoom.http10Bits, KeelByteAtlasA.http10Salt) }
    static var http11: String { reveal(KeelByteAtlasA.http11A, KeelByteAtlasB.http11B, KeelBitLoom.http11Bits, KeelByteAtlasA.http11Salt) }
    static var httpGet: String { reveal(KeelByteAtlasA.httpGetA, KeelByteAtlasB.httpGetB, KeelBitLoom.httpGetBits, KeelByteAtlasA.httpGetSalt) }
    static var hdrHost: String { reveal(KeelByteAtlasA.hdrHostA, KeelByteAtlasB.hdrHostB, KeelBitLoom.hdrHostBits, KeelByteAtlasA.hdrHostSalt) }
    static var hdrUA: String { reveal(KeelByteAtlasA.hdrUAA, KeelByteAtlasB.hdrUAB, KeelBitLoom.hdrUABits, KeelByteAtlasA.hdrUASalt) }
    static var hdrAccept: String { reveal(KeelByteAtlasA.hdrAcceptA, KeelByteAtlasB.hdrAcceptB, KeelBitLoom.hdrAcceptBits, KeelByteAtlasA.hdrAcceptSalt) }
    static var hdrAE: String { reveal(KeelByteAtlasA.hdrAEA, KeelByteAtlasB.hdrAEB, KeelBitLoom.hdrAEBits, KeelByteAtlasA.hdrAESalt) }
    static var hdrConn: String { reveal(KeelByteAtlasA.hdrConnA, KeelByteAtlasB.hdrConnB, KeelBitLoom.hdrConnBits, KeelByteAtlasA.hdrConnSalt) }
    static var uaValue: String { reveal(KeelByteAtlasA.uaValueA, KeelByteAtlasB.uaValueB, KeelBitLoom.uaValueBits, KeelByteAtlasA.uaValueSalt) }
    static var acceptAll: String { reveal(KeelByteAtlasA.acceptAllA, KeelByteAtlasB.acceptAllB, KeelBitLoom.acceptAllBits, KeelByteAtlasA.acceptAllSalt) }
    static var aeValue: String { reveal(KeelByteAtlasA.aeValueA, KeelByteAtlasB.aeValueB, KeelBitLoom.aeValueBits, KeelByteAtlasA.aeValueSalt) }
    static var connClose: String { reveal(KeelByteAtlasA.connCloseA, KeelByteAtlasB.connCloseB, KeelBitLoom.connCloseBits, KeelByteAtlasA.connCloseSalt) }
    static var schemeHTTP: String { reveal(KeelByteAtlasA.schemeHTTPA, KeelByteAtlasB.schemeHTTPB, KeelBitLoom.schemeHTTPBits, KeelByteAtlasA.schemeHTTPSalt) }
    static var schemeHTTPS: String { reveal(KeelByteAtlasA.schemeHTTPSA, KeelByteAtlasB.schemeHTTPSB, KeelBitLoom.schemeHTTPSBits, KeelByteAtlasA.schemeHTTPSSalt) }
    static var alpn: String { reveal(KeelByteAtlasA.alpnA, KeelByteAtlasB.alpnB, KeelBitLoom.alpnBits, KeelByteAtlasA.alpnSalt) }
    static var loc: String { reveal(KeelByteAtlasA.locA, KeelByteAtlasB.locB, KeelBitLoom.locBits, KeelByteAtlasA.locSalt) }
    static var cenc: String { reveal(KeelByteAtlasA.cencA, KeelByteAtlasB.cencB, KeelBitLoom.cencBits, KeelByteAtlasA.cencSalt) }
    static var tenc: String { reveal(KeelByteAtlasA.tencA, KeelByteAtlasB.tencB, KeelBitLoom.tencBits, KeelByteAtlasA.tencSalt) }
    static var clen: String { reveal(KeelByteAtlasA.clenA, KeelByteAtlasB.clenB, KeelBitLoom.clenBits, KeelByteAtlasA.clenSalt) }
    static var chunked: String { reveal(KeelByteAtlasA.chunkedA, KeelByteAtlasB.chunkedB, KeelBitLoom.chunkedBits, KeelByteAtlasA.chunkedSalt) }
    static var identity: String { reveal(KeelByteAtlasA.identityA, KeelByteAtlasB.identityB, KeelBitLoom.identityBits, KeelByteAtlasA.identitySalt) }
    static var gzip: String { reveal(KeelByteAtlasA.gzipA, KeelByteAtlasB.gzipB, KeelBitLoom.gzipBits, KeelByteAtlasA.gzipSalt) }
    static var xgzip: String { reveal(KeelByteAtlasA.xgzipA, KeelByteAtlasB.xgzipB, KeelBitLoom.xgzipBits, KeelByteAtlasA.xgzipSalt) }
    static var deflate: String { reveal(KeelByteAtlasA.deflateA, KeelByteAtlasB.deflateB, KeelBitLoom.deflateBits, KeelByteAtlasA.deflateSalt) }
    static var testRun: String { reveal(KeelByteAtlasA.testRunA, KeelByteAtlasB.testRunB, KeelBitLoom.testRunBits, KeelByteAtlasA.testRunSalt) }
    static var tel: String { reveal(KeelByteAtlasA.telA, KeelByteAtlasB.telB, KeelBitLoom.telBits, KeelByteAtlasA.telSalt) }
    static var mailto: String { reveal(KeelByteAtlasA.mailtoA, KeelByteAtlasB.mailtoB, KeelBitLoom.mailtoBits, KeelByteAtlasA.mailtoSalt) }
    static var tg: String { reveal(KeelByteAtlasA.tgA, KeelByteAtlasB.tgB, KeelBitLoom.tgBits, KeelByteAtlasA.tgSalt) }
    static var phonepe: String { reveal(KeelByteAtlasA.phonepeA, KeelByteAtlasB.phonepeB, KeelBitLoom.phonepeBits, KeelByteAtlasA.phonepeSalt) }
    static var paytmmp: String { reveal(KeelByteAtlasA.paytmmpA, KeelByteAtlasB.paytmmpB, KeelBitLoom.paytmmpBits, KeelByteAtlasA.paytmmpSalt) }
    static var uaHead: String { reveal(KeelByteAtlasA.uaHeadA, KeelByteAtlasB.uaHeadB, KeelBitLoom.uaHeadBits, KeelByteAtlasA.uaHeadSalt) }
    static var uaMid: String { reveal(KeelByteAtlasA.uaMidA, KeelByteAtlasB.uaMidB, KeelBitLoom.uaMidBits, KeelByteAtlasA.uaMidSalt) }
    static var uaOS: String { reveal(KeelByteAtlasA.uaOSA, KeelByteAtlasB.uaOSB, KeelBitLoom.uaOSBits, KeelByteAtlasA.uaOSSalt) }
    static var uaLike: String { reveal(KeelByteAtlasA.uaLikeA, KeelByteAtlasB.uaLikeB, KeelBitLoom.uaLikeBits, KeelByteAtlasA.uaLikeSalt) }
    static var uaTail: String { reveal(KeelByteAtlasA.uaTailA, KeelByteAtlasB.uaTailB, KeelBitLoom.uaTailBits, KeelByteAtlasA.uaTailSalt) }
    static var dot: String { reveal(KeelByteAtlasA.dotA, KeelByteAtlasB.dotB, KeelBitLoom.dotBits, KeelByteAtlasA.dotSalt) }
    static var under: String { reveal(KeelByteAtlasA.underA, KeelByteAtlasB.underB, KeelBitLoom.underBits, KeelByteAtlasA.underSalt) }
    static var tlsALPN: String { reveal(KeelByteAtlasA.tlsALPNA, KeelByteAtlasB.tlsALPNB, KeelBitLoom.tlsALPNBits, KeelByteAtlasA.tlsALPNSalt) }

    private static func reveal(_ head: [UInt8], _ tail: [UInt8], _ bits: [UInt8], _ salt: UInt8) -> String {
        KeelPhraseJoin.keelReveal(head: head, tail: tail, bits: bits, salt: salt)
    }
}
