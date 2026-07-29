//
//  MarkdownEditorApp.swift
//  MarkdownEditor
//
//  Created by Juan Carlos on 6/21/25.
//

import SwiftUI

@main
struct MarkdownEditorApp: App {
    var body: some Scene {
        WindowGroup {
            if ProcessInfo.processInfo.arguments.contains("-MarkdownEditorRegressionHarness")
                || ProcessInfo.processInfo.environment["MARKDOWNEDITOR_REGRESSION_HARNESS"] == "1" {
                NavigationView {
                    MarkdownEditorDemo()
                        .navigationBarTitleDisplayMode(.inline)
                }
                .navigationViewStyle(StackNavigationViewStyle())
                .ignoresSafeArea()
            } else {
                NavigationView {
                    DemoListView()
                }
                .navigationViewStyle(StackNavigationViewStyle()) // Force single view on all devices
                .ignoresSafeArea()
            }
        }
    }
}

struct DemoListView: View {
    var body: some View {
        List {
            Section("Markdown Editor Demos") {
                NavigationLink("UIKit API Demo") {
                    MarkdownEditorDemo()
                        .navigationBarTitleDisplayMode(.inline)
                }

                NavigationLink("Streaming Replacement Demo") {
                    StreamingReplacementDemo()
                        .navigationBarTitleDisplayMode(.inline)
                }

                NavigationLink("AI Editing Demo") {
                    AIMarkdownEditingDemo()
                        .navigationBarTitleDisplayMode(.inline)
                        .ignoresSafeArea()
                }
                
                if #available(iOS 17.0, *) {
                    NavigationLink("SwiftUI API Demo") {
                        APIDemo()
                            .navigationBarTitleDisplayMode(.inline)
                    }
                    
                    NavigationLink("Editing State Demo") {
                        EditingStateDemo()
                            .navigationBarTitleDisplayMode(.inline)
                            .ignoresSafeArea()
                    }
                    
                    NavigationLink("OnAppear Test") {
                        OnAppearTestView()
                            .navigationBarTitleDisplayMode(.inline)
                    }
                    
                    NavigationLink("Start With Title Test") {
                        StartWithTitleTestView()
                            .navigationBarTitleDisplayMode(.inline)
                    }
                    
                    NavigationLink("Transparent Background Demo") {
                        TransparentBackgroundDemo()
                            .navigationBarTitleDisplayMode(.inline)
                            .ignoresSafeArea()
                    }
                    
                    NavigationLink("Flexible Embedding Demo") {
                        FlexibleEmbeddingDemo()
                            .navigationBarTitleDisplayMode(.inline)
                            .ignoresSafeArea()
                    }

                    NavigationLink("Custom Command Bar") {
                        CustomCommandBarDemo()
                    }

                    NavigationLink("Companion Column") {
                        CompanionColumnDemo()
                    }
                }
            }

            Section("AIKit") {
                NavigationLink("Settings") {
                    OpenRouterSettingsView()
                }
            }
        }
        .navigationTitle("MarkdownEditor")
    }
}
