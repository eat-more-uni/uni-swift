import SwiftUI

/// Hour, minute and second wheels choosing a length of time. With
/// `allowsRange`, a Range switch adds a second set of wheels for the
/// longest length, as the step editor's timers need.
struct UniDurationPicker: View {
    @Binding var duration: TimerDuration
    var allowsRange = false

    private var isRange: Binding<Bool> {
        Binding(
            get: { duration.maximumSeconds != duration.minimumSeconds },
            set: { isRange in
                duration.maximumSeconds = isRange ? duration.minimumSeconds + 300 : duration.minimumSeconds
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s3) {
            if allowsRange, isRange.wrappedValue {
                Text("Shortest").uniText(UniFont.overline)
            }
            UniDurationWheels(seconds: Binding(
                get: { duration.minimumSeconds },
                set: { seconds in
                    let wasRange = isRange.wrappedValue
                    duration.minimumSeconds = seconds
                    if !wasRange { duration.maximumSeconds = seconds }
                }
            ))

            if allowsRange {
                Toggle("Range", isOn: isRange.animation(UniMotion.standard))
                    .uniText(UniFont.body)
                    .tint(UniColor.selected)
                if isRange.wrappedValue {
                    Text("Longest").uniText(UniFont.overline)
                    UniDurationWheels(seconds: $duration.maximumSeconds)
                }
            }
        }
    }
}

/// Three wheels for hours, minutes and seconds.
struct UniDurationWheels: View {
    @Binding var seconds: Int

    private var parts: Binding<DurationParts> {
        Binding(get: { DurationParts(seconds: seconds) }, set: { seconds = $0.totalSeconds })
    }

    var body: some View {
        HStack(spacing: 0) {
            wheel("hr", selection: parts.hours, range: 0..<24)
            wheel("min", selection: parts.minutes, range: 0..<60)
            wheel("sec", selection: parts.seconds, range: 0..<60)
        }
        .frame(height: 140)
        .sensoryFeedback(.selection, trigger: seconds)
    }

    private func wheel(_ unit: String, selection: Binding<Int>, range: Range<Int>) -> some View {
        Picker(unit, selection: selection) {
            ForEach(range, id: \.self) { value in
                Text("\(value) \(unit)").tag(value)
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
        .clipped()
    }
}

/// A duration split for the hour, minute and second wheels.
struct DurationParts: Equatable {
    var hours: Int
    var minutes: Int
    var seconds: Int

    init(seconds total: Int) {
        hours = total / 3600
        minutes = total % 3600 / 60
        seconds = total % 60
    }

    var totalSeconds: Int { hours * 3600 + minutes * 60 + seconds }
}
