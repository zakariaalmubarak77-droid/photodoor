import Foundation

/// Values the app needs that must not be readable when someone unpacks the app file:
/// `strings`, or an AI reading the binary, only sees scrambled bytes. Each one is unscrambled
/// once, at runtime, the first time it is used. Same values as before, so nothing changes for the
/// owner (the relay still pairs on its own, the Picsart key is still found in the Keychain).
/// To change one: `python3 tools/seal.py <salt> "<new value>"` and paste the array next to the same salt.
/// The key `k` must match KEY in tools/seal.py.
enum Seal {
    /// Relay server address (RemoteShare.bakedURL).
    static let relayURL = unseal([0xAE, 0xF4, 0x20, 0x02, 0xC1, 0xA3, 0xA3, 0x47, 0xC5, 0x00, 0xDE, 0xD5, 0x77, 0x11, 0x2D, 0x3F, 0x04, 0x5D, 0xB6, 0x87, 0x2E, 0x48, 0x65, 0xD5, 0x13, 0x79, 0x39, 0x52, 0xBA, 0xF4, 0x9C, 0xAF, 0x88, 0x92, 0x11, 0xFC, 0xB6, 0xDC, 0x1E, 0x66, 0xB6, 0xE7, 0xFC], salt: 3)
    /// Relay pairing code (RemoteShare.bakedCode).
    static let relayCode = unseal([0x1C, 0xC7, 0x01, 0xB8, 0x28, 0xC8], salt: 7)
    /// Home Wi-Fi laptop PIN (Hub.pin).
    static let wifiPin = unseal([0x53, 0x6E, 0xF4, 0x49, 0xFD, 0x3D], salt: 11)
    /// Keychain service of the Picsart key (KeyStore). Must stay the same value or the saved key is lost.
    static let keyService = unseal([0x03, 0xE9, 0x93, 0xEB, 0x3A, 0x35, 0xAA, 0xDD, 0x17, 0xBC, 0x45, 0x97, 0x6E, 0x74, 0xED, 0x30, 0xFF, 0x52, 0xE1, 0x3A, 0xA2, 0x0A, 0x01, 0x45, 0x96, 0x16, 0xB5, 0x7B, 0xFA], salt: 5)
    /// Keychain service of the relay settings (RemoteShare). Must stay the same value.
    static let relayService = unseal([0x8B, 0xA3, 0x44, 0x2A, 0x77, 0x2C, 0xD7, 0xB0, 0xD4, 0x9D, 0x7B, 0xC2, 0x18, 0xF6, 0x89, 0xB9, 0x17, 0x38, 0xB6, 0xDB, 0xEF, 0xF3, 0x5E, 0xC4, 0x7A, 0x05, 0xF3], salt: 9)

    private static let k: [UInt8] = [0xD7, 0x0B, 0xA0, 0xE1, 0x4E, 0x21, 0x6E, 0x71, 0xF3, 0x9D, 0xD0, 0xEA, 0x6E, 0x1C, 0xF5, 0xE3]

    /// Short inline value, scrambled then base64'd (fixed salt). For URLs, model ids, etc.
    static func str(_ b64: String) -> String { unsealB64(b64, salt: 23) }

    // Kept out of line and unoptimized so the compiler can never fold a value back into plain text.
    @inline(never) @_optimize(none)
    private static func unseal(_ b: [UInt8], salt: Int) -> String {
        var out = [UInt8](repeating: 0, count: b.count)
        for i in 0..<b.count {
            let m = UInt8(truncatingIfNeeded: i &* 167 &+ salt &* 13)
            out[i] = b[i] ^ k[(i &+ salt) % k.count] ^ m
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// Larger value stored as a base64 blob (so even its length/shape reads as noise). For the laptop HTML.
    @inline(never) @_optimize(none)
    static func unsealB64(_ s: String, salt: Int) -> String {
        guard let data = Data(base64Encoded: s) else { return "" }
        var out = [UInt8](repeating: 0, count: data.count)
        for i in 0..<data.count {
            let m = UInt8(truncatingIfNeeded: i &* 167 &+ salt &* 13)
            out[i] = data[i] ^ k[(i &+ salt) % k.count] ^ m
        }
        return String(decoding: out, as: UTF8.self)
    }
}
