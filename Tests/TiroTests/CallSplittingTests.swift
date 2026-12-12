import Foundation
import Testing
@testable import Tiro

@MainActor
struct CallSplittingTests {
	private enum Event: Equatable {
		case started(ActiveCall), released, retaken, ended
	}

	private let call = ActiveCall(appName: "Zoom", bundleID: "us.zoom")

	@Test func reconnectBeforeCutoffResumesTheSameCall() {
		check([(0, call), (1, nil), (5.9, call)],
			expecting: [.started(call), .released, .retaken])
	}

	@Test func firstActivePollAtCutoffEndsBeforeStarting() {
		check([(0, call), (1, nil), (6, call)],
			expecting: [.started(call), .released, .ended, .started(call)])
	}

	@Test func customDelayCommitsOnAnIdlePoll() {
		check([(0, call), (1, nil), (6, nil), (8, nil), (9, call)], delay: 7, endedAt: 8,
			expecting: [.started(call), .released, .ended, .started(call)])
	}

	@Test func legacyModeMergesUntilAnIdlePollCommitsTheEnd() {
		check([(0, call), (1, nil), (19.9, nil), (21, call), (22, nil), (41, nil), (42, call)], splitting: false,
			expecting: [.started(call), .released, .retaken, .released, .ended, .started(call)])
	}

	private func check(_ samples: [(TimeInterval, ActiveCall?)], splitting: Bool = true, delay: Int? = nil,
		endedAt expectedEnd: TimeInterval? = nil, expecting expected: [Event]) {
		let suite = "TiroTests.\(UUID())"
		let store = UserDefaults(suiteName: suite)!
		defer { store.removePersistentDomain(forName: suite) }
		let preferences = Preferences(store: store)
		#expect(!preferences.splitCalls)
		#expect(preferences.callEndDelay == 20)
		#expect(preferences.callSplitDelay == 5)
		if splitting { preferences.splitCalls = true }
		if let delay { preferences.callSplitDelay = delay }
		let persisted = Preferences(store: store)
		#expect(persisted.splitCalls == splitting)
		#expect(persisted.callSplitDelay == (delay ?? 5))
		let detector = CallDetector(preferences: preferences)
		var events: [Event] = []
		var time: TimeInterval = 0
		var endedAt: TimeInterval?
		detector.onCallStarted = { events.append(.started($0)) }
		detector.onMicrophoneReleased = { events.append(.released) }
		detector.onMicrophoneRetaken = { events.append(.retaken) }
		detector.onCallEnded = {
			events.append(.ended)
			endedAt = time
		}

		for (sampleTime, match) in samples {
			time = sampleTime
			detector.observe(match, at: time)
		}

		#expect(events == expected)
		if let expectedEnd { #expect(endedAt == expectedEnd) }
	}
}
