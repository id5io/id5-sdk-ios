import SwiftUI
import ID5SDKCore

struct ContentView: View {
    @ObservedObject var viewModel: ID5ViewModel
    @State private var traceEnabled: Bool = ID5SDK.traceEnabled
    @State private var settingsOpen = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Status") {
                    statusRow()
                }
                if case .ready(let id) = viewModel.state {
                    DisclosureGroup("ID details") {
                        idDetails(id)
                    }
                    DisclosureGroup("EIDs (\(id.eids.count))") {
                        eidsList(id)
                    }
                }
            }
            .navigationTitle("ID5 Sample")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        viewModel.refresh()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Refresh")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        settingsOpen = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                    .sheet(isPresented: $settingsOpen) {
                        settingsPopover
                            .presentationDetents([.height(160)])
                            .presentationDragIndicator(.visible)
                    }
                }
            }
            .onChange(of: traceEnabled) { newValue in
                ID5SDK.traceEnabled = newValue
            }
        }
    }

    private var settingsPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Trace requests", isOn: $traceEnabled)
                .toggleStyle(.switch)
            Divider()
            LabeledContent("SDK") {
                Text("v\(ID5SDK.version)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(minWidth: 260)
    }

    @ViewBuilder private func statusRow() -> some View {
        switch viewModel.state {
        case .waiting:
            HStack {
                ProgressView()
                Text("Waiting for ID5 ...")
            }
        case .ready(let id):
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(id.isFromCache ? "Ready (cached)" : "Ready (fresh)")
                        .font(.headline)
                }
                Text(id.userId)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
        case .noId(let reason):
            HStack {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.orange)
                Text("No ID: \(reason.rawValue)").font(.headline)
            }
        case .error(let error):
            HStack(alignment: .top) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                VStack(alignment: .leading) {
                    Text("Error").font(.headline)
                    Text(String(describing: error))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private func idDetails(_ id: ID5Id) -> some View {
        labeledMono("ID5ID", id.userId)
        labeledMono("Signature", id.signature)
        LabeledContent("FromCache", value: id.isFromCache.description)
        LabeledContent("CreatedAt", value: id.createdAt.formatted())
        LabeledContent("FetchedAt", value: id.fetchedAt.formatted())
        LabeledContent("ExpiresAt", value: id.expiresAt.formatted())
    }

    @ViewBuilder private func labeledMono(_ label: String, _ value: String) -> some View {
        LabeledContent(label) {
            Text(value)
                .font(.system(.caption2, design: .monospaced))
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .multilineTextAlignment(.trailing)
        }
    }

    @ViewBuilder private func eidsList(_ id: ID5Id) -> some View {
        ForEach(id.eids.keys.sorted(), id: \.self) { name in
            DisclosureGroup(name) {
                Text(prettyJSON(id.eids[name] ?? Data()))
                    .font(.system(.caption2, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
    }

    private func prettyJSON(_ data: Data) -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: pretty, encoding: .utf8)
        else { return String(data: data, encoding: .utf8) ?? "<binary>" }
        return str
    }
}

private final class PreviewProvider: ID5IdProvider {
      var recentId5Id: ID5Id?
      private let onAttach: (ID5IdListener) -> Void

      init(onAttach: @escaping (ID5IdListener) -> Void) {
          self.onAttach = onAttach
      }

      func addListener(_ listener: ID5IdListener) { onAttach(listener) }
      func addListener(_ listener: ID5IdListener, executeOn queue: DispatchQueue) {
          onAttach(listener)
      }
      func removeListener(_ listener: ID5IdListener) {}
      func refreshNow() {}
      func stop() {}
  }

  private func previewId() -> ID5Id {
      ID5Id(
          userId: "ID5*preview-uid-1234",
          signature: "ID5+preview-sig",
          isFromCache: false,
          createdAt: .now,
          fetchedAt: .now,
          expiresAt: .now.addingTimeInterval(2 * 60 * 60),
          eids: [
              "id5id": Data(#"{"source":"id5-sync.com","uids":[{"id":"preview"}]}"#.utf8),
              "other-id": Data(#"{"source":"id5-sync.com","uids":[{"id":"preview"}]}"#.utf8)
          ]
      )
  }

  private struct PreviewError: LocalizedError {
      let errorDescription: String?
  }

  #Preview("Waiting") {
      ContentView(viewModel: ID5ViewModel(
          provider: PreviewProvider { _ in  }
      ))
  }

  #Preview("Ready") {
      ContentView(viewModel: ID5ViewModel(
          provider: PreviewProvider { listener in
              listener.onId5IdReady(previewId())
          }
      ))
  }

  #Preview("NoId") {
      ContentView(viewModel: ID5ViewModel(
          provider: PreviewProvider { listener in
              listener.onNoId(.noConsent)
          }
      ))
  }

  #Preview("Error") {
      ContentView(viewModel: ID5ViewModel(
          provider: PreviewProvider { listener in
              listener.onError(PreviewError(errorDescription: "Network unreachable"))
          }
      ))
  }
