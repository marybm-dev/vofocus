import Foundation

/// Turns the runner's JSON UI tree into a short, indented outline an agent can read:
///
///     application "VOFocus Demo"
///       staticText "Create Account" [16,78,96,42]
///       button "Continue" #submit [16,186,54,24]
///
/// Containers with no identifier, label or value are left out and their children
/// moved up, which removes most of the noise. The on-screen keyboard is left out too
/// unless asked for, and a `Filter` narrows the outline further.
public enum TreeFormatter {
    struct Node: Decodable {
        let type: String
        let identifier: String?
        let label: String?
        let value: String?
        let frame: [Double]
        var children: [Node]?
    }

    /// What to show. Empty shows the whole screen (without the keyboard).
    public struct Filter: Sendable, Equatable {
        /// Only the part under the first element with this label or identifier.
        public var within: String?
        /// Only elements whose label, identifier or value contains this, ignoring case.
        public var contains: String?
        /// Only elements of this type, such as "button" or "cell".
        public var type: String?
        /// Include the on-screen keyboard's keys.
        public var keyboard: Bool
        /// Only this many levels of the outline (1: just the top element), each cut-off
        /// element saying how many more are inside it. Nil for all.
        public var depth: Int?

        public init(
            within: String? = nil, contains: String? = nil, type: String? = nil, keyboard: Bool = false, depth: Int? = nil
        ) {
            func clean(_ text: String?) -> String? {
                guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
                return text
            }
            self.within = clean(within)
            self.contains = clean(contains)
            self.type = clean(type)
            self.keyboard = keyboard
            self.depth = depth.map { max(1, $0) }
        }
    }

    public static func outline(fromJSON data: Data, filter: Filter = Filter()) throws -> String {
        var root = try JSONDecoder().decode(Node.self, from: data)
        var notes: [String] = []

        if !filter.keyboard, let pruned = withoutKeyboard(root) {
            root = pruned
            // Within a section it would only be noise.
            if filter.within == nil {
                notes.append("(The on-screen keyboard is left out; pass keyboard: true to see its keys.)")
            }
        }
        if let within = filter.within {
            guard let section = find(within, in: root) else {
                return "No element is labeled or identified \"\(within)\". Call ui_tree without within to see the screen."
            }
            root = section
        }
        if filter.contains != nil || filter.type != nil {
            guard let matched = keepingMatches(root, filter) else {
                var what: [String] = []
                if let type = filter.type { what.append("of type \(type)") }
                if let contains = filter.contains { what.append("containing \"\(contains)\"") }
                let place = filter.within.map { " in \"\($0)\"" } ?? ""
                return "No element \(what.joined(separator: " "))\(place). Call ui_tree with less filtering to see more."
            }
            root = matched
        }

        var lines: [String] = []
        let matching = filter.contains != nil || filter.type != nil
        let style = Style(shorten: filter.within == nil && !matching, fold: !matching, maxDepth: filter.depth)
        append(root, depth: 0, style: style, to: &lines)
        return (lines + notes).joined(separator: "\n")
    }

    /// A run of more siblings of one type than this is shortened to its first
    /// `shortenedTo` in the whole-screen outline (a filtered one shows them all).
    static let longRun = 30
    static let shortenedTo = 10

    struct Style {
        /// Shorten long runs of one type.
        var shorten = false
        /// Leave out the texts and images inside a labeled button, cell or link: VoiceOver
        /// reads it as one element, by its own label.
        var fold = false
        /// Outline levels to show.
        var maxDepth: Int?
    }

    static let readAsOne: Set<String> = ["button", "cell", "link"]
    static let partsOfALabel: Set<String> = ["staticText", "image", "other"]

    private static func isNoise(_ node: Node) -> Bool {
        node.identifier == nil && node.label == nil && node.value == nil
            && ["other", "window", "scrollView"].contains(node.type)
    }

    /// Only text and pictures, with nothing anyone could operate on its own.
    private static func isOnlyLabel(_ node: Node) -> Bool {
        // An image's identifier is usually its symbol's name (#sun.max.fill), not a handle.
        partsOfALabel.contains(node.type) && (node.identifier == nil || node.type == "image")
            && (node.children ?? []).allSatisfy(isOnlyLabel)
    }

    /// The children worth showing.
    private static func shownChildren(of node: Node, _ style: Style) -> [Node] {
        let children = node.children ?? []
        if style.fold, node.label != nil, readAsOne.contains(node.type) {
            return children.filter { child in
                // The same control nested inside itself: unlabeled, over the same area.
                let sameControl = child.label == nil && child.identifier == nil && child.value == nil
                    && child.frame.count == 4 && node.frame.count == 4
                    && zip(child.frame, node.frame).allSatisfy { abs($0 - $1) < 1 }
                    && (child.children ?? []).allSatisfy(isOnlyLabel)
                return !isOnlyLabel(child) && !sameControl
            }
        }
        // A text inside that only repeats the element's label ("Save" in button "Save")
        // adds nothing.
        return children.filter { child in
            !(child.children == nil && child.identifier == nil && child.value == nil
              && child.label != nil && child.label == node.label)
        }
    }

    /// How many lines the elements inside `node` would take.
    private static func lineCount(inside node: Node, _ style: Style) -> Int {
        shownChildren(of: node, style).reduce(0) { $0 + (isNoise($1) ? 0 : 1) + lineCount(inside: $1, style) }
    }

    /// The first label among `node`'s descendants, shortened to 40 characters.
    private static func firstLabel(inside node: Node) -> String? {
        for child in node.children ?? [] {
            if let label = child.label { return label.count > 40 ? String(label.prefix(40)) : label }
            if let label = firstLabel(inside: child) { return label }
        }
        return nil
    }

    private static func append(_ node: Node, depth: Int, style: Style, to lines: inout [String]) {
        var childDepth = depth
        if !isNoise(node) {
            var line = String(repeating: "  ", count: depth) + node.type
            if let label = node.label { line += " \"\(label)\"" }
            if let identifier = node.identifier { line += " #\(identifier)" }
            if let value = node.value { line += " = \(value)" }
            line += " [" + node.frame.map { String(Int($0.rounded())) }.joined(separator: ",") + "]"
            childDepth += 1
            if let maxDepth = style.maxDepth, childDepth >= maxDepth {
                let inside = lineCount(inside: node, style)
                if inside > 0 {
                    // An unlabeled row says nothing by itself, so name what's in it.
                    let hint = node.label == nil && node.identifier == nil
                        ? firstLabel(inside: node).map { ": \"\($0)\"…" } ?? "" : ""
                    line += " (\(inside) more inside\(hint))"
                }
                lines.append(line)
                return
            }
            lines.append(line)
        }
        let children = shownChildren(of: node, style)
        var index = 0
        while index < children.count {
            var end = index + 1
            while end < children.count, children[end].type == children[index].type { end += 1 }
            let run = end - index
            let shown = style.shorten && run > longRun ? shortenedTo : run
            for child in children[index..<(index + shown)] {
                append(child, depth: childDepth, style: style, to: &lines)
            }
            if shown < run {
                lines.append(String(repeating: "  ", count: childDepth)
                    + "… \(run - shown) more \(children[index].type) (ui_tree with within, contains or type shows them all)")
            }
            index = end
        }
    }

    /// The tree without the on-screen keyboard, or nil when it has none. That's the
    /// keyboard's keys and, in the window that holds it, whatever sits from its top edge
    /// down (the globe and dictation buttons under it), plus the empty #inputView
    /// placeholder. Things above it, such as the app's toolbar over the keyboard, stay.
    private static func withoutKeyboard(_ root: Node) -> Node? {
        func keyboardTop(_ node: Node) -> Double? {
            if node.type == "keyboard", node.frame.count == 4 { return node.frame[1] }
            return (node.children ?? []).lazy.compactMap(keyboardTop).first
        }
        func prune(_ node: Node, below top: Double?) -> Node? {
            if node.type == "keyboard" { return nil }
            if node.identifier == "inputView", node.children == nil { return nil }
            if let top, node.frame.count == 4, node.frame[1] >= top - 0.5 { return nil }
            var copy = node
            let kept = (node.children ?? []).compactMap { prune($0, below: top) }
            copy.children = kept.isEmpty ? nil : kept
            return copy
        }
        guard keyboardTop(root) != nil else { return nil }
        var copy = root
        // Window by window, so the keyboard's band only applies where the keyboard is.
        copy.children = (root.children ?? []).compactMap { prune($0, below: keyboardTop($0)) }
        return copy
    }

    /// The first element, in tree order, whose label or identifier is `text` (ignoring
    /// case), or failing that, contains it. One with something labeled inside comes
    /// first, since that's a section: "Search" finds the search area, not its icon.
    private static func find(_ text: String, in root: Node) -> Node? {
        func hasContent(_ node: Node) -> Bool {
            (node.children ?? []).contains { $0.label != nil || $0.identifier != nil || $0.value != nil || hasContent($0) }
        }
        func first(_ node: Node, sections: Bool, _ test: (String) -> Bool) -> Node? {
            if [node.label, node.identifier].contains(where: { $0.map(test) ?? false }),
               !sections || hasContent(node) { return node }
            for child in node.children ?? [] {
                if let found = first(child, sections: sections, test) { return found }
            }
            return nil
        }
        let exact: (String) -> Bool = { $0.caseInsensitiveCompare(text) == .orderedSame }
        let partial: (String) -> Bool = { $0.localizedCaseInsensitiveContains(text) }
        return first(root, sections: true, exact) ?? first(root, sections: true, partial)
            ?? first(root, sections: false, exact) ?? first(root, sections: false, partial)
    }

    /// Matching elements and the ones around them, or nil when nothing matches. A match's
    /// own children are left out unless they match too.
    private static func keepingMatches(_ node: Node, _ filter: Filter) -> Node? {
        let kept = (node.children ?? []).compactMap { keepingMatches($0, filter) }
        guard matches(node, filter) || !kept.isEmpty else { return nil }
        var copy = node
        copy.children = kept.isEmpty ? nil : kept
        return copy
    }

    private static func matches(_ node: Node, _ filter: Filter) -> Bool {
        if let type = filter.type, node.type.caseInsensitiveCompare(type) != .orderedSame { return false }
        if let text = filter.contains {
            return [node.label, node.identifier, node.value].contains { $0?.localizedCaseInsensitiveContains(text) ?? false }
        }
        return true
    }
}
