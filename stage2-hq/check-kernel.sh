#!/bin/sh
# WSL2のカーネルがVLAN・macvlan・VLAN対応ブリッジを使えるか確認する（最初に1回）
docker run --rm --privileged lab-linux sh -c '
ip link add d0 type dummy &&
ip link add link d0 name d0.10 type vlan id 10 && echo "VLAN      OK" &&
ip link add m0 link d0.10 type macvlan mode bridge && echo "macvlan   OK" &&
ip link add br0 type bridge vlan_filtering 1 && echo "VLANブリッジ OK"'
