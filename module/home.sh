# Only accept a single flattened HOME component. Ignore diagnostic lines.
resolve_home() {
    for mode in --components --brief; do
        raw=$(cmd package resolve-activity "$mode" --user 0 -a android.intent.action.MAIN -c android.intent.category.HOME 2>/dev/null) || continue
        component=$(printf '%s\n' "$raw" | sed -n 's/^[[:space:]]*\([[:alnum:]_.][[:alnum:]_.]*\/[[:alnum:]_.$][[:alnum:]_.$]*\)[[:space:]]*$/\1/p')
        case "$component" in
            *[[:space:]]*) return 1 ;;
            android/*|com.android.intentresolver/*|'') continue ;;
            *) echo "$component"; return 0 ;;
        esac
    done
    return 1
}
