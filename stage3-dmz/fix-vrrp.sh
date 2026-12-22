#!/bin/sh
# show vrrp が Initialize のままのときだけ使う: VRRP設定を入れ直す
for n in cs1 cs2; do
  docker exec clab-corp-$n vtysh -c 'conf t' \
    -c 'interface eth2.10' -c 'no vrrp 10' -c 'interface eth2.20' -c 'no vrrp 20'
  docker exec clab-corp-$n vtysh -f /etc/frr/frr.conf
done
