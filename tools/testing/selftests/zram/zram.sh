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
	if [ "$result" -eq 1 ]; then
		failed=1
	elif [ "$result" -ne 0 ] && [ "$result" -ne 4 ]; then
		failed=1
	fi
	if [ "$result" -eq 4 ]; then
    skipped=$((skipped + 1))
    fi

	echo ""

	./zram02.sh
	result=$?
	if [ "$result" -eq 1 ]; then
		failed=1
	elif [ "$result" -ne 0 ] && [ "$result" -ne 4 ]; then
		failed=1
	fi
	if [ "$result" -eq 4 ]; then
    skipped=$((skipped + 1))
    fi

	if [ "$failed" -eq 0 ] && [ "$skipped" -eq 2 ]; then
		return 4
	fi

	return "$failed"
}

check_prereqs

run_zram
exit $?
