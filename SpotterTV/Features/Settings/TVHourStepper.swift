/// The hour stepper's arithmetic: one step, clamped to the setting's range (never leaves it).
enum TVHourStepper {
    static func stepped(_ hours: Int, by delta: Int, in range: ClosedRange<Int>) -> Int {
        min(max(hours + delta, range.lowerBound), range.upperBound)
    }
}
