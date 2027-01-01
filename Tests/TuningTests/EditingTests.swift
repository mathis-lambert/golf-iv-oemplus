import Foundation
import Testing

@testable import Tuning

@Suite struct EditingTests {
    let original = Samples.ajm

    @Test func setAddPercent() throws {
        var draft = Draft(original)
        let map = original.the(.torqueLimiter)
        try draft.apply(.set(40), to: map, .at(2, 7))
        #expect(abs(draft.value(map, .init(row: 2, column: 7)) - 40) < 0.005)
        try draft.apply(.add(1.5), to: map, .at(2, 7))
        #expect(abs(draft.value(map, .init(row: 2, column: 7)) - 41.5) < 0.005)
        try draft.apply(.percent(-10), to: map, .at(2, 7))
        #expect(abs(draft.value(map, .init(row: 2, column: 7)) - 37.35) < 0.006)
        #expect(draft.changes.count == 1)
        #expect(draft.changes[0].old == 4_750)
        #expect(original.firmware == Samples.ajm.firmware)
        try draft.apply(.reset, to: map, .init(all: map))
        #expect(!draft.hasChanges)
        #expect(draft.firmware == original.firmware)
    }

    @Test func interpolationFollowsTheAxes() throws {
        var draft = Draft(original)
        let map = original.the(.driverWish)
        let speeds = map.rows!.values
        let pedal = map.columns!.values
        try draft.apply(.set(10), to: map, .at(4, 1))
        try draft.apply(.set(30), to: map, .at(4, 6))
        try draft.apply(.interpolateRows, to: map, .init(rows: 4...4, columns: 1...6))
        for column in 1...6 {
            let expected = 10 + 20 * (pedal[column] - pedal[1]) / (pedal[6] - pedal[1])
            #expect(abs(draft.value(map, .init(row: 4, column: column)) - expected) < 0.006)
        }
        let top = draft.value(map, .init(row: 2, column: 3))
        let bottom = draft.value(map, .init(row: 9, column: 3))
        try draft.apply(.interpolateColumns, to: map, .init(rows: 2...9, columns: 3...3))
        for row in 2...9 {
            let expected = top + (bottom - top) * (speeds[row] - speeds[2]) / (speeds[9] - speeds[2])
            #expect(abs(draft.value(map, .init(row: row, column: 3)) - expected) < 0.006)
        }
    }

    @Test func surfaceKeepsItsCorners() throws {
        var draft = Draft(original)
        let map = original.the(.boostTarget)
        let area = CellRange(rows: 3...8, columns: 2...7)
        let corners = [(3, 2), (3, 7), (8, 2), (8, 7)].map { MapCell(row: $0.0, column: $0.1) }
        let before = corners.map { draft.value(map, $0) }
        try draft.apply(.interpolateSurface, to: map, area)
        #expect(corners.map { draft.value(map, $0) } == before)
        for cell in area.cells {
            #expect(draft.value(map, cell) >= before.min()! - 1 && draft.value(map, cell) <= before.max()! + 1)
        }
        #expect(draft.changes.allSatisfy { area.contains(map.cell(at: $0.address)!) })
    }

    @Test func smoothingReducesABump() throws {
        var draft = Draft(original)
        let map = original.the(.boostTarget)
        try draft.apply(.add(80), to: map, .at(6, 5))
        let bump = draft.value(map, .init(row: 6, column: 5))
        try draft.apply(.smooth(0.5), to: map, .at(6, 5))
        #expect(draft.value(map, .init(row: 6, column: 5)) < bump)
        #expect(throws: EditError.unchanged) { try draft.apply(.smooth(0), to: map, .at(6, 5)) }
    }

    @Test func refusesNonsense() {
        var draft = Draft(original)
        let map = original.the(.torqueLimiter)
        for value in [Double.nan, .infinity, -1, 91, 400, 1e300] {
            #expect(throws: EditError.self) { try draft.apply(.set(value), to: map, .at(0, 3)) }
        }
        #expect(throws: EditError.outside) { try draft.apply(.set(20), to: map, .at(3, 0)) }
        #expect(throws: EditError.outside) { try draft.apply(.set(20), to: map, .at(0, 20)) }
        #expect(throws: EditError.outside) { try draft.apply(.set(20), to: map, .at(-1, 0)) }
        #expect(throws: EditError.tooSmall) { try draft.apply(.interpolateRows, to: map, .init(rows: 0...0, columns: 0...1)) }
        #expect(throws: EditError.outside) { try draft.apply(.set(20), to: Samples.asz.the(.driverWish), .at(0, 0)) }
        #expect(!draft.hasChanges && draft.undoTitle == nil)
    }

    @Test func oneBadCellCancelsTheWholeOperation() {
        var draft = Draft(original)
        let map = original.the(.torqueLimiter)
        #expect(throws: EditError.self) { try draft.apply(.add(-10), to: map, .init(all: map)) }
        #expect(draft.firmware == original.firmware)
    }

    @Test func lockedMapsStayLocked() {
        var draft = Draft(original)
        for map in original.maps where map.lock != nil {
            #expect(throws: EditError.locked(map.lock!)) { try draft.apply(.add(1), to: map, .at(0, 0)) }
        }
        let locked = Samples.y2002
        var second = Draft(locked)
        #expect(throws: EditError.self) { try second.apply(.add(1), to: locked.the(.driverWish), .at(3, 3)) }
    }

    @Test func undoAndRedoReplayExactly() throws {
        var random = SplitMix(state: 99)
        var draft = Draft(original)
        var states = [draft.firmware]
        let maps = original.maps.filter { $0.lock == nil }
        while states.count < 60 {
            let map = maps[Int(random.next() % UInt64(maps.count))]
            let a = MapCell(row: Int(random.next() % UInt64(map.rowCount)), column: Int(random.next() % UInt64(map.columnCount)))
            let b = MapCell(row: Int(random.next() % UInt64(map.rowCount)), column: Int(random.next() % UInt64(map.columnCount)))
            let operations: [CellOperation] = [
                .add(0.7), .percent(2), .percent(-3), .interpolateRows, .interpolateColumns, .interpolateSurface, .smooth(0.6), .reset,
            ]
            let operation = operations[Int(random.next() % 8)]
            if (try? draft.apply(operation, to: map, .init(from: a, to: b), allBlocks: random.next() % 2 == 0)) != nil {
                states.append(draft.firmware)
            }
        }
        for state in states.dropLast().reversed() {
            draft.undo()
            #expect(draft.firmware == state)
        }
        #expect(!draft.hasChanges && draft.undoTitle == nil)
        draft.undo()
        for state in states.dropFirst() {
            draft.redo()
            #expect(draft.firmware == state)
        }
        #expect(draft.redoTitle == nil)
        // The change list alone rebuilds the same bytes.
        #expect(try original.applying(draft.changes) == draft.firmware)
        draft.undo()
        try draft.apply(.add(0.5), to: original.the(.torqueLimiter), .at(1, 5))
        #expect(draft.redoTitle == nil)
    }

    @Test func allBlocksMoveTogether() throws {
        var draft = Draft(original)
        let map = original.the(.torqueLimiter)
        try draft.apply(.add(1), to: map, .at(2, 7), allBlocks: true)
        #expect(Set(draft.changes.compactMap { original.map(at: $0.address)?.block }) == [1, 2, 3])
        draft.undo()
        #expect(!draft.hasChanges)
        try draft.apply(.add(1), to: map, .at(2, 7))
        #expect(draft.changes.count == 1)
        draft.undo()
        try draft.apply(.add(1), to: map, .at(2, 7), allBlocks: true)
        try draft.reset(map)
        #expect(draft.changes.count == 2)
        try draft.reset()
        #expect(!draft.hasChanges)
    }

    @Test func blocksWithOtherAxesAreNotLinked() throws {
        let axis = try #require(original.the(.driverWish, 3).rows)
        let shifted = Samples.altered { $0.write(760, at: axis.address + 6) }
        var draft = Draft(shifted)
        #expect(throws: EditError.self) { try draft.apply(.add(1), to: shifted.the(.driverWish), .at(3, 5), allBlocks: true) }
        #expect(!draft.hasChanges)
    }
}

@Suite struct ProjectTests {
    let original = Samples.ajm

    private func revision(parent: UUID? = nil) throws -> Revision {
        var draft = Draft(original)
        try draft.apply(.add(1), to: original.the(.torqueLimiter), .init(rows: 0...2, columns: 5...9), allBlocks: true)
        return draft.revision(name: "Essai", note: "Un mg de plus", parent: parent)
    }

    @Test func roundTrip() throws {
        var project = Samples.project()
        let first = try revision()
        try project.add(first, on: original)
        try project.add(try revision(parent: first.id), on: original)
        let copy = try Project(encoded: try project.encoded())
        #expect(copy.revisions.map(\.changes) == project.revisions.map(\.changes))
        #expect(copy.originalSHA256 == original.sha256)
        try copy.validate(on: original)
        #expect(copy.children(of: first.id).count == 1)
        let draft = try Draft(original, revision: copy.revisions[0], of: copy)
        #expect(draft.changes == first.changes)
        project.remove(first.id)
        #expect(project.revisions.first?.parent == nil)
        #expect(try project.encoded().count < 20_000)
    }

    @Test func wrongOriginalIsRefused() throws {
        var project = Samples.project()
        try project.add(try revision(), on: original)
        #expect(throws: ProjectError.wrongOriginal) { try project.validate(on: Samples.asz) }
        #expect(throws: ProjectError.wrongOriginal) { try project.replay(project.revisions[0], on: Samples.first) }
        #expect(throws: ProjectError.wrongOriginal) { try Draft(Samples.asz, revision: project.revisions[0], of: project) }
        let almost = Samples.altered { $0.write(1, at: 0x20000) }
        #expect(throws: ProjectError.wrongOriginal) { try project.validate(on: almost) }
    }

    @Test func forgedChangesAreRefused() throws {
        let project = Samples.project()
        let limiter = original.the(.torqueLimiter)
        let value = original.firmware.signed(limiter.address)
        let cutoff = original.the(.boostCutoff)
        func replay(_ changes: [CellChange]) throws(ProjectError) {
            _ = try project.replay(Revision(name: "", changes: changes), on: original)
        }
        #expect(throws: ProjectError.wrongOldValue(limiter.address)) { try replay([.init(address: limiter.address, old: value + 1, new: 1)]) }
        #expect(throws: ProjectError.lockedMap(cutoff.title)) { try replay([.init(address: cutoff.address, old: 2_350, new: 3_000)]) }
        for address in [-2, 0x20000, limiter.address + 1, limiter.rows!.address + 4, Firmware.size - 1, Firmware.size, Int.max, Int.min] {
            #expect(throws: ProjectError.unknownCell(address)) { try replay([.init(address: address, old: 0, new: 1)]) }
        }
        #expect(throws: ProjectError.duplicateCell(limiter.address)) {
            try replay([.init(address: limiter.address, old: value, new: value + 1), .init(address: limiter.address, old: value, new: value + 2)])
        }
        #expect(throws: ProjectError.implausible(limiter.title)) { try replay([.init(address: limiter.address, old: value, new: 32_700)]) }
        #expect(throws: ProjectError.self) {
            _ = try Samples.project(Samples.y2002).replay(Revision(name: "", changes: []), on: Samples.y2002)
        }
    }

    @Test func familyTreeIsChecked() throws {
        var project = Samples.project()
        #expect(throws: ProjectError.unknownParent) { try project.add(try revision(parent: UUID()), on: original) }
        let first = try revision()
        try project.add(first, on: original)
        #expect(throws: ProjectError.duplicateRevision) { try project.add(first, on: original) }
    }
}
