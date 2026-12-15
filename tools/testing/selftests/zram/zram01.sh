#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (c) 2015 Oracle and/or its affiliates. All Rights Reserved.
#
# Test creates several zram devices with different filesystems on them.
# It fills each device with zeros and checks that compression works.
#
# Author: Alexey Kodanev <alexey.kodanev@oracle.com>
# Modified: Naresh Kamboj <naresh.kamboj@linaro.org>

TCID="zram01"
ERR_CODE=0

. ./zram_lib.sh

# Test will create the following number of zram devices:
dev_num=1

# Number of items must be equal to dev_num.
zram_max_streams="2"

# Use bytes for compatibility with older kernels.
zram_sizes="2097152" # 2MB
zram_mem_limits="2M"
zram_filesystems="ext4"
zram_algs="lzo"

zram_fill_fs()
{
	local i
	local b
	local mem_used_total
	local v

	for i in $dev_ids; do
		echo "fill zram$i..."
		b=0

		while true; do
			dd conv=notrunc if=/dev/zero of="zram${i}/file" \
				oflag=append count=1 bs=1024 status=none \
				> /dev/null 2>&1 || break

			b=$((b + 1))
		done

		echo "zram$i can be filled with '$b' KB"

		mem_used_total=$(awk '{print $3}' \
			"/sys/block/zram$i/mm_stat")

		if [ -z "$mem_used_total" ] || [ "$mem_used_total" -eq 0 ]; then
			zram_error "invalid memory usage reported by zram$i"
			return 1
		fi

		v=$((100 * 1024 * b / mem_used_total))

		if [ "$v" -lt 100 ]; then
			zram_error "compression ratio too low: 0.$v:1"
			return 1
		fi

		echo "zram compression ratio: $(echo "scale=2; $v / 100" | bc):1: OK"
	done
}

check_prereqs

zram_load || exit $?

if [ "$ERR_CODE" -eq 0 ]; then
	zram_max_streams
fi

if [ "$ERR_CODE" -eq 0 ]; then
	zram_compress_alg
fi

if [ "$ERR_CODE" -eq 0 ]; then
	zram_set_disksizes
fi

if [ "$ERR_CODE" -eq 0 ]; then
	zram_set_memlimit
fi

if [ "$ERR_CODE" -eq 0 ]; then
	zram_makefs
fi

if [ "$ERR_CODE" -eq 0 ]; then
	zram_mount
fi

if [ "$ERR_CODE" -eq 0 ]; then
	zram_fill_fs
fi

zram_cleanup

if [ "$ERR_CODE" -ne 0 ]; then
	echo "$TCID : [FAIL]"
	exit 1
fi

echo "$TCID : [PASS]"
exit 0
