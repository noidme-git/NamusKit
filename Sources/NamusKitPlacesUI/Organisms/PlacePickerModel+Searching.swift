import Foundation
import NamusKitCore
import NamusKitPlaces

// Searching: the app's search asked after the person pauses typing, near the location as the picker has it, with the
// results of a search the person typed past dropped.
extension PlacePickerModel {
    var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func searchTextChanged(from old: String) {
        guard trimmedSearchText != old.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        guard isStarted else { return }
        searchAgain(after: searchDelay)
    }

    func nextSearchID() -> Int {
        searchID += 1
        return searchID
    }

    /// Searches for the present text near the present location after `delay`, cancelling the search before it.
    func searchAgain(after delay: Duration) {
        guard isStarted else { return }
        let id = nextSearchID()
        let query = trimmedSearchText
        let location = currentLocation
        isSearching = true
        tasks.run(.search, Task { [weak self, stopwatch] in
            if delay > .zero {
                do {
                    try await stopwatch.sleep(for: delay)
                } catch {
                    return
                }
            }
            await self?.runSearch(id: id, query: query, near: location)
        })
    }

    func runSearch(id: Int, query: String, near location: Location?) async {
        guard id == searchID else { return }
        isSearching = true
        if query.isEmpty {
            log.info("Searching for places nearby (location known: \(location != nil))")
        } else {
            log.info("Searching for places matching the typed text (location known: \(location != nil))")
        }
        let result: Result<[Place], any Error>
        do {
            result = .success(try await search.places(matching: query, near: location))
        } catch {
            result = .failure(error)
        }
        guard id == searchID else {
            log.debug("Dropped the results of a search the person typed past")
            return
        }
        isSearching = false
        switch result {
        case .success(let found):
            var seen = Set<Place.ID>()
            let unique = found.filter { seen.insert($0.id).inserted }
            if unique.count < found.count {
                log.warning("Left out \(found.count - unique.count) places the search listed twice")
            }
            places = unique
            searchError = nil
            log.info("The search found \(unique.count) places")
        case .failure(let error as CancellationError):
            log.debug("The search was cancelled: \(error)")
        case .failure(let error):
            searchError = .searchFailed
            log.error("The search failed: \(error)")
        }
    }
}
