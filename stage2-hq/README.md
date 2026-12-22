# 段階2: 本社LAN（VLAN・VRRP・DHCP）

## 構成図
```
              r4 (AS65002, 203.0.113.0/24)
             /  \
       主系 r2——r3 副系        ← 段階1と同じ
             \  /
              r1  本社ルーター（192.168.0.0/16 を広報）
         eth3 /  \ eth4
            cs1   cs2   コアL3SW（VRRP）
         eth2 \   / eth2   トランク(VLAN10,20)
               sw1      アクセスL2SW
          /     |     \
       pc1    pc2    srv1(DHCP)
     VLAN10  VLAN20  トランク
```

## 設計
| VLAN | 用途 | サブネット | VIP(GW) | cs1 | cs2 | VRRP Master | DHCP範囲 |
|---|---|---|---|---|---|---|---|
| 10 | 社員 | 192.168.10.0/24 | .1 | .2 (優先度150) | .3 (100) | cs1 | .100〜.199 |
| 20 | 開発 | 192.168.20.0/24 | .1 | .2 (100) | .3 (150) | cs2 | .100〜.199 |

| リンク | サブネット |
|---|---|
| r1 eth3 – cs1 eth1 | 10.1.101.0/30 |
| r1 eth4 – cs2 eth1 | 10.1.102.0/30 |
| srv1 | 192.168.10.10 / 192.168.20.10 |

- VLANごとにMasterを分けて、2台とも働かせる（負荷分散）
- cs1/cs2の/24はOSPFでr1へ。r1は192.168.0.0/16にまとめてBGPで外へ
- VRRPの仮想MAC: VRID10=00:00:5e:00:01:0a、VRID20=00:00:5e:00:01:14（FRRはmacvlanにVIPを置く方式）

## 動かし方（リポジトリ NW_practice の中で）
```bash
cd ~/NW_practice
docker build -t lab-linux images/lab-linux
sh stage2-hq/check-kernel.sh        # OKが3行出ればよい
cd stage2-hq && clab deploy -t hq.clab.yml
```
止めるときは `clab destroy -t hq.clab.yml --cleanup`。VRRPが `Initialize` のままなら `sh fix-vrrp.sh`。

## 検証で見るもの
| # | コマンド | 期待 |
|---|---|---|
| 1 | `docker exec clab-hq-cs1 vtysh -c "show vrrp"` | VRID10=Master、VRID20=Backup（cs2は逆） |
| 2 | `docker exec clab-hq-pc1 dhclient -v eth1` | 192.168.10.1xx を取得 |
| 3 | `docker exec clab-hq-pc1 ip route` | default via 192.168.10.1 |
| 4 | `docker exec clab-hq-pc1 ping -c3 192.168.20.100` 前後 | VLAN間通信できる |
| 5 | `docker exec clab-hq-pc1 ping -c3 203.0.113.1` | 社外（r4）まで届く |
| 6 | pc1でping継続中に `docker exec clab-hq-cs1 ip link set eth2 down` | 数秒の欠けでcs2がMasterに |
| 7 | `docker exec clab-hq-cs1 ip link set eth2 up` | cs1がMasterに戻る（プリエンプト） |

## 分かった課題（記録用）
- 【修正済み 12/21】初版ではcs1/cs2が社外(203.0.113.0/24)への経路を持たず、管理用eth0の既定経路に流れて #5 が失敗する作りだった。
  r1で `default-information originate always`（OSPFで既定経路を配る）＋ cs1/cs2で `ip route del default` に修正。
  確認: `docker exec clab-hq-cs1 ip route show default` → `via 10.1.101.1 dev eth1 proto ospf`
- FRRのVRRPはアップリンク（cs1 eth1）断を検知しない → cs1のeth1を切ってもMasterのまま、通信はOSPFで迂回
