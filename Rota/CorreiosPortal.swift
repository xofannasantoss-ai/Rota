import SwiftUI
import WebKit
import UIKit

struct PortalQuery: Identifiable {
    let id = UUID()
    let value: String
}

// Only reads the text rendered by the official site, after the user performs the consulta.
struct CorreiosPortal: View {
    @EnvironmentObject private var store: ParcelStore
    @Environment(\.dismiss) private var dismiss
    let query: String
    @State private var web = WKWebView()
    @State private var resultMessage = ""
    @State private var pasted = ""
    @State private var showPaste = false
    @State private var preview: [RemoteParcel] = []
    @State private var confirming = false
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text("Consulte no portal oficial e toque em Importar histórico. Se houver verificação, conclua-a normalmente.")
                    .font(.caption).foregroundStyle(.secondary).padding(12)
                PortalWeb(web: web, query: query)
                VStack(spacing: 10) {
                    if !resultMessage.isEmpty {
                        Text(resultMessage).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    Button {
                        guard web.url?.scheme == "https", web.url?.host == "rastreamento.correios.com.br" else {
                            resultMessage = "Abra a página de resultados oficial antes de importar."
                            return
                        }
                        web.evaluateJavaScript("document.body.innerText") { value, _ in
                            if let text = value as? String { prepare(text) }
                            else { resultMessage = "Não foi possível ler o resultado." }
                        }
                    } label: {
                        Label("Importar histórico", systemImage: "tray.and.arrow.down").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    HStack {
                        if !query.isEmpty {
                            Button("Copiar consulta") { UIPasteboard.general.string = query }
                        }
                        Button("Colar resultado copiado") { showPaste = true }
                    }.font(.subheadline)
                }
                .padding()
                .background(.regularMaterial)
            }
            .navigationTitle("Correios")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
            .sheet(isPresented: $showPaste) {
                NavigationStack {
                    VStack {
                        Text("Cole o texto do resultado, incluindo o código, os eventos e as datas.").font(.subheadline).foregroundStyle(.secondary)
                        TextEditor(text: $pasted).border(Color.secondary.opacity(0.3))
                        Button("Interpretar resultado") { showPaste = false; prepare(pasted) }.buttonStyle(.glassProminent)
                    }.padding().navigationTitle("Importar texto")
                }
            }
            .confirmationDialog("Importar \(preview.count) encomenda(s)?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Confirmar importação") {
                    let n = store.importRemote(preview)
                    preview = []
                    resultMessage = "\(n) encomenda(s) atualizada(s)."
                }
                Button("Cancelar", role: .cancel) { preview = [] }
            } message: {
                Text(preview.map { "\($0.code): \($0.status.label)" }.joined(separator: "\n"))
            }
        }
    }
    private func prepare(_ text: String) {
        let parsed = PortalParser.parse(text, selectedCode: query)
        if parsed.isEmpty {
            resultMessage = "Não encontrei movimentações com data. Faça a consulta, expanda o histórico e tente novamente."
        } else {
            preview = parsed
            confirming = true
        }
    }
}

struct PortalWeb: UIViewRepresentable {
    let web: WKWebView
    let query: String
    func makeCoordinator() -> Coordinator { Coordinator(query: query) }
    func makeUIView(context: Context) -> WKWebView {
        web.navigationDelegate = context.coordinator
        web.load(URLRequest(url: URL(string: "https://rastreamento.correios.com.br/app/")!))
        return web
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
    final class Coordinator: NSObject, WKNavigationDelegate {
        let query: String
        var prefilled = false
        init(query: String) { self.query = query }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !prefilled, webView.url?.host == "rastreamento.correios.com.br",
                  !query.isEmpty, let bytes = try? JSONEncoder().encode(query), let literal = String(data: bytes, encoding: .utf8) else { return }
            prefilled = true
            // Prefill the user-selected value only. No auto-submit or CAPTCHA automation.
            webView.evaluateJavaScript("""
            (() => {
              const inputs = Array.from(document.querySelectorAll('input'));
              const field = inputs.find(i => /AA123456785BR|CPF|rastreio/i.test(i.placeholder || '') && !/captcha/i.test(i.id || ''));
              if (!field) return false;
              field.value = \(literal);
              field.dispatchEvent(new Event('input', {bubbles:true}));
              field.dispatchEvent(new Event('change', {bubbles:true}));
              return true;
            })()
            """)
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url, url.scheme == "https",
                  let host = url.host, host == "correios.com.br" || host.hasSuffix(".correios.com.br") else {
                decisionHandler(.cancel); return
            }
            decisionHandler(.allow)
        }
    }
}

