extension Double {
    /// This number as a fraction a view can show, such as a transfer's progress: kept inside 0 to 1, or nil when it
    /// isn't a number. The one owner of that rule, for the values that carry a progress and the views that show one.
    var shownFraction: Double? {
        isNaN ? nil : min(max(self, 0), 1)
    }
}
