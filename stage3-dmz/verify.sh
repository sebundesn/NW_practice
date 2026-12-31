#!/usr/bin/env bash
# 段階3（stage3-dmz）の確認をまとめて実行し、OK/NGを一覧にする
#
#   ./verify.sh              ふだんの確認（ラボの状態は変えない）
#   ./verify.sh -v           NGだった項目のコマンドと出力も表示する
#   ./verify.sh --failover   主系回線とVRRPのMasterを一時的に落とし、切り替わるか試す
#
# 「期待=NG」の項目は、つながらない（拒否される）のが正しい項目。
#   例: 社外から社内へは入れない、社外向けDNSに社内の名前は載っていない

set -u
LAB=corp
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
export -f on vrrp_state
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
  echo "ラボが起動していません。先に: clab deploy -t corp.clab.yml" >&2
  exit 1
fi
stopped=$(printf '%s\n' "$nodes" | awk '$2 != "running" {print $1}' | tr '\n' ' ')
if [ -n "$stopped" ]; then
  echo "止まっているノードがあります: $stopped" >&2
  echo "PCの再起動などで止まったラボは、docker start では元に戻りません（ノード間のリンクが消えるため）。" >&2
  echo "作り直してください: clab destroy -t corp.clab.yml --cleanup && clab deploy -t corp.clab.yml" >&2
  exit 1
fi

echo "準備: 経路が揃うのを待ちます（最大60秒）"
wait_until 60 "on r4 vtysh -c 'show ip bgp' | grep -q 198.51.100.0/24" \
  || echo "  （60秒待ってもr4に経路が来ません。そのまま続けます）"

echo "準備: pc1・pc2 でDHCPを取り直します"
for pc in pc1 pc2; do
  on "$pc" sh -c 'dhclient -r eth1 >/dev/null 2>&1; timeout 20 dhclient -1 eth1 >/dev/null 2>&1' || true
done
P1=$(on pc1 ip -4 -o addr show eth1 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n 1)
P2=$(on pc2 ip -4 -o addr show eth1 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n 1)
echo "  pc1=${P1:-取得できず}  pc2=${P2:-取得できず}"

# ---------------------------------------------------------------- 1. 経路
section "1. 経路（OSPF・BGP）"
check 1-1 ok "cs1の既定経路はOSPFでr1から来ている" \
  "on cs1 ip route show default | grep -q 'via 10.1.101.1'"
check 1-2 ok "ISP(r4)に会社の公開アドレス198.51.100.0/24が届いている" \
  "on r4 vtysh -c 'show ip bgp' | grep -q '198.51.100.0/24'"
check 1-3 ng "ISP(r4)に社内の私設アドレス(192.168.x.x)は出ていない" \
  "on r4 vtysh -c 'show ip bgp' | grep -q '192\.168\.'"
check 1-4 ok "r1から社外へは主系（r2・eth1）を通る" \
  "on r1 ip route get 203.0.113.10 | grep -q 'dev eth1'"

# ---------------------------------------------------------------- 2. LAN
section "2. VLAN・VRRP・DHCP（段階2の部分）"
check 2-1 ok "VRRPのMaster: VLAN10はcs1、VLAN20はcs2" \
  "vrrp_state cs1 | grep -qx '10 Master' && vrrp_state cs2 | grep -qx '20 Master'"
check 2-2 ok "pc1がVLAN10のアドレスをDHCPで取得" \
  "on pc1 ip -4 addr show eth1 | grep -q 'inet 192\.168\.10\.1[0-9][0-9]/24'"
check 2-3 ok "pc2がVLAN20のアドレスをDHCPで取得" \
  "on pc2 ip -4 addr show eth1 | grep -q 'inet 192\.168\.20\.1[0-9][0-9]/24'"
check 2-4 ok "pc1の既定経路は仮想IP 192.168.10.1" \
  "on pc1 ip route show default | grep -q 'via 192.168.10.1'"
check 2-5 ok "VLAN間通信（pc1→pc2）" \
  "[ -n '$P2' ] && on pc1 ping -c 2 -W 2 '$P2'"

# ---------------------------------------------------------------- 3. DNS
section "3. DNS（社内向け unbound と 社外向け BIND を分ける）"
check 3-1 ok "pc1はDHCPで配られた社内DNS(srv1)を使っている" \
  "on pc1 grep -q 'nameserver 192.168.10.10' /etc/resolv.conf"
check 3-2 ok "社内から引くと www.corp.example = 192.168.100.10（内部ビュー）" \
  "[ \"\$(on pc1 dig +short www.corp.example @192.168.10.10)\" = 192.168.100.10 ]"
check 3-3 ok "社外から引くと www.corp.example = 198.51.100.10（外部ビュー）" \
  "[ \"\$(on ext1 dig +short www.corp.example @198.51.100.10)\" = 198.51.100.10 ]"
check 3-4 ng "社外向けDNSに社内の名前(srv1)は載っていない" \
  "on ext1 dig +short srv1.corp.example @198.51.100.10 | grep -q ."
check 3-5 ok "社外向けDNSは再帰問い合わせを断る（オープンリゾルバ対策）" \
  "on ext1 dig example.com @198.51.100.10 | grep -q 'status: REFUSED'"
check 3-6 ok "社外向けDNSはゾーン転送(AXFR)を断る" \
  "on ext1 dig axfr corp.example @198.51.100.10 | grep -q 'Transfer failed'"

# ---------------------------------------------------------------- 4. Web・NAT
section "4. Web・NAT"
check 4-1 ok "社内→DMZのWeb（名前で接続。送信元は社内のアドレスのまま）" \
  "on pc1 curl -s -m 5 http://www.corp.example/ | grep -q 'server=dmz1 client=192.168.10.'"
check 4-2 ok "社外→公開Web（静的NAT 198.51.100.10→192.168.100.10）" \
  "on ext1 curl -s -m 5 http://198.51.100.10/ | grep -q 'server=dmz1 client=203.0.113.10'"
check 4-3 ok "社内→社外のWeb（NAPT。送信元が198.51.100.1に変わる）" \
  "on pc1 curl -s -m 5 http://203.0.113.10/ | grep -q 'server=ext1 client=198.51.100.1'"
check 4-4 ng "社内から公開アドレス198.51.100.10へは届かない（だから内部DNSは私設アドレスを返す）" \
  "on pc1 curl -s -m 3 http://198.51.100.10/"

# ---------------------------------------------------------------- 5. FW
section "5. ファイアウォール（r1のnftables）"
check 5-1 ok "社内→DMZ は通す（pc1→dmz1）" \
  "on pc1 ping -c 1 -W 2 192.168.100.10"
check 5-2 ng "DMZ→社内 は止める（dmz1→srv1）" \
  "on dmz1 ping -c 1 -W 2 192.168.10.10"
check 5-3 ng "DMZ→社外 も止める（公開サーバから外へは出さない）" \
  "on dmz1 curl -s -m 3 http://203.0.113.10/"
check 5-4 ng "FWの外側(r2)→社内 は止める（r2→srv1）" \
  "on r2 ping -c 1 -W 2 192.168.10.10"
check 5-5 ok "社外→公開サーバの80番は開いている" \
  "on ext1 nc -z -w 2 198.51.100.10 80"
check 5-6 ng "社外→公開サーバの許可していないポート(22)は閉じている" \
  "on ext1 nc -z -w 2 198.51.100.10 22"

# ---------------------------------------------------------------- 6. 切り替え
if [ "$FAILOVER" -eq 1 ]; then
  section "6. 冗長化の切り替え試験（一時的に落として戻す）"

  echo "  主系(r2-r4)を切断します。pc1→ext1へ0.2秒間隔でpingを打ち続けます"
  on pc1 sh -c 'ping -i 0.2 -c 75 -W 1 203.0.113.10 > /tmp/fo-bgp.txt 2>&1' &
  sleep 3
  on r2 ip link set eth3 down
  wait
  check 6-1 ok "主系断のあと、r1の出口が副系（r3・eth2）に変わった" \
    "on r1 ip route get 203.0.113.10 | grep -q 'dev eth2'"
  check 6-2 ok "主系断のあとも社外のWebに届く" \
    "on pc1 curl -s -m 5 http://203.0.113.10/ | grep -q 'server=ext1'"
  echo "      切替中のping: $(on pc1 sh -c "grep 'packets transmitted' /tmp/fo-bgp.txt")"
  on r2 ip link set eth3 up
  wait_until 30 "on r1 ip route get 203.0.113.10 | grep -q 'dev eth1'" \
    && echo "      主系を戻しました（出口がeth1に復帰）"

  echo "  cs1のLAN側(eth2)を切断します（VLAN10のMasterが落ちる）"
  on pc1 sh -c 'ping -i 0.2 -c 75 -W 1 203.0.113.10 > /tmp/fo-vrrp.txt 2>&1' &
  sleep 3
  on cs1 ip link set eth2 down
  wait
  check 6-3 ok "cs1断のあと、VLAN10のMasterがcs2に移った" \
    "vrrp_state cs2 | grep -qx '10 Master'"
  echo "      切替中のping: $(on pc1 sh -c "grep 'packets transmitted' /tmp/fo-vrrp.txt")"
  on cs1 ip link set eth2 up
  wait_until 30 "vrrp_state cs1 | grep -qx '10 Master'" \
    && echo "      cs1を戻しました（プリエンプトでMasterに復帰）"
fi

# ---------------------------------------------------------------- 結果
printf '\n結果: OK %d / NG %d\n' "$pass" "$fail"
echo
echo "[r1のFWで破棄したパケット数]"
on r1 nft list ruleset 2>/dev/null | grep -E 'counter packets' | sed 's/^[[:space:]]*/  /'
[ "$fail" -eq 0 ]
