#!/bin/bash
# Asks the real questions in questions.txt and looks for the right words in each answer. Use: questions.sh <sanad> [part] [parts] [file]
# new.txt has questions that Sanad was not improved with, so its score is the honest one.
# The answers come from the web of today, so a miss is something to read, not always a mistake.
cd "$(dirname "$0")"
sanad="$1" part="${2:-1}" parts="${3:-1}" n=0 good=0 all=0
while IFS=$'\t' read -r ask right; do
    n=$((n + 1)); [ $((n % parts)) = $((part % parts)) ] || continue
    from=$SECONDS answer="$("$sanad" "$ask" 2>steps.txt </dev/null)" all=$((all + 1))
    if sed '/^•/,$d' <<<"$answer" | grep -v '^$' | grep -qE "$right"; then good=$((good + 1)) mark="RIGHT"; else mark="LOOK"; fi
    printf '\n=== %s  %s  (%s s)\n' "$mark" "$ask" "$((SECONDS - from))"
    grep -E '^(✓|✗|!)' steps.txt | tr '\n' ' '; echo; echo "$answer"
done <"${4:-questions.txt}"
rm -f steps.txt
echo; echo "TOTAL $good of $all"
