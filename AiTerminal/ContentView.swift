//
//  ContentView.swift
//  AiTerminal
//
//  Created by ByteDance on 2026/11/19.
//

#if !os(macOS)
import SwiftUI

struct ContentView: View {
    @State private var history: [String] = []
    @State private var input = ""

    var body: some View {
        VStack(spacing: 12) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(history.indices, id: \.self) { index in
                        Text(verbatim: history[index])
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .font(.system(.body, design: .monospaced))
            }

            TextField("Enter text", text: $input)
                .onSubmit(submit)
        }
        .padding()
        .frame(minWidth: 320, minHeight: 220)
    }

    private func submit() {
        guard input.contains(where: { !$0.isWhitespace }) else { return }

        history.append(input)
        input = ""
    }
}

#Preview {
    ContentView()
}
#endif
