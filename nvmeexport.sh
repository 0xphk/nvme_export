#!/usr/bin/env bash
# helper script to export nvme blockdev over tcp
#
# dependencies:
#   - server: nvmetcli
#   - client: nvme-cli
#
#                                       2024 phk

ADRFAM=ipv4
TRTYPE=tcp
TRSVCID=4420
DEV=/dev/nvme0n1
HOSTIP=0.0.0.0

DM='\e[2;38;5;10m'
RD='\e[1;31m'
GN='\e[1;19m'
RS='\e[0m'

NQN="$(cat /etc/nvme/hostnqn)"
HID="$(cat /etc/nvme/hostid)"

ROOT=0; [[ $EUID -eq 0 ]] && ROOT=1
CLI=0; [[ $(which nvmetcli 2>/dev/null) ]] && CLI=1
ACTIVE=0; [[ -f /sys/kernel/config/nvmet/ports/0/subsystems/testnqn/namespaces/1/enable ]] && ACTIVE=1
TRADDR=0.0.0.0; [[ $ACTIVE -eq 1 ]] && TRADDR=${HOSTIP}
COMP=0; [[ $(complete -p | grep nvmeexport) ]] && COMP=1

#complete -p | grep nvmeexport && echo 1
#COMP=0
#if [[ ! -z $1 && $1 == "comp" ]]; then
#  if complete -p | grep nvmeexport; then
#    COMP=1
#    echo -e "\n${DM}  bash-completion already active$CMP${RS}\n"
#  else
#    echo -e "${DM}"
#    read -n1 -sp "  activate bash-completion for future use? [Y]" Yy
#    case $Yy in
#      Y|y) echo -e "\n  enabling bash-completion${RS}" && complete -W "enable disable list help" nvmeexport.sh && COMP=1;;
#      *) echo -e "\n  not enabling :(${RS}";;
#    esac
#  fi
#fi

help() {
  echo -e "
  helper script to export nvme disk over tcp ${DM}(requires root permissions)${RS}\n
  usage : ${0##*/} [enable|disable|list|(-h|--help|help)]${DM}\n
  stats : [root=$ROOT]  [cli=$CLI]  [device=$DEV]  [traddr=$TRADDR]  [trsvcid=$TRSVCID]  [trtype=$TRTYPE]  [addr_fam=$ADRFAM]\n"
  [[ $ACTIVE -eq 1 ]] && echo -e "          ${GN}[active=$ACTIVE]${RS}  ${DM}[$TRADDR]  [hostid=$HID]  [$NQN]${RS}"
  [[ $COMP -eq 1 ]] && echo -e "${DM}  bash-completion active${RS}\n"
  [[ $CLI -eq 0 ]] && echo -e "${RD}  nvmetcli${DM} not installed, list & disable options not available${RS}\n"
  echo -e "${DM}  2024 phk${RS}\n"
  exit 0
}
([[ -z $1 ]] || [[ ! -z $1 && $1 =~ ^(-h|--help|help)$ ]]) && help

[[ $ROOT != 1 ]] && echo -e "${RD}\n  must be run as root, exiting..\n${RS}" && exit 1

list() {
  [[ $CLI -eq 0 ]] && echo "nvmetcli not installed, list option not available" && exit 1
  echo -e "\ncurrent target configuration"; nvmetcli ls; echo ""
  exit 0
}
[[ ! -z $1 && $1 == "list" ]] && list

disable() {
  [[ $ACTIVE -eq 0 ]] && echo -e "\n${DM}  target not active${RS}\n" && exit 0
  [[ $CLI -eq 0 ]] && echo "${RD}  nvmetcli${DM} not installed, disable option not available\n${RS}" && exit 1
  echo -e "\ncurrent target configuration"; nvmetcli ls
  echo -ne "clearing target configuration\r"; sleep 1
  nvmetcli clear && echo -e "nvme target configuration cleared"
  echo -e "\ncurrent target configuration"; nvmetcli ls; echo ""
  exit 0
}
[[ ! -z $1 && $1 == "disable" ]] && disable

enable() {
  [[ $ACTIVE -eq 1 ]] && echo -e "\n${DM}  target already active\n\n  ${GN}[active=$ACTIVE]  [$TRADDR]  [hostid=$HID]  [$NQN]${RS}\n" && exit 0
  if modprobe nvmet_tcp && modprobe nvme_tcp; then
    if ! cd /sys/kernel/config/nvmet; then echo "chdir '/sys/kernel/config/nvmet' failed"; exit 1; fi
    if ! mkdir ports/0; then echo "mkdir 'ports/0' failed"; exit 1; fi
    if ! cd ports/0; then echo "chdir 'ports/0' failed"; exit 1; fi
    if ! echo "$ADRFAM" > addr_adrfam; then echo "add addr_adrfam ($ADRFAM) failed"; exit 1; fi
    if ! echo "$TRADDR" > addr_traddr; then echo "add addr_traddr ($TRADDR) failed"; exit 1; fi
    if ! echo "$TRSVCID" > addr_trsvcid; then echo "add addr_trsvcid ($TRSVCID) failed"; exit 1; fi
    if ! echo "$TRTYPE" > addr_trtype; then echo "add addr_trtype ($TRTYPE) failed"; exit 1; fi
    if ! cd /sys/kernel/config/nvmet/subsystems; then echo "chdir '/sys/kernel/config/nvmet/subsystems' failed"; exit 1; fi
    if ! mkdir testnqn; then echo "mkdir 'testnqn' failed"; exit 1; fi
    if ! echo 1 >testnqn/attr_allow_any_host; then echo "add attr_allow_any_host failed"; exit 1; fi
    if ! mkdir testnqn/namespaces/1; then echo "mkdir 'testnqn/namespaces/1' failed"; exit 1; fi
    if ! cd testnqn; then echo "chdir 'testnqn' failed"; exit 1; fi
    if ! echo "$DEV" > namespaces/1/device_path; then echo "export device_path failed"; exit 1; fi
    if ! echo 1 > namespaces/1/enable; then echo "enable namespace failed"; exit 1; fi
    if ! ln -s "../../subsystems/testnqn" /sys/kernel/config/nvmet/ports/0/subsystems/testnqn; then echo "set symlink failed"; exit 1; fi
    [[ -f /sys/kernel/config/nvmet/ports/0/subsystems/testnqn/namespaces/1/enable ]] && ACTIVE=1 && TRADDR=${HOSTIP}
    echo -e "\n${GN}  [active=$ACTIVE]  ${DM}[$TRADDR]  [hostid=$HID]  [$NQN]${RS}\n
  export successfull, on remote-side, make sure nvme_tcp module is loaded (modprobe nvme_tcp), then issue either:\n
  ${DM}[discover target]${RS}
    nvme discover -t ${TRTYPE} -a ${TRADDR} -s ${TRSVCID}
  ${DM}[connect target]${RS}
    nvme connect-all  -t ${TRTYPE} -a ${TRADDR} -s ${TRSVCID}
  ${DM}[disconnect target]${RS}
    nvme disconnect-all\n"
    exit 0
  else
    echo -e "modules not loaded, exit 1"; exit 1
  fi
}
[[ ! -z $1 && $1 == "enable" ]] && enable
