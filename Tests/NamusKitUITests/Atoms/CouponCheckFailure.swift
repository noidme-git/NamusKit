/// A coupon check that couldn't reach the app's server, as the coupon field's tests throw it.
enum CouponCheckFailure: Error {
    case offline
}
