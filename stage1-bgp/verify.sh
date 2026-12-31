#!/usr/bin/env bash
# 段階1-2（stage1-bgp）の確認をまとめて実行し、OK/NGを一覧にする
#
#   ./verify.sh              ふだんの確認（ラボの状態は変えない）
#   ./verify.sh -v           NGだった項目のコマンドと出力も表示する
#   ./verify.sh --failover   主系（r2–r4）を一時的に切り、副系（r3）に切り替わるか試す

set -u
LAB=bgp
VERBOSE=0
FAILOVER=0
for a in "$@"; do
  case "$a" in
    -v) VERBOSE=1 ;;
    --failover) FAILOVER=1 ;;
    -h|--help) sed -n '2,7p' "$0"; exit 0 ;;
    *) echo "不明なオプション: $a" >&2; exit 2 ;;
  esac
done

# ノードの中でコマンドを実行する（例: on r1 ip route）
on() { local node=$1; shift; docker exec "clab-$LAB-$node" "$@"; }
export -f on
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
wait_until() {
  local limit=$1 i=0; shift
  until bash -c "$*" >/dev/null 2>&1; do
    i=$((i + 1)); [ "$i" -ge "$limit" ] && return 1; sleep 1
  done
}

# BGPのネイバーのうち、つながっている（State/PfxRcd が数字の）ものを数える
#   bgp_up ノード ネイバーのアドレス（正規表現）
bgp_up() {
  on "$1" vtysh -c 'show ip bgp summary' | grep -E "^($2) " | grep -cvE 'Idle|Connect|Active|Open|never'
}
export -f bgp_up

# ラボのノードが全部「running」かを確かめる（止まったノードがあると確認にならない）
nodes=$(docker ps -a --filter "name=clab-$LAB-" --format '{{.Names}} {{.State}}')
if [ -z "$nodes" ]; then
  echo "ラボが起動していません。先に: clab deploy -t bgp.clab.yml" >&2
  exit 1
fi
stopped=$(printf '%s\n' "$nodes" | awk '$2 != "running" {print $1}' | tr '\n' ' ')
if [ -n "$stopped" ]; then
  echo "止まっているノードがあります: $stopped" >&2
  echo "PCの再起動などで止まったラボは、docker start では元に戻りません（ノード間のリンクが消えるため）。" >&2
  echo "作り直してください: clab destroy -t bgp.clab.yml --cleanup && clab deploy -t bgp.clab.yml" >&2
  exit 1
fi
echo "準備: BGPのセッションがそろうのを待ちます（最大60秒）"
wait_until 60 "[ \"\$(bgp_up r4 '172\.16\.24\.1|172\.16\.34\.1')\" = 2 ] && [ \"\$(bgp_up r1 '10\.0\.0\.2|10\.0\.0\.3')\" = 2 ]" \
  || echo "  （60秒待ってもそろいません。そのまま続けます）"

section "1. セッション"
check 1-1 ok "r1 の iBGP（r2・r3）が2つともつながっている" \
  "[ \"\$(bgp_up r1 '10\.0\.0\.2|10\.0\.0\.3')\" = 2 ]"
check 1-2 ok "r4 の eBGP（主系・副系）が2つともつながっている" \
  "[ \"\$(bgp_up r4 '172\.16\.24\.1|172\.16\.34\.1')\" = 2 ]"
check 1-3 ok "OSPFの隣接（r1のネイバー2つがFull）" \
  "[ \"\$(on r1 vtysh -c 'show ip ospf neighbor' | grep -c Full)\" = 2 ]"

section "2. 行き（社内→ISP）は主系"
check 2-1 ok "r1 のベストは r2 経由（LOCAL_PREF 200）" \
  "on r1 vtysh -c 'show ip bgp 203.0.113.0/24' | grep -q 'localpref 200.*best'"
check 2-2 ok "r1 から 203.0.113.1 へは eth1（r2側）を通る" \
  "on r1 ip route get 203.0.113.1 | grep -q 'dev eth1'"

section "3. 帰り（ISP→社内）は主系"
check 3-1 ok "r4 から 192.168.1.0/24 へは 172.16.24.1（r2）を通る" \
  "on r4 ip route get 192.168.1.1 | grep -q 'via 172.16.24.1'"
check 3-2 ok "r4 が受けた r3 経由の経路はプリペンドされている（65001 65001 65001）" \
  "on r4 vtysh -c 'show ip bgp 192.168.1.0/24' | grep -q '65001 65001 65001'"

section "4. 疎通"
check 4-1 ok "社内(192.168.1.1) → ISP(203.0.113.1)" \
  "on r1 ping -c 2 -W 2 -I 192.168.1.1 203.0.113.1"

if [ "$FAILOVER" -eq 1 ]; then
  section "5. 切り替え試験（主系 r2–r4 を切って戻す）"
  echo "  192.168.1.1 → 203.0.113.1 へ0.2秒間隔でpingを打ちながら、3秒後に主系を切ります"
  docker run --rm --net "container:clab-$LAB-r1" lab-linux \
    ping -i 0.2 -c 75 -W 1 -I 192.168.1.1 203.0.113.1 > /tmp/stage1-bgp-fo.txt 2>&1 &
  sleep 3
  on r2 ip link set eth3 down
  wait
  check 5-1 ok "主系断のあと、r1 の出口が eth2（r3側）に変わった" \
    "on r1 ip route get 203.0.113.1 | grep -q 'dev eth2'"
  check 5-2 ok "主系断のあと、r4 からの帰りは 172.16.34.1（r3）" \
    "on r4 ip route get 192.168.1.1 | grep -q 'via 172.16.34.1'"
  check 5-3 ok "主系断のあとも届く" "on r1 ping -c 2 -W 2 -I 192.168.1.1 203.0.113.1"
  echo "      切替中のping: $(grep 'packets transmitted' /tmp/stage1-bgp-fo.txt)"
  on r2 ip link set eth3 up
  wait_until 60 "on r1 ip route get 203.0.113.1 | grep -q 'dev eth1'" \
    && echo "      主系を戻しました（出口がeth1に復帰）"
fi

printf '\n結果: OK %d / NG %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
