#!/bin/sh
# WSL2のカーネルが段階3で使う機能を持っているか確認する（イメージを作った後に1回）
#   段階2: VLAN・macvlan・VLAN対応ブリッジ   段階3: nftables のNATとコネクション追跡
docker run --rm --privileged lab-server sh -c '
ip link add d0 type dummy &&
ip link add link d0 name d0.10 type vlan id 10 && echo "VLAN          OK" &&
ip link add m0 link d0.10 type macvlan mode bridge && echo "macvlan       OK" &&
ip link add br0 type bridge vlan_filtering 1 && echo "VLANブリッジ  OK"'

docker run --rm --privileged --entrypoint sh lab-frr -c '
nft add table ip t &&
nft add chain ip t post "{ type nat hook postrouting priority srcnat; }" &&
nft add rule ip t post oifname "eth1" snat to 198.51.100.1 && echo "nftables NAT  OK" &&
nft add table inet f &&
nft add chain inet f fw "{ type filter hook forward priority filter; policy drop; }" &&
nft add rule inet f fw ct state established,related accept && echo "conntrack     OK"'
