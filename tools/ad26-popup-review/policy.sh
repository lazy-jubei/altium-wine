# Pure requested mode only; caller must first prove exact host/editor/runtime/driver.
ad26_popup_owner_requested() {
    case "$1:$2" in
        auto:air|1:air|1:intel) return 0 ;;
        *) return 1 ;;
    esac
}
