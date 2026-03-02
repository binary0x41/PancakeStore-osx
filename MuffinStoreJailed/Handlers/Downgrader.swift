//
//  Downgrader.swift
//  MuffinStoreJailed
//
//  Created by Mineek on 19/10/2024.
//

import Foundation
#if os(iOS)
import UIKit
import SafariServices
#endif
#if !PREVENT_UI
import Telegraph
import Zip
#endif
import SwiftUI

#if os(iOS)
struct SafariWebView: UIViewControllerRepresentable {
    let url: URL
    
    func makeUIViewController(context: Context) -> SFSafariViewController {
        return SFSafariViewController(url: url)
    }
    
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {
    }
}
#endif

func downgradeAppToVersion(appId: String, versionId: String, ipaTool: IPATool) async {
    let appData = AppData.shared
    
    DispatchQueue.main.async {
        appData.applicationStatus = "Downloading IPA..."
    }
    
    let path = await ipaTool.downloadIPAForVersion(appId: appId, appVerId: versionId)
    print("IPA downloaded to \(path)")
    
    if path.isEmpty {
        DispatchQueue.main.async {
            appData.applicationStatus = "Download failed."
        }
        return
    }

    DispatchQueue.main.async {
        appData.applicationStatus = "Processing IPA..."
    }
    #if os(macOS)
    let tempDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    #else
    let tempDir = FileManager.default.temporaryDirectory
    #endif
    guard let contents = try? FileManager.default.contentsOfDirectory(atPath: path) else {
        print("Error: Could not list contents of \(path)")
        return
    }
    print("Contents: \(contents)")
    var destinationUrl = tempDir.appendingPathComponent("signed.ipa")
    #if !PREVENT_UI
    try? Zip.zipFiles(paths: contents.map { URL(fileURLWithPath: path).appendingPathComponent($0) }, zipFilePath: destinationUrl, password: nil, progress: nil)
    print("IPA zipped to \(destinationUrl)")
    #else
    print("Zipping is disabled in PREVENT_UI mode. Using path directly.")
    // En CLI/macOS ya manejamos el unzip/zip mediante comandos de sistema si es necesario
    #endif
    let path2 = URL(fileURLWithPath: path)
    var appDir = path2.appendingPathComponent("Payload")
    guard let appDirContents = try? FileManager.default.contentsOfDirectory(atPath: appDir.path) else {
        print("Error: Could not list contents of Payload")
        return
    }
    for file in appDirContents {
        if file.hasSuffix(".app") {
            print("Found app: \(file)")
            appDir = appDir.appendingPathComponent(file)
            break
        }
    }
    let infoPlistPath = appDir.appendingPathComponent("Info.plist")
    guard let infoPlist = NSDictionary(contentsOf: infoPlistPath),
          let appBundleId = infoPlist["CFBundleIdentifier"] as? String,
          let appVersion = infoPlist["CFBundleShortVersionString"] as? String else {
        print("Error: Could not read Info.plist from \(infoPlistPath)")
        return
    }
    print("appBundleId: \(appBundleId)")
    print("appVersion: \(appVersion)")
    
    // Renombrar el IPA con el nombre de la app y versión
    #if os(macOS)
    let appDisplayName = (infoPlist["CFBundleDisplayName"] as? String)
        ?? (infoPlist["CFBundleName"] as? String)
        ?? appBundleId
    let cleanAppName = appDisplayName.replacingOccurrences(of: "/", with: "-")
        .replacingOccurrences(of: ":", with: "-")
    let finalIpaName = "\(cleanAppName)_\(appVersion).ipa"
    let finalIpaUrl = tempDir.appendingPathComponent(finalIpaName)
    if FileManager.default.fileExists(atPath: finalIpaUrl.path) {
        try? FileManager.default.removeItem(at: finalIpaUrl)
    }
    try? FileManager.default.moveItem(at: destinationUrl, to: finalIpaUrl)
    destinationUrl = finalIpaUrl
    print("IPA renamed to \(finalIpaName)")
    #endif

    appData.appBundleID = appBundleId
    appData.appVersion = appVersion
    
    #if !PREVENT_UI
    let finalURL = "https://api.palera.in/genPlist?bundleid=\(appBundleId)&name=\(appBundleId)&version=\(appVersion)&fetchurl=http://127.0.0.1:9090/signed.ipa"
    let installURL = "itms-services://?action=download-manifest&url=" + finalURL.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
    
    DispatchQueue.global(qos: .background).async {
        let server = Server()

        server.route(.GET, "signed.ipa", { _ in
            print("Serving signed.ipa")
            let signedIPAData = try Data(contentsOf: destinationUrl)
            return HTTPResponse(body: signedIPAData)
        })

        server.route(.GET, "install", { _ in
            print("Serving install page")
            appData.hasAppBeenServed = true
            appData.applicationStatus = "Downgraded \(appBundleId) successfully!"
            appData.applicationIcon = "checkmark.circle.fill"
            appData.applicationIconColor = .green
            let installPage = """
            <script type="text/javascript">
                window.location = "\(installURL)"
            </script>
            """
            return HTTPResponse(.ok, headers: ["Content-Type": "text/html"], content: installPage)
        })
        
        do {
            try server.start(port: 9090)
            print("Server has started listening on port 9090")
        } catch {
            print("Failed to start server: \(error)")
        }
        print("Server has started listening")
        
        #if os(iOS)
        DispatchQueue.main.async {
            print("Requesting app install")
            let majoriOSVersion = Int(UIDevice.current.systemVersion.components(separatedBy: ".").first!)!
            if majoriOSVersion >= 18 {
                // iOS 18+ ( idk why this is needed but it seems to fix it for some people )
                let safariView = SafariWebView(url: URL(string: "http://127.0.0.1:9090/install")!)
                UIApplication.shared.windows.first?.rootViewController?.present(UIHostingController(rootView: safariView), animated: true, completion: nil)
            } else {
                // iOS 17-
                UIApplication.shared.open(URL(string: installURL)!)
            }
        }
        #else
        print("App downloaded to: \(destinationUrl.path)")
        DispatchQueue.main.async {
            appData.applicationStatus = "Downloaded to ~/Downloads/\(destinationUrl.lastPathComponent)"
            appData.applicationIcon = "checkmark.circle.fill"
            appData.applicationIconColor = .green
        }
        #endif
        
        while server.isRunning {
            sleep(1)
        }
        print("Server has stopped")
    }
    #else
    print("UI/Server features (Telegraph/Zip) are disabled in this build.")
    #endif
}

func promptForVersionId(appId: String, versionIds: [String], ipaTool: IPATool) async {
    #if os(iOS)
    let isiPad = UIDevice.current.userInterfaceIdiom == .pad
    let alert = UIAlertController(title: "Enter version ID", message: "Select a version to downgrade to", preferredStyle: isiPad ? .alert : .actionSheet)
    for versionId in versionIds {
        alert.addAction(UIAlertAction(title: versionId, style: .default, handler: { _ in
            Task {
                await downgradeAppToVersion(appId: appId, versionId: versionId, ipaTool: ipaTool)
            }
        }))
    }
    alert.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
    if let rootVC = UIApplication.shared.windows.first?.rootViewController {
        rootVC.present(alert, animated: true, completion: nil)
    }
    #else
    print("Available versions: \(versionIds)")
    // En macOS/CLI, esto se manejaría de forma interactiva en la terminal o mediante la UI de macOS.
    #endif
}

func showAlert(title: String, message: String) {
    #if os(iOS)
    let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "OK", style: .default, handler: nil))
    UIApplication.shared.windows.first?.rootViewController?.present(alert, animated: true, completion: nil)
    #else
    print("Alert [\(title)]: \(message)")
    #endif
}

func getAllAppVersionIdsFromServer(appId: String, ipaTool: IPATool, rawFallbackIds: [String] = []) {
    let appData = AppData.shared
    let serverURL = "https://apis.bilin.eu.org/history/"
    guard let url = URL(string: "\(serverURL)\(appId)") else {
        print("Invalid URL for history server")
        return
    }
    
    var request = URLRequest(url: url)
    request.timeoutInterval = 10.0 // 10 segundos de timeout
    
    let task = URLSession.shared.dataTask(with: request) { data, response, error in
        if let error = error {
            print("Server history request failed: \(error.localizedDescription)")
            DispatchQueue.main.async {
                // Si el servidor falla, usamos los IDs crudos obtenidos de ipatool
                appData.availableVersions = rawFallbackIds.map { ["version": "Version", "id": $0] }
                appData.applicationStatus = "Server unreachable. Using raw IDs."
            }
            return
        }
        
        guard let data = data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let versionData = json["data"] as? [[String: Any]] else {
            print("Failed to parse JSON from history server")
            DispatchQueue.main.async {
                appData.availableVersions = rawFallbackIds.map { ["version": "Version", "id": $0] }
                appData.applicationStatus = "Parsing error or no data. Using raw IDs."
            }
            return
        }
        
        DispatchQueue.main.async {
            appData.availableVersions = versionData.map { [
                "version": "\($0["bundle_version"] ?? "Unknown")",
                "id": "\($0["external_identifier"] ?? "")"
            ] }
            
            #if os(iOS)
            let isiPad = UIDevice.current.userInterfaceIdiom == .pad
            let alert = UIAlertController(title: "Select a version", message: "Select a version to downgrade to", preferredStyle: isiPad ? .alert : .actionSheet)
            for version in appData.availableVersions {
                alert.addAction(UIAlertAction(title: "\(version["version"]!)", style: .default, handler: { _ in
                    Task {
                        await downgradeAppToVersion(appId: appId, versionId: version["id"]!, ipaTool: ipaTool)
                    }
                }))
            }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
            if let rootVC = UIApplication.shared.windows.first?.rootViewController {
                rootVC.present(alert, animated: true, completion: nil)
            }
            #else
            print("History loaded successfully.")
            #endif
        }
    }
    task.resume()
}

func downgradeApp(appId: String, ipaTool: IPATool) async {
    let versionIds = await ipaTool.getVersionIDList(appId: appId)
    
    #if os(iOS)
    let isiPad = UIDevice.current.userInterfaceIdiom == .pad
    let alert = UIAlertController(title: "Version ID", message: "Do you want to enter the version ID manually or request the list of version IDs from the server?", preferredStyle: isiPad ? .alert : .actionSheet)
    alert.addAction(UIAlertAction(title: "Manual", style: .default, handler: { _ in
        Task {
            await promptForVersionId(appId: appId, versionIds: versionIds, ipaTool: ipaTool)
        }
    }))
    alert.addAction(UIAlertAction(title: "Server", style: .default, handler: { _ in
        getAllAppVersionIdsFromServer(appId: appId, ipaTool: ipaTool, rawFallbackIds: versionIds)
    }))
    alert.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
    if let rootVC = UIApplication.shared.windows.first?.rootViewController {
        rootVC.present(alert, animated: true, completion: nil)
    }
    #else
    print("Requesting versions from server with local fallback...")
    // Guardamos los IDs locales de inmediato para que el selector se llene si algo falla
    DispatchQueue.main.async {
        AppData.shared.availableVersions = versionIds.map { ["version": "ID", "id": $0] }
    }
    getAllAppVersionIdsFromServer(appId: appId, ipaTool: ipaTool, rawFallbackIds: versionIds)
    #endif
}
