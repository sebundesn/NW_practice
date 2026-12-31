# 段階2: 本社LAN（VLAN・VRRP・DHCP）（stage2-hq）

段階1-2のBGP網の r1 の下に、本社のLANをつなぐ。
「社員PC（VLAN10）と開発PC（VLAN20）をVLANで分け、デフォルトゲートウェイをL3スイッチ2台で冗長化し、IPアドレスはDHCPで配る」ことを確かめる。

## 構成
```
              r4 (AS65002, 203.0.113.0/24)
             /  \
       主系 r2——r3 副系        ← 段階1-2と同じ
             \  /
              r1  本社ルーター（192.168.0.0/16 をまとめてBGPで広報）
         eth3 /  \ eth4
            cs1   cs2   コアL3スイッチ（VRRP）
         eth2 \   / eth2   トランク（VLAN10・20）
               sw1      アクセスL2スイッチ（VLAN対応ブリッジ）
          /     |     \
       pc1    pc2    srv1（DHCP）
     VLAN10  VLAN20  トランク
```

| VLAN | 用途 | サブネット | ゲートウェイ（VIP） | cs1 | cs2 | VRRPのMaster | DHCPで配る範囲 |
|---|---|---|---|---|---|---|---|
| 10 | 社員 | 192.168.10.0/24 | .1 | .2（優先度150） | .3（100） | cs1 | .100〜.199 |
| 20 | 開発 | 192.168.20.0/24 | .1 | .2（100） | .3（150） | cs2 | .100〜.199 |

| リンク | サブネット・役割 |
|---|---|
| r1 eth3 – cs1 eth1 | 10.1.101.0/30（cs1のアップリンク） |
| r1 eth4 – cs2 eth1 | 10.1.102.0/30（cs2のアップリンク） |
| cs1 eth2 – sw1 eth1 | トランク（VLAN10・20にタグを付けて1本で通す） |
| cs2 eth2 – sw1 eth2 | トランク |
| pc1 eth1 – sw1 eth3 | アクセス（VLAN10） |
| pc2 eth1 – sw1 eth4 | アクセス（VLAN20） |
| srv1 eth1 – sw1 eth5 | トランク。srv1 は 192.168.10.10 と 192.168.20.10 の両方を持つ |

## 設計（ここが面接で話すところ）
| やりたいこと | 方法 | どこで |
|---|---|---|
| 部署ごとにネットワークを分ける | **VLAN**（802.1Q）。PCをつなぐポートはアクセス、スイッチ同士はトランク | sw1 の `bridge vlan`、cs1/cs2 の `eth2.10`・`eth2.20` |
| VLAN間の通信 | **L3スイッチ**（cs1/cs2）がVLANごとのインターフェースを持ってルーティングする | cs1/cs2 |
| ゲートウェイを止めない | **VRRP**。2台で1つの仮想IP（.1）と仮想MAC（00:00:5e:00:01:VRID）を持ち、Masterが落ちたらBackupが引き継ぐ | cs1/cs2 の `vrrp 10`・`vrrp 20` |
| 2台とも働かせる | VLANごとに **Masterを逆にする**（VLAN10はcs1、VLAN20はcs2） | 優先度 150 / 100 |
| アドレスを配る | **DHCP**（dnsmasq）。ゲートウェイ（VIP）も一緒に教える | srv1 |
| LANの経路を社内に知らせる | OSPF。VLAN側は **passive**（経路は広報するが、PCとはOSPFの会話をしない） | cs1/cs2 |
| 社外に出す経路をまとめる | r1 で 192.168.0.0/16 に **集約**してBGPで出す（中の/24は外に見せない） | r1 の `ip route 192.168.0.0/16 blackhole` と `network` |
| cs1/cs2 から社外へ | r1 が OSPF で **既定経路を配る** | r1 の `default-information originate always` |

- FRRのVRRPは、Linuxの **macvlan**（1つのNICに別のMACを持つ分身を作る機能）に仮想MACとVIPを置く方式。cs1/cs2 の起動時に `vrrp10`・`vrrp20` を作っている（`hq.clab.yml` の exec）

---

## 手順

### 0. 準備
段階1のラボは止めておく。止まったまま残っているものも含めて確認する。
```bash
docker ps -a | grep clab-
```
`clab-bgp-` や `clab-ospf-` が残っていれば、それぞれのフォルダで `clab destroy -t ○○.clab.yml --cleanup`。

イメージと、WSL2のカーネルの機能を確認する（`~/NW_practice` で）。
```bash
cd ~/NW_practice
docker build -t lab-linux images/lab-linux
sh stage2-hq/check-kernel.sh
```
**期待**: `VLAN OK`・`macvlan OK`・`VLANブリッジ OK` の3行。
**分かること**: 段階2で使う3つの機能（VLANのタグ付け、macvlan、VLANを理解するブリッジ）をこのカーネルが持っている。

### 1. 起動する
```bash
cd ~/NW_practice/stage2-hq
clab deploy -t hq.clab.yml
```
**期待**: 10台（r1〜r4、cs1、cs2、sw1、srv1、pc1、pc2）ができる。

ログに出る `ERRO` のうち、次の2つ（cs1・cs2）は**害がない**。
```
ERRO Failed to execute command command="ip route del default" node=cs1 rc=2
  │ RTNETLINK answers: No such process
```
「消そうとした既定経路が最初から無かった」という意味で、目的（管理用 eth0 の既定経路を使わせない）はもう満たされている。
これ以外の `ERRO` が出たら、止めて原因を調べる（下の「分かった課題」も参照）。

### 2. VLAN（L2）を見る
```bash
docker exec clab-hq-sw1 bridge vlan show
docker exec clab-hq-cs1 ip -d link show eth2.10
```
**期待**:
- sw1 の eth3 は `10 PVID Egress Untagged`、eth4 は `20 PVID Egress Untagged`（アクセスポート）
- sw1 の eth1・eth2・eth5 には `10` と `20` がある（トランク。`1 PVID Egress Untagged` も残っているが使っていない）
- cs1 の eth2.10 に `vlan protocol 802.1Q id 10`

| 表示 | 意味 |
|---|---|
| `PVID` | タグの付いていないフレームが入ってきたら、このVLANとして扱う |
| `Egress Untagged` | このポートから出すときはタグを外す（PCはタグを知らないので） |
| 数字だけ（`10`・`20`） | タグを付けたまま通す（トランク） |

**分かること**: PCはVLANを意識しない。sw1が「eth3から来たものはVLAN10」と決め、cs1/cs2・srv1へはタグ付きで1本のケーブルに混ぜて送っている。
（ネスペ: 802.1Qタグは4バイトでイーサネットのヘッダに入る。VLAN IDは12ビットで1〜4094）

### 3. OSPFと経路を見る
```bash
docker exec clab-hq-cs1 vtysh -c "show ip ospf neighbor"
docker exec clab-hq-cs1 ip route show default
docker exec clab-hq-r1 ip route show 192.168.10.0/24
docker exec clab-hq-r4 vtysh -c "show ip bgp"
```
**期待**:
- cs1 のOSPFネイバーは **r1（10.0.0.1）だけ**で `Full/-`。VLAN側（eth2.10・eth2.20）は passive なので、ネイバーはできない
- cs1 の既定経路は `default via 10.1.101.1 dev eth1 proto ospf`（r1 が配ったもの）
- r1 から 192.168.10.0/24 へは `nexthop via 10.1.101.2`（cs1）と `nexthop via 10.1.102.2`（cs2）の**2本**（ECMP）
- r4 には `192.168.0.0/16` だけが届き、192.168.10.0/24 などの細かい経路は来ていない

**分かること**:
- passive にすると「このネットワークはここにある」とは広報するが、PCが並ぶVLANにOSPFのパケット（Hello）を流さない。PCのふりをした機器とOSPFでつながってしまう危険も防げる
- 帰りの通信は、cs1・cs2 のどちらを通ってもよい（どちらもVLAN10に直接つながっている）
- 社外には集約した /16 だけを見せる。中の作りを外に見せず、経路の数も減らせる

### 4. VRRPを見る
```bash
docker exec clab-hq-cs1 vtysh -c "show vrrp summary"
docker exec clab-hq-cs2 vtysh -c "show vrrp summary"
docker exec clab-hq-cs1 vtysh -c "show vrrp"
docker exec clab-hq-cs1 ip -br link show type macvlan
```
**期待**:
- cs1 は VRID 10 が **Master**、VRID 20 が **Backup**。cs2 はその逆
- `State (v6)` が `Initialize` なのは気にしなくてよい（IPv6は使っていない）
- `show vrrp` で `Virtual MAC (v4)` が `00:00:5e:00:01:0a`、`VRRP interface (v4)` が `vrrp10`、`Priority 150`、`Preempt Mode Yes`、`Advertisement Interval 1000 ms`
- macvlan の `vrrp10`（MAC `…:0a`）と `vrrp20`（MAC `…:14`）がある

`Initialize` のままなら `sh fix-vrrp.sh` で設定を入れ直す。

**分かること**:
- 仮想MACは `00:00:5e:00:01` ＋ VRID（16進数）と決まっている。10 → `0a`、20 → `14`
- Masterは1秒ごとに「生きている」という広告（Advertisement）を 224.0.0.18 に送っている。Backupはそれを聞いて待機している

パケットで見る（任意。cs2 の VLAN10 側で、cs1 の広告を受け取っている様子）:
```bash
docker run --rm --net container:clab-hq-cs2 lab-linux tcpdump -ni eth2.10 -c 3 ip proto 112
```
**期待**: `192.168.10.2 > 224.0.0.18: VRRPv3, Advertisement, vrid 10, prio 150, intvl 100cs`
（VRRPは IPプロトコル番号112。OSPFの89と同じく、TCP・UDPではない）

### 5. DHCPでアドレスをもらう
```bash
docker exec clab-hq-pc1 dhclient -v eth1
docker exec clab-hq-pc2 dhclient -v eth1
docker exec clab-hq-pc1 ip -br addr show eth1
docker exec clab-hq-pc2 ip -br addr show eth1
```
**期待**:
- `DHCPDISCOVER` → `DHCPOFFER` → `DHCPREQUEST` → `DHCPACK` の順に出て、最後に `bound to 192.168.10.1xx`
- pc1 は 192.168.10.100〜199、pc2 は 192.168.20.100〜199 のどれか（どれになるかは dnsmasq が決める。**.100 とは限らない**ので、記録に実際の値を書く）

サーバ側の記録も見る:
```bash
docker exec clab-hq-srv1 tail -n 20 /var/log/dnsmasq.log
```

**分かること**:
- DHCPはまだアドレスの無いPCが使うので、最初はブロードキャスト（0.0.0.0 → 255.255.255.255、UDP 68→67）
- DHCPはルーターを越えない。サーバを別のネットワークに置くなら、ルーターに **DHCPリレー**（Ciscoなら `ip helper-address`）が要る。ここでは srv1 が両方のVLANに足を出しているので、リレーなしで届く

DORAをパケットで見る（任意）: 別の端末で次を動かしてから、pc1 で `dhclient -r eth1` → `dhclient -v eth1`。
```bash
docker exec clab-hq-srv1 tcpdump -ni eth1.10 port 67 or port 68
```

### 6. ゲートウェイ（VIP）の正体を見る
```bash
docker exec clab-hq-pc1 ip route
docker exec clab-hq-pc1 ping -c 1 192.168.10.1
docker exec clab-hq-pc1 ip neigh
docker exec clab-hq-sw1 bridge fdb show br br0 | grep 00:00:5e
```
**期待**:
- pc1 の既定経路は `default via 192.168.10.1 dev eth1`（DHCPで教わったVIP）
- `ip neigh` で 192.168.10.1 の MAC が **00:00:5e:00:01:0a**（仮想MAC）
- sw1 は仮想MACの場所を覚えている: `00:00:5e:00:01:0a dev eth1 vlan 10`（**cs1** 側のポート）、`00:00:5e:00:01:14 dev eth2 vlan 20`（**cs2** 側のポート）

**分かること**: PCが知っているのは「VIPと仮想MAC」だけ。実際にどちらのスイッチが受け取るかは、sw1 がその仮想MACをどのポートで覚えているかで決まる。Masterが変わっても、PCの設定もARPの表も変えなくてよい。
もし `00:00:5e:00:01:0a` が eth2（cs2 側）に出ていたら、VLAN10 の通信を cs2 が受けている。設計と違うので記録して調べる。

### 7. VLAN間で通信する
pc2 のアドレスは毎回同じとは限らないので、取り出して変数に入れる。
```bash
P2=$(docker exec clab-hq-pc2 ip -4 -o addr show eth1 | awk '{print $4}' | cut -d/ -f1)
echo $P2
docker exec clab-hq-pc1 ping -c 3 $P2
docker exec clab-hq-pc1 traceroute -n $P2
```
（`$( )` はコマンドの出力をそこに入れる、`awk '{print $4}'` は4列目を取り出す、`cut -d/ -f1` は `/` で区切った1つ目）

**期待**:
- ping が返る。`ttl=63`
- traceroute は1つ目が **cs1**（`192.168.10.2` か `192.168.10.1`）、2つ目が pc2

**分かること**:
- 行き（pc1→pc2）は VLAN10 の Master の **cs1** がルーティングする
- 帰り（pc2→pc1）は、pc2 のゲートウェイ（VLAN20 の Master）の **cs2** を通る。逆向きの `docker exec clab-hq-pc2 traceroute -n 192.168.10.1xx`（pc1のアドレス）で確かめられる
- VLANごとにMasterを分けたので、2台とも働いている

### 8. 社外（r4）まで通信する
```bash
docker exec clab-hq-pc1 ping -c 3 203.0.113.1
docker exec clab-hq-pc1 traceroute -n 203.0.113.1
```
**期待**:
- ping が返る。`ttl=61`
- traceroute: cs1（192.168.10.2 か .1）→ r1（10.1.101.1）→ r2（10.1.12.2、主系）→ 203.0.113.1
  （ルーターは「返事を送り出すインターフェースのアドレス」で答える。r1 は pc1 への帰り道が2本（ECMP）なので、10.1.102.1 と出ることもある）

**分かること**:
- `ttl=61` は、r4 が 64 で返した返事が r2 → r1 → cs（cs1 か cs2）で1つずつ減った結果
- 段階1-2で作った「行きも帰りも主系（r2）」が、社員PCからの通信でもそのまま効いている

### 9. 障害1: VLAN10 の Master（cs1 の LAN 側）を落とす
別の端末で ping を流しっぱなしにする（`-D` 時刻つき、`-O` 返ってこなかった番号も表示、`-i 0.2` 0.2秒ごと）:
```bash
docker exec clab-hq-pc1 ping -D -O -i 0.2 203.0.113.1
```
元の端末で cs1 の LAN 側を切り、5秒ほど待ってから状態を見る:
```bash
docker exec clab-hq-cs1 ip link set eth2 down
docker exec clab-hq-cs2 vtysh -c "show vrrp summary"
docker exec clab-hq-sw1 bridge fdb show br br0 | grep 00:00:5e
```
**期待**:
- cs2 が VRID 10 でも **Master** になる（両方のVLANのMaster）
- sw1 が `00:00:5e:00:01:0a` を **eth2**（cs2 側）で覚え直している
- ping は数秒欠けたあと戻る

ping を `Ctrl + C` で止め、**欠けた数 × 0.2秒 ≒ 切り替わりにかかった時間** を記録に書く。

**分かること**:
- Backup は、Masterの広告が「3回分＋少し」来ないと Master になる（Master_Down_Interval ＝ 3 × 1秒 ＋ (256 − 優先度100) ÷ 256秒 ≒ **3.6秒**）。実際はこれに、sw1 の覚え直しや経路の更新の時間が足される
- cs2 は Master になると、仮想MACからARP（Gratuitous ARP）を出して、sw1 に「この MAC はこっち」と知らせる
- PC側は何も変えていないのに、通信が戻る

### 10. 元に戻す（プリエンプト）
```bash
docker exec clab-hq-cs1 ip link set eth2 up
docker exec clab-hq-cs1 vtysh -c "show vrrp summary"    # 数秒待つと VRID 10 が Master に戻る
```
**分かること**: 優先度が高い cs1 が戻ってくると、Masterを取り返す（**プリエンプト**）。取り返さない設定（`no vrrp 10 preempt`）にすると、戻るときの切り替え（瞬断）を1回減らせる。どちらにするかは設計の判断。

### 11. 障害2: 弱点を確かめる（cs1 のアップリンクを落とす）
別の端末で手順9と同じ ping を流し、cs1 の **r1 側**（eth1）を切る:
```bash
docker exec clab-hq-cs1 ip link set eth1 down
docker exec clab-hq-cs1 vtysh -c "show vrrp summary"
docker exec clab-hq-cs1 ip route show default
docker exec clab-hq-pc1 ping -c 3 $P2    # $P2 は手順7で作った変数（同じ端末で）
```
**期待（＝弱点）**:
- cs1 は VRID 10 の **Master のまま**
- cs1 の既定経路が**消えている**（何も表示されない）
- pc1 から社外への ping は止まり、ときどき `From 192.168.10.2（か .1） Destination Net Unreachable` が出る（ルーターはエラーを出しすぎないよう間引くので、毎回ではない）
- pc1 → pc2（VLAN間）は通る

**分かること**:
- VRRP が見ているのは「LAN側でMasterの広告が届くか」だけ。cs1 は LAN 側では元気なので、cs2 は引き継がない
- cs1 のOSPFネイバーは r1 だけ（VLAN側は passive）。r1 とのリンクが切れると、cs1 は社外への道をすべて失う。cs2 経由で迂回する道も無い
- `Net Unreachable`（経路が無い）と `Host Unreachable`（経路はあるが相手が見つからない）は、原因の場所が違う

元に戻す:
```bash
docker exec clab-hq-cs1 ip link set eth1 up
docker exec clab-hq-cs1 ip route show default    # 数秒で via 10.1.101.1 が戻る
```
直し方は下の「発展」に書いた。

### 12. まとめて確認・結果を保存する
```bash
./verify.sh | tee ../results/stage2-hq-verify-$(date +%Y%m%d).txt
./verify.sh --failover | tee ../results/stage2-hq-failover-$(date +%Y%m%d).txt
```
`--failover` は、手順9〜11（Master断・プリエンプト・アップリンク断）を自動でやって元に戻す。手順11の「社外へ届かない」は**期待=NG**の項目（弱点が再現できたらOKと表示される）。

### 13. 片付け
```bash
clab destroy -t hq.clab.yml --cleanup
```

---

## 発展（余裕があれば）
- **弱点を直す（どちらか）**。直したら手順11をやり直し、verify.sh の 6-6 の期待を `ng` から `ok` に変える
  - A. cs1 と cs2 を直接つなぐリンク（例: `cs1:eth3 – cs2:eth3`、10.1.112.0/30）を足し、OSPF を張る。cs1 のアップリンクが切れても、cs2 → r1 へ迂回できる
  - B. アップリンクが切れたら VRRP の優先度を下げて、cs2 に Master を譲る（Ciscoの `track` の考え方）。FRRのVRRPにはこの機能が無いので、アップリンクを見張って `vrrp 10 priority 90` に変えるスクリプトを書く
- **切り替えを速くする**: cs1/cs2 で `vrrp 10 advertisement-interval 100`（単位はミリ秒）にして、手順9の欠けがどう変わるか比べる。短くするほど、一瞬の遅れを故障と勘違いしやすくなる
- **プリエンプトを止める**: `no vrrp 10 preempt` で手順10の動きがどう変わるか見る
- **ブロードキャストドメインを確かめる**: pc1 で `ping -b -c 2 192.168.10.255` を打ちながら、pc2 で tcpdump。VLANが違うと届かない
- STP・LACP は「段階2+」でこの構成に足す（docs/ROADMAP.md）

## 記録（やったら書く）
| 日付 | やったこと | 結果 | つまずき・分かったこと |
|---|---|---|---|
| | verify.sh | OK __ / NG __ | |
| | DHCP（手順5） | pc1 = __ / pc2 = __ | |
| | Master断（手順9） | 欠けたping __ 個 × 0.2秒（≒ __ 秒） | |
| | アップリンク断（手順11） | 社外へ届いた？ __ | |

## 分かった課題（記録用）
- 【修正済み 12/21】初版では cs1/cs2 が社外（203.0.113.0/24）への経路を持たず、手順8が失敗する作りだった。r1 で `default-information originate always`（OSPFで既定経路を配る）に修正。
  cs1/cs2 の exec の `ip route del default` は、起動時に `No such process` になる（消す経路が最初から無い。害はない）。
- 【修正済み 12/27】`hq.clab.yml` の macvlan 作成に `addrgenmode random`（IPv6 のリンクローカルアドレスの作り方の指定）が付いていて、IPv6 が使えない環境で `Address family not supported by protocol` になり、vrrp10/vrrp20 が作れなかった。IPv4 の VRRP には不要なので削除（段階3の `corp.clab.yml` も同じ）。
- 【弱点・未対策】cs1 のアップリンク（eth1）が切れても VRRP は Master のまま。VLAN側は passive で cs1–cs2 間に OSPF が無いので迂回もできず、VLAN10 から社外への通信が止まる（手順11で再現）。直し方は「発展」。
  ※初版のREADMEには「OSPFで迂回する」と書いていたが、誤りだった。

## この段階で使った技術・コマンド
- ネスペ: VLAN（802.1Q、アクセス／トランク、PVID）、L3スイッチによるVLAN間ルーティング、VRRP（VIP・仮想MAC・優先度・プリエンプト・Master_Down_Interval・Gratuitous ARP）、DHCP（DORA・リレー）、OSPF passive、経路集約、ECMP、ICMP（Net／Host Unreachable）
- LinuC: `ip link add … type vlan / macvlan / bridge`、`ip -d link`、`bridge vlan`、`bridge fdb`、`ip neigh`、`dhclient`、`dnsmasq`、`sysctl`、`tcpdump`、`traceroute`、`$( )`、`awk`、`cut`
