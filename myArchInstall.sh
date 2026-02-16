#!/bin/bash

TIMEZONE="America/Mexico_City"
read -p "username: " USERNAME
read -p "pcname: " HOSTNAME
read -p "SSID: " WIFI_SSID
read -s -p "Wifi password: " WIFI_PASS
echo ""

DISK=$(lsblk -dno NAME | grep -v "loop" | head -n1)
DISK_PATH="/dev/$DISK"
echo "Disk in use: $DISK_PATH"

timedatectl set-timezone $TIMEZONE

ADAPTER=$(iwctl adapter list | awk '/powa/ {print $2}' | head -n1)
iwctl adapter "$ADAPTER" set-property Powered on
iwctl station all scan
iwctl station all connect "$WIFI_SSID" --passphrase "$WIFI_PASS"

echo "Making the partitions $DISK_PATH..."
sed -e 's/\s*\([\+0-9a-zA-Z]*\).*/\1/' << EOF | fdisk $DISK_PATH
  g # Nueva tabla GPT
  n # EFI
  1
  
  +512M
  n # Swap
  2
  
  +4G
  n # Root
  3
  
  
  t
  1
  1
  t
  2
  19
  w
EOF

if [[ $DISK_PATH == *"nvme"* ]]; then
    P1="${DISK_PATH}p1"; P2="${DISK_PATH}p2"; P3="${DISK_PATH}p3"
else
    P1="${DISK_PATH}1"; P2="${DISK_PATH}2"; P3="${DISK_PATH}3"
fi

mkfs.fat -F 32 "$P1"
mkswap "$P2"
swapon "$P2"
mkfs.ext4 "$P3"

mount "$P3" /mnt
mount --mkdir "$P1" /mnt/boot

pacstrap /mnt base base-devel linux-zen linux-firmware linux-headers nano networkmanager grub efibootmgr

genfstab -U /mnt >> /mnt/etc/fstab

cat <<INNER_EOF > /mnt/setup_chroot.sh
ln -sf /usr/share/zoneinfo/$TIMEZONE /etc/localtime
hwclock --systohc
echo "$HOSTNAME" > /etc/hostname

echo "Configuring Mirrorlist..."
pacman -S --noconfirm reflector
reflector --latest 10 --sort rate --save /etc/pacman.d/mirrorlist

echo "ROOT password:"
passwd

useradd -m -g users -G wheel -s /bin/bash "$USERNAME"
echo "$USERNAME password:"
passwd "$USERNAME"

pacman -S --noconfirm networkmanager grub efibootmgr
systemctl enable NetworkManager

grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB
grub-mkconfig -o /boot/grub/grub.cfg

exit
INNER_EOF

arch-chroot /mnt bash /setup_chroot.sh

# Limpieza
rm /mnt/setup_chroot.sh
umount -R /mnt
echo "Instalation completed. you can reboot now."
