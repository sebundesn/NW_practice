#!/usr/bin/env bash
# 段階2（stage2-hq）の確認をまとめて実行し、OK/NGを一覧にする
#
#   ./verify.sh              ふだんの確認（pc1・pc2のDHCPだけ取り直す）
#   ./verify.sh -v           NGだった項目のコマンドと出力も表示する
#   ./verify.sh --failover   VRRPのMaster断・プリエンプト・アップリンク断を試して元に戻す
#
# 「期待=NG」の項目は、つながらないのが正しい項目。
#   例: 社外に社内の細かい経路は出ていない、アップリンク断で社外へ届かない（分かっている弱点）

set -u
LAB=hq
VERBOSE=0
FAILOVER=0
for a in "$@"; do
  case "$a" in
    -v) VERBOSE=1 ;;
    --failover) FAILOVER=1 ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "不明なオプション: $a" >&2; exit 2 ;;
  esac
done

# ノードの中でコマンドを実行する（例: on pc1 ip route）
on() { local node=$1; shift; docker exec "clab-$LAB-$node" "$@"; }
# VRRPの状態を「VRID 状態」の形で出す（例: 10 Master）
vrrp_state() {
  on "$1" vtysh -c 'show vrrp' | awk '/Virtual Router ID/{id=$NF} /Status \(v4\)/{print id, $NF}'
}
# sw1 が仮想MACをどのポートで覚えているか（例: fdb_port 00:00:5e:00:01:0a 10 → eth1）
fdb_port() {
  on sw1 bridge fdb show br br0 | awk -v m="$1" -v v="$2" '
    $1 == m { d = ""; vl = ""
              for (i = 2; i < NF; i++) { if ($i == "dev") d = $(i+1); if ($i == "vlan") vl = $(i+1) }
              if (vl == v) { print d; exit } }'
}
export -f on vrrp_state fdb_port
export LAB

pass=0
fail=0
# check 番号 期待(ok|ng) 説明 コマンド（文字列で渡す）
check() {
  local no=$1 want=$2 desc=$3 cmd=$4 out got
  out=$(bash -c "$cmd" 2>&1)
  if [ $? -eq 0 ]; then got=ok; else got=ng; fi
  if [ "$got" = "$want" ]; then
    printf ' OK  %-4s %s\n' "$no" "$desc"
    pass=$((pass + 1))
  else
    printf ' NG  %-4s %s（期待=%s 実際=%s）\n' "$no" "$desc" "$want" "$got"
    fail=$((fail + 1))
    if [ "$VERBOSE" -eq 1 ]; then
      printf '        $ %s\n' "$cmd"
      printf '%s\n' "$out" | head -n 8 | sed 's/^/        /'
    fi
  fi
}
section() { printf '\n[%s]\n' "$1"; }
# 条件が満たされるまで最大N秒待つ（wait_until 秒数 コマンド）
wait_until() {
  local limit=$1 i=0; shift
  until bash -c "$*" >/dev/null 2>&1; do
    i=$((i + 1)); [ "$i" -ge "$limit" ] && return 1; sleep 1
  done
}

# ---------------------------------------------------------------- 準備
# ラボのノードが全部「running」かを確かめる（止まったノードがあると確認にならない）
nodes=$(docker ps -a --filter "name=clab-$LAB-" --format '{{.Names}} {{.State}}')
if [ -z "$nodes" ]; then
  echo "ラボが起動していません。先に: clab deploy -t hq.clab.yml" >&2
  exit 1
fi
stopped=$(printf '%s\n' "$nodes" | awk '$2 != "running" {print $1}' | tr '\n' ' ')
if [ -n "$stopped" ]; then
  echo "止まっているノードがあります: $stopped" >&2
  echo "PCの再起動などで止まったラボは、docker start では元に戻りません（ノード間のリンクが消えるため）。" >&2
  echo "作り直してください: clab destroy -t hq.clab.yml --cleanup && clab deploy -t hq.clab.yml" >&2
  exit 1
fi

echo "準備: OSPFの既定経路とVRRPがそろうのを待ちます（最大60秒）"
wait_until 60 "on cs1 ip route show default | grep -q 'via 10.1.101.1' && on cs2 ip route show default | grep -q 'via 10.1.102.1'" \
  || echo "  （60秒待ってもcs1/cs2に既定経路が来ません。そのまま続けます）"
wait_until 30 "vrrp_state cs1 | grep -q Master && vrrp_state cs2 | grep -q Master" \
  || echo "  （VRRPにMasterがいません。Initializeのままなら sh fix-vrrp.sh）"

echo "準備: pc1・pc2 でDHCPを取り直します"
for pc in pc1 pc2; do
  on "$pc" sh -c 'dhclient -r eth1 >/dev/null 2>&1; timeout 20 dhclient -1 eth1 >/dev/null 2>&1' || true
done
P1=$(on pc1 ip -4 -o addr show eth1 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n 1)
P2=$(on pc2 ip -4 -o addr show eth1 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n 1)
echo "  pc1=${P1:-取得できず}  pc2=${P2:-取得できず}"

# ---------------------------------------------------------------- 1. 経路
section "1. 経路（OSPF・BGP）"
check 1-1 ok "cs1のOSPFネイバーはr1（Full）" \
  "on cs1 vtysh -c 'show ip ospf neighbor' | grep -Eq '^10\.0\.0\.1 .*Full'"
check 1-2 ok "cs2のOSPFネイバーはr1（Full）" \
  "on cs2 vtysh -c 'show ip ospf neighbor' | grep -Eq '^10\.0\.0\.1 .*Full'"
check 1-3 ok "cs1の既定経路はOSPFでr1から来ている" \
  "on cs1 ip route show default | grep -q 'via 10.1.101.1'"
check 1-4 ok "r1はVLAN10・20の経路をOSPFで知っている" \
  "on r1 ip route show 192.168.10.0/24 | grep -q 'proto ospf' && on r1 ip route show 192.168.20.0/24 | grep -q 'proto ospf'"
check 1-5 ok "ISP(r4)には集約した192.168.0.0/16が届いている" \
  "on r4 vtysh -c 'show ip bgp' | grep -q '192.168.0.0/16'"
check 1-6 ng "ISP(r4)にVLANの細かい経路（192.168.10.0/24）は出ていない" \
  "on r4 vtysh -c 'show ip bgp' | grep -q '192\.168\.10\.0'"

# ---------------------------------------------------------------- 2. VLAN
section "2. VLAN（sw1・cs1）"
check 2-1 ok "sw1 eth3（pc1）はVLAN10のアクセスポート" \
  "on sw1 bridge vlan show dev eth3 | grep -q '10 PVID Egress Untagged'"
check 2-2 ok "sw1 eth4（pc2）はVLAN20のアクセスポート" \
  "on sw1 bridge vlan show dev eth4 | grep -q '20 PVID Egress Untagged'"
check 2-3 ok "sw1 eth1（cs1）はVLAN10・20を通すトランク" \
  "on sw1 bridge vlan show dev eth1 | grep -qw 10 && on sw1 bridge vlan show dev eth1 | grep -qw 20"
check 2-4 ok "cs1のeth2.10は802.1QのVLAN10" \
  "on cs1 ip -d link show eth2.10 | grep -q 'vlan protocol 802.1Q id 10'"

# ---------------------------------------------------------------- 3. VRRP
section "3. VRRP"
check 3-1 ok "VLAN10: cs1がMaster、cs2がBackup" \
  "vrrp_state cs1 | grep -qx '10 Master' && vrrp_state cs2 | grep -qx '10 Backup'"
check 3-2 ok "VLAN20: cs2がMaster、cs1がBackup" \
  "vrrp_state cs2 | grep -qx '20 Master' && vrrp_state cs1 | grep -qx '20 Backup'"
check 3-3 ok "pc1から見たゲートウェイ(192.168.10.1)のMACは仮想MAC 00:00:5e:00:01:0a" \
  "on pc1 ping -c 1 -W 2 192.168.10.1 >/dev/null; on pc1 ip neigh show 192.168.10.1 | grep -q '00:00:5e:00:01:0a'"
check 3-4 ok "sw1はVLAN10の仮想MACをcs1側(eth1)で覚えている" \
  "[ \"\$(fdb_port 00:00:5e:00:01:0a 10)\" = eth1 ]"
check 3-5 ok "sw1はVLAN20の仮想MACをcs2側(eth2)で覚えている" \
  "[ \"\$(fdb_port 00:00:5e:00:01:14 20)\" = eth2 ]"

# ---------------------------------------------------------------- 4. DHCP
section "4. DHCP"
check 4-1 ok "pc1がVLAN10のアドレス(.100〜.199)を取得" \
  "on pc1 ip -4 addr show eth1 | grep -q 'inet 192\.168\.10\.1[0-9][0-9]/24'"
check 4-2 ok "pc2がVLAN20のアドレス(.100〜.199)を取得" \
  "on pc2 ip -4 addr show eth1 | grep -q 'inet 192\.168\.20\.1[0-9][0-9]/24'"
check 4-3 ok "pc1の既定経路は仮想IP 192.168.10.1" \
  "on pc1 ip route show default | grep -q 'via 192.168.10.1'"
check 4-4 ok "pc2の既定経路は仮想IP 192.168.20.1" \
  "on pc2 ip route show default | grep -q 'via 192.168.20.1'"

# ---------------------------------------------------------------- 5. 通信
section "5. 通信"
check 5-1 ok "同じVLAN内（pc1→srv1 192.168.10.10）" \
  "on pc1 ping -c 2 -W 2 192.168.10.10"
check 5-2 ok "VLAN間（pc1→pc2）" \
  "[ -n '$P2' ] && on pc1 ping -c 2 -W 2 '$P2'"
check 5-3 ok "pc1→pc2 は cs1（VLAN10のMaster）がルーティングする" \
  "[ -n '$P2' ] && on pc1 traceroute -n -m 1 -q 1 -w 2 '$P2' | grep -Eq ' 192\.168\.10\.[12] '"
check 5-4 ok "pc2→pc1 は cs2（VLAN20のMaster）がルーティングする（行きと帰りで別の機器）" \
  "[ -n '$P1' ] && on pc2 traceroute -n -m 1 -q 1 -w 2 '$P1' | grep -Eq ' 192\.168\.20\.[13] '"
check 5-5 ok "社外へ（pc1→r4 203.0.113.1）" \
  "on pc1 ping -c 2 -W 2 203.0.113.1"
check 5-6 ok "社外へ（pc2→r4 203.0.113.1）" \
  "on pc2 ping -c 2 -W 2 203.0.113.1"

# ---------------------------------------------------------------- 6. 切り替え
if [ "$FAILOVER" -eq 1 ]; then
  section "6. 冗長化の切り替え試験（一時的に落として戻す）"

  echo "  cs1のLAN側(eth2)を切断します（VLAN10のMasterが落ちる）。pc1→r4へ0.2秒間隔でping"
  on pc1 sh -c 'ping -i 0.2 -c 75 -W 1 203.0.113.1 > /tmp/fo-vrrp.txt 2>&1' &
  sleep 3
  on cs1 ip link set eth2 down
  sleep 8
  check 6-1 ok "cs1断のあと、VLAN10のMasterがcs2に移った" \
    "vrrp_state cs2 | grep -qx '10 Master'"
  check 6-2 ok "sw1がVLAN10の仮想MACをcs2側(eth2)で覚え直した" \
    "[ \"\$(fdb_port 00:00:5e:00:01:0a 10)\" = eth2 ]"
  wait
  echo "      切替中のping: $(on pc1 sh -c "grep 'packets transmitted' /tmp/fo-vrrp.txt")"
  check 6-3 ok "切り替え後も pc1 から社外へ届く" \
    "on pc1 ping -c 2 -W 2 203.0.113.1"

  on cs1 ip link set eth2 up
  wait_until 30 "vrrp_state cs1 | grep -qx '10 Master'"
  check 6-4 ok "cs1を戻すとMasterに復帰（プリエンプト）" \
    "vrrp_state cs1 | grep -qx '10 Master'"

  echo "  cs1のアップリンク(eth1)を切断します（分かっている弱点の再現）"
  on cs1 ip link set eth1 down
  sleep 3
  check 6-5 ok "アップリンクが切れても、cs1はVLAN10のMasterのまま" \
    "vrrp_state cs1 | grep -qx '10 Master'"
  # 弱点を直したら、6-6 の期待を ng → ok に変える
  check 6-6 ng "そのため pc1 から社外へ届かない（弱点。直すまでは届かないのが正しい）" \
    "on pc1 ping -c 2 -W 2 203.0.113.1"
  check 6-7 ok "VLAN間（pc1→pc2）は通る" \
    "[ -n '$P2' ] && on pc1 ping -c 2 -W 2 '$P2'"
  on cs1 ip link set eth1 up
  wait_until 30 "on cs1 ip route show default | grep -q 'via 10.1.101.1'" \
    && echo "      アップリンクを戻しました（cs1の既定経路が復帰）"
fi

# ---------------------------------------------------------------- 結果
printf '\n結果: OK %d / NG %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
