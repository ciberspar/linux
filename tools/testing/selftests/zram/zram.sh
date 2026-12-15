#!/bin/bash
# SPDX-License-Identifier: GPL-2.0

TCID="zram.sh"

. ./zram_lib.sh

run_zram()
{
	local skipped=0
	local failed=0
	local result

	echo "--------------------"
	echo "running zram tests"
	echo "--------------------"

	./zram01.sh
	result=$?

	case "$result" in
		0)
			;;
		4)
			skipped=$((skipped + 1))
			;;
		*)
			failed=1
			;;
	esac

	echo ""

	./zram02.sh
	result=$?

	case "$result" in
		0)
			;;
		4)
			skipped=$((skipped + 1))
			;;
		*)
			failed=1
			;;
	esac

	if [ "$failed" -eq 0 ] && [ "$skipped" -eq 2 ]; then
		return 4
	fi

	return "$failed"
}

check_prereqs

run_zram
exit $?
