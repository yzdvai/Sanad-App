#!/bin/bash
# Tries everything besides a single question. The answers are for a person to read. Use: functions.sh <sanad>
cd "$(dirname "$0")"
sanad="$1"
try() { printf '\n\n=================== %s\n' "$*"; from=$SECONDS; "$sanad" "$@" </dev/null 2>&1 | cat; echo "($((SECONDS - from)) s)"; }
try check message.txt
try check message-ar.txt
try message.txt
try message-ar.txt "كم طول الجسر في هذه الرسالة؟"
try "https://en.wikipedia.org/wiki/Riyadh_Metro"
try check "https://en.wikipedia.org/wiki/King_Fahd_Causeway"
try "Write a two-sentence thank-you message to my team"
try "Give me a report on tourism in Saudi Arabia this year"
try "وش الجديد في السعودية اليوم؟"
try "Today's news"
try "أخبار الرياضة اليوم"
try "كيف الطقس في الرياض بكرة؟"
try "Will it rain in Jeddah this week?"
printf '\n\n=================== follow-up questions\n'
printf 'Who was the first Saudi woman in space?\nWhen did she fly?\nAnd who flew with her?\n\n' | "$sanad" 2>&1 | cat
