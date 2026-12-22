# 段階1-1: OSPF（stage1-ospf）

ルーター3台を三角形につなぎ、OSPFで経路を自動で作らせる。
リンクを1本切って、経路が別の道に切り替わることを確かめる。

## 構成
```
        r1 (10.0.0.1)
  eth1 /          \ eth2
      /            \
 r2 (10.0.0.2) -- r3 (10.0.0.3)
          eth2   eth2
```
| リンク | サブネット | 両端 |
|---|---|---|
| r1 eth1 – r2 eth1 | 10.1.12.0/30 | r1 = .1、r2 = .2 |
| r1 eth2 – r3 eth1 | 10.1.13.0/30 | r1 = .1、r3 = .2 |
| r2 eth2 – r3 eth2 | 10.1.23.0/30 | r2 = .1、r3 = .2 |

- 全部 OSPF のエリア0。ループバック（10.0.0.x/32）もOSPFで広報する
- `point-to-point`（DR/BDRの選出をしない）、hello 1秒・dead 4秒（障害に早く気づくよう短くしている）

---

## 手順

### 0. 準備（最初の1回）
```bash
cd ~/NW_practice
docker version          # Client と Server の両方が表示されればOK
clab version            # containerlab のバージョンが出ればOK
docker build -t lab-linux images/lab-linux   # パケットを見る道具（tcpdump）入りのイメージ
```
- containerlab が入っていなければ https://containerlab.dev/install/ の手順で入れる
- 前に作ったラボが**止まったまま残っている**と、同じ名前のラボの起動でエラーになる。`docker ps -a | grep clab-` で確認し、残っていれば `clab destroy --all --cleanup`（`docker ps` だけだと止まっているコンテナは見えない）
- 以下で「権限がない」と言われたら、`clab` の前に `sudo` を付ける

### 1. 起動する
```bash
cd ~/NW_practice/stage1-ospf
clab deploy -t ospf.clab.yml
```
**期待**: 最後に表が出て、`clab-ospf-r1`〜`r3` の3台が `running`。
**分かること**: YAMLに書いた機器と配線どおりに、コンテナ3台と仮想ケーブル3本ができた。

### 2. ルーターの中に入って設定を見る
```bash
docker exec -it clab-ospf-r1 vtysh
```
vtysh の中で:
```
show running-config
show interface brief
exit
```
**期待**: `frr.conf` に書いたアドレスとOSPFの設定が見える。eth1・eth2・lo が `up`。
**分かること**: vtysh はCisco風のコマンドでFRRを操作する入口。

### 3. OSPFの隣接（ネイバー）を確認する
```bash
docker exec clab-ospf-r1 vtysh -c "show ip ospf neighbor"
```
**期待**: 10.0.0.2 と 10.0.0.3 の2行。State が `Full`。
**分かること**: 隣のルーターと「Full＝情報を全部交換し終えた」状態。point-to-point なので DR/BDR は `-` になる。
（ネスペ: 隣接の状態は Init → 2-Way → ExStart → Exchange → Loading → Full）

### 4. OSPFのデータベース（LSDB）を見る
```bash
docker exec clab-ospf-r1 vtysh -c "show ip ospf database"
```
**期待**: Router Link States に 10.0.0.1・10.0.0.2・10.0.0.3 の3つ。
**分かること**: 3台が同じ「地図」（LSA）を持っていて、そこから各自が最短経路を計算している（SPF）。

### 5. 経路表を見る（FRRとLinuxの両方）
```bash
docker exec clab-ospf-r1 vtysh -c "show ip route"
docker exec clab-ospf-r1 ip route
```
**期待**:
- `O>*` の行に 10.0.0.2/32（eth1経由）、10.0.0.3/32（eth2経由）
- 10.1.23.0/30 は eth1経由とeth2経由の**2本**が並ぶ（距離が同じなので両方使う＝ECMP）
- `ip route` にも同じ経路が `proto ospf` で入っている（ECMPの経路は `nexthop via ...` が2行）

**分かること**: FRRは経路を「決める」だけで、決めた経路はLinuxカーネルの経路表に入り、実際の転送はカーネルがする。

### 6. 疎通を確かめる
```bash
docker exec clab-ospf-r1 ping -c 3 -I 10.0.0.1 10.0.0.3
docker exec clab-ospf-r1 traceroute -n 10.0.0.3
```
**期待**: ping が返る。traceroute は1ホップ（直結のr3）。

### 7. OSPFのパケットを見る
```bash
docker run --rm --net container:clab-ospf-r1 lab-linux tcpdump -ni eth1 -c 4 ip proto 89
```
**期待**: 1秒ごとに `OSPFv2, Hello` が流れる（宛先は 224.0.0.5）。89はOSPFのプロトコル番号。
**分かること**: hello-interval 1秒のとおりに挨拶を送り合っている。
（`--net container:` は、r1と同じネットワーク名前空間に一時的に入る方法。LinuC 2.06 のコンテナの仕組み）

### 8. 障害: r1–r2 のリンクを切る
別の端末で ping を流しっぱなしにしておく:
```bash
docker run --rm --net container:clab-ospf-r1 lab-linux ping -i 0.2 -I 10.0.0.1 10.0.0.2
```
元の端末でリンクを切る:
```bash
docker exec clab-ospf-r1 ip link set eth1 down
docker exec clab-ospf-r1 vtysh -c "show ip ospf neighbor"
docker exec clab-ospf-r1 vtysh -c "show ip route 10.0.0.2"
```
**期待**:
- ネイバーが 10.0.0.3 の1つだけになる
- 10.0.0.2 への経路が **eth2（r3経由）** に切り替わる
- ping は少し欠けたあと、また返り始める（r1→r3→r2 の遠回り）

ping を `Ctrl + C` で止めると、最後に `xx packets transmitted, yy received` が出る。
**欠けた数 × 0.2秒 ≒ 切り替わりにかかった時間**。記録に書く。

### 9. 元に戻す
```bash
docker exec clab-ospf-r1 ip link set eth1 up
docker exec clab-ospf-r1 vtysh -c "show ip ospf neighbor"     # 数秒で2つに戻る
```

### 10. まとめて確認・結果を保存する
```bash
./verify.sh | tee ../results/stage1-ospf-verify-$(date +%Y%m%d).txt
./verify.sh --failover | tee ../results/stage1-ospf-failover-$(date +%Y%m%d).txt
```

### 11. 片付け
```bash
clab destroy -t ospf.clab.yml --cleanup
```

---

## 発展（余裕があれば）
- **dead-interval を体感する**: リンクは切らずにhelloだけ落とす。
  `docker run --rm --cap-add NET_ADMIN --net container:clab-ospf-r1 lab-linux tc qdisc add dev eth1 root netem loss 100%`
  → 約4秒（dead-interval）後にネイバーが消える。戻すときは同じコマンドの `add ... loss 100%` を `del dev eth1 root` に変える
- **コストを変える**: r1 の eth1 に `ip ospf cost 100` を設定すると、10.0.0.2 へも r3 経由になる（vtysh で `configure terminal` → `interface eth1` → `ip ospf cost 100`）

## 記録（やったら書く）
| 日付 | やったこと | 結果 | つまずき・分かったこと |
|---|---|---|---|
| | verify.sh | OK __ / NG __ | |
| | リンク断（手順8） | 欠けたping __ 個（≒ __ 秒） | |

## この段階で使った技術・コマンド
- ネスペ: OSPF（エリア、隣接の状態、LSA・LSDB、SPF、コスト、ECMP、hello/dead間隔）、経路の切り替わり
- LinuC: `ip addr`・`ip route`・`ip link set`・`ping`・`traceroute`・`tcpdump`・`docker exec`・`docker run --net container:`（名前空間）
