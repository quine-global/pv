#!/bin/sh
#
# Report which test scripts use each of the available short options,
# highlighting any options which aren't tested at all.
#
# This isn't foolproof, and will in particular miss a call to an option
# which was passed via a variable, e.g.  "xyz=-a; runTestSubject $xyz".
#
# Run this from the directory containing the configure.ac file.
#
# Copyright 2026 Andrew Wood
# License GPLv3+: GNU GPL version 3 or later; see `docs/COPYING'.

topDir='.'

test -e "${topDir}/configure.ac" \
|| { printf '%s: %s: %s\n' "${0##*/}" "${topDir}/configure.ac" 'not found' 1>&2; exit 1; }

workDir="$(mktemp -d)" || exit 1
trap 'rm -rf "${workDir}"' EXIT

# List the available options, excluding --debug, giving the short option
# letter first, then the long option name, such as "h help".
sed -n '/struct option long_options/,/};/p' "${topDir}"/src/main/options.c \
| sed -n '/^.*"\([^"]\+\)"[^'"'"']*'"'"'\(.\).*$/s//\2 \1/p' \
| grep -v '^!' \
> "${workDir}/options"

# List only the short options, removing duplicates (since some options have
# several aliases, like "-O / --sparse / --sparse-output").
awk '{print $1}' < "${workDir}/options" | sort -u > "${workDir}/shortOptions"

# For each test script, find any invocations of runTestSubject or
# ${testSubject} and determine the options passed to them.
mkdir "${workDir}/testedShort" "${workDir}/testedLong"
find "${topDir}/tests" -type f -name "*.test" -print \
| sort \
| while read -r testFile; do
	# Strip the path from the filename since "find -printf '%f\n'" isn't
	# available on BSDs.
	testFile="${testFile##*/}"
	# Rejoin lines ending in "\"; then break lines on command endings,
	# redirections, and pipes; then find only lines calling
	# runTestSubject or ${testSubject} and remove everything up to that
	# invocation; remove anything after the end-of-option marker "--";
	# then split lines on spaces to get one argument per line and show
	# only lines starting "-", i.e. option arguments; finally, remove
	# any trailing " from invocations that were within quotes, such as
	# when calling runInTerminal.
	# shellcheck disable=SC2020 # for the "tr ... \n\n\n\n".
	tr -d '!' < "${topDir}/tests/${testFile}" \
	| tr '\n' '!' \
	| sed 's,\\!,,g' \
	| tr '!;<>|' '\n\n\n\n\n' \
	| sed -n '/^.*\(runTestSubject\|{testSubject}\)/s///p' \
	| sed 's/ -- .*$//' \
	| tr ' ' '\n' \
	| sed -n '/^-/{s/"$//;p}' \
	> "${workDir}/allOptionsUsedByTest"

	# List the short and long options in separate files.
	grep -E '^-[^-]' < "${workDir}/allOptionsUsedByTest" \
	> "${workDir}/testedShort/${testFile}"
	grep -E '^--' < "${workDir}/allOptionsUsedByTest" \
	> "${workDir}/testedLong/${testFile}"
done

# Report on the test coverage for each of the short options.
countChecked=0
countUntestedShort=0
countUntestedEntirely=0
listUntestedShort=''
listUntestedEntirely=''
{
while read -r shortOption; do
	longOptions="$(awk -v "opt=${shortOption}" '$1==opt {print $2}' < "${workDir}/options" | tr '\n' ' ')"

	grep -Frl "${shortOption}" "${workDir}/testedShort/" \
	| awk -F '/' '{print $NF}' \
	> "${workDir}/testsUsingShortOption"

	{
	for longOption in ${longOptions}; do
		grep -Erl "^--${longOption}\$" "${workDir}/testedLong/"
	done
	} | awk -F '/' '{print $NF}' | sort -u > "${workDir}/testsUsingLongOption"

	testedStatus='++ Short option covered'
	if ! test -s "${workDir}/testsUsingShortOption"; then
		if test -s "${workDir}/testsUsingLongOption"; then
			testedStatus='** Only long option covered'
			countUntestedShort=$((1+countUntestedShort))
			listUntestedShort="${listUntestedShort} ${shortOption}"
		else
			testedStatus='!! Not covered'
			printf '%s\n' "${shortOption}" >> "${workDir}/untestedEntirely"
			countUntestedEntirely=$((1+countUntestedEntirely))
			listUntestedEntirely="${listUntestedEntirely} ${shortOption}"
		fi
	fi
	printf '%-30s | -%s, --%s\n' "${testedStatus}" "${shortOption}" "$(printf '%s\n' "${longOptions}" | sed 's/ /, --/g;s/, --$//')"
	cat "${workDir}/testsUsingShortOption" "${workDir}/testsUsingLongOption" \
	| sort -u \
	| sed 's/^/    /;s/\.test$//'
	printf '\n'
	countChecked=$((1+countChecked))
done
} < "${workDir}/shortOptions"

test -n "${listUntestedShort}" && listUntestedShort=" (${listUntestedShort# })"
test -n "${listUntestedEntirely}" && listUntestedEntirely=" (${listUntestedEntirely# })"

printf '%-77s\n' '' | tr ' ' '-'
printf '%40s: %d\n' 'Number of options checked' "${countChecked}"
printf '%40s: %d%s\n' 'Options with only the long form tested' "${countUntestedShort}" "${listUntestedShort}"
printf '%40s: %d%s\n' 'Options with no associated tests' "${countUntestedEntirely}" "${listUntestedEntirely}"
printf '%-77s\n' '' | tr ' ' '-'
printf '%s\n' '(TODO) - Note that this gives no indication of valgrind coverage.'
