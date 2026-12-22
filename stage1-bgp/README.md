# 段階1-2: BGPで2回線の冗長化（stage1-bgp）

段階1-1のOSPFの三角形（自社 AS65001）に、ISP役の r4（AS65002）を2回線でつなぐ。
「行きも帰りも主系(r2)を使い、主系が切れたら副系(r3)に切り替わる」ことを確かめる。

## 構成
```
        AS65001（社内: OSPF + iBGP）
             r1 (10.0.0.1) ... 192.168.1.0/24 を広報
            /  \
          r2 -- r3
 (primary) |    | (backup)        eBGP 2本
            \  /
             r4 (10.0.0.4) ... 203.0.113.0/24 を広報
        AS65002（ISP）
```
| リンク | サブネット |
|---|---|
| r1 eth1 – r2 eth1 | 10.1.12.0/30 |
| r1 eth2 – r3 eth1 | 10.1.13.0/30 |
| r2 eth2 – r3 eth2 | 10.1.23.0/30 |
| r2 eth3 – r4 eth1（主系） | 172.16.24.0/30 |
| r3 eth3 – r4 eth2（副系） | 172.16.34.0/30 |

## 設計（ここが面接で話すところ）
| 方向 | やりたいこと | 方法 | どこで |
|---|---|---|---|
| 行き（社内→ISP） | r2から出る | r4から受けた経路の **LOCAL_PREF を200**（既定は100）にする。AS内で大きいほうが優先 | r2 の `route-map PRIMARY-IN` |
| 帰り（ISP→社内） | r2に戻ってくる | r3からr4へ出す経路に **AS_PATH を2回足す**（プリペンド）。r4から見るとr3経由が遠回りに見える | r3 の `route-map BACKUP-OUT` |

- iBGPはループバック同士でつなぐ（`update-source`）。物理リンクが1本切れてもOSPFで迂回できるので、セッションが切れない
- r2・r3は `next-hop-self`: r4から受けた経路の次の宛先を自分に書き換えてiBGPで配る（r1が172.16.x.xを知らなくても届く）

---

## 手順

### 0. 準備
段階1-1（stage1-ospf）のラボは止めておく（`clab destroy -t ../stage1-ospf/ospf.clab.yml --cleanup`）。
`lab-linux` イメージは段階1-1で作ったものを使う。

### 1. 起動する
```bash
cd ~/NW_practice/stage1-bgp
clab deploy -t bgp.clab.yml
```
**期待**: `clab-bgp-r1`〜`r4` の4台が `running`。

### 2. BGPのセッションを確認する
```bash
docker exec clab-bgp-r1 vtysh -c "show ip bgp summary"
docker exec clab-bgp-r4 vtysh -c "show ip bgp summary"
```
**期待**: Neighbor ごとの `State/PfxRcd` が**数字**（受け取った経路の数）。`Active` や `Connect` なら、まだつながっていない。
**分かること**: r1は r2・r3 とiBGP、r4は r2・r3 とeBGPでつながっている。
（ネスペ: BGPは TCP 179番でつなぐ。状態は Idle → Connect/Active → OpenSent → OpenConfirm → Established）

### 3. 行きの経路（社内→ISP）を見る
```bash
docker exec clab-bgp-r1 vtysh -c "show ip bgp"
docker exec clab-bgp-r1 vtysh -c "show ip bgp 203.0.113.0/24"
```
**期待**:
- 203.0.113.0/24 の候補が2つ。`>`（ベスト）が付くのは Next Hop **10.0.0.2**（r2）
- 詳しく見ると、r2経由は `localpref 200`、r3経由は `localpref 100`

**分かること**: LOCAL_PREFが大きいr2経由が選ばれた ＝ 行きは主系。

### 4. 帰りの経路（ISP→社内）を見る
```bash
docker exec clab-bgp-r4 vtysh -c "show ip bgp"
```
**期待**:
- 192.168.1.0/24 の候補が2つ。ベストは **172.16.24.1**（r2）
- r3経由のほうは Path が `65001 65001 65001`（プリペンドで長くなっている）

**分かること**: AS_PATHが短いr2経由が選ばれた ＝ 帰りも主系。

### 5. 疎通を確かめる
```bash
docker exec clab-bgp-r1 ping -c 3 -I 192.168.1.1 203.0.113.1
docker exec clab-bgp-r1 traceroute -n -s 192.168.1.1 203.0.113.1
```
**期待**: ping が返る。traceroute は r2（10.1.12.2）を通って r4 へ。

### 6. 障害: 主系（r2–r4）を切る
別の端末で ping を流しっぱなしにしておく:
```bash
docker run --rm --net container:clab-bgp-r1 lab-linux ping -i 0.2 -I 192.168.1.1 203.0.113.1
```
元の端末で主系を切る:
```bash
docker exec clab-bgp-r2 ip link set eth3 down
docker exec clab-bgp-r1 vtysh -c "show ip bgp 203.0.113.0/24"
docker exec clab-bgp-r4 vtysh -c "show ip bgp"
```
**期待**:
- r1 のベストが Next Hop **10.0.0.3**（r3）に変わる
- r4 の 192.168.1.0/24 のベストが **172.16.34.1**（r3、プリペンドされた経路しか残っていない）
- ping は少し欠けたあと復旧する

ping を `Ctrl + C` で止め、**欠けた数 × 0.2秒 ≒ 切り替わりにかかった時間** を記録に書く。

### 7. 元に戻す
```bash
docker exec clab-bgp-r2 ip link set eth3 up
docker exec clab-bgp-r1 vtysh -c "show ip bgp 203.0.113.0/24"    # 少し待つとベストが10.0.0.2に戻る
```

### 8. まとめて確認・結果を保存する
```bash
./verify.sh | tee ../results/stage1-bgp-verify-$(date +%Y%m%d).txt
./verify.sh --failover | tee ../results/stage1-bgp-failover-$(date +%Y%m%d).txt
```

### 9. 片付け
```bash
clab destroy -t bgp.clab.yml --cleanup
```

---

## 発展（余裕があれば）
- **BGPのパケットを見る**: `docker run --rm --net container:clab-bgp-r2 lab-linux tcpdump -ni eth3 -c 6 tcp port 179`（KEEPALIVEが流れている）
- **プリペンドを外してみる**: r3 の `neighbor 172.16.34.2 route-map BACKUP-OUT out` を消すと、r4から見て2本が同じ長さになり、帰りがどちらになるかはBGPの選択ルールの後半（ルーターIDなど）で決まる
- **主系を切ったときに何秒かかるか**を、OSPFの切り替え（段階1-1）と比べる

## 記録（やったら書く）
| 日付 | やったこと | 結果 | つまずき・分かったこと |
|---|---|---|---|
| | verify.sh | OK __ / NG __ | |
| | 主系断（手順6） | 欠けたping __ 個（≒ __ 秒） | |

## この段階で使った技術・コマンド
- ネスペ: iBGP/eBGP、AS、LOCAL_PREF、AS_PATHプリペンド、next-hop-self、ループバック間のiBGP、マルチホーム（2回線の主系/副系）、ベストパスの選び方
- LinuC: `ping -I`（送信元を指定）、`traceroute -s`、`ip link set`、`docker run --net container:`、`tcpdump`
