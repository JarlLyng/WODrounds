//
//  WODroundsLiveBundle.swift
//  WODrounds Live (widget extension)
//
//  The workout's Live Activity (#224): the Lock Screen, the Dynamic Island and, on a
//  paired Apple Watch, the Smart Stack. Nothing here runs the timer; the app does, and sends
//  the state (LiveActivity/WorkoutActivityAttributes.swift).
//

import SwiftUI
import WidgetKit

@main
struct WODroundsLiveBundle: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivityWidget()
    }
}
