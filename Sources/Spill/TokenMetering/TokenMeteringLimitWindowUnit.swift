/// The unit a limit window is named in ("5-hour", "2-week"); its raw value
/// selects the localized `format.limits_window_*` template.
enum TokenMeteringLimitWindowUnit: String {
    case minutes
    case hours
    case days
    case weeks
}
