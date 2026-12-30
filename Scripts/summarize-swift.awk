# Count successful invocations from one Swift Testing run. Parameterized
# functions emit a single completion plus a case count. Never count both.
 /skipped\.$/ { skipped++; print; next }
 /Test run with .* passed after / {
    for (i=1; i<=NF; i++) if ($i == "with") functions = $(i+1)
    print
    next
 }
 / Test .* passed after / {
    if (/ with [0-9]+ test cases? passed after /) {
        for (i=2; i<=NF; i++) if ($i == "test" && $(i+1) ~ /^cases?$/ && $(i+2) == "passed") {
            cases += $(i-1)
            groups++
        }
    } else singles++
 }
 END {
    if (!functions || groups + singles + skipped != functions) {
        print "Swift case counts unavailable. Inspect the full test log." > "/dev/stderr"
    } else {
        printf "%d native cases passed (%d parameterized cases across %d functions, %d single cases). %d functions skipped.\n", \
            cases + singles, cases, groups, singles, skipped
    }
 }
