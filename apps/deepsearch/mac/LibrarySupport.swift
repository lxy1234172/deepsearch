import AppKit

enum LibraryReadError: Error {
  case resourcesUnavailable
  case invalidResponse
}

/// Launches `run.mjs` from the packaged runtime for one local library read.
func makeDeepSearchTask() throws -> Process {
  guard let resources = Bundle.main.resourceURL else { throw LibraryReadError.resourcesUnavailable }
  let root = resources.appendingPathComponent("runtime")
  let task = Process()
  task.executableURL = resources.appendingPathComponent("bin/node")
  task.arguments = [root.appendingPathComponent("apps/deepsearch/run.mjs").path]
  task.currentDirectoryURL = root
  return task
}

/// A paper record returned by the local library bridge.
struct LibraryPaper: Decodable {
  let id: String
  let title: String
  let authors: [String]
  let year: String
  let source: String
}

/// A paper and its saved content summary. A paper can exist before a summary is saved.
struct PaperDetails: Decodable {
  struct Summary: Decodable {
    let content: String
    let coverage: String?
    let evidence: String?
  }

  let paper: LibraryPaper
  let summary: Summary?
}

/// A stored relation with endpoints already resolved to canonical paper IDs.
struct LibraryRelation: Decodable {
  let kind: String
  let from: String
  let to: String
  let author: String?
  let evidence: String?
}

/// The papers and relations of the whole library in one reply.
struct LibraryGraph: Decodable {
  let papers: [LibraryPaper]
  let relations: [LibraryRelation]
}

/// A saved content summary keyed by canonical paper ID.
struct LibrarySummary: Decodable {
  let paperId: String
  let content: String
  let coverage: String?
  let evidence: String?
}

/// The papers and saved content summaries of the whole library in one reply.
struct LibrarySummaries: Decodable {
  let papers: [LibraryPaper]
  let summaries: [LibrarySummary]
}

private struct LibraryReply<Value: Decodable>: Decodable {
  let type: String
  let value: Value
}

/// Runs one `run.mjs` library read and decodes its reply back on the main queue.
final class LibraryReader {
  private let queue = DispatchQueue(label: "org.coursework.deepsearch.library")

  func read<Value: Decodable>(
    _ mode: String, fields: [String: String] = [:], completion: @escaping @MainActor (Result<Value, Error>) -> Void
  ) {
    queue.async {
      let result = Result {
        var request = fields
        request["mode"] = mode
        let data = try JSONEncoder().encode(request)
        let task = try makeDeepSearchTask()
        let input = Pipe()
        let output = Pipe()
        task.standardInput = input
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        try task.run()
        defer { task.waitUntilExit() }
        do {
          try input.fileHandleForWriting.write(contentsOf: data)
          try input.fileHandleForWriting.close()
        } catch {
          if task.isRunning { task.terminate() }
          throw error
        }
        let response = try output.fileHandleForReading.readToEnd() ?? Data()
        let reply = try JSONDecoder().decode(LibraryReply<Value>.self, from: response)
        guard reply.type == mode else { throw LibraryReadError.invalidResponse }
        return reply.value
      }
      DispatchQueue.main.async { completion(result) }
    }
  }
}

/// Renders a paper's metadata, source, and summary as the shared detail text.
func paperDetailText(_ entry: PaperDetails) -> NSAttributedString {
  let paper = entry.paper
  let text = NSMutableAttributedString()
  appendLibraryText(paper.title + "\n", to: text, font: .systemFont(ofSize: 18, weight: .semibold))
  let metadata = ([paper.year].filter { !$0.isEmpty } + paper.authors).joined(separator: " · ")
  appendLibraryText(metadata + "\n\n", to: text, color: .secondaryLabelColor)
  appendLibraryText("论文来源\n", to: text, font: .systemFont(ofSize: 13, weight: .semibold))
  appendLibraryText(paper.source + "\n\n", to: text, links: true)
  appendLibraryText("内容总结\n", to: text, font: .systemFont(ofSize: 13, weight: .semibold))
  if let summary = entry.summary, !summary.content.isEmpty {
    if let coverage = summary.coverage {
      appendLibraryText("资料范围 · \(coverage)\n\n", to: text, color: .secondaryLabelColor)
    }
    appendLibraryText(summary.content, to: text)
    if let evidence = summary.evidence, !evidence.isEmpty {
      appendLibraryText("\n\n总结依据\n", to: text, font: .systemFont(ofSize: 13, weight: .semibold))
      appendLibraryText(evidence, to: text, links: true)
    }
  } else {
    appendLibraryText("这篇论文还没有保存内容总结。", to: text, color: .secondaryLabelColor)
  }
  return text
}

/// A short status or guidance message in the secondary label color.
func libraryMessageText(_ message: String) -> NSAttributedString {
  NSMutableAttributedString(string: message, attributes: [
    .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor,
  ])
}

func appendLibraryText(
  _ value: String, to document: NSMutableAttributedString, font: NSFont = .systemFont(ofSize: 13),
  color: NSColor = .labelColor, links: Bool = false
) {
  let text = NSMutableAttributedString(string: value, attributes: [.font: font, .foregroundColor: color])
  if links, let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
    for match in detector.matches(in: value, range: NSRange(value.startIndex..., in: value)) {
      if let url = match.url, let scheme = url.scheme, ["https", "http"].contains(scheme) {
        text.addAttribute(.link, value: url, range: match.range)
      }
    }
  }
  document.append(text)
}

/// Builds the two-line paper title cell shared by the library tables.
func makePaperCell(_ paper: LibraryPaper) -> NSView {
  let title = NSTextField(wrappingLabelWithString: paper.title)
  title.maximumNumberOfLines = 2
  title.lineBreakMode = .byTruncatingTail
  title.toolTip = paper.title
  let cell = NSTableCellView()
  title.translatesAutoresizingMaskIntoConstraints = false
  cell.addSubview(title)
  NSLayoutConstraint.activate([
    title.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
    title.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
    title.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
  ])
  return cell
}

/// Bezel-bordered scroll wrapper shared by the library windows.
func makeLibraryScrollView(for view: NSView) -> NSScrollView {
  let scroll = NSScrollView()
  scroll.documentView = view
  scroll.hasVerticalScroller = true
  scroll.borderType = .bezelBorder
  return scroll
}
