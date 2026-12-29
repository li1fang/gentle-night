/// A display without a persistent identity cannot be excluded reliably. Show it
/// disabled in the menu and omit it from both the mask and the assertion.
package struct DisplaySelection: Sendable {
    package private(set) var excluded: Set<String>

    package init(excluded: Set<String>) {
        self.excluded = excluded
    }

    package func includes(_ key: String?) -> Bool {
        guard let key, !key.isEmpty else { return false }
        return !excluded.contains(key)
    }

    package mutating func toggle(_ key: String) {
        guard !key.isEmpty else { return }
        excluded.formSymmetricDifference([key])
    }
}

/// Sleep and user switching can overlap. A wake must not implicitly reactivate
/// a session that is still switched out.
package struct DisplayActivity: Sendable {
    package enum Block: Hashable, Sendable { case systemSleep, screenSleep, inactiveSession }
    private var blocks = Set<Block>()
    package init() {}
    package var active: Bool { blocks.isEmpty }

    package mutating func set(_ reason: Block, blocked: Bool) {
        if blocked { blocks.insert(reason) } else { blocks.remove(reason) }
    }

    package func needsPower(enabled: Bool, smoke: Bool, hasSelection: Bool) -> Bool {
        active && enabled && !smoke && hasSelection
    }

    package func shouldHideCursor(requested: Bool, recovering: Bool, pointerCovered: Bool) -> Bool {
        active && requested && !recovering && pointerCovered
    }
}
