#!/usr/bin/env bash
# 段階1-1（stage1-ospf）の確認をまとめて実行し、OK/NGを一覧にする
#
#   ./verify.sh              ふだんの確認（ラボの状態は変えない）
#   ./verify.sh -v           NGだった項目のコマンドと出力も表示する
#   ./verify.sh --failover   r1–r2のリンクを一時的に切り、r3経由に切り替わるか試す

set -u
LAB=ospf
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

# ラボのノードが全部「running」かを確かめる（止まったノードがあると確認にならない）
nodes=$(docker ps -a --filter "name=clab-$LAB-" --format '{{.Names}} {{.State}}')
if [ -z "$nodes" ]; then
  echo "ラボが起動していません。先に: clab deploy -t ospf.clab.yml" >&2
  exit 1
fi
stopped=$(printf '%s\n' "$nodes" | awk '$2 != "running" {print $1}' | tr '\n' ' ')
if [ -n "$stopped" ]; then
  echo "止まっているノードがあります: $stopped" >&2
  echo "PCの再起動などで止まったラボは、docker start では元に戻りません（ノード間のリンクが消えるため）。" >&2
  echo "作り直してください: clab destroy -t ospf.clab.yml --cleanup && clab deploy -t ospf.clab.yml" >&2
  exit 1
fi
echo "準備: OSPFの隣接がそろうのを待ちます（最大30秒）"
wait_until 30 "[ \"\$(on r1 vtysh -c 'show ip ospf neighbor' | grep -c Full)\" = 2 ]" \
  || echo "  （30秒待ってもそろいません。そのまま続けます）"

section "1. OSPFの隣接"
for r in r1 r2 r3; do
  check "1-$r" ok "$r のネイバーが2つとも Full" \
    "[ \"\$(on $r vtysh -c 'show ip ospf neighbor' | grep -c Full)\" = 2 ]"
done

section "2. 経路"
check 2-1 ok "r1 → 10.0.0.2 は eth1（r2直結）を通る" \
  "on r1 ip route get 10.0.0.2 | grep -q 'dev eth1'"
check 2-2 ok "r1 → 10.0.0.3 は eth2（r3直結）を通る" \
  "on r1 ip route get 10.0.0.3 | grep -q 'dev eth2'"
check 2-3 ok "r1 → 10.1.23.0/30 は2本の等コスト経路（ECMP）" \
  "[ \"\$(on r1 ip route show 10.1.23.0/30 | grep -c nexthop)\" = 2 ]"

section "3. 疎通"
check 3-1 ok "r1(10.0.0.1) → r3(10.0.0.3)" "on r1 ping -c 2 -W 2 -I 10.0.0.1 10.0.0.3"
check 3-2 ok "r2(10.0.0.2) → r3(10.0.0.3)" "on r2 ping -c 2 -W 2 -I 10.0.0.2 10.0.0.3"

if [ "$FAILOVER" -eq 1 ]; then
  section "4. 切り替え試験（r1–r2 を切って戻す）"
  echo "  r1→r2 へ0.2秒間隔でpingを打ちながら、3秒後にr1のeth1を切ります"
  docker run --rm --net "container:clab-$LAB-r1" lab-linux \
    ping -i 0.2 -c 50 -W 1 -I 10.0.0.1 10.0.0.2 > /tmp/stage1-ospf-fo.txt 2>&1 &
  sleep 3
  on r1 ip link set eth1 down
  wait
  check 4-1 ok "リンク断のあと、r1 → 10.0.0.2 は eth2（r3経由）に変わった" \
    "on r1 ip route get 10.0.0.2 | grep -q 'dev eth2'"
  check 4-2 ok "リンク断のあとも r2 に届く" "on r1 ping -c 2 -W 2 -I 10.0.0.1 10.0.0.2"
  echo "      切替中のping: $(grep 'packets transmitted' /tmp/stage1-ospf-fo.txt)"
  on r1 ip link set eth1 up
  wait_until 30 "on r1 ip route get 10.0.0.2 | grep -q 'dev eth1'" \
    && echo "      リンクを戻しました（経路がeth1に復帰）"
fi

printf '\n結果: OK %d / NG %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
