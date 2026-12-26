import SwiftUI

/// In-app help: renders the bundled `HELP.md` (added to both app targets as a
/// resource). A small block parser keeps the dependency count at zero —
/// headings, paragraphs, bullets, fenced code and rules are all it needs for
/// a doc like ours.
struct HelpView: View {
    #if os(macOS)
    @Environment(\.dismissWindow) private var dismissWindow
    #else
    @Environment(\.dismiss) private var dismiss
    #endif

    var body: some View {
        NavigationStack {
            ScrollView {
                MarkdownDocumentView(text: Self.bundledHelp())
                    .padding(20)
                    .frame(maxWidth: 760, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
            #if os(macOS)
            .frame(minWidth: 680, idealWidth: 760, minHeight: 640, idealHeight: 760)
            #endif
            .navigationTitle("Help")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { close() }
                }
            }
        }
    }

    static func bundledHelp() -> String {
        if let url = Bundle.main.url(forResource: "HELP", withExtension: "md"),
           let text = try? String(contentsOf: url, encoding: .utf8)
        {
            return text
        }
        return """
        # Help

        The bundled help document could not be found. It ships with the app as
        `HELP.md`; reinstall or rebuild from source to restore it.
        """
    }

    /// Window on macOS, sheet on iOS/iPadOS.
    private func close() {
        #if os(macOS)
        dismissWindow()
        #else
        dismiss()
        #endif
    }
}

// MARK: - Minimal markdown rendering

enum MarkdownBlock: Identifiable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case bullets([String])
    case code([String])
    case rule

    private var identity: String {
        switch self {
        case .heading(_, let text): return "h\(text.hashValue)"
        case .paragraph(let text): return "p\(text.hashValue)"
        case .bullets(let items): return "b\(items.joined().hashValue)"
        case .code(let lines): return "c\(lines.joined().hashValue)"
        case .rule: return "r"
        }
    }

    var id: String { identity }
}

/// Parses the subset of markdown HELP.md uses into renderable blocks.
enum MarkdownParser {
    static func blocks(from text: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var bullets: [String] = []
        var code: [String]? = nil
        var inCodeFence = false

        func flushParagraph() {
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: " ")))
                paragraph = []
            }
        }
        func flushBullets() {
            if !bullets.isEmpty {
                blocks.append(.bullets(bullets))
                bullets = []
            }
        }

        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if line.hasPrefix("```") {
                if inCodeFence {
                    if let code {
                        blocks.append(.code(code))
                    }
                    code = nil
                    inCodeFence = false
                } else {
                    flushParagraph()
                    flushBullets()
                    inCodeFence = true
                    code = []
                }
                continue
            }
            if inCodeFence {
                code?.append(rawLine)
                continue
            }

            if line.isEmpty {
                flushParagraph()
                flushBullets()
                continue
            }
            if line == "---" || line == "***" {
                flushParagraph()
                flushBullets()
                blocks.append(.rule)
                continue
            }
            if line.hasPrefix("#") {
                flushParagraph()
                flushBullets()
                let level = line.prefix(while: { $0 == "#" }).count
                let title = line.drop(while: { $0 == "#" || $0 == " " })
                blocks.append(.heading(level: min(level, 3), text: String(title)))
                continue
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                flushParagraph()
                bullets.append(String(line.dropFirst(2)))
                continue
            }
            flushBullets()
            paragraph.append(line)
        }
        if inCodeFence, let code {
            blocks.append(.code(code))
        }
        flushParagraph()
        flushBullets()
        return blocks
    }
}

struct MarkdownDocumentView: View {
    var text: String

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            ForEach(MarkdownParser.blocks(from: text)) { block in
                switch block {
                case .heading(let level, let content):
                    heading(level, content)
                        .padding(.top, level == 1 ? 4 : 10)
                case .paragraph(let content):
                    inline(content)
                        .fixedSize(horizontal: false, vertical: true)
                case .bullets(let items):
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("•")
                                    .foregroundStyle(.secondary)
                                inline(item)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                case .code(let lines):
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(lines.joined(separator: "\n"))
                            .font(.system(.caption, design: .monospaced))
                            .padding(10)
                    }
                    .background(
                        Color.secondary.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 8))
                case .rule:
                    Divider()
                }
            }
        }
    }

    @ViewBuilder
    private func heading(_ level: Int, _ content: String) -> some View {
        let attributed = attributedInline(content)
        switch level {
        case 1:
            Text(attributed).font(.title.bold())
        case 2:
            Text(attributed).font(.title2.weight(.semibold))
        default:
            Text(attributed).font(.headline)
        }
    }

    private func inline(_ content: String) -> some View {
        Text(attributedInline(content))
    }

    /// Inline markdown (bold, italic, code, links) without block parsing.
    private func attributedInline(_ content: String) -> AttributedString {
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        return (try? AttributedString(markdown: content, options: options))
            ?? AttributedString(content)
    }
}