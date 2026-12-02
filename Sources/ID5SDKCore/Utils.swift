#if canImport(CryptoKit)
import CryptoKit
internal typealias SHA256 = CryptoKit.SHA256
#else
import Crypto
internal typealias SHA256 = Crypto.SHA256
#endif
