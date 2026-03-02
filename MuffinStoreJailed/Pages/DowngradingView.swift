//
//  DowngradingView.swift
//  PancakeStore
//
//  Created by lunginspector on 2/24/26.
//

import SwiftUI
import PartyUI

struct DowngradingView: View {
    @EnvironmentObject var appData: AppData
    
    var body: some View {
        Section(header: HeaderLabel(text: "App Info", icon: "info.circle")) {
            LabeledContent {
                if appData.appLink.isEmpty {
                    ProgressView()
                } else {
                    Text(appData.appLink)
                }
            } label: {
                HStack {
                    Image(systemName: "link")
                        .frame(width: 24, alignment: .center)
                    Text("App Store Link")
                }
            }
            .contextMenu {
                Button(action: {
                    PlatformPasteboard.generalString = appData.appLink
                }) {
                    Label("Copy Link", systemImage: "link")
                }
            }
            LabeledContent {
                if appData.appBundleID.isEmpty {
                    ProgressView()
                } else {
                    Text(appData.appBundleID)
                }
            } label: {
                HStack {
                    Image(systemName: "shippingbox")
                        .frame(width: 24, alignment: .center)
                    Text("App Bundle ID")
                }
            }
            LabeledContent {
                if appData.appVersion.isEmpty {
                    ProgressView()
                } else {
                    Text(appData.appVersion)
                }
            } label: {
                HStack {
                    Image(systemName: "arrow.down.app")
                        .frame(width: 24, alignment: .center)
                    Text("Target App Version")
                }
            }
        }
        
        if !appData.availableVersions.isEmpty {
            Section(header: HeaderLabel(text: "Select Version", icon: "list.bullet")) {
                Picker("Available Versions", selection: $appData.selectedVersionId) {
                    Text("Select a version...").tag("")
                    ForEach(appData.availableVersions, id: \.self) { version in
                        Text("\(version["version"] ?? "Unknown") (\(version["id"] ?? ""))")
                            .tag(version["id"] ?? "")
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: appData.selectedVersionId) { newValue in
                    if !newValue.isEmpty {
                        // Iniciar la degradación para la versión seleccionada
                        // Necesitamos acceso a ipaTool.
                        if let ipaTool = appData.ipaTool {
                            var appId = appData.appLink
                            if appId.contains("id") {
                                appId = appId.components(separatedBy: "id").last ?? appId
                                if let firstNonDigit = appId.firstIndex(where: { !$0.isNumber }) {
                                    appId = String(appId.prefix(upTo: firstNonDigit))
                                }
                            }
                            Task {
                                await downgradeAppToVersion(appId: appId, versionId: newValue, ipaTool: ipaTool)
                            }
                        }
                    }
                }
            }
        }
    }
}
