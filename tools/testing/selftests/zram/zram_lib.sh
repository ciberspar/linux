
#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (c) 2015 Oracle and/or its affiliates. All Rights Reserved.
#
# Author: Alexey Kodanev <alexey.kodanev@oracle.com>
# Modified: Naresh Kamboj <naresh.kamboj@linaro.org>

dev_makeswap=-1
dev_mounted=-1
dev_start=0
dev_end=-1
dev_ids=""
dev_swap_ids=""
dev_mounted_ids=""
module_load=-1
sys_control=-1

# Kselftest framework requirement - SKIP code is 4.
ksft_skip=4

zram_error()
{
	echo "FAIL: $*" >&2
	ERR_CODE=1
}

kernel_version=$(uname -r | cut -d'.' -f1,2)
kernel_major=${kernel_version%.*}
kernel_minor=${kernel_version#*.}

trap INT

check_prereqs()
{
	local msg="skip all tests:"
	local uid

	uid=$(id -u)

	if [ "$uid" -ne 0 ]; then
		echo "$msg must be run as root" >&2
		exit "$ksft_skip"
	fi
}

kernel_gte()
{
	local major=${1%.*}
	local minor=${1#*.}

	if [ "$kernel_major" -gt "$major" ]; then
		return 0
	elif [ "$kernel_major" -eq "$major" ] &&
	     [ "$kernel_minor" -ge "$minor" ]; then
		return 0
	fi

	return 1
}

zram_cleanup()
{
	local i
	local remaining_swap_ids=""
	local remaining_mounted_ids=""
	local remaining_ids=""
	local blocked_ids=""
	local reset_failed

	echo "zram cleanup"

	# Disable all swap devices activated by this test.
	for i in $dev_swap_ids; do
		if ! swapoff "/dev/zram$i"; then
			zram_error "swapoff failed on /dev/zram$i during cleanup"
			remaining_swap_ids="$remaining_swap_ids $i"
			blocked_ids="$blocked_ids $i"
		fi
	done

	dev_swap_ids=${remaining_swap_ids# }
	[ -z "$dev_swap_ids" ] && dev_makeswap=-1

	# Unmount filesystems and remove only test-created directories.
	for i in $dev_mounted_ids; do
		if mountpoint -q "zram$i"; then
			if ! umount "zram$i"; then
				zram_error "umount failed on zram$i during cleanup"
				remaining_mounted_ids="$remaining_mounted_ids $i"
				blocked_ids="$blocked_ids $i"
				continue
			fi
		fi

		if [ -d "zram$i" ]; then
			if ! rmdir "zram$i"; then
				zram_error "failed to remove mount directory zram$i"
				remaining_mounted_ids="$remaining_mounted_ids $i"
			fi
		fi
	done

	dev_mounted_ids=${remaining_mounted_ids# }
	[ -z "$dev_mounted_ids" ] && dev_mounted=-1

	# Reset and remove devices only when they are no longer in use.
	for i in $dev_ids; do
		case " $blocked_ids " in
			*" $i "*)
				remaining_ids="$remaining_ids $i"
				continue
				;;
		esac

		reset_failed=0

		if [ -e "/sys/block/zram$i/reset" ]; then
			if ! echo 1 > "/sys/block/zram$i/reset"; then
				zram_error "reset failed on zram$i"
				reset_failed=1
			fi
		fi

		if [ "$reset_failed" -eq 1 ]; then
			remaining_ids="$remaining_ids $i"
			continue
		fi

		# Remove devices created through zram-control.
		if [ "$sys_control" -eq 1 ] &&
		   [ -e "/sys/block/zram$i" ]; then
			if ! echo "$i" > /sys/class/zram-control/hot_remove; then
				zram_error "hot_remove failed on zram$i"
				remaining_ids="$remaining_ids $i"
			fi
		fi
	done

	dev_ids=${remaining_ids# }

	# Unload the module only when this test loaded it.
	if [ "$module_load" -eq 1 ] && [ -z "$dev_ids" ]; then
		if rmmod zram > /dev/null 2>&1; then
			module_load=-1
		else
			zram_error "failed to unload zram module"
		fi
	fi

	dev_start=0
	dev_end=-1
	dev_makeswap=-1
	dev_mounted=-1

	if [ -z "$dev_ids" ] && [ -z "$dev_swap_ids" ] &&
	   [ -z "$dev_mounted_ids" ]; then
		sys_control=-1
	fi
}

zram_load()
{
	local i
	local added_id

	echo "create '$dev_num' zram device(s)"

	# zram module loaded, new kernel.
	if [ -d /sys/class/zram-control ]; then
		echo "zram modules already loaded, kernel supports" \
			"zram-control interface"

		sys_control=1

		for i in $(seq 1 "$dev_num"); do
			if ! added_id=$(cat /sys/class/zram-control/hot_add); then
				zram_error "failed to add zram device"
				zram_cleanup
				return 1
			fi

			case "$added_id" in
				''|*[!0-9]*)
					zram_error "invalid zram device ID returned by hot_add"
					zram_cleanup
					return 1
					;;
			esac

			# Register the ID immediately so cleanup can remove it
			# even if the following sysfs check fails.
			dev_ids="$dev_ids $added_id"

			if [ ! -e "/sys/block/zram$added_id" ]; then
				zram_error "zram device $added_id was not created"
				zram_cleanup
				return 1
			fi
		done

		dev_ids=${dev_ids# }
		echo "created zram devices: $dev_ids"
		return 0
	fi

	# Detect old kernel or built-in.
	if ! modprobe zram num_devices="$dev_num"; then
		zram_error "failed to load zram module"
		return 1
	fi

	if grep -q '^zram' /proc/modules; then
		if ! rmmod zram > /dev/null 2>&1; then
			echo "zram module is being used on old kernel" \
				"without zram-control interface"
			return "$ksft_skip"
		fi
	else
		echo "test needs CONFIG_ZRAM=m on old kernels without" \
			"zram-control interface"
		return "$ksft_skip"
	fi

	if ! modprobe zram num_devices="$dev_num"; then
		zram_error "failed to load zram module"
		return 1
	fi

	module_load=1
	dev_start=0
	dev_end=$((dev_num - 1))

	for i in $(seq "$dev_start" "$dev_end"); do
		dev_ids="$dev_ids $i"

		if [ ! -e "/sys/block/zram$i" ]; then
			zram_error "zram device $i was not created"
			zram_cleanup
			return 1
		fi
	done

	dev_ids=${dev_ids# }
	echo "created zram devices: $dev_ids"
	return 0
}

zram_max_streams()
{
	local i
	local max_s
	local sys_path
	local max_streams
	local index=1
	local failed=0

	echo "set max_comp_streams to zram device(s)"

	if kernel_gte 4.7; then
		echo "The device attribute max_comp_streams was deprecated in 4.7"
		return 0
	fi

	for i in $dev_ids; do
		max_s=$(echo "$zram_max_streams" | cut -d' ' -f"$index")
		sys_path="/sys/block/zram$i/max_comp_streams"

		if [ -z "$max_s" ]; then
			zram_error "missing max_comp_streams value for zram$i"
			failed=1
			index=$((index + 1))
			continue
		fi

		if ! echo "$max_s" > "$sys_path"; then
			zram_error "can't set '$max_s' to $sys_path"
			failed=1
			index=$((index + 1))
			continue
		fi

		sleep 1
		max_streams=$(cat "$sys_path")

		if [ "$max_s" -ne "$max_streams" ]; then
			zram_error "can't set max_streams '$max_s', got '$max_streams'"
			failed=1
		fi

		echo "$sys_path = '$max_streams'"
		index=$((index + 1))
	done

	return "$failed"
}

zram_compress_alg()
{
	local i
	local alg
	local sys_path
	local index=1
	local failed=0

	echo "test that we can set compression algorithm"

	for alg in $zram_algs; do
		i=$(echo "$dev_ids" | cut -d' ' -f"$index")

		if [ -z "$i" ]; then
			zram_error "missing zram device for compression algorithm '$alg'"
			failed=1
			index=$((index + 1))
			continue
		fi

		sys_path="/sys/block/zram$i/comp_algorithm"
		echo "supported algs: $(cat "$sys_path")"

		if ! echo "$alg" > "$sys_path"; then
			zram_error "can't set compression algorithm '$alg' on /dev/zram$i"
			failed=1
			index=$((index + 1))
			continue
		fi

		echo "$sys_path = '$alg'"
		index=$((index + 1))
	done

	return "$failed"
}

zram_set_disksizes()
{
	local i
	local ds
	local sys_path
	local index=1
	local failed=0

	echo "set disk size to zram device(s)"

	for i in $dev_ids; do
		ds=$(echo "$zram_sizes" | cut -d' ' -f"$index")
		sys_path="/sys/block/zram$i/disksize"

		if [ -z "$ds" ]; then
			zram_error "missing disk size for zram$i"
			failed=1
			index=$((index + 1))
			continue
		fi

		if ! echo "$ds" > "$sys_path"; then
			zram_error "can't set disk size '$ds' on /dev/zram$i"
			failed=1
			index=$((index + 1))
			continue
		fi

		echo "$sys_path = '$ds'"
		index=$((index + 1))
	done

	return "$failed"
}

zram_set_memlimit()
{
	local i
	local ds
	local sys_path
	local index=1
	local failed=0

	echo "set memory limit to zram device(s)"

	for i in $dev_ids; do
		ds=$(echo "$zram_mem_limits" | cut -d' ' -f"$index")
		sys_path="/sys/block/zram$i/mem_limit"

		if [ -z "$ds" ]; then
			zram_error "missing memory limit for zram$i"
			failed=1
			index=$((index + 1))
			continue
		fi

		if ! echo "$ds" > "$sys_path"; then
			zram_error "can't set memory limit '$ds' on /dev/zram$i"
			failed=1
			index=$((index + 1))
			continue
		fi

		echo "$sys_path = '$ds'"
		index=$((index + 1))
	done

	return "$failed"
}

zram_makeswap()
{
	local i
	local failed=0

	echo "make swap with zram device(s)"

	for i in $dev_ids; do
		if ! mkswap "/dev/zram$i" > err.log 2>&1; then
			cat err.log
			zram_error "mkswap failed on /dev/zram$i"
			failed=1
			continue
		fi

		if ! swapon "/dev/zram$i" > err.log 2>&1; then
			cat err.log
			zram_error "swapon failed on /dev/zram$i"
			failed=1
			continue
		fi

		dev_swap_ids="$dev_swap_ids $i"
		dev_makeswap=$i
		echo "done with /dev/zram$i"
	done

	if [ "$failed" -eq 0 ]; then
		echo "zram making mkswap and swapon: OK"
	fi

	return "$failed"
}

zram_swapoff()
{
	local i
	local failed=0
	local remaining=""

	for i in $dev_swap_ids; do
		if ! swapoff "/dev/zram$i" > err.log 2>&1; then
			cat err.log
			zram_error "swapoff failed on /dev/zram$i"
			failed=1
			remaining="$remaining $i"
		else
			echo "swapoff /dev/zram$i: OK"
		fi
	done

	dev_swap_ids=${remaining# }

	return "$failed"
}

zram_makefs()
{
	local i
	local fs
	local failed=0
	local index=1

	for i in $dev_ids; do
		fs=$(echo "$zram_filesystems" | cut -d' ' -f"$index")

		if [ -z "$fs" ]; then
			zram_error "missing filesystem for zram$i"
			failed=1
			index=$((index + 1))
			continue
		fi

		# If requested filesystem is not supported, use ext2.
		if ! command -v "mkfs.$fs" > /dev/null 2>&1; then
			fs=ext2
		fi

		echo "make $fs filesystem on /dev/zram$i"

		if ! "mkfs.$fs" "/dev/zram$i" > err.log 2>&1; then
			cat err.log
			zram_error "mkfs.$fs failed on /dev/zram$i"
			failed=1
		else
			echo "zram mkfs.$fs: OK"
		fi

		index=$((index + 1))
	done

	return "$failed"
}

zram_mount()
{
	local i
	local failed=0

	for i in $dev_ids; do
		echo "mount /dev/zram$i"

		# Do not reuse or remove a directory that existed before the test.
		if [ -e "zram$i" ] || [ -L "zram$i" ]; then
			zram_error "mount directory zram$i already exists"
			failed=1
			continue
		fi

		if ! mkdir "zram$i"; then
			zram_error "can't create mount directory zram$i"
			failed=1
			continue
		fi

		if ! mount "/dev/zram$i" "zram$i" > err.log 2>&1; then
			cat err.log
			zram_error "mount failed on /dev/zram$i"
			rmdir "zram$i" 2>/dev/null
			failed=1
			continue
		fi

		dev_mounted_ids="$dev_mounted_ids $i"
		dev_mounted=$i
		echo "mounted /dev/zram$i"
	done

	return "$failed"
}
