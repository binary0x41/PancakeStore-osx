import Foundation
import SwiftUI

var pipe = Pipe()
var sema = DispatchSemaphore(value: 0)
var weOnADebugBuild: Bool = false

let validCommands = ["login", "downgrade", "--help", "-h"]
let arguments = CommandLine.arguments

// Solo entramos al CLI si el SEGUNDO argumento es un comando válido de PancakeStore
if arguments.count > 1 && validCommands.contains(arguments[1]) {
    await PancakeStoreCLI.main()
} else {
    MuffinStoreJailedApp.main()
}

struct PancakeStoreCLI {
    static func main() async {
        let arguments = CommandLine.arguments
        print("--- PancakeStore CLI ---")
        if arguments.count < 2 {
            printUsage()
            return
        }
        
        let command = arguments[1]
        
        switch command {
        case "login":
            await handleLogin()
        case "downgrade":
            if arguments.count < 3 {
                print("Error: Se requiere el enlace de la App Store o el ID de la App.")
                return
            }
            let appIdentifier = arguments[2]
            await handleDowngrade(appIdentifier: appIdentifier)
        case "--help", "-h":
            printUsage()
        default:
            print("Comando desconocido: \(command)")
            printUsage()
        }
    }
    
    static func printUsage() {
        print("""
        Uso: pancakestore <comando> [opciones]
        
        Comandos:
          login              Inicia sesión con tu Apple ID (soporta 2FA)
          downgrade <id>     Inicia el proceso de degradación de una App (ID o Link)
          --help             Muestra esta ayuda
        """)
    }
    
    static func handleLogin() async {
        print("Apple ID: ", terminator: "")
        guard let appleId = readLine(), !appleId.isEmpty else { return }
        
        print("Password: ", terminator: "")
        guard let password = readLine(), !password.isEmpty else { return }
        
        let ipaTool = IPATool(appleId: appleId, password: password)
        print("Enviando código 2FA...")
        _ = await ipaTool.authenticate(requestCode: true)
        
        print("Introduce el código 2FA: ", terminator: "")
        guard let code = readLine(), !code.isEmpty else { return }
        
        let finalPassword = password + code
        let finalIpaTool = IPATool(appleId: appleId, password: finalPassword)
        let success = await finalIpaTool.authenticate()
        
        if success {
            print("Autenticación completada con éxito.")
        } else {
            print("Error en la autenticación.")
        }
    }
    
    static func handleDowngrade(appIdentifier: String) async {
        // Cargar info de autenticación guardada si existe
        let appleId = "" // Esto debería cargarse del Keychain
        let password = "" // Esto debería cargarse del Keychain
        
        let ipaTool = IPATool(appleId: appleId, password: password)
        let authenticated = await ipaTool.authenticate()
        if !authenticated {
            print("Error: No se ha iniciado sesión o la sesión ha expirado. Ejecuta 'login' primero.")
            return
        }
        
        var appId = appIdentifier
        if appId.contains("id") {
            appId = appId.components(separatedBy: "id").last ?? appId
            if let firstNonDigit = appId.firstIndex(where: { !$0.isNumber }) {
                appId = String(appId.prefix(upTo: firstNonDigit))
            }
        }
        
        print("Buscando versiones para la App ID: \(appId)...")
        let versionIds = await ipaTool.getVersionIDList(appId: appId)
        
        if versionIds.isEmpty {
            print("No se encontraron versiones disponibles.")
            return
        }
        
        // Intentar obtener nombres de versión del servidor
        print("Consultando servidor de historial de versiones...")
        var versions: [(name: String, id: String)] = []
        
        let serverURL = "https://apis.bilin.eu.org/history/\(appId)"
        if let url = URL(string: serverURL) {
            var request = URLRequest(url: url)
            request.timeoutInterval = 10.0
            
            do {
                let (data, _) = try await URLSession.shared.data(for: request)
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let versionData = json["data"] as? [[String: Any]] {
                    versions = versionData.compactMap { entry in
                        guard let versionName = entry["bundle_version"] as? String,
                              let externalId = entry["external_identifier"] else { return nil }
                        return (name: versionName, id: "\(externalId)")
                    }
                }
            } catch {
                print("No se pudo conectar al servidor de historial: \(error.localizedDescription)")
            }
        }
        
        // Si tenemos versiones del servidor, mostrar con nombre
        if !versions.isEmpty {
            // Mostrar las más recientes primero
            let reversed = Array(versions.reversed())
            print("\nVersiones disponibles:")
            for (index, version) in reversed.enumerated() {
                print("[\(index)] \(version.name) (ID: \(version.id))")
            }
            
            print("\nSelecciona el índice de la versión a descargar: ", terminator: "")
            guard let input = readLine(), let index = Int(input), index >= 0, index < reversed.count else {
                print("Selección inválida.")
                return
            }
            
            let selected = reversed[index]
            print("Iniciando descarga de \(selected.name) (ID: \(selected.id))...")
            await downgradeAppToVersion(appId: appId, versionId: selected.id, ipaTool: ipaTool)
        } else {
            // Fallback: mostrar IDs crudos (últimos primero)
            print("\nNo se pudieron obtener nombres de versión. Mostrando IDs:")
            let reversed = Array(versionIds.reversed())
            for (index, vId) in reversed.enumerated() {
                print("[\(index)] ID: \(vId)")
            }
            
            print("\nSelecciona el índice de la versión a descargar: ", terminator: "")
            guard let input = readLine(), let index = Int(input), index >= 0, index < reversed.count else {
                print("Selección inválida.")
                return
            }
            
            let selectedVersion = reversed[index]
            print("Iniciando descarga de la versión \(selectedVersion)...")
            await downgradeAppToVersion(appId: appId, versionId: selectedVersion, ipaTool: ipaTool)
        }
        print("\nProceso finalizado.")
    }
}
