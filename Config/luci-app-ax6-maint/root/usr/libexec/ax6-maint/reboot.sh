#!/bin/sh
logger -t ax6-maint "scheduled reboot triggered"
sync
sleep 5
reboot
