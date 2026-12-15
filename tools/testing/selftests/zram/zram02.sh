#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (c) 2015 Oracle and/or its affiliates. All Rights Reserved.
#
# Test checks that we can create swap zram device.
#
# Author: Alexey Kododanev <alexey.kodanev@oracle.com>
# Modified: Naresh Kamboj <naresh.kamboj@linaro.org>

TCID="zram02"
ERR_CODE=0

. ./zram_lib.sh

# Test will create the following number of zram devices:
dev_num=1

# Number of items must be equal to dev_num.
zram_max_streams="2"

# Use bytes for compatibility with older kernels.
zram_sizes="1048576" # 1M
zram_mem_limits="1M"

check_prereqs

zram_load || exit $?

if [ "$ERR_CODE" -eq 0 ]; then
	zram_max_streams
fi

if [ "$ERR_CODE" -eq 0 ]; then
	zram_set_disksizes
fi

if [ "$ERR_CODE" -eq 0 ]; then
	zram_set_memlimit
fi

if [ "$ERR_CODE" -eq 0 ]; then
	zram_makeswap
fi

# Always attempt to disable swap devices that were activated,
# including devices activated before a later swapon failure.
if [ -n "$dev_swap_ids" ]; then
	zram_swapoff
fi

zram_cleanup

if [ "$ERR_CODE" -ne 0 ]; then
	echo "$TCID : [FAIL]"
	exit 1
fi

echo "$TCID : [PASS]"
exit 0
