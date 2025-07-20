#!/bin/bash -e
#脚本开头设置了 set -e 命令失败时会立即退出。此时可以通过 || 覆盖
### BEGIN INIT INFO
# Provides:          LubanCat
# Required-Start:
# Required-Stop:
# Default-Start:
# Default-Stop:
# Short-Description:
# Description:       This script initializes custom services or configurations at boot time.
### END INIT INFO

PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
exec > /tmp/boot_init.log 2>&1

board_info() {
	if [[ "$2" == "rk3566" ||  "$2" == "rk3568" ]]; then
		case $1 in
			0000)
				BOARD_NAME='LubanCat-1'
				BOARD_DTB='rk3566-lubancat-1.dtb'
				BOARD_uEnv='uEnvLubanCat1.txt'
				;;
			0500 |\
			0600)
				BOARD_NAME='LubanCat-2N'
				BOARD_DTB='rk3568-lubancat-2n.dtb'
				BOARD_uEnv='uEnvLubanCat2N.txt'
				;;
			*)
				echo "Device ID Error !!!"
				BOARD_NAME='LubanCat-RK356X'
				BOARD_DTB='rk356x-lubancat-generic.dtb'
				BOARD_uEnv='uEnvLubanCat.txt'
				;;
		esac
	elif [[ "$2" == "rk3588" ||  "$2" == "rk3588s" ]]; then
			case $1 in
			0505)
				BOARD_NAME='vis-RK3588-2025'
				BOARD_DTB='rk3588-vis-5.dtb'
				BOARD_uEnv='uEnv.txt'
				;;
			0101)
				BOARD_NAME='reserve1'
				BOARD_DTB='rk3588-vis-1.dtb'
				BOARD_uEnv='uEnv01.txt'
				;;
			0202)
				BOARD_NAME='reserve2'
				BOARD_DTB='rk3588-vis-2.dtb'
				BOARD_uEnv='uEnv02.txt'
				;;
			*)
				echo "Device ID Error !!!"
				BOARD_NAME='vis-generic-RK3588'
				BOARD_DTB='rk3588-lubancat-generic.dtb'
				BOARD_uEnv='uEnvgeneric.txt'
				;;
		esac
	fi

	echo "BOARD_NAME:"$BOARD_NAME
	echo "BOARD_DTB:"$BOARD_DTB
	echo "BOARD_uEnv:"$BOARD_uEnv
}

# voltage_scale
# 1.7578125 1.8v/10bit
# 3.222656250 3.3v/10bit
# 0.439453125 1.8v/12bit
# 0.8056640625 3.3v/12bit
get_index(){

	ADC_RAW=$(cat /sys/bus/iio/devices/iio\:device0/in_voltage${1}_raw)
	echo ADC_CH:$1 ADC_RAW:$ADC_RAW
	INDEX=0xff

	if [ $(echo "$ADC_voltage_scale > 1 "|bc) -eq 1 ] ; then
		declare -a ADC_INDEX=(0 344 460 595 732 858 975 1024)
	else
		declare -a ADC_INDEX=(100 2048 2400 2730 3079 3850 3966 4095)
	fi

	for i in 00 01 02 03 04 05 06 07; do
		if [ $ADC_RAW -lt ${ADC_INDEX[$i]} ]; then
			INDEX=$i
			break
		fi
	done
}

board_id() {
	ADC_voltage_scale=$(cat /sys/bus/iio/devices/iio\:device0/in_voltage_scale)
	echo "ADC_voltage_scale:"$ADC_voltage_scale

	SOC_type=$(cat /proc/device-tree/compatible | cut -d,  -f 3 | sed 's/\x0//g')
	echo "SOC_type:"$SOC_type

	if [[ "$SOC_type" == "rk3128" ]]; then
		get_index 0; ADC_INDEX_H=$INDEX
		get_index 2; ADC_INDEX_L=$INDEX
	else
		get_index 5; ADC_INDEX_H=$INDEX
		#get_index 3;
					ADC_INDEX_L=$INDEX
	fi

	BOARD_ID=$ADC_INDEX_H$ADC_INDEX_L
	echo "BOARD_ID:"$BOARD_ID
}

board_id
board_info ${BOARD_ID} ${SOC_type}

# first boot configure

until [ -e "/dev/disk/by-partlabel/boot" ]
do
	echo "wait /dev/disk/by-partlabel/boot"
	sleep 0.1
done

if [ ! -e "/boot/boot_init" ] ; then
	if [ ! -e "/dev/disk/by-partlabel/userdata" ] ; then
		if [ ! -L "/boot/rk-kernel.dtb" ] ; then
			Root_Part=$(findmnt -n -o SOURCE /)
			echo "INFO: Root_Part@: "$Root_Part
			# 解析分区表获取boot分区盘符(mmcblk0)
			DISK=$(lsblk -no PKNAME "$Root_Part")
			Boot_Part=""
			if [ -e "/dev/disk/by-label/boot" ]; then
				Boot_Part=$(realpath "/dev/disk/by-label/boot")
				echo "INFO: (by realpath)Boot_Part@: "$Boot_Part
			else
				# 没有boot标签则查找第一个分区
				Boot_Part="/dev/${DISK}p2"  # 默认boot分区
				# 验证分区是否存在
				if [ ! -e "$Boot_Part" ]; then
					echo "ERROR: Boot partition $Boot_Part not found"
					echo "Available partitions:"
					ls -1 /dev/${DISK}p*
					exit 1
				fi
			fi
			echo "当前工作目录0:"$(pwd)  # 调试输出
			mount "$Boot_Part" /boot || echo "警告: 挂载boot异常"
			#echo "$Boot_Part  /boot  auto  defaults  0 2" >> /etc/fstab
			if ! grep -q "^[[:space:]]*$Boot_Part[[:space:]]\+/boot[[:space:]]" /etc/fstab; then
				echo "$Boot_Part  /boot  auto  defaults  0 2" >> /etc/fstab
			fi
			echo "当前工作目录1:"$(pwd)  # 调试输出
		fi

		service lightdm stop || echo "skip error"

		apt install -fy --allow-downgrades /boot/kerneldeb/* || true
		apt-mark hold linux-headers-$(uname -r) linux-image-$(uname -r) || true
		echo "当前工作目录2"$(pwd)  # 调试输出
		ln -f /boot/dtb/$BOARD_DTB /boot/rk-kernel.dtb
		#ln -sf $BOARD_uEnv /boot/uEnv/uEnv.txt
		# 软链接形式的设备树文件 (rk-kernel.dtb → dtb/rk3588-lubancat-5.dtb) 在断电重启后导致系统无法启动
		# 冷启动时 U-Boot 的 ​​FAT/ext4 驱动可能未完全初始化符号链接解析功能​​
		# 部分 U-Boot 版本对 FAT/ext4 文件系统的软链接解析不完善，冷启动可能无法正确追踪链接目标
		# 某些 U-Boot 版本（尤其是定制分支）对文件系统的高级功能（如软链接、长文件名）支持不完善
		#
		touch /boot/boot_init
		rm -f /boot/kerneldeb/*
		#cp -f /boot/logo_kernel.bmp /boot/logo.bmp
		reboot
	else
		echo "PARTLABEL=oem  /oem  ext2  defaults  0 2" >> /etc/fstab
		echo "PARTLABEL=userdata  /userdata  ext2  defaults  0 2" >> /etc/fstab
		touch /boot/boot_init
	fi
fi
