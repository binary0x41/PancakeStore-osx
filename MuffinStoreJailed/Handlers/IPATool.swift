//
//  IPATool.swift
//  MuffinStoreJailed
//
//  Created by Mineek on 19/10/2024.
//

// Heavily inspired by ipatool-py.
// https://github.com/NyaMisty/ipatool-py

import Foundation
import CommonCrypto
#if os(iOS)
import Zip
#endif
// Para macOS/CLI usaremos una alternativa o manejo de archivos si Zip no está disponible

extension Data {
    var hexString: String {
        return map { String(format: "%02x", $0) }.joined()
    }
}

class SHA1 {
    static func hash(_ data: Data) -> Data {
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
        data.withUnsafeBytes {
            _ = CC_SHA1($0.baseAddress, CC_LONG(data.count), &digest)
        }
        return Data(digest)
    }
}

extension String {
    subscript (i: Int) -> String {
        return String(self[index(startIndex, offsetBy: i)])
    }

    subscript (r: Range<Int>) -> String {
        let start = index(startIndex, offsetBy: r.lowerBound)
        let end = index(startIndex, offsetBy: r.upperBound)
        return String(self[start..<end])
    }
}

class StoreClient {
    var session: URLSession
    var appleId: String
    var password: String
    var guid: String?
    var accountName: String?
    var authHeaders: [String: String]?
    var authCookies: [HTTPCookie]?
    var pod: String?

    init(appleId: String, password: String) {
        session = URLSession.shared
        self.appleId = appleId
        self.password = password
        self.guid = nil
        self.accountName = nil
        self.authHeaders = nil
        self.authCookies = nil
        self.pod = nil
    }

    func generateGuid(appleId: String) -> String {
        print("Generating GUID")
        let DEFAULT_GUID = "000C2941396B"
        let GUID_DEFAULT_PREFIX = 2
        let GUID_SEED = "CAFEBABE"
        let GUID_POS = 10

        guard let seedData = (GUID_SEED + appleId + GUID_SEED).data(using: .utf8) else { return DEFAULT_GUID }
        let h = SHA1.hash(seedData).hexString
        let defaultPart = DEFAULT_GUID.prefix(GUID_DEFAULT_PREFIX)
        let hashPart = h[GUID_POS..<GUID_POS + (DEFAULT_GUID.count - GUID_DEFAULT_PREFIX)]
        let guid = (defaultPart + hashPart).uppercased()

        print("Came up with GUID: \(guid)")
        return guid
    }
    
    // pancakestore is saved! thanks ipatool!
    // admittedly i kinda owe this hoorah to that vibecoded ass pull-request, i had to stoop to its level too :(
    // oh well. - skadz, 2.24.26
    func getBagEndpoint() async -> String {
        let fallback = "https://buy.itunes.apple.com/WebObjects/MZFinance.woa/wa/authenticate" // this is the old broken one, i'm just gonna have it as a fallback in case this amazingness somehow fails one day
        
        if guid == nil {
            guid = generateGuid(appleId: appleId)
        }
        guard let guid = guid else { return fallback }

        guard let url = URL(string: "https://init.itunes.apple.com/bag.xml?guid=\(guid)") else { return fallback }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/xml", forHTTPHeaderField: "Accept")
        request.setValue("Configurator/2.17 (Macintosh; OS X 15.2; 24C5089c) AppleWebKit/0620.1.16.11.6", forHTTPHeaderField: "User-Agent")

        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            guard !data.isEmpty else { return fallback }

            // i'm sorry i'm sorry please don't hit me i know i know
            if let xmlString = String(data: data, encoding: .utf8),
               let plistStart = xmlString.range(of: "<plist"),
               let plistEnd = xmlString.range(of: "</plist>") {
                let plistSection = String(xmlString[plistStart.lowerBound..<plistEnd.upperBound])
                if let cleanData = plistSection.data(using: .utf8),
                   let plist = try PropertyListSerialization.propertyList(from: cleanData, options: [], format: nil) as? [String: Any],
                   let urlBag = plist["urlBag"] as? [String: Any],
                   let endpoint = urlBag["authenticateAccount"] as? String {
                    return endpoint
                }
            }
        } catch {
            print("failed to get bag endpoint!! \(error)")
        }

        return fallback
    }

    func authenticate(requestCode: Bool = false) async -> Bool {
        if self.guid == nil {
            self.guid = generateGuid(appleId: appleId)
        }

        var req: [String: Any] = [
            "appleId": appleId,
            "password": password,
            "guid": guid!,
            "rmp": "0",
            "why": "signIn"
        ]
        
        if requestCode {
            req["requestCode"] = "true"
        }
        
        let authURL = await getBagEndpoint()
        guard let url = URL(string: authURL) else { return false }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.allHTTPHeaderFields = [
            "Accept": "*/*",
            "Content-Type": "application/x-www-form-urlencoded",
            "User-Agent": "Configurator/2.17 (Macintosh; OS X 15.2; 24C5089c) AppleWebKit/0620.1.16.11.6"
        ]
        
        var ret = false
        
        for attempt in 1...4 {
            req["attempt"] = String(attempt)
            request.httpBody = try! JSONSerialization.data(withJSONObject: req, options: [])
            
            do {
                let (data, response) = try await session.data(for: request)
                
                if let httpResponse = response as? HTTPURLResponse {
                    print("New URL: \(httpResponse.url!)")
                    request.url = httpResponse.url
                    
                    if let pod = httpResponse.value(forHTTPHeaderField: "pod") {
                        print("pod gotten: \(pod)")
                        self.pod = pod
                    }
                    
                    let resp = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as! [String: Any]
                    if let dsPersonId = resp["dsPersonId"] as? String, let passwordToken = resp["passwordToken"] as? String, !dsPersonId.isEmpty, !passwordToken.isEmpty {
                        print("Authentication successful")
                        if let download_queue_info = resp["download-queue-info"] as? [String: Any],
                           let dsid = download_queue_info["dsid"] as? Int {
                            
                            let storeFront = httpResponse.value(forHTTPHeaderField: "x-set-apple-store-front") ?? ""
                            print("Store front: \(storeFront)")
                            
                            self.authHeaders = [
                                "X-Dsid": String(dsid),
                                "iCloud-Dsid": String(dsid),
                                "X-Apple-Store-Front": storeFront,
                                "X-Token": passwordToken
                            ]
                            self.authCookies = self.session.configuration.httpCookieStorage?.cookies
                            if let accountInfo = resp["accountInfo"] as? [String: Any],
                               let address = accountInfo["address"] as? [String: String],
                               let firstName = address["firstName"],
                               let lastName = address["lastName"] {
                                self.accountName = firstName + " " + lastName
                            }
                            self.saveAuthInfo()
                            ret = true
                        }
                    } else if let customerMessage = resp["customerMessage"] as? String {
                        print("Authentication failed: \(customerMessage)")
                    }
                }
            } catch {
                print("Error in authenticate attempt \(attempt): \(error)")
            }
            
            if ret {
                break
            }
            
            if requestCode {
                // If we are just requesting a code, we don't expect a full success yet
                // But Apple might have already sent the code.
                // Actually, if requestCode is true, we want to return true IF the request was sent successfully.
                // The server usually returns a 200 with some info about the 2FA.
                ret = true
                break
            }
        }
        return ret
    }

    func volumeStoreDownloadProduct(appId: String, appVerId: String = "") async -> [String: Any] {
        var req = [
            "creditDisplay": "",
            "guid": self.guid ?? "",
            "salableAdamId": appId,
        ]
        if appVerId != "" {
            req["externalVersionId"] = appVerId
        }
        
        guard let pod = self.pod else {
            print("Error: No pod found")
            return [:]
        }
        
        let url = URL(string: "https://p\(pod)-buy.itunes.apple.com/WebObjects/MZFinance.woa/wa/volumeStoreDownloadProduct?guid=\(self.guid ?? "")")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.allHTTPHeaderFields = [
            "Content-Type": "application/x-www-form-urlencoded",
            "User-Agent": "Configurator/2.17 (Macintosh; OS X 15.2; 24C5089c) AppleWebKit/0620.1.16.11.6"
        ]
        request.httpBody = try! JSONSerialization.data(withJSONObject: req, options: [])
        
        if let headers = self.authHeaders {
            print("Setting headers")
            for (key, value) in headers {
                request.addValue(value, forHTTPHeaderField: key)
            }
        }
        
        if let cookies = self.authCookies {
            print("Setting cookies")
            self.session.configuration.httpCookieStorage?.setCookies(cookies, for: url, mainDocumentURL: nil)
        }

        do {
            let (data, _) = try await session.data(for: request)
            print("Got download response")
            guard let resp1 = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
                return [:]
            }
            if let customerMessage = resp1["customerMessage"] as? String {
                print("Failed to download product: \(customerMessage)")
            }
            return resp1
        } catch {
            print("Error: \(error)")
            return [:]
        }
    }

    func download(appId: String, appVer: String = "", isRedownload: Bool = false) async -> [String: Any] {
        return await self.volumeStoreDownloadProduct(appId: appId, appVerId: appVer)
    }

    func downloadToPath(url: String, path: String) async -> Void {
        guard let urlObj = URL(string: url) else { return }
        var req = URLRequest(url: urlObj)
        req.httpMethod = "GET"
        
        do {
            let (data, _) = try await session.data(for: req)
            try data.write(to: URL(fileURLWithPath: path))
            print("Downloaded to \(path)")
        } catch {
            print("Error downloading to path: \(error)")
        }
    }
}

class IPATool {
    var session: URLSession
    var appleId: String
    var password: String
    var storeClient: StoreClient

    init(appleId: String, password: String) {
        print("init!")
        session = URLSession.shared
        self.appleId = appleId
        self.password = password
        storeClient = StoreClient(appleId: appleId, password: password)
    }

    func authenticate(requestCode: Bool = false) async -> Bool {
        print("Authenticating to iTunes Store...")
        if !storeClient.tryLoadAuthInfo() {
            return await storeClient.authenticate(requestCode: requestCode)
        } else {
            return true
        }
    }

    func getVersionIDList(appId: String) async -> [String] {
        print("Retrieving download info for appId \(appId)")
        var downResp = await storeClient.download(appId: appId, isRedownload: true)
        guard let songList = downResp["songList"] as? [[String: Any]], !songList.isEmpty else {
            print("Failed to get app download info!")
            return []
        }
        let downInfo = songList[0]
        guard let metadata = downInfo["metadata"] as? [String: Any],
              let appVerIds = metadata["softwareVersionExternalIdentifiers"] as? [Int] else {
            print("Failed to get softwareVersionExternalIdentifiers!")
            return []
        }
        print("Got available version ids \(appVerIds)")
        return appVerIds.map { String($0) }
    }

    func downloadIPAForVersion(appId: String, appVerId: String) async -> String {
        print("Downloading IPA for app \(appId) version \(appVerId)")
        var downResp = await storeClient.download(appId: appId, appVer: appVerId)
        guard let songList = downResp["songList"] as? [[String: Any]], !songList.isEmpty else {
            print("Failed to get app download info!")
            return ""
        }
        let downInfo = songList[0]
        guard let url = downInfo["URL"] as? String else {
            print("Failed to get download URL!")
            return ""
        }
        print("Got download URL: \(url)")
        let fm = FileManager.default
        
        // Extraer nombre y versión de la app desde metadata para nombrar el archivo
        var ipaFileName = "app.ipa"
        if let metadata = downInfo["metadata"] as? [String: Any] {
            let appName = (metadata["bundleDisplayName"] as? String)
                ?? (metadata["itemName"] as? String)
                ?? "app"
            let appVersion = (metadata["bundleShortVersionString"] as? String) ?? ""
            // Limpiar el nombre para que sea válido como nombre de archivo
            let cleanName = appName.replacingOccurrences(of: "/", with: "-")
                .replacingOccurrences(of: ":", with: "-")
            if !appVersion.isEmpty {
                ipaFileName = "\(cleanName)_\(appVersion).ipa"
            } else {
                ipaFileName = "\(cleanName).ipa"
            }
        }
        
        #if os(macOS)
        let baseDir = fm.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        #else
        let baseDir = fm.temporaryDirectory
        #endif
        let path = baseDir.appendingPathComponent(ipaFileName).path
        await storeClient.downloadToPath(url: url, path: path)
        #if os(iOS)
        Zip.addCustomFileExtension("ipa")
        #endif
        sleep(3)
        let pathURL = URL(fileURLWithPath: path)
        let fileExtension = pathURL.pathExtension
        let fileName = pathURL.lastPathComponent
        let directoryName = fileName.replacingOccurrences(of: ".\(fileExtension)", with: "")
        let documentsUrl = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let destinationUrl = documentsUrl.appendingPathComponent(directoryName, isDirectory: true)
        if fm.fileExists(atPath: destinationUrl.path) {
            print("Removing existing folder at \(destinationUrl.path)")
            try? fm.removeItem(at: destinationUrl)
        }
        
        #if os(iOS)
        let unzipDirectory = try! Zip.quickUnzipFile(URL(fileURLWithPath: path))
        #else
        // Fallback para macOS/CLI: descomprimir en ~/Downloads con el nombre de la app
        let unzipDirectory = URL(fileURLWithPath: path.replacingOccurrences(of: ".ipa", with: ""))
        try? fm.createDirectory(at: unzipDirectory, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-o", path, "-d", unzipDirectory.path]
        try? process.run()
        process.waitUntilExit()
        #endif
        guard let metadata = downInfo["metadata"] as? [String: Any] else {
            print("Failed to get metadata from downInfo")
            return ""
        }
        var metadataMut = metadata
        var metadataPath = unzipDirectory.appendingPathComponent("iTunesMetadata.plist").path
        metadataMut["apple-id"] = appleId
        metadataMut["userName"] = appleId
        (metadataMut as NSDictionary).write(toFile: metadataPath, atomically: true)
        print("Wrote iTunesMetadata.plist")
        var appContentDir = ""
        let payloadDir = unzipDirectory.appendingPathComponent("Payload")
        guard let contents = try? fm.contentsOfDirectory(atPath: payloadDir.path) else {
            print("Failed to read payload directory")
            return ""
        }
        for entry in contents {
            if entry.hasSuffix(".app") {
                print("Found app content dir: \(entry)")
                appContentDir = "Payload/" + entry
                break
            }
        }
        print("Found app content dir: \(appContentDir)")
        guard let scManifestData = try? Data(contentsOf: unzipDirectory.appendingPathComponent(appContentDir).appendingPathComponent("SC_Info").appendingPathComponent("Manifest.plist")),
              let scManifest = try? PropertyListSerialization.propertyList(from: scManifestData, options: [], format: nil) as? [String: Any],
              let sinfsDict = downInfo["sinfs"] as? [[String: Any]] else {
            print("Failed to load SC_Info/Manifest.plist or sinfs")
            return ""
        }
        if let sinfPaths = scManifest["SinfPaths"] as? [String] {
            for (i, sinfPath) in sinfPaths.enumerated() {
                let sinfData = sinfsDict[i]["sinf"] as! Data
                try! sinfData.write(to: unzipDirectory.appendingPathComponent(appContentDir).appendingPathComponent(sinfPath))
                print("Wrote sinf to \(sinfPath)")
            }
        } else {
            print("Manifest.plist does not exist! Assuming it is an old app without one...")
            guard let infoListData = try? Data(contentsOf: unzipDirectory.appendingPathComponent(appContentDir).appendingPathComponent("Info.plist")),
                  let infoList = try? PropertyListSerialization.propertyList(from: infoListData, options: [], format: nil) as? [String: Any],
                  let cfBundleExecutable = infoList["CFBundleExecutable"] as? String else {
                print("Failed to load Info.plist or CFBundleExecutable")
                return ""
            }
            let sinfPath = appContentDir + "/SC_Info/" + cfBundleExecutable + ".sinf"
            guard !sinfsDict.isEmpty, let sinfData = sinfsDict[0]["sinf"] as? Data else {
                print("No sinf data found")
                return ""
            }
            try? sinfData.write(to: unzipDirectory.appendingPathComponent(sinfPath))
            print("Wrote sinf to \(sinfPath)")
        }
        print("Downloaded IPA to \(unzipDirectory.path)")
        return unzipDirectory.path
    }
}

class EncryptedKeychainWrapper {
    static func generateAndStoreKey() -> Void {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        self.deleteKey()
        print("Generating key")
        var query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecAttrApplicationTag as String: "dev.mineek.muffinstorejailed.key",
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: "dev.mineek.muffinstorejailed.key"
            ]
        ]
        
        query[kSecAttrTokenID as String] = kSecAttrTokenIDSecureEnclave
        var privateKeyAttrs = query[kSecPrivateKeyAttrs as String] as! [String: Any]
        privateKeyAttrs[kSecAttrAccessControl as String] = SecAccessControlCreateWithFlags(
            kCFAllocatorDefault,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            [.privateKeyUsage, .biometryAny],
            nil
        )!
        query[kSecPrivateKeyAttrs as String] = privateKeyAttrs

        var error: Unmanaged<CFError>?
        guard let privateKey = SecKeyCreateRandomKey(query as CFDictionary, &error) else {
            print("Failed to generate key!!")
            return
        }
        print("Generated key!")
        print("Getting public key")
        let pubKey = SecKeyCopyPublicKey(privateKey)!
        print("Got public key")
        let pubKeyData = SecKeyCopyExternalRepresentation(pubKey, &error)! as Data
        let pubKeyBase64 = pubKeyData.base64EncodedString()
        print("Public key: \(pubKeyBase64)")
        #else
        print("Skipping key generation on macOS (using plain storage)")
        #endif
    }

    static func deleteKey() -> Void {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: "dev.mineek.muffinstorejailed.key"
        ]
        SecItemDelete(query as CFDictionary)
        #endif
    }

    static func saveAuthInfo(base64: String) -> Void {
        let fm = FileManager.default
        let documentsUrl = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let path = documentsUrl.appendingPathComponent("authinfo").path
        
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: "dev.mineek.muffinstorejailed.key",
            kSecReturnRef as String: true
        ]
        var keyRef: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &keyRef)
        if status != errSecSuccess {
            print("Failed to get key!")
            return
        }
        let key = keyRef as! SecKey
        let pubKey = SecKeyCopyPublicKey(key)!
        var error: Unmanaged<CFError>?
        guard let encryptedData = SecKeyCreateEncryptedData(pubKey, .eciesEncryptionCofactorVariableIVX963SHA256AESGCM, base64.data(using: .utf8)! as CFData, &error) else {
            print("Failed to encrypt data!")
            return
        }
        fm.createFile(atPath: path, contents: encryptedData as Data, attributes: nil)
        #else
        // En macOS guardamos en texto plano (Base64) para evitar problemas de Keychain en apps sin firmar
        fm.createFile(atPath: path, contents: base64.data(using: .utf8), attributes: nil)
        #endif
        print("Saved auth info")
    }

    static func loadAuthInfo() -> String? {
        let fm = FileManager.default
        let path = fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("authinfo").path
        if !fm.fileExists(atPath: path) {
            return nil
        }
        let data = fm.contents(atPath: path)!
        
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: "dev.mineek.muffinstorejailed.key",
            kSecReturnRef as String: true
        ]
        var keyRef: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &keyRef)
        if status != errSecSuccess {
            print("Failed to get key!")
            return nil
        }
        let key = keyRef as! SecKey
        var error: Unmanaged<CFError>?
        guard let decryptedData = SecKeyCreateDecryptedData(key, .eciesEncryptionCofactorVariableIVX963SHA256AESGCM, data as CFData, &error) else {
            print("Failed to decrypt data!")
            return nil
        }
        return String(data: decryptedData as Data, encoding: .utf8)
        #else
        return String(data: data, encoding: .utf8)
        #endif
    }

    static func deleteAuthInfo() -> Void {
        let fm = FileManager.default
        let documentsUrl = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let path = documentsUrl.appendingPathComponent("authinfo").path
        if fm.fileExists(atPath: path) {
            try? fm.removeItem(atPath: path)
        }
    }

    static func hasAuthInfo() -> Bool {
        return loadAuthInfo() != nil
    }

    static func getAuthInfo() -> [String: Any]? {
        if let base64 = loadAuthInfo() {
            if let data = Data(base64Encoded: base64) {
                let out = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
                return out
            }
        }
        return nil
    }

    static func nuke() -> Void {
        deleteAuthInfo()
        deleteKey()
    }
}

extension StoreClient {
    func saveAuthInfo() -> Void {
        var out: [String: Any?] = [
            "appleId": appleId,
            "password": password,
            "guid": guid,
            "accountName": accountName,
            "authHeaders": authHeaders,
            "pod": pod
        ]
        
        if let cookies = authCookies {
            #if os(iOS)
            let authCookiesEnc1 = try? NSKeyedArchiver.archivedData(withRootObject: cookies, requiringSecureCoding: false)
            out["authCookies"] = authCookiesEnc1?.base64EncodedString()
            #else
            // Para macOS/CLI, simplificamos o usamos otro método si es necesario
            out["authCookies"] = nil 
            #endif
        }

        if let data = try? JSONSerialization.data(withJSONObject: out as Any, options: []),
           let base64 = String(data: data.base64EncodedData(), encoding: .utf8) {
             EncryptedKeychainWrapper.saveAuthInfo(base64: base64)
        }
    }

    func tryLoadAuthInfo() -> Bool {
        if let base64 = EncryptedKeychainWrapper.loadAuthInfo(),
           let data = Data(base64Encoded: base64),
           let out = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] {
            appleId = out["appleId"] as? String ?? ""
            password = out["password"] as? String ?? ""
            guid = out["guid"] as? String
            accountName = out["accountName"] as? String
            authHeaders = out["authHeaders"] as? [String: String]
            pod = out["pod"] as? String
            
            if let authCookiesEnc = out["authCookies"] as? String,
               let authCookiesEnc1 = Data(base64Encoded: authCookiesEnc) {
                #if os(iOS)
                authCookies = try? NSKeyedUnarchiver.unarchiveTopLevelObjectWithData(authCookiesEnc1) as? [HTTPCookie]
                #endif
            }
            print("Loaded auth info")
            return true
        }
        print("No auth info found, need to authenticate")
        return false
    }
}
