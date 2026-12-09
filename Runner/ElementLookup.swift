import XCTest

/// Turns element queries into XCUIElements, and the app into a JSON tree agents can
/// read to decide what to tap.
@MainActor
enum ElementLookup {
    static func resolve(_ query: ElementQuery, in app: XCUIApplication) throws -> XCUIElement {
        guard query.identifier != nil || query.label != nil || query.labelContains != nil || query.type != nil else {
            throw RunnerError.badRequest("element needs an identifier, a label, labelContains or a type")
        }
        let type = try elementType(named: query.type)
        var predicates: [NSPredicate] = []
        if let identifier = query.identifier {
            predicates.append(NSPredicate(format: "identifier == %@", identifier))
        }
        if let label = query.label {
            predicates.append(NSPredicate(format: "label == %@", label))
        }
        if let part = query.labelContains {
            predicates.append(NSPredicate(format: "label CONTAINS[c] %@", part))
        }
        var matches = app.descendants(matching: type)
        if !predicates.isEmpty {
            matches = matches.matching(NSCompoundPredicate(andPredicateWithSubpredicates: predicates))
        }
        // Part of a label can match several elements (a row and the text in it): say
        // which rather than pick one.
        if query.labelContains != nil, query.index == nil {
            let found = matches.allElementsBoundByIndex
            if found.count > 1 {
                throw RunnerError.ambiguous(query, matches: found.prefix(6).map {
                    "\"\($0.label)\" (\(namesByType[$0.elementType] ?? "other"))"
                })
            }
        }
        let element = matches.element(boundBy: query.index ?? 0)
        if element.exists { return element }
        // Labels can hold spaces a person wouldn't type: a weather app writes "8:21 AM"
        // with a narrow no-break space. Match those, and spacing before commas, loosely.
        if let label = query.label, let loose = try looseMatch(label, query, type: type, in: app) {
            return loose
        }
        if element.waitForExistence(timeout: query.timeout ?? 3) { return element }
        if let label = query.label, let loose = try looseMatch(label, query, type: type, in: app) {
            return loose
        }
        throw RunnerError.elementNotFound(query, near: (query.label ?? query.labelContains).map { nearLabels($0, in: app) } ?? [])
    }

    /// The element whose label matches `label` when spaces are normalized, or nil.
    private static func looseMatch(
        _ label: String, _ query: ElementQuery, type: XCUIElement.ElementType, in app: XCUIApplication
    ) throws -> XCUIElement? {
        let wanted = Runner.normalized(label)
        var found: [(label: String, type: XCUIElement.ElementType)] = []
        func visit(_ node: any XCUIElementSnapshot) {
            if (type == .any || node.elementType == type), Runner.normalized(node.label) == wanted,
               query.identifier == nil || node.identifier == query.identifier {
                found.append((node.label, node.elementType))
            }
            node.children.forEach(visit)
        }
        guard let root = try? app.snapshot() else { return nil }
        visit(root)
        guard let match = found.first else { return nil }
        var predicates = [NSPredicate(format: "label == %@", match.label)]
        if let identifier = query.identifier { predicates.append(NSPredicate(format: "identifier == %@", identifier)) }
        let element = app.descendants(matching: type == .any ? match.type : type)
            .matching(NSCompoundPredicate(andPredicateWithSubpredicates: predicates))
            .element(boundBy: query.index ?? 0)
        return element.exists ? element : nil
    }

    /// Up to five labels on screen most like `label`, each with its type, for an
    /// elementNotFound error: `"Los Angeles" (staticText)`. The type matters when the
    /// query has one: a row's text can have the label while the cell's is longer.
    static func nearLabels(_ label: String, in app: XCUIApplication) -> [String] {
        guard let root = try? app.snapshot() else { return [] }
        let wanted = Runner.normalized(label).lowercased()
        let firstWord = wanted.split(separator: " ").first.map(String.init) ?? wanted
        var scored: [(String, Int)] = []
        var seen = Set<String>()
        func visit(_ node: any XCUIElementSnapshot) {
            let candidate = Runner.normalized(node.label).lowercased()
            let type = namesByType[node.elementType] ?? "other"
            let entry = "\"\(node.label)\" (\(type))"
            if !candidate.isEmpty, node.elementType != .application, seen.insert(entry).inserted {
                let shared = zip(candidate, wanted).prefix { $0 == $1 }.count
                let related = candidate.contains(wanted) || wanted.contains(candidate)
                    || candidate.hasPrefix(firstWord)
                if related || shared >= 4 { scored.append((entry, related ? shared + 1000 : shared)) }
            }
            node.children.forEach(visit)
        }
        visit(root)
        return scored.sorted { $0.1 > $1.1 }.prefix(5).map(\.0)
    }

    /// Types VoiceOver never focuses as one element: it moves among what's inside.
    static let containerTypes: Set<XCUIElement.ElementType> = [
        .scrollView, .table, .collectionView, .webView, .application, .window,
    ]

    static func isContainer(_ element: XCUIElement) -> Bool {
        containerTypes.contains(element.elementType)
    }

    static func tree(of app: XCUIApplication) throws -> TreeNode {
        TreeNode(try app.snapshot())
    }

    private static func elementType(named name: String?) throws -> XCUIElement.ElementType {
        guard let name else { return .any }
        guard let type = typesByName[name] else {
            throw RunnerError.badRequest(
                "unknown element type \"\(name)\"; known: \(typesByName.keys.sorted().joined(separator: ", "))")
        }
        return type
    }

    static let typesByName: [String: XCUIElement.ElementType] = [
        "any": .any, "other": .other, "application": .application, "window": .window,
        "alert": .alert, "sheet": .sheet, "button": .button, "link": .link,
        "staticText": .staticText, "textField": .textField, "secureTextField": .secureTextField,
        "searchField": .searchField, "textView": .textView, "image": .image, "icon": .icon,
        "cell": .cell, "table": .table, "collectionView": .collectionView,
        "scrollView": .scrollView, "navigationBar": .navigationBar, "tabBar": .tabBar,
        "toolbar": .toolbar, "switch": .switch, "toggle": .toggle, "slider": .slider,
        "stepper": .stepper, "segmentedControl": .segmentedControl, "picker": .picker,
        "pickerWheel": .pickerWheel, "keyboard": .keyboard, "key": .key, "menu": .menu,
        "menuItem": .menuItem, "progressIndicator": .progressIndicator,
        "activityIndicator": .activityIndicator, "pageIndicator": .pageIndicator,
        "webView": .webView, "map": .map,
    ]

    static let namesByType: [XCUIElement.ElementType: String] =
        Dictionary(uniqueKeysWithValues: typesByName.map { ($1, $0) })
}

/// One element in the app's UI tree. Empty fields are left out.
struct TreeNode: Encodable {
    let type: String
    let identifier: String?
    let label: String?
    let value: String?
    /// [x, y, width, height] in points.
    let frame: [Double]
    let children: [TreeNode]?

    @MainActor
    init(_ snapshot: any XCUIElementSnapshot) {
        type = ElementLookup.namesByType[snapshot.elementType] ?? "type\(snapshot.elementType.rawValue)"
        identifier = snapshot.identifier.isEmpty ? nil : snapshot.identifier
        label = snapshot.label.isEmpty ? nil : snapshot.label
        if let value = snapshot.value.map({ String(describing: $0) }), !value.isEmpty {
            self.value = value
        } else {
            value = nil
        }
        let f = snapshot.frame
        frame = [f.origin.x, f.origin.y, f.size.width, f.size.height].map { Double($0) }
        let kids = snapshot.children.map { TreeNode($0) }
        children = kids.isEmpty ? nil : kids
    }
}

/// Where an element sits in a snapshot of the app: the labels VoiceOver may read it by,
/// and what's drawn over the point where XCUI taps it.
@MainActor
struct ElementSurroundings {
    /// The element's own label, then those of enclosing elements of about its size,
    /// innermost first. VoiceOver often reads a row by its container's label ("Saturday,
    /// Mostly Clear, …") while XCUI shows the button inside ("Sat, 46°, 59°").
    let labels: [String]
    /// Other elements that cover its center, which is where XCUI taps: usually
    /// something floating over it, such as a tip or a banner. The tree's order isn't
    /// the drawing order (SwiftUI sorts it for VoiceOver), so ones before it count too,
    /// unless they enclose its whole frame, as a background behind it does. Ones
    /// outside the area of an element around them (scrolled out of a list) don't count.
    let coveredBy: [String]

    init?(of element: XCUIElement, in app: XCUIApplication) {
        guard let root = try? app.snapshot() else { return nil }
        let type = element.elementType, label = element.label
        let identifier = element.identifier, frame = element.frame
        guard !frame.isNull, !frame.isEmpty else { return nil }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let screenArea = app.frame.width * app.frame.height

        var path: [any XCUIElementSnapshot] = []
        var found: [any XCUIElementSnapshot]?
        var covering: [any XCUIElementSnapshot] = []

        func isTarget(_ node: any XCUIElementSnapshot) -> Bool {
            node.elementType == type && node.label == label && node.identifier == identifier
                && abs(node.frame.minX - frame.minX) < 1 && abs(node.frame.minY - frame.minY) < 1
                && abs(node.frame.width - frame.width) < 1 && abs(node.frame.height - frame.height) < 1
        }
        func describable(_ node: any XCUIElementSnapshot) -> Bool {
            !node.label.isEmpty || !node.identifier.isEmpty || node.children.contains(where: describable)
        }
        func find(_ node: any XCUIElementSnapshot) {
            guard found == nil else { return }
            if isTarget(node) { found = path; return }
            path.append(node)
            node.children.forEach(find)
            path.removeLast()
        }
        find(root)
        guard let ancestors = found else { return nil }

        // `visible` is where a node can show: inside every element around it. A list
        // cell scrolled past its list's area (under a toolbar, say) isn't drawn at the
        // tap point even though its frame says so.
        var passed = false
        func visit(_ node: any XCUIElementSnapshot, visible: CGRect) {
            if isTarget(node) { passed = true; return }  // Its own subtree doesn't cover it.
            let isAncestor = ancestors.contains { $0 === node }
            let area = node.frame.width * node.frame.height
            if !isAncestor, node.frame.contains(center), visible.contains(center),
               area < screenArea / 2, describable(node),
               passed || !node.frame.insetBy(dx: -1, dy: -1).contains(frame) {
                covering.append(node)  // The outermost one; its contents go in its description.
            } else {
                let inner = node.frame.isEmpty ? visible : visible.intersection(node.frame.insetBy(dx: -1, dy: -1))
                for child in node.children { visit(child, visible: inner) }
            }
        }
        visit(root, visible: root.frame.insetBy(dx: -1, dy: -1))

        let area = frame.width * frame.height
        let enclosing = ancestors.reversed().filter { node in
            !node.label.isEmpty && node.elementType != .application
                && node.frame.insetBy(dx: -1, dy: -1).contains(frame)
                && node.frame.width * node.frame.height <= area * 1.5
        }
        var labels = label.isEmpty ? [] : [label]
        for node in enclosing where !labels.contains(node.label) { labels.append(node.label) }
        self.labels = labels
        coveredBy = covering.prefix(3).map(Self.describe)
    }

    /// "other #TipView (Tap for More Detail; button "Close" #tip.close)".
    private static func describe(_ node: any XCUIElementSnapshot) -> String {
        func name(_ node: any XCUIElementSnapshot) -> String {
            var parts = [ElementLookup.namesByType[node.elementType] ?? "element"]
            if !node.label.isEmpty { parts.append("\"\(node.label)\"") }
            if !node.identifier.isEmpty { parts.append("#\(node.identifier)") }
            return parts.joined(separator: " ")
        }
        var texts: [String] = [], buttons: [String] = []
        func collect(_ node: any XCUIElementSnapshot) {
            if node.elementType == .button { buttons.append(name(node)) }
            else if node.elementType == .staticText, !node.label.isEmpty { texts.append(node.label) }
            node.children.forEach(collect)
        }
        node.children.forEach(collect)
        let inside = (texts.prefix(2) + buttons.prefix(2)).joined(separator: "; ")
        return inside.isEmpty ? name(node) : "\(name(node)) (\(inside))"
    }
}
