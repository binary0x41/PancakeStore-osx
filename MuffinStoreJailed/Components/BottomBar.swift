//
//  BottomBar.swift
//  PancakeStore
//
//  Created by lunginspector on 2/24/26.
//

import SwiftUI
import PartyUI

struct BottomBar: View {
    @EnvironmentObject var appData: AppData
    
    var body: some View {
        VStack {
            // i hate this.
            if !appData.isAuthenticated {
                Button(action: {
                    Haptic.shared.play(.soft)
                    Task {
                        if appData.appleId.isEmpty || appData.password.isEmpty {
                            Alertinator.shared.alert(title: "No Apple ID details were input!", body: "Please type both your Apple ID email address & password, then try again.")
                        } else {
                            if appData.code.isEmpty {
                                appData.ipaTool = IPATool(appleId: appData.appleId, password: appData.password)
                                let ret = await appData.ipaTool?.authenticate(requestCode: true)
                                if ret == true {
                                    appData.isAuthenticated = true
                                    appData.applicationStatus = "Ready to Downgrade!"
                                    appData.applicationIcon = "checkmark.circle.fill"
                                    appData.applicationIconColor = .primary
                                } else {
                                    appData.hasSent2FACode = true
                                }
                                return
                            }
                            let finalPassword = appData.password + appData.code
                            appData.ipaTool = IPATool(appleId: appData.appleId, password: finalPassword)
                            let ret = await appData.ipaTool?.authenticate()
                            appData.isAuthenticated = ret ?? false
                            
                            if appData.isAuthenticated {
                                appData.applicationStatus = "Ready to Downgrade!"
                                appData.applicationIcon = "checkmark.circle.fill"
                                appData.applicationIconColor = .primary
                            }
                        }
                    }
                }) {
                    if appData.hasSent2FACode {
                        ButtonLabel(text: "Log In", icon: "arrow.right")
                    } else {
                        ButtonLabel(text: "Send 2FA Code", icon: "key")
                    }
                }
                .buttonStyle(GlassyButtonStyle(isDisabled: appData.hasSent2FACode ? appData.code.isEmpty : false, isMaterialButton: true))
            } else {
                if appData.isDowngrading {
                    #if os(macOS)
                    Button(action: {
                        // Resetear el estado para buscar una nueva app
                        appData.isDowngrading = false
                        appData.hasAppBeenServed = false
                        appData.appLink = ""
                        appData.appBundleID = ""
                        appData.appVersion = ""
                        appData.availableVersions = []
                        appData.selectedVersionId = ""
                        appData.applicationStatus = "Ready to Downgrade!"
                        appData.applicationIcon = "checkmark.circle.fill"
                        appData.applicationIconColor = .primary
                    }) {
                        ButtonLabel(text: "Search New App", icon: "magnifyingglass")
                    }
                    .buttonStyle(GlassyButtonStyle(isMaterialButton: true))
                    #else
                    Button(action: {
                        Haptic.shared.play(.soft)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            #if os(iOS)
                            LSApplicationWorkspace.default().openApplication(withBundleID: "com.jbdotparty.PancakeStore2")
                            #else
                            print("Open Application is only supported on iOS")
                            #endif
                        }
                    }) {
                        ButtonLabel(text: "Open App", icon: "arrow.up.forward.app")
                    }
                    .buttonStyle(GlassyButtonStyle(isDisabled: !appData.hasAppBeenServed, isMaterialButton: true))
                    Button(action: {
                        Haptic.shared.play(.heavy)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            exitinator()
                        }
                    }) {
                        ButtonLabel(text: "Go to Home Screen", icon: "house")
                    }
                    .buttonStyle(GlassyButtonStyle(isDisabled: !appData.hasAppBeenServed, color: .blue, isMaterialButton: true))
                    #endif
                } else {
                    Button(action: {
                        Haptic.shared.play(.soft)
                            Task {
                                if appData.appLink.isEmpty {
                                    return
                                }
                                var appLinkParsed = appData.appLink
                                appLinkParsed = appLinkParsed.components(separatedBy: "id").last ?? ""
                                for char in appLinkParsed {
                                    if !char.isNumber {
                                        appLinkParsed = String(appLinkParsed.prefix(upTo: appLinkParsed.firstIndex(of: char)!))
                                        break
                                    }
                                }
                                print("App ID: \(appLinkParsed)")
                                appData.isDowngrading = true
                                if let tool = appData.ipaTool {
                                    await downgradeApp(appId: appLinkParsed, ipaTool: tool)
                                }
                                appData.applicationStatus = "Downgrading Application..."
                                appData.applicationIcon = "showMeProgressPlease"
                            }
                    }) {
                        ButtonLabel(text: "Downgrade App", icon: "arrow.down")
                    }
                    .buttonStyle(GlassyButtonStyle(isMaterialButton: true))
                    
                    Button(action: {
                        Haptic.shared.play(.heavy)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            appData.isAuthenticated = false
                            EncryptedKeychainWrapper.nuke()
                            EncryptedKeychainWrapper.generateAndStoreKey()
                            sleep(3)
                            exitinator()
                        }
                    }) {
                        ButtonLabel(text: "Log Out & Exit", icon: "xmark")
                    }
                    .buttonStyle(GlassyButtonStyle(color: .red, isMaterialButton: true))
                }
            }
        }
    }
}
