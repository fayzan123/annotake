@testable import AnnotakeApp
import AnnotakeCore
import Testing

struct FilmstripSelectionTests {
    @Test func toggleRemovesAndRestores() {
        var selection = FilmstripSelection(frameIndices: [1, 2, 3])
        selection.toggle(2)
        #expect(selection.removed == [2])
        selection.toggle(2)
        #expect(selection.removed == [])
    }

    @Test func noFramesLeavesTheCurrentFrameAlone() {
        var selection = FilmstripSelection(frameIndices: [])
        selection.moveCurrent(by: 1)
        selection.moveCurrent(to: 3)
        selection.toggleCurrent()
        #expect(selection.current == 0)
        #expect(selection.removed == [])
    }

    @Test func lastFrameStays() {
        var selection = FilmstripSelection(frameIndices: [1, 2])
        selection.toggle(1)
        #expect(!selection.canRemove(2))
        selection.toggle(2)
        #expect(selection.removed == [1])
        #expect(selection.canRemove(1) == false)
    }

    // MARK: - Crops (spec §3.4)

    let rect = PixelRect(x: 400, y: 200, width: 800, height: 400)
    let other = PixelRect(x: 0, y: 0, width: 600, height: 300)

    @Test func settingACropCountsIt() {
        var selection = FilmstripSelection(frameIndices: [1, 2, 3])
        #expect(selection.cropCount == 0)
        #expect(selection.crop(for: 2) == nil)
        selection.setCrop(rect, for: 2)
        #expect(selection.cropCount == 1)
        #expect(selection.crop(for: 2) == rect)
        #expect(selection.cropChanges == [2: rect])
        #expect(!selection.isResetPending(2))
    }

    @Test func resettingAPendingCropLeavesNoChange() {
        var selection = FilmstripSelection(frameIndices: [1, 2, 3])
        selection.setCrop(rect, for: 2)
        selection.resetCrop(2)
        #expect(selection.cropCount == 0)
        #expect(selection.cropChanges.isEmpty)
        #expect(selection.crop(for: 2) == nil)
        // A frame with no crop at all.
        selection.resetCrop(3)
        #expect(selection.cropChanges.isEmpty)
    }

    @Test func resettingASavedCropIsAPendingReset() {
        var selection = FilmstripSelection(frameIndices: [1, 2, 3], savedCrops: [2: rect])
        #expect(selection.crop(for: 2) == rect)
        #expect(selection.cropCount == 0)
        selection.resetCrop(2)
        #expect(selection.cropChanges[2] == .some(nil))
        #expect(selection.isResetPending(2))
        #expect(selection.cropCount == 1)
        #expect(selection.crop(for: 2) == nil)
        #expect(!selection.isResetPending(1))
    }

    @Test func settingTheSavedCropAgainLeavesNoChange() {
        var selection = FilmstripSelection(frameIndices: [1, 2, 3], savedCrops: [2: rect])
        selection.setCrop(other, for: 2)
        #expect(selection.cropCount == 1)
        selection.setCrop(rect, for: 2)
        #expect(selection.cropChanges.isEmpty)
        #expect(selection.cropCount == 0)
        // Back from a pending reset, too.
        selection.resetCrop(2)
        selection.setCrop(rect, for: 2)
        #expect(selection.cropChanges.isEmpty)
        #expect(!selection.isResetPending(2))
    }

    @Test func applyToAllGivesEveryFrameTheCrop() {
        var selection = FilmstripSelection(frameIndices: [1, 2, 3, 4, 5])
        selection.setCrop(rect, for: 3)
        selection.applyCropToAll(from: 3)
        #expect([1, 2, 3, 4, 5].map { selection.crop(for: $0) } == Array(repeating: rect, count: 5))
        #expect(selection.cropCount == 5)

        // One frame can then go its own way, or back to full size.
        selection.setCrop(other, for: 2)
        #expect([1, 2, 3, 4, 5].map { selection.crop(for: $0) } == [rect, other, rect, rect, rect])
        selection.resetCrop(4)
        #expect(selection.crop(for: 4) == nil)
        #expect(selection.cropCount == 4)
    }

    @Test func applyToAllFromAFrameWithNoCropDoesNothing() {
        var selection = FilmstripSelection(frameIndices: [1, 2, 3], savedCrops: [2: rect])
        selection.applyCropToAll(from: 1)
        #expect(selection.cropChanges.isEmpty)
        // From a frame whose reset is pending, too: it has no crop to give.
        selection.resetCrop(2)
        selection.applyCropToAll(from: 2)
        #expect(selection.cropChanges == [2: nil])
    }

    @Test func applyToAllFromASavedCropChangesOnlyTheOthers() {
        var selection = FilmstripSelection(frameIndices: [1, 2, 3], savedCrops: [2: rect])
        selection.applyCropToAll(from: 2)
        #expect(selection.cropChanges == [1: rect, 3: rect])
        #expect(selection.cropCount == 2)
    }

    /// A frame that is going away doesn't count as one to crop.
    @Test func aRemovedFramesCropIsNotCounted() {
        var selection = FilmstripSelection(frameIndices: [1, 2, 3])
        selection.setCrop(rect, for: 2)
        selection.toggle(2)
        #expect(selection.cropCount == 0)
        selection.toggle(2)
        #expect(selection.cropCount == 1)
    }

    @Test func aCropForAFrameNotInTheStripIsIgnored() {
        var selection = FilmstripSelection(frameIndices: [1, 2, 3])
        selection.setCrop(rect, for: 9)
        selection.resetCrop(9)
        #expect(selection.cropChanges.isEmpty)
    }

    @Test func theCurrentFramesIndex() {
        var selection = FilmstripSelection(frameIndices: [4, 7, 9])
        #expect(selection.currentFrameIndex == 4)
        selection.moveCurrent(to: 2)
        #expect(selection.currentFrameIndex == 9)
        #expect(FilmstripSelection(frameIndices: []).currentFrameIndex == nil)
    }
}
