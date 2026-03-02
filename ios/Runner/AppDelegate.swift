import UIKit
import Flutter
import os.log
import Security

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let iosConsoleChannelName = "dimipay_kiosk/ios_console"
  private let iosCryptoChannelName = "dimipay_kiosk/ios_crypto"
  private let iosConsoleLog = OSLog(
    subsystem: "com.dimigo.dimipayKiosk",
    category: "ios_console"
  )
  private var scannerPrivateKey: SecKey?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: iosConsoleChannelName,
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { [weak self] call, result in
        guard call.method == "log" else {
          result(FlutterMethodNotImplemented)
          return
        }

        guard let args = call.arguments as? [String: Any] else {
          result(
            FlutterError(
              code: "bad_args",
              message: "Expected dictionary args for ios log",
              details: nil
            )
          )
          return
        }

        let level = ((args["level"] as? String) ?? "INFO").uppercased()
        let tag = (args["tag"] as? String) ?? "APP"
        let message = (args["message"] as? String) ?? ""
        self?.writeIosConsole(level: level, tag: tag, message: message)
        result(nil)
      }

      let cryptoChannel = FlutterMethodChannel(
        name: iosCryptoChannelName,
        binaryMessenger: controller.binaryMessenger
      )
      cryptoChannel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(FlutterError(code: "deallocated", message: "AppDelegate released", details: nil))
          return
        }
        switch call.method {
        case "generate_rsa_2048_pkcs1_public_der":
          self.handleGenerateScannerRsa(result: result)
        case "decrypt_rsa_pkcs1v15":
          self.handleDecryptScannerRsa(call: call, result: result)
        case "clear_rsa":
          self.scannerPrivateKey = nil
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func writeIosConsole(level: String, tag: String, message: String) {
    let type: OSLogType
    switch level {
    case "ERROR":
      type = .error
    case "WARN":
      type = .default
    default:
      type = .info
    }
    let line = "[\(tag)][\(level)] \(message)"
    os_log("%{public}@", log: iosConsoleLog, type: type, line)
  }

  private func handleGenerateScannerRsa(result: FlutterResult) {
    var error: Unmanaged<CFError>?
    let attributes: [String: Any] = [
      kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
      kSecAttrKeySizeInBits as String: 2048
    ]
    guard let privateKey = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
      result(
        FlutterError(
          code: "rsa_generate_failed",
          message: error?.takeRetainedValue().localizedDescription ?? "Failed to generate RSA key",
          details: nil
        )
      )
      return
    }
    guard let publicKey = SecKeyCopyPublicKey(privateKey) else {
      result(FlutterError(code: "rsa_public_missing", message: "Public key missing", details: nil))
      return
    }

    var pubError: Unmanaged<CFError>?
    guard let publicDer = SecKeyCopyExternalRepresentation(publicKey, &pubError) as Data? else {
      result(
        FlutterError(
          code: "rsa_public_export_failed",
          message: pubError?.takeRetainedValue().localizedDescription ?? "Failed to export RSA public key",
          details: nil
        )
      )
      return
    }

    scannerPrivateKey = privateKey
    result(["public_der": FlutterStandardTypedData(bytes: publicDer)])
  }

  private func handleDecryptScannerRsa(call: FlutterMethodCall, result: FlutterResult) {
    guard let privateKey = scannerPrivateKey else {
      result(FlutterError(code: "rsa_private_missing", message: "No scanner private key", details: nil))
      return
    }
    guard
      let args = call.arguments as? [String: Any],
      let cipherTyped = args["cipher"] as? FlutterStandardTypedData
    else {
      result(FlutterError(code: "bad_args", message: "Missing cipher bytes", details: nil))
      return
    }

    var error: Unmanaged<CFError>?
    guard let clear = SecKeyCreateDecryptedData(
      privateKey,
      .rsaEncryptionPKCS1,
      cipherTyped.data as CFData,
      &error
    ) as Data? else {
      result(
        FlutterError(
          code: "rsa_decrypt_failed",
          message: error?.takeRetainedValue().localizedDescription ?? "RSA decrypt failed",
          details: nil
        )
      )
      return
    }

    result(FlutterStandardTypedData(bytes: clear))
  }
}
